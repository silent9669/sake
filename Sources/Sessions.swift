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
    var directDispatch: Bool? = nil
    /// Engine switches the tuner leaves alone.
    var extras: String? = nil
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
    /// The GPU's clock (share of its fastest) and power in the world, averaged.
    var gpuClock: Double? = nil
    var gpuWatts: Double? = nil

    static func == (a: SessionReport, b: SessionReport) -> Bool { a.id == b.id && a.settings == b.settings && a.gpuWatts == b.gpuWatts }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Frames the game rendered: generated frames do not count toward the goal.
    var realFPS: Double { frameGeneration ? renderFPS : fps }
    /// Played on WinMac (its play logs are named so); sessions only compare within one engine.
    var winmac: Bool { id.hasPrefix("play-winmac-") || id.hasPrefix("play-sake-") }
    var engineLabel: String { id.hasPrefix("play-sake-") ? "Sake" : winmac ? "WinMac" : "VODKA" }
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
            } else if line.contains("upload_file_minidump") || line.hasPrefix("wine: signal ")
                        || line.contains(": unhandled exception 0x") {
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

    func record(_ report: SessionReport, gpuClock: Double, gpuWatts: Double) {
        guard let i = reports.firstIndex(where: { $0.id == report.id }) else { return }
        reports[i].gpuClock = gpuClock
        reports[i].gpuWatts = gpuWatts
        save()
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
    case shadowsLow, grassHalf, directDispatch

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
        case .directDispatch: return "Direct GPU dispatch"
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
        case .directDispatch: return "arrow.right.to.line"
        }
    }

    static func ladder(for bottleneck: Bottleneck, winmac: Bool) -> [TuneStep] {
        switch bottleneck {
        case .gpuHang: return [.safeGraphics]
        case .shaders: return [.prewarm]
        // On WinMac ray tracing off swaps in an even fill light, the last resort.
        case .gpu where winmac: return [.postFX, .distance50, .directDispatch, .scalePerformance, .rayTracingOff]
        // Never ray tracing off on VODKA: the game then skips its lighting passes and the picture goes dark.
        // Most of a frame here is geometry (shadows, grass, distance), not pixels.
        case .gpu: return [.postFX, .shadowsLow, .grassHalf, .distance75, .scaleBalanced, .distance50, .scalePerformance]
        case .submission: return [.distance75, .submitAhead, .distance50]
        case .onTarget, .notEnoughData: return []
        }
    }

    @MainActor
    func isApplied(_ m: LauncherModel) -> Bool {
        let scale = m.renderScale.factor(for: m.output)
        let detail = m.settingsSnapshot.detail
        switch self {
        case .safeGraphics: return m.graphicsAPI == .metal3 && m.frameGeneration == .off
        case .prewarm: return m.prewarm
        case .postFX: return m.reducedPostFX
        case .scaleBalanced: return scale <= 0.581
        case .distance75: return detail <= 0.75
        case .rayTracingOff: return !m.rayTracing
        case .submitAhead: return m.submitAhead
        case .directDispatch: return m.directDispatch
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
        case .directDispatch: m.setOption(\.directDispatch, true)
        case .shadowsLow, .grassHalf:
            for (key, value) in gameValues { m.gameOptions.set(key, to: value) }
        case .distance75, .distance50:
            let draw: DrawScaleOption = self == .distance75 ? .p75 : .p50
            let density: DensityOption = self == .distance75 ? .p75 : .p50
            let now = m.settingsSnapshot
            if (Double(now.drawScale) ?? 1) > (Double(draw.rawValue) ?? 1) { m.setOption(\.drawScale, draw) }
            if (Double(now.crowdDensity) ?? 1) > (Double(density.rawValue) ?? 1) { m.setOption(\.crowdDensity, density) }
            if (Double(now.trafficDensity) ?? 1) > (Double(density.rawValue) ?? 1) { m.setOption(\.trafficDensity, density) }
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
         String(scale), String(detail), String(reducedPostFX), gameOptionsKey,
         String(directDispatch ?? false), extras ?? ""]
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
        case .rayTracingOff: s.rayTracing = false
        case .directDispatch: s.directDispatch = true
        case .shadowsLow, .grassHalf: s.gameOptions = (s.gameOptions ?? [:]).merging(step.gameValues) { $1 }
        case .safeGraphics, .prewarm: break
        }
        return s
    }
}

/// What each setting does to a frame's time on this Mac: a line fitted through every comparable session at once
/// (ridge regression on the logarithm of frame time). It starts from typical values and moves toward this Mac's own as
/// sessions add up, so sessions that differ in several settings count too, and one odd run cannot swing it.
struct TuneModel {
    let winmac: Bool

    /// Pixels drawn, scaling above 1080p, draw distance, crowds and traffic, post-processing, ray tracing, bounded dispatches, shadows, grass.
    private static func features(_ s: SessionSettings, winmac: Bool) -> [Double] {
        let value = { (raw: String) in Double(raw) ?? 1 }
        let size = Double((OutputSize(rawValue: s.output) ?? .p1080).size.width) / 1920
        // In units of 960 x 540. Above 1080p WinMac's engines draw no more, they scale further.
        let drawn = pow(s.scale * (winmac ? min(size, 1) : size) * 2, 2)
        return [drawn, winmac ? max(log2(size), 0) : 0, value(s.drawScale), (value(s.crowdDensity) + value(s.trafficDensity)) / 2,
                s.reducedPostFX ? 0 : 1, s.rayTracing ? 1 : 0, s.directDispatch == true ? 0 : 1,
                s.gameOptions?["grass_lod"] == "0.5" ? 0 : 1,
                TuneStep.shadowKeys.contains { s.gameOptions?[$0] == "low" } ? 0 : 1]
    }

    /// Starting guesses, from an M3 Pro: in a heavy scene Quality took 68 ms a frame and Performance 55, in a light one
    /// the pixels hardly counted; 2K took 4 ms of 80 more than 1080p.
    private static let typical = [0.2, 0.12, 0.08, 0.04, 0.01, 0.22, 0.04, 0.04, 0.05]

    private(set) var effect = Self.typical
    private(set) var sessions = 0
    /// Which settings this Mac's sessions have tried both ways; the others still use typical values.
    private(set) var measured = [Bool](repeating: false, count: Self.typical.count)

    /// Capped sessions hide what the GPU could do, crashes end early, VODKA without ray tracing skips its lighting.
    private static func usable(_ reports: [SessionReport], winmac: Bool) -> [SessionReport] {
        reports.filter {
            guard $0.winmac == winmac, let s = $0.settings else { return false }
            return (winmac || s.rayTracing) && !$0.crashed && !$0.gpuHang && $0.gameplaySeconds >= 120
                && $0.realFPS < Double(s.frameCap) * 0.95
        }
    }

    /// Rendered FPS to expect of `s` here: from the last five sessions, longer ones counting more, each carried over to
    /// `s`. A Mac with none yet is put on the scale of the M3 Pro these were measured on.
    func expectedFPS(_ s: SessionSettings, reports: [SessionReport], machine: MachineInfo = .current) -> Double {
        let recent = Self.usable(reports, winmac: winmac).sorted { $0.date > $1.date }.prefix(5)
        guard !recent.isEmpty else {
            var measured = s
            (measured.output, measured.renderScale, measured.drawScale) = ("1080p", RenderScale.quality.rawValue, "0.7")
            (measured.crowdDensity, measured.trafficDensity, measured.rayTracing) = ("0.5", "0.5", true)
            return 18.4 * machine.gpuScore / 24.3 * gain(measured, s)
        }
        let weights = recent.map { min(Double($0.gameplaySeconds) / 600, 1) }
        let logs = zip(recent, weights).map { log($0.realFPS * gain($0.settings!, s)) * $1 }
        return exp(logs.reduce(0, +) / weights.reduce(0, +))
    }

    /// Sharpest first; the last is for Macs that hold none of the others.
    static let ladder: [(output: OutputSize, scale: RenderScale)] = [
        (.p1440, .quality), (.p1440, .balanced), (.p1080, .balanced), (.p1440, .performance), (.p1080, .performance),
    ]
    /// A 46-minute session that averaged 18.4 rendered frames (37 shown) had a low of 27 shown and played well.
    static let smooth = 18.0

    func pick(from s: SessionSettings, reports: [SessionReport], machine: MachineInfo = .current) -> (output: OutputSize, scale: RenderScale) {
        Self.ladder.first { step in
            var t = s
            (t.output, t.renderScale) = (step.output.rawValue, step.scale.rawValue)
            return expectedFPS(t, reports: reports, machine: machine) >= Self.smooth
        } ?? Self.ladder.last!
    }

    init(from reports: [SessionReport], winmac: Bool) {
        self.winmac = winmac
        let usable = Self.usable(reports, winmac: winmac)
        sessions = usable.count
        guard usable.count > 1 else { return }
        let tried = usable.map { Self.features($0.settings!, winmac: winmac) }
        measured = tried[0].indices.map { i in Set(tried.map { ($0[i] * 100).rounded() }).count > 1 }
        let n = Self.typical.count
        // Identical runs differ by about 7%; an effect is within about 0.1 of its typical value.
        let prior = pow(0.07 / 0.1, 2)
        var a = [[Double]](repeating: [Double](repeating: 0, count: n + 2), count: n + 1)
        for i in 0..<n { a[i][i] = prior; a[i][n + 1] = prior * Self.typical[i] }
        for r in usable {
            let x = Self.features(r.settings!, winmac: winmac) + [1], y = log(1 / r.realFPS)
            let weight = min(Double(r.gameplaySeconds) / 600, 1)
            for i in 0...n {
                for j in 0...n { a[i][j] += weight * x[i] * x[j] }
                a[i][n + 1] += weight * x[i] * y
            }
        }
        for i in 0...n {
            let p = (i...n).max { abs(a[$0][i]) < abs(a[$1][i]) }!
            a.swapAt(i, p)
            for j in 0...n where j != i {
                let f = a[j][i] / a[i][i]
                for k in i...(n + 1) { a[j][k] -= f * a[i][k] }
            }
        }
        // No setting that draws more is taken to be faster: that is noise.
        effect = (0..<n).map { max(a[$0][n + 1] / a[$0][$0], 0) }
    }

    /// `Sake --check-tuner`: sessions made with a known cost of ray tracing give that cost back, and pixels none.
    static func check() {
        func session(_ i: Int, scale: String, rays: Bool, fps: Double) -> SessionReport {
            let s = SessionSettings(preset: "", output: "1080p", renderScale: scale, frameCap: 60, rayTracing: rays, reducedPostFX: true,
                                    textureDetail: "", drawScale: "0.5", crowdDensity: "0.5", trafficDensity: "0.5",
                                    frameGeneration: "off", graphicsAPI: "", asyncCompute: true, submitAhead: false, prewarm: true)
            return SessionReport(id: "play-winmac-\(i)", date: .now, minutes: 10, gameplaySeconds: 600, fps: fps, renderFPS: fps, low: 0,
                                 gpuBusyMs: 0, submitWaitMs: 0, draws: 0, stutters: 0, shaderStalls: 0, worstHitchMs: 0,
                                 minHeadroomMB: nil, frameGeneration: false, metal4: nil, gpuHang: false, crashed: false,
                                 samples: [], settings: s)
        }
        let runs = (0..<12).map { i in
            session(i, scale: i % 2 == 0 ? "0.58" : "0.5", rays: i % 4 < 2, fps: i % 4 < 2 ? 20 : 30)
        }
        let model = TuneModel(from: runs, winmac: true)
        let rays = model.gain(runs[0].settings!, runs[2].settings!), pixels = model.gain(runs[0].settings!, runs[1].settings!)
        precondition(abs(rays - 1.5) < 0.05, "ray tracing \(rays)")
        precondition(abs(pixels - 1) < 0.05, "pixels \(pixels)")
        precondition(model.knows(runs[0].settings!, runs[2].settings!))
        precondition(TuneModel(from: runs, winmac: false).sessions == 0)
        // The pick goes down as the sessions get slower, and to the ends of the ladder at the extremes.
        let places = [30.0, 18, 16, 8].map { fps -> Int in
            let past = [session(0, scale: "0.66666667", rays: true, fps: fps)]
            let step = TuneModel(from: past, winmac: true).pick(from: past[0].settings!, reports: past)
            return ladder.firstIndex { $0 == step }!
        }
        precondition(places == places.sorted() && places.first == 0 && places.last == ladder.count - 1, "picks \(places)")
    }

    /// Whether every setting that differs between `a` and `b` was tried both ways here.
    func knows(_ a: SessionSettings, _ b: SessionSettings) -> Bool {
        zip(measured, zip(Self.features(a, winmac: winmac), Self.features(b, winmac: winmac))).allSatisfy { $0 || $1.0 == $1.1 }
    }

    /// Expected frame-rate ratio from settings `a` to `b`.
    func gain(_ a: SessionSettings, _ b: SessionSettings, gpuLimited: Bool = true) -> Double {
        let change = zip(effect, zip(Self.features(a, winmac: winmac), Self.features(b, winmac: winmac))).map { $0 * ($1.0 - $1.1) }.reduce(0, +)
        return exp(gpuLimited ? change : change * 0.4)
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
