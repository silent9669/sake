import Foundation
import SwiftUI

// MARK: - Session reports

struct SessionSample: Codable, Hashable {
    let minute: Double
    let fps: Double
}

/// The launch options a session was played with, enough to tune from and to undo a tuning.
struct SessionSettings: Codable, Equatable {
    var preset: String
    var output: String
    var renderScale: String
    var frameCap: Int
    var rayTracing: Bool
    var reducedPostFX: Bool
    var textureDetail: String
    var drawScale: String
    var crowdDensity: String
    var trafficDensity: String
    var frameGeneration: String
    var graphicsAPI: String
    var asyncCompute: Bool
    var submitAhead: Bool
    var prewarm: Bool
    /// The game's own options the tuner changes (settings.ini); "default" values are left out.
    var gameOptions: [String: String]? = nil
}

enum Bottleneck: String, Codable {
    case notEnoughData, onTarget, gpu, submission, shaders, gpuHang

    var title: String {
        switch self {
        case .notEnoughData: return "Not enough gameplay"
        case .onTarget: return "On target"
        case .gpu: return "GPU limited"
        case .submission: return "Submission limited"
        case .shaders: return "Shader stutter"
        case .gpuHang: return "GPU hang"
        }
    }

    var detail: String {
        switch self {
        case .notEnoughData: return "Play a minute or more in the world to get a report."
        case .onTarget: return "Gameplay held your frame-rate goal."
        case .gpu: return "The GPU was busy for most of each frame. Less render work raises FPS."
        case .submission: return "The game waited on handing frames to the GPU. Fewer draws help."
        case .shaders: return "Shaders compiled during play and caused stutter."
        case .gpuHang: return "The GPU stopped responding. Safe graphics settings avoid this."
        }
    }

    var symbol: String {
        switch self {
        case .notEnoughData: return "hourglass"
        case .onTarget: return "checkmark.seal.fill"
        case .gpu: return "cpu.fill"
        case .submission: return "arrow.triangle.branch"
        case .shaders: return "sparkles"
        case .gpuHang: return "exclamationmark.octagon.fill"
        }
    }
}

struct SessionReport: Codable, Identifiable, Hashable {
    let id: String
    let date: Date
    let minutes: Double
    let gameplaySeconds: Int
    let fps: Double
    let renderFPS: Double
    let low: Double
    let gpuBusyMs: Double
    let submitWaitMs: Double
    let draws: Double
    let stutters: Int
    let shaderStalls: Int
    let worstHitchMs: Double
    let minHeadroomMB: Double?
    let frameGeneration: Bool
    let metal4: Bool?
    let gpuHang: Bool
    let crashed: Bool
    var samples: [SessionSample]
    var settings: SessionSettings?

    static func == (a: SessionReport, b: SessionReport) -> Bool { a.id == b.id && a.settings == b.settings }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Frames the game rendered: generated frames do not count toward the goal.
    var realFPS: Double { frameGeneration ? renderFPS : fps }
    /// Played on WinMac (its play logs are named so); sessions only compare within one engine.
    var winmac: Bool { id.hasPrefix("play-winmac-") }
    var frameMs: Double { realFPS > 0 ? 1000 / realFPS : 0 }

    func bottleneck(goal: Int) -> Bottleneck {
        if gpuHang { return .gpuHang }
        if gameplaySeconds < 45 || realFPS <= 0 { return .notEnoughData }
        // The goal is what the player sees: with frame generation, the doubled rate.
        if fps >= Double(goal) * 0.95 { return .onTarget }
        if shaderStalls >= 15, settings?.prewarm == false { return .shaders }
        if submitWaitMs / frameMs >= 0.3 && gpuBusyMs / frameMs < 0.3 { return .submission }
        return .gpu
    }
}

// MARK: - Log analysis

enum SessionAnalyzer {
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    private static func time(_ line: Substring) -> Date? {
        guard line.count > 19, let base = stamp.date(from: String(line.prefix(19))) else { return nil }
        var fraction = 0.0
        let rest = line.dropFirst(19)
        if rest.first == "." { fraction = Double("0" + rest.prefix { $0 == "." || $0.isNumber }) ?? 0 }
        return base.addingTimeInterval(fraction)
    }

    private static func values(_ line: Substring) -> [String: Double] {
        var out: [String: Double] = [:]
        for token in line.split(separator: " ") {
            guard let eq = token.firstIndex(of: "=") else { continue }
            let key = String(token[..<eq])
            if let v = Double(token[token.index(after: eq)...]) { out[key] = v }
        }
        return out
    }

    private static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Reads one play log. Gameplay is every second with more than 1,000 draws a frame (menus draw a handful).
    static func analyze(_ url: URL) -> SessionReport? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let text = stripANSI(String(decoding: data, as: UTF8.self))
        var first: Date?
        var last: Date?
        var gameplayStart: Date?
        var fps: [Double] = []
        var render: [Double] = []
        var busy: [Double] = []
        var submit: [Double] = []
        var draws: [Double] = []
        var samples: [SessionSample] = []
        var stutters = 0
        var shaderStalls = 0
        var worst = 0.0
        var headroom: Double?
        var generated = false
        var metal4: Bool?
        var hang = false
        var crashed = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let at = time(line)
            if let at {
                if first == nil { first = at }
                last = at
            }
            if line.contains("macOS frame rates") {
                let v = values(line)
                guard let present = v["present_fps"], let d = v["draws_per_frame"], d > 1000, let at else { continue }
                if gameplayStart == nil { gameplayStart = at }
                fps.append(present)
                render.append(v["render_fps"] ?? present)
                busy.append(v["compute_wait_graphics_avg_ms"] ?? 0)
                submit.append(v["thin_wait_avg_ms"] ?? 0)
                draws.append(d)
                if (v["generated_fps"] ?? 0) > 0.5 { generated = true }
                samples.append(SessionSample(minute: at.timeIntervalSince(first ?? at) / 60, fps: present))
            } else if line.contains("metal frame summary") {
                // WinMac: one line per 5 s, the title's own frames and the GPU's time per frame. Menus and
                // loading screens keep the GPU under 15 ms a frame.
                let v = values(line)
                guard let rate = v["fps"], let gpu = v["gpu_ms"], gpu >= 15, let at else { continue }
                if gameplayStart == nil { gameplayStart = at }
                for _ in 0..<5 {
                    fps.append(generated ? rate * 2 : rate)
                    render.append(rate)
                    busy.append(gpu)
                    submit.append(v["present_ms"] ?? 0)
                }
                samples.append(SessionSample(minute: at.timeIntervalSince(first ?? at) / 60, fps: rate))
            } else if line.contains("metal hitch:"), gameplayStart != nil {
                let dt = values(line)["ms"] ?? 0
                if dt >= 100 { stutters += 1 }
                worst = max(worst, dt)
            } else if line.contains("Frame Generation active") {
                generated = true
            } else if line.contains("hitch: frame interval"), gameplayStart != nil {
                let v = values(line)
                let dt = v["dt_ms"] ?? 0
                if dt >= 100 { stutters += 1 }
                if (v["pso_wait_ms"] ?? 0) >= 50 { shaderStalls += 1 }
                worst = max(worst, dt)
            } else if line.contains("card memory summary") {
                if let h = values(line)["min_headroom_mb"] { headroom = min(headroom ?? h, h) }
            } else if line.contains("VODKA requested D3DM_MTL4=") {
                metal4 = line.contains("D3DM_MTL4=1")
            } else if line.contains("Caused GPU Hang Error") {
                hang = true
            } else if line.contains("upload_file_minidump") || line.hasPrefix("wine: signal ") {
                crashed = true
            }
        }
        guard let start = first else { return nil }
        let sortedFPS = fps.sorted()
        let low = sortedFPS.isEmpty ? 0 : sortedFPS[Int(Double(sortedFPS.count - 1) * 0.01)]
        return SessionReport(
            id: url.lastPathComponent, date: start,
            minutes: (last ?? start).timeIntervalSince(start) / 60,
            gameplaySeconds: fps.count, fps: median(fps), renderFPS: median(render), low: low,
            gpuBusyMs: median(busy), submitWaitMs: median(submit), draws: median(draws),
            stutters: stutters, shaderStalls: shaderStalls, worstHitchMs: worst, minHeadroomMB: headroom,
            frameGeneration: generated, metal4: metal4, gpuHang: hang, crashed: crashed,
            samples: downsample(samples, to: 240), settings: nil)
    }

    private static func downsample(_ s: [SessionSample], to limit: Int) -> [SessionSample] {
        guard s.count > limit else { return s }
        let size = Double(s.count) / Double(limit)
        return (0..<limit).map { i in
            let chunk = s[Int(Double(i) * size)..<min(s.count, Int(Double(i + 1) * size))]
            return SessionSample(minute: chunk.first!.minute, fps: chunk.map(\.fps).reduce(0, +) / Double(chunk.count))
        }
    }
}

// MARK: - History

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var reports: [SessionReport] = []
    @Published private(set) var analyzing = false
    private let file: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sake", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("sessions.json")
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([SessionReport].self, from: data) {
            reports = saved.sorted { $0.date > $1.date }
        }
    }

    var latest: SessionReport? { reports.first }

    /// Analyzes play logs not in the history yet. Logs made after `since` get `settings` attached.
    func scan(_ logs: URL, settings: SessionSettings? = nil, since: Date? = nil,
              completion: @escaping ([SessionReport]) -> Void = { _ in }) {
        let known = Set(reports.map(\.id))
        let items = (try? FileManager.default.contentsOfDirectory(
            at: logs, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        let fresh = items.filter {
            $0.lastPathComponent.hasPrefix("play-") && $0.pathExtension == "log" && !known.contains($0.lastPathComponent)
        }
        guard !fresh.isEmpty else { return completion([]) }
        analyzing = true
        Task.detached(priority: .utility) {
            var made: [SessionReport] = []
            for url in fresh {
                guard var report = SessionAnalyzer.analyze(url) else { continue }
                let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                if let since, created >= since.addingTimeInterval(-5) { report.settings = settings }
                made.append(report)
            }
            let result = made.sorted { $0.date > $1.date }
            await MainActor.run {
                self.reports = (self.reports + result).sorted { $0.date > $1.date }
                self.analyzing = false
                self.save()
                completion(result)
            }
        }
    }

    func remove(_ report: SessionReport) {
        reports.removeAll { $0.id == report.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(reports) { try? data.write(to: file, options: .atomic) }
    }
}

// MARK: - Tuning

/// One change toward the frame-rate goal, ordered from least to most visible.
enum TuneStep: String, CaseIterable, Codable, Identifiable {
    case safeGraphics, prewarm, postFX, scaleBalanced, distance75, rayTracingOff, submitAhead, scalePerformance, distance50
    case shadowsLow, grassHalf

    /// The game options each step writes to settings.ini.
    static let shadowKeys = ["directional_shadow_quality", "local_shadow_quality", "shadow_grass_shadows", "shadow_soft_shadows"]
    static let gameKeys = shadowKeys + ["grass_lod"]
    var gameValues: [String: String] {
        switch self {
        case .shadowsLow: return Dictionary(uniqueKeysWithValues: Self.shadowKeys.map { ($0, "low") })
        case .grassHalf: return ["grass_lod": "0.5"]
        default: return [:]
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .safeGraphics: return "Metal 3 with frame generation off"
        case .prewarm: return "Prewarm shaders before launch"
        case .postFX: return "Depth of field and heat haze off"
        case .scaleBalanced: return "Render scale Balanced"
        case .distance75: return "Draw distance and density 75%"
        case .rayTracingOff: return "Ray tracing off"
        case .submitAhead: return "Submit ahead on"
        case .scalePerformance: return "Render scale Performance"
        case .distance50: return "Draw distance and density 50%"
        case .shadowsLow: return "Shadows low"
        case .grassHalf: return "Grass detail 50%"
        }
    }

    var symbol: String {
        switch self {
        case .safeGraphics: return "shield.lefthalf.filled"
        case .prewarm: return "flame"
        case .postFX: return "camera.filters"
        case .scaleBalanced, .scalePerformance: return "arrow.down.right.and.arrow.up.left"
        case .distance75, .distance50: return "mountain.2"
        case .rayTracingOff: return "light.beacon.max"
        case .submitAhead: return "forward.end"
        case .shadowsLow: return "shadow"
        case .grassHalf: return "leaf"
        }
    }

    static func ladder(for bottleneck: Bottleneck) -> [TuneStep] {
        switch bottleneck {
        case .gpuHang: return [.safeGraphics]
        case .shaders: return [.prewarm]
        // Never ray tracing off: the game then skips its lighting passes and the picture goes dark.
        // Most of a frame here is geometry (shadows, grass, distance), not pixels.
        case .gpu: return [.postFX, .shadowsLow, .grassHalf, .distance75, .scaleBalanced, .distance50, .scalePerformance]
        case .submission: return [.distance75, .submitAhead, .distance50]
        case .onTarget, .notEnoughData: return []
        }
    }

    @MainActor
    func isApplied(_ m: LauncherModel) -> Bool {
        func factor(_ raw: String) -> Double { Double(raw) ?? 1 }
        let scale = m.renderScale.factor(for: m.output)
        let detail = [m.drawScale.rawValue, m.crowdDensity.rawValue, m.trafficDensity.rawValue].map(factor).max() ?? 1
        switch self {
        case .safeGraphics: return m.graphicsAPI == .metal3 && m.frameGeneration == .off
        case .prewarm: return m.prewarm
        case .postFX: return m.reducedPostFX
        case .scaleBalanced: return scale <= 0.581
        case .distance75: return detail <= 0.75
        case .rayTracingOff: return !m.rayTracing
        case .submitAhead: return m.submitAhead
        case .scalePerformance: return scale <= 0.501
        case .distance50: return detail <= 0.5
        case .shadowsLow, .grassHalf:
            return gameValues.allSatisfy { key, value in m.gameOptions.options.first { $0.key == key }?.value ?? value == value }
        }
    }

    @MainActor
    func apply(_ m: LauncherModel) {
        switch self {
        case .safeGraphics:
            m.setOption(\.graphicsAPI, .metal3)
            m.setOption(\.frameGeneration, .off)
        case .prewarm: m.setOption(\.prewarm, true)
        case .postFX: m.setOption(\.reducedPostFX, true)
        case .scaleBalanced: m.setOption(\.renderScale, .balanced)
        case .scalePerformance: m.setOption(\.renderScale, .performance)
        case .rayTracingOff: m.setOption(\.rayTracing, false)
        case .submitAhead: m.setOption(\.submitAhead, true)
        case .shadowsLow, .grassHalf:
            for (key, value) in gameValues { m.gameOptions.set(key, to: value) }
        case .distance75, .distance50:
            let draw: DrawScaleOption = self == .distance75 ? .p75 : .p50
            let density: DensityOption = self == .distance75 ? .p75 : .p50
            if (Double(m.drawScale.rawValue) ?? 1) > (Double(draw.rawValue) ?? 1) { m.setOption(\.drawScale, draw) }
            if (Double(m.crowdDensity.rawValue) ?? 1) > (Double(density.rawValue) ?? 1) { m.setOption(\.crowdDensity, density) }
            if (Double(m.trafficDensity.rawValue) ?? 1) > (Double(density.rawValue) ?? 1) { m.setOption(\.trafficDensity, density) }
        }
    }
}

/// A tuning Sake applied, kept so it can be undone.
struct TuneRecord: Codable {
    let date: Date
    let steps: [TuneStep]
    let previous: SessionSettings
    let automatic: Bool
}

// MARK: - Tuning model

extension SessionSettings {
    var scale: Double { (RenderScale(rawValue: renderScale) ?? .auto).factor(for: OutputSize(rawValue: output) ?? .p1080) }
    var detail: Double { [drawScale, crowdDensity, trafficDensity].map { Double($0) ?? 1 }.max() ?? 1 }
    /// The settings that change what a session measures; the preset name and frame cap do not.
    var measured: [String] {
        [output, String(rayTracing), textureDetail, frameGeneration, graphicsAPI, String(asyncCompute), String(submitAhead),
         String(scale), String(detail), String(reducedPostFX), gameOptionsKey]
    }

    var gameOptionsKey: String {
        (gameOptions ?? [:]).filter { $0.value != "default" }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            .joined(separator: ",")
    }

    func applying(_ step: TuneStep) -> SessionSettings {
        var s = self
        switch step {
        case .scaleBalanced, .scalePerformance:
            let target = step == .scaleBalanced ? RenderScale.balanced : .performance
            if Double(target.rawValue)! < scale { s.renderScale = target.rawValue }
        case .distance75, .distance50:
            let target = step == .distance75 ? "0.75" : "0.5"
            for path in [\SessionSettings.drawScale, \.crowdDensity, \.trafficDensity]
            where (Double(s[keyPath: path]) ?? 1) > Double(target)! { s[keyPath: path] = target }
        case .postFX: s.reducedPostFX = true
        case .submitAhead: s.submitAhead = true
        case .shadowsLow, .grassHalf: s.gameOptions = (s.gameOptions ?? [:]).merging(step.gameValues) { $1 }
        case .safeGraphics, .prewarm, .rayTracingOff: break
        }
        return s
    }
}

/// What one change does to frame rate on this Mac. Starts from typical values and switches to this Mac's own
/// result once two sessions differ in that setting alone.
struct TuneModel {
    /// Share of a GPU-limited frame that grows with the number of rendered pixels. An M3 Pro measured about 0.15
    /// (19.7 FPS at 1280x720, 19.8 at 960x540): the frame is mostly geometry, so start low.
    var pixelShare = 0.3
    /// Frame-rate gain for each 25% less draw distance and density.
    var detailGain = 1.06
    var postFXGain = 1.03
    var shadowGain = 1.05
    var grassGain = 1.04
    var learned: [String] = []

    init(from reports: [SessionReport]) {
        // Capped sessions hide what the GPU could do, ray tracing off skips the game's lighting, crashes end early.
        let usable = reports.filter {
            guard let s = $0.settings else { return false }
            return s.rayTracing && !$0.crashed && !$0.gpuHang && $0.gameplaySeconds >= 120
                && $0.realFPS < Double(s.frameCap) * 0.95
        }
        var shares: [Double] = [], details: [Double] = [], posts: [Double] = [], shadows: [Double] = [], grass: [Double] = []
        for (i, a) in usable.enumerated() {
            for b in usable.dropFirst(i + 1) {
                guard let sa = a.settings, let sb = b.settings else { continue }
                let differ = zip(sa.measured, sb.measured).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
                let q = b.realFPS / a.realFPS
                switch differ {
                case [7]: shares.append((1 / q - 1) / (pow(sb.scale / sa.scale, 2) - 1))
                case [8]: details.append(pow(q, 0.25 / (sa.detail - sb.detail)))
                case [9]: posts.append(sb.reducedPostFX ? q : 1 / q)
                case [10]:
                    let a = sa.gameOptions ?? [:], b = sb.gameOptions ?? [:]
                    let keys = Set(a.keys).union(b.keys).filter { (a[$0] ?? "default") != (b[$0] ?? "default") }
                    let lowered = keys.allSatisfy { (b[$0] ?? "default") != "default" }
                    if keys.isSubset(of: TuneStep.shadowKeys) { shadows.append(lowered ? q : 1 / q) }
                    if keys == ["grass_lod"] { grass.append(lowered ? q : 1 / q) }
                default: break
                }
            }
        }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }
        if !shares.isEmpty { pixelShare = min(max(mean(shares), 0.1), 0.95); learned.append("render scale") }
        if !details.isEmpty { detailGain = min(max(mean(details), 1), 1.3); learned.append("draw distance") }
        if !posts.isEmpty { postFXGain = min(max(mean(posts), 1), 1.2); learned.append("post-processing") }
        if !shadows.isEmpty { shadowGain = min(max(mean(shadows), 1), 1.4); learned.append("shadows") }
        if !grass.isEmpty { grassGain = min(max(mean(grass), 1), 1.3); learned.append("grass") }
    }

    /// Expected frame-rate ratio from `step` on top of `s`.
    func gain(_ step: TuneStep, on s: SessionSettings, gpuLimited: Bool) -> Double {
        let after = s.applying(step)
        switch step {
        case .scaleBalanced, .scalePerformance:
            let share = gpuLimited ? pixelShare : pixelShare * 0.4
            return 1 / (1 - share + share * pow(after.scale / s.scale, 2))
        case .distance75, .distance50: return pow(detailGain, (s.detail - after.detail) / 0.25)
        case .postFX: return after.reducedPostFX != s.reducedPostFX ? postFXGain : 1
        case .submitAhead: return after.submitAhead != s.submitAhead && !gpuLimited ? 1.03 : 1
        case .shadowsLow: return after.gameOptionsKey != s.gameOptionsKey ? shadowGain : 1
        case .grassHalf: return after.gameOptionsKey != s.gameOptionsKey ? grassGain : 1
        case .safeGraphics, .prewarm, .rayTracingOff: return 1
        }
    }
}

/// The changes Sake suggests after a session, and what they should give.
struct TunePlan {
    var steps: [TuneStep] = []
    var expected: Double = 0
    var reachable = true
    /// The last tuning gained too little: undo it rather than trade more picture.
    var undo = false
    var note: String?
}
