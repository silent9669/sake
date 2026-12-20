import SwiftUI
import AppKit
import Carbon
import Combine
import CryptoKit
import Foundation

// MARK: - Paths and checks

struct RuntimePaths {
    let home: URL
    let fork: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, forkOverride: String = "") {
        self.home = home
        if !forkOverride.isEmpty {
            self.fork = URL(fileURLWithPath: (forkOverride as NSString).expandingTildeInPath).standardizedFileURL
        } else if let detected = RuntimePaths.detectFork(home: home) {
            self.fork = detected
        } else {
            self.fork = home.appendingPathComponent("vodka-macos-crossarch-quick-start")
        }
    }

    static func detectFork(home: URL) -> URL? {
        let fm = FileManager.default
        func valid(_ dir: URL) -> Bool {
            fm.isExecutableFile(atPath: dir.appendingPathComponent("start-macos.sh").path)
                && fm.fileExists(atPath: dir.appendingPathComponent("tools/macos/translator.py").path)
        }
        if let env = ProcessInfo.processInfo.environment["SAKE_FORK"], !env.isEmpty {
            let url = URL(fileURLWithPath: (env as NSString).expandingTildeInPath).standardizedFileURL
            if valid(url) { return url }
        }
        let direct = home.appendingPathComponent("vodka-macos-crossarch-quick-start")
        if valid(direct) { return direct }
        let fetched = home.appendingPathComponent("Sake/Runtime/vodka-macos-crossarch-quick-start")
        if valid(fetched) { return fetched }
        let children = (try? fm.contentsOfDirectory(
            at: home, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for child in children {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let nested = child.appendingPathComponent("vodka-macos-crossarch-quick-start")
            if valid(nested) { return nested }
        }
        return nil
    }

    var cache: URL { home.appendingPathComponent(".cache/vodka-macos") }
    var config: URL { cache.appendingPathComponent("launcher.json") }
    var binary: URL { fork.appendingPathComponent("target/x86_64-pc-windows-gnullvm/macdev/vodka.exe") }
    var wine: URL { fork.appendingPathComponent("MetalSharp-Wine.app/Contents/MacOS/wine") }
    var toolkit: URL {
        fork.appendingPathComponent("MetalSharp-Wine.app/Contents/share/metalsharp/runtime/d3dmetal-gptk4-beta4")
    }
    var fxc: URL { cache.appendingPathComponent("bin/d3dcompiler_47.dll") }
    var playLogs: URL { cache.appendingPathComponent("translator-comparison/.play/crossarch") }
}

let requiredGameFiles = [
    "MicrosoftGame.config",
    "XboxBvhBuilder.dll",
    "amd_fidelityfx_loader_xbox.dll",
    "libHttpClient.GDK.dll",
    "Bink2Scarlett.dll",
    "common.rpf"
]

let fxcSHA256 = "4432bbd1a390874f3f0a503d45cc48d346abc3a8c0213c289f4b615bf0ee84f3"
let forkArchiveURL = "https://github.com/mathiash98/vodka-macos/archive/ea9df825b610515d2d2e780d16946d65fb8db18f.tar.gz"
let forkArchiveSHA256 = "105373c554a4d2e080777cf7bc36ca2871e711f37b626728f96ba772b0785dea"
let wineArchiveURL = "https://github.com/metalsharp/MetalSharp-Wine/releases/download/v15.0/MetalSharp-Wine-15.0-arm64.zip"
let wineArchiveSHA256 = "c2b65452380dd50d2d62070a2a8423149a654b9fb319d5901d19bde6b846ae24"
let fxcURL = "https://raw.githubusercontent.com/mozilla/fxc2/807d26f4e4e9e9d0d0d6c1e05493b28eafb20e91/dll/d3dcompiler_47.dll"

func missingGameFiles(at exe: URL) -> [String] {
    let dir = exe.deletingLastPathComponent()
    return requiredGameFiles.filter { !FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
}

func findGameExecutable(in root: URL, maxDepth: Int = 4) -> URL? {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { return nil }
    var queue: [(URL, Int)] = [(root, 0)]
    while !queue.isEmpty {
        let (dir, depth) = queue.removeFirst()
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for item in items {
            if item.lastPathComponent == "game_scarlett_master.exe" { return item }
            if depth < maxDepth {
                var childIsDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: item.path, isDirectory: &childIsDir), childIsDir.boolValue {
                    let name = item.lastPathComponent
                    if name != "target" && name != "node_modules" && name != ".git" {
                        queue.append((item, depth + 1))
                    }
                }
            }
        }
    }
    return nil
}

func stripANSI(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{001B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression)
}

func readableGTKVersion(_ paths: RuntimePaths) -> String {
    let plist = paths.toolkit
        .appendingPathComponent("external/D3DMetal.framework/Versions/A/Resources/Info.plist")
    guard let data = try? Data(contentsOf: plist),
          let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let version = obj["CFBundleShortVersionString"] as? String else {
        return "missing"
    }
    return version
}

func savedGamePath(_ paths: RuntimePaths) -> String? {
    guard let data = try? Data(contentsOf: paths.config),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let game = obj["game"] as? String else { return nil }
    return URL(fileURLWithPath: game).standardizedFileURL.path
}

func configMatches(_ game: String, paths: RuntimePaths) -> Bool {
    guard let saved = savedGamePath(paths) else { return false }
    return saved == URL(fileURLWithPath: game).standardizedFileURL.path
}

func pipelineHistoryDirectory(_ paths: RuntimePaths) -> URL? {
    let caches = paths.playLogs.appendingPathComponent("cache")
    guard let items = try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil) else {
        return nil
    }
    for item in items where item.lastPathComponent.hasPrefix("d3dmetal-") {
        let pipelines = item.appendingPathComponent("pipelines")
        if FileManager.default.fileExists(atPath: pipelines.appendingPathComponent("drawn-pipelines.txt").path) {
            return pipelines
        }
    }
    return nil
}

func firstExecutable(_ candidates: [String]) -> String? {
    candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
}

func rustChannel(_ paths: RuntimePaths) -> String {
    let file = paths.fork.appendingPathComponent("rust-toolchain.toml")
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return "1.98.1" }
    for line in text.split(separator: "\n") {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("channel"),
              let l = trimmed.firstIndex(of: "\""),
              let r = trimmed.lastIndex(of: "\""), l < r else { continue }
        return String(trimmed[trimmed.index(after: l)..<r])
    }
    return "1.98.1"
}

func shellQuoted(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

// MARK: - Settings

enum Preset: String, CaseIterable, Identifiable {
    case balanced = "Balanced"
    case performance = "Max FPS"
    case fastStart = "Fast Launch"
    case fsr4 = "FSR 4"
    case custom = "Custom"

    var id: String { rawValue }

    var summary: String {
        switch self {
        case .balanced: return "Series S, 720p -> 1080p, Metal 3, VSync, full prewarm, 30 FPS cap. Stable defaults."
        case .performance: return "Series S native 720p, Metal 3, ray tracing off, reduced detail and density, 60 FPS cap. Highest FPS."
        case .fastStart: return "Series S, 720p -> 1080p, Metal 3, VSync, selective prewarm. Faster launch."
        case .fsr4: return "Series S, 720p -> 1080p, Metal 3, VSync, FSR 4 Full RG upscaling, full prewarm."
        case .custom: return "Manual settings."
        }
    }
}

enum OutputSize: String, CaseIterable, Identifiable {
    case p1080 = "1080p"
    case p720 = "720p"
    case p4k = "4k"
    var id: String { rawValue }
}

enum FSR4Mode: String, CaseIterable, Identifiable {
    case off = "off"
    case full = "full"
    case lossy = "lossy"
    case fullRG = "full-rg"
    case lite = "lite"
    case liteRG = "lite-rg"
    var id: String { rawValue }
}

enum FrameGeneration: String, CaseIterable, Identifiable {
    case off = "off"
    case x2 = "2x"
    case x3 = "3x"
    case x4 = "4x"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .x2: return "2×"
        case .x3: return "3×"
        case .x4: return "4×"
        }
    }
}

enum TextureDetailOption: String, CaseIterable, Identifiable {
    case standard = ""
    case level1 = "1 level down"
    case level2 = "2 levels down"
    var id: String { rawValue }

    var label: String { self == .standard ? "Default" : rawValue }
}

enum DrawScaleOption: String, CaseIterable, Identifiable {
    case standard = ""
    case p50 = "0.5"
    case p75 = "0.75"
    case p100 = "1.0"
    case p125 = "1.25"
    var id: String { rawValue }

    var label: String { self == .standard ? "Default" : "\(Int((Double(rawValue) ?? 1) * 100))%" }
}

enum DensityOption: String, CaseIterable, Identifiable {
    case standard = ""
    case p50 = "0.5"
    case p75 = "0.75"
    case p100 = "1.0"
    var id: String { rawValue }

    var label: String { self == .standard ? "Default" : "\(Int((Double(rawValue) ?? 1) * 100))%" }
}

enum HUDMode {
    case off
    case simple
    case full

    var next: HUDMode {
        switch self {
        case .off: return .simple
        case .simple: return .full
        case .full: return .off
        }
    }
}

enum GraphicsAPI: String, CaseIterable, Identifiable {
    case metal3 = "Metal 3"
    case metal4 = "Metal 4 (Experimental)"
    var id: String { rawValue }
}

enum AccentTheme: String, CaseIterable, Identifiable {
    case blue = "Blue"
    case purple = "Purple"
    case pink = "Pink"
    case orange = "Orange"
    case green = "Green"
    case graphite = "Graphite"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: return Color.accentColor
        case .purple: return .purple
        case .pink: return .pink
        case .orange: return .orange
        case .green: return .green
        case .graphite: return .gray
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum UIScale: Double, CaseIterable, Identifiable {
    case normal = 1.0
    case large = 1.12
    case extraLarge = 1.25
    case huge = 1.4

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .large: return "Large"
        case .extraLarge: return "XL"
        case .huge: return "Huge"
        }
    }
}

struct ToolCheck: Identifiable {
    let id: String
    let name: String
    let ok: Bool
    let detail: String
}

// MARK: - FPS stats and runtime launch wrapper

@MainActor
final class FPSStats: ObservableObject {
    @Published var presentFPS: Double = 0
    @Published var renderFPS: Double = 0
    @Published var generatedFPS: Double = 0
    @Published var p99Ms: Double = 0
    @Published var longestMs: Double = 0
    @Published var prepMs: Double = 0
    @Published var frameWaitMs: Double = 0
    @Published var psoMs: Double = 0
    @Published var drawsPerFrame: Double = 0
    @Published var dxrBuilds: Double = 0
    @Published var history: [Double] = []
    @Published var gpuHang = false
    @Published var mode: HUDMode = .off

    var frameMs: Double { presentFPS > 0 ? 1000 / presentFPS : 0 }
    var low1Percent: Double { p99Ms > 0 ? 1000 / p99Ms : 0 }

    func reset() {
        presentFPS = 0
        renderFPS = 0
        generatedFPS = 0
        p99Ms = 0
        longestMs = 0
        prepMs = 0
        frameWaitMs = 0
        psoMs = 0
        drawsPerFrame = 0
        dxrBuilds = 0
        history = []
        gpuHang = false
        mode = .off
    }
}

// Patches the runtime translator's SETTINGS in-process so launcher controls reach the game.
enum RuntimeLauncher {
    static let script = """
import importlib.util, json, os, sys
path = sys.argv[1]
spec = importlib.util.spec_from_file_location("sake_translator", path)
mod = importlib.util.module_from_spec(spec)
sys.path.insert(0, os.path.dirname(path))
spec.loader.exec_module(mod)
mod.SETTINGS.update(json.loads(os.environ.get("SAKE_RUNTIME_SETTINGS", "{}")))
sys.argv = [path] + sys.argv[2:]
try:
    mod.main()
except (OSError, ValueError, mod.subprocess.SubprocessError) as exc:
    sys.exit(f"VODKA runtime comparison: {exc}")
"""
}

func settingsJSON(_ settings: [String: String]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: settings),
          let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

enum SakeVersion {
    static func parts(_ text: String) -> [Int] {
        text.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            .split(separator: ".")
            .map { Int($0) ?? 0 }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parts(candidate)
        let b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

enum SakeUpdate {
    static func findApp(in folder: URL) -> URL? {
        guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles]) else { return nil }
        var fallback: URL?
        for case let url as URL in e where url.lastPathComponent == "Sake.app" {
            if url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path {
                return url
            }
            if fallback == nil { fallback = url }
        }
        return fallback
    }
}

// MARK: - Model

@MainActor
final class LauncherModel: ObservableObject {
    var paths: RuntimePaths = RuntimePaths()

    @Published var gamePath: String = ""
    @Published var forkPath: String = ""
    @Published var preset: Preset = .balanced { didSet { if !applyingPreset { applyPreset(preset) } } }
    @Published var output: OutputSize = .p1080
    @Published var vsync: Bool = true
    @Published var prewarm: Bool = true
    @Published var fsr4: FSR4Mode = .off
    @Published var threadQoS: Bool = true
    @Published var keepAwake: Bool = true
    @Published var frameCap: Int = 30
    @Published var frameGeneration: FrameGeneration = .off
    @Published var textureDetail: TextureDetailOption = .standard
    @Published var drawScale: DrawScaleOption = .standard
    @Published var crowdDensity: DensityOption = .standard
    @Published var trafficDensity: DensityOption = .standard
    @Published var perfOverlay: Bool = true
    @Published var graphicsAPI: GraphicsAPI = .metal3
    @Published var rayTracing: Bool = true
    @Published var framePriority: Bool = true
    @Published var reducedPostFX: Bool = false
    @Published var pipelineWorkers: String = ""
    @Published var streamedTextures: Bool = false
    @Published var sdlController: Bool = false
    @Published var stereoAudio: Bool = false
    @Published var uiScale: Double = UIScale.large.rawValue
    @Published var accent: AccentTheme = .blue
    @Published var appearance: AppearanceMode = .system

    @Published var forkReady = false
    @Published var wineReady = false
    @Published var toolkitVersion = "missing"
    @Published var binaryReady = false
    @Published var fxcReady = false
    @Published var configReady = false
    @Published var probePassed = false
    @Published var gameExecutable: URL?
    @Published var missingFiles: [String] = []
    @Published var dependencies: [ToolCheck] = []

    @Published var logText = ""
    @Published var isBusy = false
    @Published var isRunning = false
    @Published var taskLabel = ""
    @Published var updateStatus = ""
    @Published var updateAvailable: String?
    private var pendingUpdateURL: URL?
    private var pendingUpdateHash: String?
    private var isUpdating = false

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    let fps = FPSStats()
    private var hud: FPSHUDController?
    private var metricsBuffer = ""
    private var process: Process?
    private var autoInput: Pipe?
    private var applyingPreset = false
    private var f9HotKey: EventHotKeyRef?
    private var f9Handler: EventHandlerRef?

    var runningFromDiskImage: Bool { Bundle.main.bundlePath.hasPrefix("/Volumes/") }

    init() {
        loadSettings()
        paths = RuntimePaths(forkOverride: forkPath)
        refreshStatus()
        if gamePath.isEmpty { autoDetectGame() } else { setGame(gamePath) }
        probePassed = UserDefaults.standard.bool(forKey: "probePassed")
        refreshDependencies()
        installF9HotKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.checkForUpdates(silent: true)
        }
    }

    private func installF9HotKey() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), sakeF9Handler, 1, &type,
                            Unmanaged.passUnretained(self).toOpaque(), &f9Handler)
        let id = EventHotKeyID(signature: OSType(0x53414B45), id: 1)
        RegisterEventHotKey(UInt32(kVK_F9), 0, id, GetApplicationEventTarget(), 0, &f9HotKey)
    }

    var accentColor: Color { accent.color }
    var missingDependencies: [ToolCheck] { dependencies.filter { !$0.ok } }

    var gameReady: Bool {
        gameExecutable != nil && missingFiles.isEmpty
    }

    var canPlay: Bool {
        gameReady && forkReady && wineReady && binaryReady && !isBusy && !isRunning
    }

    var statusSummary: String {
        if !forkReady { return "Runtime not installed" }
        if !wineReady { return "MetalSharp-Wine missing" }
        if toolkitVersion == "missing" { return "GPTK missing" }
        if !binaryReady { return "vodka.exe not built" }
        if gameExecutable == nil { return "Game not found" }
        if !missingFiles.isEmpty { return "Game files incomplete" }
        if !configReady { return "Ready to configure" }
        return "Ready to play"
    }

    // MARK: Settings persistence

    func loadSettings() {
        let d = UserDefaults.standard
        gamePath = d.string(forKey: "gamePath") ?? ""
        forkPath = d.string(forKey: "forkPath") ?? ""
        let savedPreset = d.string(forKey: "preset").flatMap(Preset.init(rawValue:)) ?? .balanced
        output = d.string(forKey: "output").flatMap(OutputSize.init(rawValue:)) ?? .p1080
        vsync = d.object(forKey: "vsync") as? Bool ?? true
        prewarm = d.object(forKey: "prewarm") as? Bool ?? true
        fsr4 = d.string(forKey: "fsr4").flatMap(FSR4Mode.init(rawValue:)) ?? .off
        threadQoS = d.object(forKey: "threadQoS") as? Bool ?? true
        keepAwake = d.object(forKey: "keepAwake") as? Bool ?? true
        frameCap = d.object(forKey: "frameCap") as? Int ?? 30
        frameGeneration = d.string(forKey: "frameGeneration").flatMap(FrameGeneration.init(rawValue:)) ?? .off
        textureDetail = d.string(forKey: "textureDetail").flatMap(TextureDetailOption.init(rawValue:)) ?? .standard
        drawScale = d.string(forKey: "drawScale").flatMap(DrawScaleOption.init(rawValue:)) ?? .standard
        crowdDensity = d.string(forKey: "crowdDensity").flatMap(DensityOption.init(rawValue:)) ?? .standard
        trafficDensity = d.string(forKey: "trafficDensity").flatMap(DensityOption.init(rawValue:)) ?? .standard
        perfOverlay = d.object(forKey: "perfOverlay") as? Bool ?? true
        graphicsAPI = d.string(forKey: "graphicsAPI").flatMap(GraphicsAPI.init(rawValue:)) ?? .metal3
        rayTracing = d.object(forKey: "rayTracing") as? Bool ?? true
        framePriority = d.object(forKey: "framePriority") as? Bool ?? true
        reducedPostFX = d.object(forKey: "reducedPostFX") as? Bool ?? false
        streamedTextures = d.object(forKey: "streamedTextures") as? Bool ?? false
        sdlController = d.object(forKey: "sdlController") as? Bool ?? false
        stereoAudio = d.object(forKey: "stereoAudio") as? Bool ?? false
        uiScale = d.object(forKey: "uiScale") as? Double ?? UIScale.large.rawValue
        accent = d.string(forKey: "accent").flatMap(AccentTheme.init(rawValue:)) ?? .blue
        appearance = d.string(forKey: "appearance").flatMap(AppearanceMode.init(rawValue:)) ?? .system
        let workers = d.string(forKey: "pipelineWorkers") ?? ""
        pipelineWorkers = ["", "low", "medium", "high", "max"].contains(workers) ? workers : ""
        applyingPreset = true
        preset = savedPreset
        applyingPreset = false
    }

    func saveSettings() {
        let d = UserDefaults.standard
        d.set(gamePath, forKey: "gamePath")
        d.set(forkPath, forKey: "forkPath")
        d.set(preset.rawValue, forKey: "preset")
        d.set(output.rawValue, forKey: "output")
        d.set(vsync, forKey: "vsync")
        d.set(prewarm, forKey: "prewarm")
        d.set(fsr4.rawValue, forKey: "fsr4")
        d.set(threadQoS, forKey: "threadQoS")
        d.set(keepAwake, forKey: "keepAwake")
        d.set(frameCap, forKey: "frameCap")
        d.set(frameGeneration.rawValue, forKey: "frameGeneration")
        d.set(textureDetail.rawValue, forKey: "textureDetail")
        d.set(drawScale.rawValue, forKey: "drawScale")
        d.set(crowdDensity.rawValue, forKey: "crowdDensity")
        d.set(trafficDensity.rawValue, forKey: "trafficDensity")
        d.set(perfOverlay, forKey: "perfOverlay")
        d.set(graphicsAPI.rawValue, forKey: "graphicsAPI")
        d.set(rayTracing, forKey: "rayTracing")
        d.set(framePriority, forKey: "framePriority")
        d.set(reducedPostFX, forKey: "reducedPostFX")
        d.set(pipelineWorkers, forKey: "pipelineWorkers")
        d.set(streamedTextures, forKey: "streamedTextures")
        d.set(sdlController, forKey: "sdlController")
        d.set(stereoAudio, forKey: "stereoAudio")
        d.set(uiScale, forKey: "uiScale")
        d.set(accent.rawValue, forKey: "accent")
        d.set(appearance.rawValue, forKey: "appearance")
        d.set(probePassed, forKey: "probePassed")
    }

    func resetSettings() {
        let d = UserDefaults.standard
        for key in ["gamePath", "forkPath", "preset", "output", "vsync", "prewarm", "fsr4", "threadQoS",
                    "keepAwake", "frameCap", "perfOverlay", "frameGeneration", "textureDetail",
                    "drawScale", "crowdDensity", "trafficDensity", "graphicsAPI", "rayTracing",
                    "framePriority", "reducedPostFX", "pipelineWorkers", "streamedTextures",
                    "sdlController", "stereoAudio", "uiScale", "accent", "appearance",
                    "backgroundGlow", "probePassed"] {
            d.removeObject(forKey: key)
        }
        loadSettings()
        paths = RuntimePaths(forkOverride: forkPath)
        refreshStatus()
        autoDetectGame()
        refreshDependencies()
    }

    func applyPreset(_ p: Preset) {
        guard p != .custom else { return }
        switch p {
        case .balanced:
            output = .p1080; vsync = true; prewarm = true; fsr4 = .off; frameCap = 30
        case .performance:
            output = .p720; vsync = false; prewarm = false; fsr4 = .off; frameCap = 60
        case .fastStart:
            output = .p1080; vsync = true; prewarm = false; fsr4 = .off; frameCap = 30
        case .fsr4:
            output = .p1080; vsync = true; prewarm = true; fsr4 = .fullRG; frameCap = 30
        case .custom:
            break
        }
        frameGeneration = .off
        textureDetail = .standard
        drawScale = .standard
        crowdDensity = .standard
        trafficDensity = .standard
        graphicsAPI = .metal3
        rayTracing = true
        framePriority = true
        reducedPostFX = false
        threadQoS = true
        if p == .performance {
            textureDetail = .level1
            drawScale = .p75
            crowdDensity = .p50
            trafficDensity = .p50
            rayTracing = false
        }
        saveSettings()
    }

    // MARK: Status

    func refreshStatus() {
        refreshStatusSilently()
        refreshDependencies()
        appendLog("Status refreshed: \(statusSummary)")
    }

    func refreshStatusSilently() {
        let fm = FileManager.default
        forkReady = fm.isExecutableFile(atPath: paths.fork.appendingPathComponent("start-macos.sh").path)
            && fm.fileExists(atPath: paths.fork.appendingPathComponent("tools/macos/translator.py").path)
        wineReady = fm.isExecutableFile(atPath: paths.wine.path)
        toolkitVersion = readableGTKVersion(paths)
        binaryReady = fm.isExecutableFile(atPath: paths.binary.path)
        fxcReady = fm.fileExists(atPath: paths.fxc.path)
        configReady = !gamePath.isEmpty && configMatches(gamePath, paths: paths)
    }

    func refreshDependencies() {
        let fm = FileManager.default
        let home = paths.home.path
        let xcode = fm.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/clang")
            || fm.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang")
        let rosetta = fm.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
            || fm.fileExists(atPath: "/Library/Apple/usr/libexec/oah")
        let brew = firstExecutable(["/opt/homebrew/bin/brew"])
        let llvm = fm.isExecutableFile(atPath: "/opt/homebrew/opt/llvm/bin/clang++")
        let lld = fm.isExecutableFile(atPath: "/opt/homebrew/opt/lld/bin/ld.lld")
        let mingw = fm.isExecutableFile(atPath: "/opt/homebrew/opt/mingw-w64/toolchain-x86_64/bin/x86_64-w64-mingw32-gcc")
        let rustup = firstExecutable(["/opt/homebrew/bin/rustup", home + "/.cargo/bin/rustup"])
        let channel = rustChannel(paths)
        var rustOK = false
        var rustDetail = "run Auto Setup"
        if let toolchains = try? fm.contentsOfDirectory(atPath: home + "/.rustup/toolchains"),
           let dir = toolchains.first(where: { $0.contains(channel) }) {
            let lib = home + "/.rustup/toolchains/" + dir + "/lib/rustlib/"
            rustOK = fm.fileExists(atPath: lib + "x86_64-pc-windows-gnullvm")
                && fm.fileExists(atPath: lib + "x86_64-pc-windows-msvc")
            rustDetail = rustOK ? channel : "targets missing"
        }
        let fxc = fm.fileExists(atPath: paths.fxc.path)
        let wine = fm.isExecutableFile(atPath: paths.wine.path)
        let gptk = readableGTKVersion(paths)
        let binary = fm.isExecutableFile(atPath: paths.binary.path)
        dependencies = [
            ToolCheck(id: "xcode", name: "Xcode Command Line Tools", ok: xcode, detail: xcode ? "installed" : "xcode-select --install"),
            ToolCheck(id: "rosetta", name: "Rosetta 2", ok: rosetta, detail: rosetta ? "installed" : "fetched by Fetch"),
            ToolCheck(id: "brew", name: "Homebrew", ok: brew != nil, detail: brew == nil ? "brew.sh" : "arm64"),
            ToolCheck(id: "llvm", name: "LLVM compiler", ok: llvm, detail: llvm ? "Homebrew" : "brew install llvm"),
            ToolCheck(id: "lld", name: "LLD linker", ok: lld, detail: lld ? "Homebrew" : "brew install lld"),
            ToolCheck(id: "mingw", name: "MinGW-w64", ok: mingw, detail: mingw ? "Homebrew" : "brew install mingw-w64"),
            ToolCheck(id: "rustup", name: "Rustup", ok: rustup != nil, detail: rustup == nil ? "brew install rustup" : "installed"),
            ToolCheck(id: "rust", name: "Rust \(channel) targets", ok: rustOK, detail: rustDetail),
            ToolCheck(id: "fxc", name: "d3dcompiler_47.dll", ok: fxc, detail: fxc ? "verified" : "fetched by Fetch"),
            ToolCheck(id: "wine", name: "MetalSharp-Wine", ok: wine, detail: wine ? "arm64" : "fetched by Fetch"),
            ToolCheck(id: "gptk", name: "D3DMetal GPTK", ok: gptk != "missing", detail: "D3DMetal \(gptk)"),
            ToolCheck(id: "binary", name: "vodka.exe build", ok: binary, detail: binary ? "built" : "run Auto Setup"),
        ]
    }

    func autoDetectGame() {
        let fm = FileManager.default
        let home = paths.home
        let skip: Set<String> = ["Library", "Applications", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"]
        var roots: [URL] = [home.appendingPathComponent("Games"), home.appendingPathComponent("Game")]
        var tops: [URL] = []
        let children = (try? fm.contentsOfDirectory(
            at: home, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for child in children where !skip.contains(child.lastPathComponent) {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
            tops.append(child)
            roots.append(child.appendingPathComponent("Game"))
            roots.append(child.appendingPathComponent("Games"))
        }
        var partial: URL?
        func consider(_ exe: URL) -> Bool {
            if missingGameFiles(at: exe).isEmpty { setGame(exe.path); return true }
            if partial == nil { partial = exe }
            return false
        }
        for root in roots {
            if let exe = findGameExecutable(in: root, maxDepth: 3), consider(exe) { return }
        }
        for top in tops {
            if let exe = findGameExecutable(in: top, maxDepth: 3), consider(exe) { return }
        }
        if let exe = partial {
            setGame(exe.path)
        } else {
            gameExecutable = nil
            missingFiles = []
            gamePath = ""
        }
    }

    func chooseGame() {
        let panel = NSOpenPanel()
        panel.title = "Select game folder or executable"
        panel.message = "Choose the unpacked game folder or game_scarlett_master.exe"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            setGame(url.path)
            saveSettings()
        }
    }

    func setGame(_ raw: String) {
        var url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            if let found = findGameExecutable(in: url, maxDepth: 3) { url = found }
            else { url = url.appendingPathComponent("game_scarlett_master.exe") }
        }
        gameExecutable = FileManager.default.fileExists(atPath: url.path) ? url : nil
        missingFiles = gameExecutable.map { missingGameFiles(at: $0) } ?? []
        gamePath = url.path
        configReady = !gamePath.isEmpty && configMatches(gamePath, paths: paths)
    }

    func chooseFork() {
        let panel = NSOpenPanel()
        panel.title = "Select runtime folder"
        panel.message = "Choose the VODKA macOS fork folder containing start-macos.sh"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = paths.fork
        if panel.runModal() == .OK, let url = panel.url {
            forkPath = url.path
            paths = RuntimePaths(forkOverride: forkPath)
            refreshStatus()
            saveSettings()
        }
    }

    func resetFork() {
        forkPath = ""
        paths = RuntimePaths()
        refreshStatus()
        saveSettings()
    }

    // MARK: Process helpers

    private func baseEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let prefix = "/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:"
        env["PATH"] = prefix + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["HOME"] = paths.home.path
        env["PYTHONUNBUFFERED"] = "1"
        return env
    }

    private func appendLog(_ line: String) {
        let cleaned = stripANSI(line)
        if logText.count > 80000 { logText = String(logText.suffix(60000)) }
        logText += cleaned
        if !cleaned.hasSuffix("\n") { logText += "\n" }
    }

    private func metricValue(_ line: String, _ key: String) -> Double? {
        guard let range = line.range(of: key) else { return nil }
        let tail = line[range.upperBound...].drop { !$0.isNumber && $0 != "." }
        let number = tail.prefix { $0.isNumber || $0 == "." }
        return Double(number)
    }

    private func ingestMetrics(_ text: String) {
        metricsBuffer += stripANSI(text)
        var lines = metricsBuffer.components(separatedBy: "\n")
        metricsBuffer = lines.removeLast()
        if metricsBuffer.count > 4096 { metricsBuffer = "" }
        for line in lines {
            if line.contains("macOS frame rates") {
                guard let render = metricValue(line, "render_fps="),
                      let present = metricValue(line, "present_fps="),
                      let generated = metricValue(line, "generated_fps=") else { continue }
                fps.renderFPS = render
                fps.presentFPS = present
                fps.generatedFPS = generated
                if let v = metricValue(line, "prep_avg_ms=") { fps.prepMs = v }
                if let v = metricValue(line, "frame_wait_avg_ms=") { fps.frameWaitMs = v }
                if let v = metricValue(line, "pso_wait_avg_ms=") { fps.psoMs = v }
                if let v = metricValue(line, "draws_per_frame=") { fps.drawsPerFrame = v }
                if let v = metricValue(line, "dxr_builds_recorded=") { fps.dxrBuilds = v }
                fps.history.append(present)
                if fps.history.count > 48 { fps.history.removeFirst(fps.history.count - 48) }
            } else if line.contains("times between presents") {
                if let p99 = metricValue(line, "99th") { fps.p99Ms = p99 }
                if let longest = metricValue(line, "longest") { fps.longestMs = longest }
            } else if line.contains("Caused GPU Hang Error") {
                fps.gpuHang = true
            }
        }
    }

    func updateHUDVisibility() {
        let show = isRunning && fps.mode != .off
        if show && hud == nil { hud = FPSHUDController(stats: fps) }
        if show { hud?.show() } else { hud?.hide() }
    }

    func cyclePerformanceHUD() {
        guard isRunning else { return }
        fps.mode = fps.mode.next
        updateHUDVisibility()
    }

    func installToApplications() {
        let src = Bundle.main.bundleURL
        let dest = URL(fileURLWithPath: "/Applications/Sake.app")
        guard src.standardizedFileURL.path != dest.path else { return }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: src, to: dest)
            let xattr = Process()
            xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            xattr.arguments = ["-dr", "com.apple.quarantine", dest.path]
            try? xattr.run()
            xattr.waitUntilExit()
            appendLog("Installed Sake to /Applications.")
            NSWorkspace.shared.open(dest)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not install to Applications"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    // MARK: Auto-update

    func checkForUpdates(silent: Bool) {
        guard !isUpdating else { return }
        if silent && (isRunning || isBusy) { return }
        if !silent { updateStatus = "Checking…" }
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/silent9669/sake/releases/latest")!)
        req.timeoutInterval = 15
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Sake/\(appVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            var tag = ""
            var assetURL: URL?
            var assetHash: String?
            var failure: String?
            if let error = error {
                failure = error.localizedDescription
            } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                failure = "GitHub returned HTTP \(http.statusCode)"
            } else if let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let name = json["tag_name"] as? String {
                tag = name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                let assets = json["assets"] as? [[String: Any]] ?? []
                let expected = "Sake-\(tag).zip"
                let zip = assets.first { ($0["name"] as? String) == expected }
                if let raw = zip?["browser_download_url"] as? String,
                   let url = URL(string: raw),
                   url.scheme == "https",
                   let host = url.host,
                   host == "github.com" || host == "objects.githubusercontent.com" {
                    assetURL = url
                }
                let digest = zip?["digest"] as? String ?? ""
                if digest.lowercased().hasPrefix("sha256:") {
                    let hex = String(digest.dropFirst("sha256:".count))
                    if hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) { assetHash = hex.lowercased() }
                }
            } else {
                failure = "Unexpected response from GitHub"
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let failure = failure {
                    self.updateStatus = "Update check failed: \(failure)"
                    if !silent { self.appendLog("Update check failed: \(failure)") }
                    return
                }
                guard !tag.isEmpty else { return }
                if SakeVersion.isNewer(tag, than: self.appVersion) {
                    guard let assetURL = assetURL, let assetHash = assetHash else {
                        self.updateAvailable = nil
                        self.pendingUpdateURL = nil
                        self.pendingUpdateHash = nil
                        self.updateStatus = "Update v\(tag) has no verified zip asset"
                        self.appendLog("Sake v\(tag) found, but no Sake-\(tag).zip with SHA-256 digest is attached.")
                        return
                    }
                    self.updateAvailable = tag
                    self.pendingUpdateURL = assetURL
                    self.pendingUpdateHash = assetHash
                    self.updateStatus = "Update available: v\(tag)"
                    self.appendLog("Sake v\(tag) is available (running v\(self.appVersion)).")
                    if silent && !self.runningFromDiskImage && !self.isRunning && !self.isBusy {
                        self.promptToInstallUpdate(tag: tag)
                    }
                } else {
                    self.updateAvailable = nil
                    self.pendingUpdateURL = nil
                    self.pendingUpdateHash = nil
                    self.updateStatus = "Up to date (v\(self.appVersion))"
                    if !silent { self.appendLog("Sake is up to date (v\(self.appVersion)).") }
                }
            }
        }.resume()
    }

    private func promptToInstallUpdate(tag: String) {
        let alert = NSAlert()
        alert.messageText = "Sake v\(tag) is available"
        alert.informativeText = "Download and install the update now? Sake will restart."
        alert.addButton(withTitle: "Install Update")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            installUpdate()
        }
    }

    func installUpdate() {
        guard let url = pendingUpdateURL, let expectedHash = pendingUpdateHash, !isUpdating, !isRunning, !isBusy else { return }
        let current = appVersion
        let expectedBundleID = Bundle.main.bundleIdentifier ?? "com.silent9669.sake"
        let target = (runningFromDiskImage ? URL(fileURLWithPath: "/Applications/Sake.app") : Bundle.main.bundleURL)
            .standardizedFileURL
        guard target.pathExtension == "app" else {
            updateStatus = "Update failed: not running from Sake.app"
            return
        }
        guard url.scheme == "https", let host = url.host,
              host == "github.com" || host == "objects.githubusercontent.com" else {
            updateStatus = "Update failed: untrusted download host"
            return
        }
        isUpdating = true
        updateStatus = "Downloading update…"
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("SakeUpdate-\(UUID().uuidString)")
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        req.setValue("Sake/\(current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.downloadTask(with: req) { [weak self] temp, response, error in
            var failure: String?
            var newApp: URL?
            if let error = error {
                failure = error.localizedDescription
            } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                failure = "Download failed (HTTP \(http.statusCode))"
            } else if let temp = temp {
                do {
                    let files = FileManager.default
                    let data = try Data(contentsOf: temp)
                    let actualHash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    guard actualHash == expectedHash else {
                        throw NSError(domain: "SakeUpdate", code: -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Update checksum does not match release asset"])
                    }
                    try files.createDirectory(at: work, withIntermediateDirectories: true)
                    let zip = work.appendingPathComponent("Sake.zip")
                    try files.moveItem(at: temp, to: zip)
                    let ditto = Process()
                    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    ditto.arguments = ["-x", "-k", zip.path, work.path]
                    try ditto.run()
                    ditto.waitUntilExit()
                    guard ditto.terminationStatus == 0 else {
                        throw NSError(domain: "SakeUpdate", code: Int(ditto.terminationStatus),
                                      userInfo: [NSLocalizedDescriptionKey: "Could not unpack update archive"])
                    }
                    guard let app = SakeUpdate.findApp(in: work) else {
                        throw NSError(domain: "SakeUpdate", code: -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Sake.app not found in update archive"])
                    }
                    let bundle = Bundle(path: app.path)
                    let newVersion = bundle?.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                    guard bundle?.bundleIdentifier == expectedBundleID else {
                        throw NSError(domain: "SakeUpdate", code: -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Update bundle identifier does not match"])
                    }
                    guard SakeVersion.isNewer(newVersion, than: current) else {
                        throw NSError(domain: "SakeUpdate", code: -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Update archive is not newer (v\(newVersion))"])
                    }
                    let verify = Process()
                    verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                    verify.arguments = ["--verify", "--deep", "--strict", app.path]
                    verify.standardOutput = FileHandle.nullDevice
                    verify.standardError = FileHandle.nullDevice
                    try verify.run()
                    verify.waitUntilExit()
                    guard verify.terminationStatus == 0 else {
                        throw NSError(domain: "SakeUpdate", code: Int(verify.terminationStatus),
                                      userInfo: [NSLocalizedDescriptionKey: "Update bundle signature is invalid"])
                    }
                    newApp = app
                } catch {
                    failure = error.localizedDescription
                }
            } else {
                failure = "Download failed"
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let failure = failure {
                    self.finishUpdate(error: failure, work: work)
                    return
                }
                guard let app = newApp else { return }
                self.replaceApp(at: target, with: app, work: work)
            }
        }.resume()
    }

    private func replaceApp(at target: URL, with newApp: URL, work: URL) {
        updateStatus = "Installing update…"
        let fm = FileManager.default
        let backup = work.appendingPathComponent("OldSake.app")
        do {
            if fm.fileExists(atPath: target.path) {
                try fm.moveItem(at: target, to: backup)
            }
            do {
                try fm.moveItem(at: newApp, to: target)
            } catch {
                if fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: target) }
                throw error
            }
            try? fm.removeItem(at: work)
            appendLog("Updated Sake to v\(updateAvailable ?? "?") at \(target.path).")
            let reopen = Process()
            reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            reopen.arguments = ["-n", target.path]
            try? reopen.run()
            reopen.waitUntilExit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        } catch {
            finishUpdate(error: error.localizedDescription, work: work)
        }
    }

    private func finishUpdate(error: String, work: URL) {
        isUpdating = false
        updateStatus = "Update failed: \(error)"
        appendLog("Update failed: \(error)")
        try? FileManager.default.removeItem(at: work)
        let alert = NSAlert()
        alert.messageText = "Could not install update"
        alert.informativeText = error
        alert.runModal()
    }

    private func run(
        executable: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        label: String,
        markRunning: Bool = false,
        autoConfirm: Bool = false,
        completion: @escaping (Int32) -> Void
    ) {
        let proc = Process()
        if autoConfirm {
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/script")
            proc.arguments = ["-q", "/dev/null", executable.path] + arguments
        } else {
            proc.executableURL = executable
            proc.arguments = arguments
        }
        if FileManager.default.fileExists(atPath: paths.fork.path) {
            proc.currentDirectoryURL = paths.fork
        }
        proc.environment = environment ?? baseEnvironment()
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice
        if autoConfirm {
            let input = Pipe()
            proc.standardInput = input
            input.fileHandleForWriting.write(Data(String(repeating: "y\n", count: 32).utf8))
            autoInput = input
        }
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { return }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async {
                self?.ingestMetrics(text)
                self?.appendLog(text)
            }
        }
        proc.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.process = nil
                self.autoInput = nil
                self.isBusy = false
                if markRunning { self.isRunning = false }
                self.taskLabel = ""
                self.updateHUDVisibility()
                self.appendLog("\n[\(label) exited \(finished.terminationStatus)]")
                completion(finished.terminationStatus)
            }
        }
        taskLabel = label
        if markRunning { isRunning = true } else { isBusy = true }
        if markRunning { updateHUDVisibility() }
        appendLog("\n$ \(executable.path) \(arguments.joined(separator: " "))")
        do {
            try proc.run()
            process = proc
        } catch {
            autoInput = nil
            isBusy = false
            isRunning = false
            taskLabel = ""
            appendLog("Failed to launch: \(error.localizedDescription)")
            completion(-1)
        }
    }

    private func capture(executable: String, arguments: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        if FileManager.default.fileExists(atPath: paths.fork.path) {
            proc.currentDirectoryURL = paths.fork
        }
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return "Failed to run \(executable): \(error.localizedDescription)"
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return proc.terminationStatus == 0 ? output : "[exit \(proc.terminationStatus)]\n\(output)"
    }

    // MARK: Actions

    func runProbe() {
        guard forkReady, wineReady, !isBusy, !isRunning else { return }
        saveSettings()
        let translator = paths.fork.appendingPathComponent("tools/macos/translator.py")
        var args = ["-B", translator.path, "crossarch", "--output", output.rawValue]
        if threadQoS { args.append("--thread-qos") }
        if vsync { args.append("--vsync") }
        args.append("--probe")
        let mark = logText.count
        run(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: args, label: "Probe") { [weak self] status in
            guard let self = self else { return }
            let fresh = String(self.logText.dropFirst(min(mark, self.logText.count)))
            let passed = status == 0
                && fresh.contains("D3D12 copy, fence and readback passed")
                && fresh.contains("DXR tier:")
            self.probePassed = passed
            self.saveSettings()
            self.appendLog(passed ? "Probe PASSED: D3D12 and DXR available." : "Probe FAILED. See log.")
        }
    }

    func fetchDependencies() {
        guard !isBusy, !isRunning else { return }
        let targetFork: URL
        if forkReady || !forkPath.isEmpty {
            targetFork = paths.fork
        } else {
            targetFork = paths.home.appendingPathComponent("Sake/Runtime/vodka-macos-crossarch-quick-start")
        }
        let fork = shellQuoted(targetFork.path)
        let cache = shellQuoted(paths.cache.path)
        let script = """
        set -eu
        FORK=\(fork)
        CACHE=\(cache)
        TMP="$(mktemp -d)"
        trap 'rm -rf "$TMP"' EXIT
        verify_sha() {
            GOT="$(shasum -a 256 "$1" | awk '{print $1}')"
            if [ "$GOT" != "$2" ]; then
                echo "Checksum mismatch for $1"
                exit 1
            fi
        }
        if [ ! -x "$FORK/start-macos.sh" ] || [ ! -f "$FORK/tools/macos/translator.py" ]; then
            echo "Downloading runtime fork..."
            mkdir -p "$(dirname "$FORK")"
            curl -fL --retry 3 --progress-bar -o "$TMP/fork.tar.gz" "\(forkArchiveURL)"
            verify_sha "$TMP/fork.tar.gz" "\(forkArchiveSHA256)"
            mkdir -p "$TMP/fork"
            tar -xzf "$TMP/fork.tar.gz" -C "$TMP/fork"
            SRC="$(find "$TMP/fork" -maxdepth 1 -mindepth 1 -type d | head -n 1)"
            [ -n "$SRC" ]
            rm -rf "$FORK"
            mv "$SRC" "$FORK"
        fi
        if [ ! -x "$FORK/MetalSharp-Wine.app/Contents/MacOS/wine" ]; then
            echo "Downloading MetalSharp-Wine 15.0 arm64 (about 1.5 GB)..."
            curl -fL --retry 3 --progress-bar -o "$TMP/wine.zip" "\(wineArchiveURL)"
            verify_sha "$TMP/wine.zip" "\(wineArchiveSHA256)"
            mkdir -p "$TMP/wine"
            ditto -x -k "$TMP/wine.zip" "$TMP/wine"
            APP="$(find "$TMP/wine" -maxdepth 3 -name 'MetalSharp-Wine.app' -type d | head -n 1)"
            [ -n "$APP" ]
            rm -rf "$FORK/MetalSharp-Wine.app"
            mv "$APP" "$FORK/MetalSharp-Wine.app"
        fi
        if [ ! -f "$CACHE/bin/d3dcompiler_47.dll" ]; then
            echo "Downloading d3dcompiler_47.dll..."
            mkdir -p "$CACHE/bin"
            curl -fL --retry 3 -o "$CACHE/bin/d3dcompiler_47.dll" "\(fxcURL)"
            GOT="$(shasum -a 256 "$CACHE/bin/d3dcompiler_47.dll" | awk '{print $1}')"
            if [ "$GOT" != "\(fxcSHA256)" ]; then
                rm -f "$CACHE/bin/d3dcompiler_47.dll"
                echo "Checksum mismatch for d3dcompiler_47.dll"
                exit 1
            fi
        fi
        export PATH="/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:$HOME/.cargo/bin:$PATH"
        if [ ! -f /Library/Apple/usr/share/rosetta/rosetta ] && [ ! -d /Library/Apple/usr/libexec/oah ]; then
            echo "Installing Rosetta 2..."
            /usr/sbin/softwareupdate --install-rosetta --agree-to-license || echo "Rosetta install needs manual approval"
        fi
        if command -v brew >/dev/null 2>&1; then
            PKGS=""
            [ -x /opt/homebrew/opt/llvm/bin/clang++ ] || PKGS="$PKGS llvm"
            [ -x /opt/homebrew/opt/lld/bin/ld.lld ] || PKGS="$PKGS lld"
            [ -x /opt/homebrew/opt/mingw-w64/toolchain-x86_64/bin/x86_64-w64-mingw32-gcc ] || PKGS="$PKGS mingw-w64"
            command -v rustup >/dev/null 2>&1 || PKGS="$PKGS rustup"
            if [ -n "$PKGS" ]; then
                echo "Installing Homebrew packages:$PKGS"
                brew install $PKGS
            fi
        else
            echo "Homebrew missing. Install it from https://brew.sh and run Fetch Dependencies again."
        fi
        if command -v rustup >/dev/null 2>&1 && [ -f "$FORK/rust-toolchain.toml" ]; then
            (cd "$FORK" && rustup toolchain install)
        fi
        echo "Fetched dependencies are ready."
        """
        appendLog("Fetch Dependencies: downloading missing runtime, Wine, compiler DLL and toolchain libraries...")
        run(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script], label: "Fetch Dependencies") { [weak self] status in
            guard let self = self else { return }
            if status == 0 {
                if self.forkPath != targetFork.path {
                    self.forkPath = targetFork.path
                    self.paths = RuntimePaths(forkOverride: self.forkPath)
                    self.saveSettings()
                }
                self.refreshStatus()
                self.appendLog("Dependencies fetched.")
                if self.gameReady && !self.binaryReady {
                    self.appendLog("Game found. Running Auto Setup...")
                    self.autoSetup()
                } else if !self.gameReady {
                    self.appendLog("Next: choose your game folder in Play. Game files are not downloadable.")
                }
            } else {
                self.appendLog("Fetch Dependencies failed with exit \(status). See log above.")
            }
        }
    }

    func autoSetup() {
        guard forkReady, !isBusy, !isRunning else {
            appendLog("Auto Setup needs the runtime folder. Run Fetch Dependencies first.")
            return
        }
        if gameExecutable == nil { autoDetectGame() }
        guard gameReady, let exe = gameExecutable else {
            appendLog("Auto Setup: choose a complete game folder first.")
            return
        }
        saveSettings()
        let script = paths.fork.appendingPathComponent("start-macos.sh")
        appendLog("Auto Setup: checking toolchain, installing missing libraries and building...")
        run(executable: script, arguments: ["--setup-crossarch", exe.path], label: "Auto Setup", autoConfirm: true) { [weak self] status in
            guard let self = self else { return }
            self.refreshStatus()
            if status == 0 {
                self.appendLog("Auto Setup complete. Running D3D12 + DXR probe...")
                self.runProbe()
            } else {
                self.appendLog("Auto Setup failed with exit \(status). See log above.")
            }
        }
    }

    func play() {
        guard forkReady, wineReady, binaryReady, gameReady, let exe = gameExecutable, !isBusy, !isRunning else {
            appendLog("Cannot play: \(statusSummary)")
            return
        }
        saveSettings()
        if !configMatches(exe.path, paths: paths) {
            let script = paths.fork.appendingPathComponent("start-macos.sh")
            appendLog("Saving game path and checking build...")
            run(executable: script, arguments: ["--setup-crossarch", exe.path], label: "Setup", markRunning: true, autoConfirm: true) { [weak self] status in
                guard let self = self else { return }
                self.refreshStatusSilently()
                if status == 0 {
                    self.isRunning = false
                    self.startPlayProcess()
                } else {
                    self.appendLog("Setup failed with exit \(status).")
                }
            }
        } else {
            startPlayProcess()
        }
    }

    private func startPlayProcess() {
        guard let exe = gameExecutable else { return }
        let translator = paths.fork.appendingPathComponent("tools/macos/translator.py")
        var args = ["crossarch", "--output", output.rawValue]
        if threadQoS { args.append("--thread-qos") }
        if vsync { args.append("--vsync") }
        if prewarm { args.append("--prewarm") }
        if fsr4 != .off { args += ["--fsr4", fsr4.rawValue] }
        if output != .p1080, let history = pipelineHistoryDirectory(paths) {
            args += ["--draw-history", history.path]
        }
        args.append("--play")
        var env = baseEnvironment()
        env["VODKA_KEEP_AWAKE"] = keepAwake ? "1" : "0"
        env["LARP_FRAME_RATE"] = String(frameCap)
        if !pipelineWorkers.isEmpty { env["LARP_PIPELINE_WORKERS"] = pipelineWorkers }
        if streamedTextures { env["LARP_STREAMED_DISCARD"] = "0" }
        if sdlController { env["LARP_DS_SDL"] = "1" }
        if stereoAudio { env["LARP_MACOS_STEREO"] = "1" }
        var runtime: [String: String] = [
            "D3DM_MTL4": graphicsAPI == .metal4 ? "1" : "0",
            "LARP_RT": rayTracing ? "hardware" : "off",
            "LARP_FRAME_GENERATION": frameGeneration.rawValue,
            "LARP_MACOS_FRAME_PRIORITY": framePriority ? "1" : "0",
            "LARP_PERF_OVERLAY": "0",
        ]
        if reducedPostFX {
            runtime["LARP_DEPTH_OF_FIELD"] = "off"
            runtime["LARP_HEAT_HAZE"] = "off"
        }
        if textureDetail != .standard { runtime["LARP_TEXTURE_DETAIL"] = textureDetail.rawValue }
        if drawScale != .standard { runtime["LARP_DRAW_SCALE"] = drawScale.rawValue }
        if crowdDensity != .standard { runtime["LARP_CROWD_DENSITY"] = crowdDensity.rawValue }
        if trafficDensity != .standard { runtime["LARP_TRAFFIC_DENSITY"] = trafficDensity.rawValue }
        env["SAKE_RUNTIME_SETTINGS"] = settingsJSON(runtime)
        fps.reset()
        fps.mode = perfOverlay ? .full : .off
        metricsBuffer = ""
        appendLog("Launching \(exe.lastPathComponent) with \(preset.rawValue) preset.")
        run(executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-B", "-c", RuntimeLauncher.script, translator.path] + args,
            environment: env, label: "Game", markRunning: true) { [weak self] status in
            self?.appendLog(status == 0 ? "Game exited normally." : "Game exited with code \(status).")
        }
    }

    func stop() {
        guard let proc = process, proc.isRunning else { return }
        appendLog("Stopping...")
        proc.terminate()
    }

    func openLogs() {
        try? FileManager.default.createDirectory(at: paths.playLogs, withIntermediateDirectories: true)
        NSWorkspace.shared.open(paths.playLogs)
    }

    func openCache() {
        NSWorkspace.shared.open(paths.cache)
    }

    func openFork() {
        NSWorkspace.shared.open(paths.fork)
    }

    // MARK: Diagnostics and benchmark export

    private func latestPlayLog() -> URL? {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(
            at: paths.playLogs, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        let logs = items.filter { $0.lastPathComponent.hasPrefix("play-") && $0.pathExtension == "log" }
        return logs.max { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da < db
        }
    }

    private func benchmarkReport(for log: URL) -> String {
        let rates = paths.fork.appendingPathComponent("tools/macos/rates.py").path
        var parts: [String] = []
        let startup = capture(executable: "/usr/bin/python3", arguments: ["-B", rates, log.path, "--startup"])
        parts.append("== Startup ==\n\(startup.isEmpty ? "(no output)" : startup)")
        let sample = capture(executable: "/usr/bin/grep", arguments: ["-m1", "macOS frame rates", log.path])
        if let range = sample.range(of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z"#, options: .regularExpression) {
            let stamp = String(sample[range])
            let ratesOut = capture(executable: "/usr/bin/python3",
                                   arguments: ["-B", rates, log.path, "--start", stamp, "--seconds", "60", "--target-fps", String(frameCap)])
            parts.append("== Gameplay: first 60 s from first sample (\(stamp)) ==\n\(ratesOut.isEmpty ? "(no output)" : ratesOut)")
        } else {
            parts.append("== Gameplay ==\nNo 'macOS frame rates' samples found in log.")
        }
        return parts.joined(separator: "\n\n")
    }

    func benchmarkLatest() {
        guard let log = latestPlayLog() else {
            appendLog("Benchmark: no runtime play log found yet. Play once first.")
            return
        }
        appendLog("Benchmark: \(log.lastPathComponent)")
        appendLog(benchmarkReport(for: log))
    }

    private func hardwareSummary() -> String {
        let brand = capture(executable: "/usr/sbin/sysctl", arguments: ["-n", "machdep.cpu.brand_string"])
            .replacingOccurrences(of: "\n", with: " ")
        let mem = capture(executable: "/usr/sbin/sysctl", arguments: ["-n", "hw.memsize"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let gb = (Double(mem) ?? 0) / 1_073_741_824
        return "\(brand), \(String(format: "%.0f", gb)) GB RAM"
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.title = "Export Logs & Benchmark"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        panel.nameFieldStringValue = "Sake-Diagnostics-\(formatter.string(from: Date())).zip"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Sake-Diagnostics-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: folder) }
            let log = latestPlayLog()
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
            var report = ""
            report += "Sake Diagnostics\n"
            report += "Generated: \(ISO8601DateFormatter().string(from: Date()))\n"
            report += "App: Sake \(version) (build \(build))\n"
            report += "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
            report += "Hardware: \(hardwareSummary())\n\n"
            report += "Settings\n"
            report += "  preset=\(preset.rawValue) output=\(output.rawValue) vsync=\(vsync) prewarm=\(prewarm) fsr4=\(fsr4.rawValue)\n"
            report += "  frameCap=\(frameCap) frameGeneration=\(frameGeneration.rawValue) threadQoS=\(threadQoS) keepAwake=\(keepAwake) perfOverlay=\(perfOverlay) pipelineWorkers=\(pipelineWorkers.isEmpty ? "auto" : pipelineWorkers)\n"
            report += "  textureDetail=\(textureDetail.rawValue.isEmpty ? "default" : textureDetail.rawValue) drawScale=\(drawScale.rawValue.isEmpty ? "default" : drawScale.rawValue) crowd=\(crowdDensity.rawValue.isEmpty ? "default" : crowdDensity.rawValue) traffic=\(trafficDensity.rawValue.isEmpty ? "default" : trafficDensity.rawValue)\n"
            report += "  graphicsAPI=\(graphicsAPI == .metal4 ? "Metal 4" : "Metal 3") rayTracing=\(rayTracing ? "hardware" : "off") framePriority=\(framePriority) reducedPostFX=\(reducedPostFX)\n"
            report += "  streamedTextures=\(streamedTextures) sdlController=\(sdlController) stereoAudio=\(stereoAudio)\n\n"
            report += "Paths\n"
            report += "  runtime=\(paths.fork.path)\n"
            report += "  game=\(gamePath.isEmpty ? "none" : gamePath)\n"
            report += "  logs=\(paths.playLogs.path)\n\n"
            report += "Dependencies\n"
            report += dependencies.map { "  [\($0.ok ? "ok" : "missing")] \($0.name): \($0.detail)" }.joined(separator: "\n") + "\n\n"
            report += "Benchmark\n"
            if let log = log {
                report += "  source: \(log.lastPathComponent)\n\n" + benchmarkReport(for: log) + "\n"
            } else {
                report += "  No runtime play log yet.\n"
            }
            try report.write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
            try logText.write(to: folder.appendingPathComponent("session.log"), atomically: true, encoding: .utf8)
            if let log = log {
                let data = try Data(contentsOf: log, options: .mappedIfSafe)
                try data.write(to: folder.appendingPathComponent(log.lastPathComponent))
            }
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            zip.arguments = ["-c", "-k", "--sequesterRsrc", folder.path, dest.path]
            try zip.run()
            zip.waitUntilExit()
            if zip.terminationStatus == 0 {
                appendLog("Exported diagnostics to \(dest.path)")
            } else {
                appendLog("Export failed (ditto exit \(zip.terminationStatus)).")
            }
        } catch {
            appendLog("Export failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - UI

private struct UIScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.12
}

extension EnvironmentValues {
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
}

extension Font {
    static func sake(_ size: CGFloat, weight: Font.Weight = .regular, scale: CGFloat) -> Font {
        .system(size: size * scale, weight: weight)
    }
}

// MARK: - Liquid Glass FPS HUD

private func sakeF9Handler(_ call: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let userData else { return noErr }
    let model = Unmanaged<LauncherModel>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async { model.cyclePerformanceHUD() }
    return noErr
}

final class HUDWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FPSHUDController {
    private let panel: HUDWindow
    private let hosting: NSHostingView<FPSHUDView>
    private var modeSink: AnyCancellable?

    init(stats: FPSStats) {
        hosting = NSHostingView(rootView: FPSHUDView(stats: stats))
        hosting.layoutSubtreeIfNeeded()
        var size = hosting.fittingSize
        if size.width < 1 || size.height < 1 { size = NSSize(width: 300, height: 164) }
        let panel = HUDWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        self.panel = panel
        modeSink = stats.$mode.receive(on: DispatchQueue.main).sink { [weak self] mode in
            guard mode != .off else { return }
            DispatchQueue.main.async { self?.fit() }
        }
    }

    private func place() {
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.frame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: frame.minX + 24, y: frame.maxY - size.height - 24))
        }
    }

    private func fit() {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        if size.width > 0 && size.height > 0 && panel.frame.size != size {
            panel.setContentSize(size)
        }
        place()
    }

    func show() {
        fit()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}

struct FPSHUDView: View {
    @ObservedObject var stats: FPSStats

    var body: some View {
        Group {
            switch stats.mode {
            case .off:
                EmptyView()
            case .simple:
                panel(simple: true)
            case .full:
                panel(simple: false)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func panel(simple: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(stats.presentFPS > 0 ? "\(Int(stats.presentFPS.rounded()))" : "—")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text("FPS")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                if stats.generatedFPS > 0.5 {
                    pill("FG \(max(2, Int((stats.presentFPS / max(stats.renderFPS, 0.1)).rounded())))×", tint: .white)
                } else if stats.gpuHang {
                    pill("GPU hang", tint: .orange)
                }
            }
            HStack(spacing: 18) {
                metric("Render", stats.renderFPS > 0 ? String(format: "%.0f", stats.renderFPS) : "—")
                metric("Frame", stats.frameMs > 0 ? String(format: "%.1f ms", stats.frameMs) : "—")
                metric("1% low", stats.low1Percent > 0 ? String(format: "%.0f", stats.low1Percent) : "—")
            }
            if !simple {
                FPSGraph(values: stats.history)
                    .frame(height: 24)
                HStack(spacing: 18) {
                    metric("Longest", stats.longestMs > 0 ? String(format: "%.1f ms", stats.longestMs) : "—")
                    metric("Prepare", stats.prepMs > 0 ? String(format: "%.2f ms", stats.prepMs) : "—")
                    metric("Wait", stats.frameWaitMs > 0 ? String(format: "%.1f ms", stats.frameWaitMs) : "—")
                }
                HStack(spacing: 18) {
                    metric("PSO wait", stats.psoMs > 0 ? String(format: "%.2f ms", stats.psoMs) : "—")
                    metric("Draws", stats.drawsPerFrame > 0 ? String(format: "%.0f", stats.drawsPerFrame) : "—")
                    metric("DXR", stats.dxrBuilds > 0 ? String(format: "%.0f", stats.dxrBuilds) : "—")
                }
            }
        }
        .padding(16)
        .frame(width: simple ? 260 : 300)
        .glassEffect(.regular.tint(Color.black.opacity(0.34)),
                     in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }

    private func pill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.14)))
    }
}

struct FPSGraph: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let upper = max(values.max() ?? 60, 60)
            var path = Path()
            for (index, value) in values.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
                let y = size.height * (1 - CGFloat(value / upper))
                let point = CGPoint(x: x, y: min(max(y, 0), size.height))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(.white.opacity(0.85)),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
            )
    }
}

struct SectionBlock<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.uiScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.sake(12.5, weight: .semibold, scale: scale))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            Card { content }
        }
    }
}

struct StatusRow: View {
    let ok: Bool
    let title: String
    let detail: String
    @Environment(\.uiScale) private var scale

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(ok ? Color.green : Color.orange)
                .font(.system(size: 15 * scale))
            Text(title).font(.sake(14, weight: .medium, scale: scale))
            Spacer(minLength: 8)
            Text(detail)
                .font(.system(size: 12 * scale, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

enum Pane: String, CaseIterable, Identifiable, Hashable {
    case play = "Play"
    case performance = "Performance"
    case status = "Status"
    case log = "Log"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .play: return "play.fill"
        case .performance: return "speedometer"
        case .status: return "checkmark.circle"
        case .log: return "doc.text"
        case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: LauncherModel
    @State private var pane: Pane? = .play
    @State private var confirmReset = false

    private var s: CGFloat { CGFloat(model.uiScale) }

    private var appIcon: NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSImage(named: "AppIcon")
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                ForEach(Pane.allCases) { p in
                    Label(p.rawValue, systemImage: p.icon)
                        .font(.sake(14, weight: .medium, scale: s))
                        .padding(.vertical, 5)
                        .tag(p)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
            .safeAreaInset(edge: .top, spacing: 0) { sidebarHeader }
            .safeAreaInset(edge: .bottom, spacing: 0) { sidebarFooter }
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .environment(\.uiScale, s)
        .preferredColorScheme(model.appearance.colorScheme)
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 1020, minHeight: 700)
    }

    private var statusColor: Color {
        if model.isRunning || model.canPlay { return .green }
        return model.gameReady && model.binaryReady ? .yellow : .orange
    }

    private var sidebarHeader: some View {
        HStack(spacing: 10) {
            if let icon = appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 36, height: 36)
            }
            Text("Sake")
                .font(.sake(19, weight: .bold, scale: s))
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var sidebarFooter: some View {
        VStack(spacing: 10) {
            Divider()
            HStack(spacing: 8) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(model.statusSummary)
                    .font(.sake(12.5, weight: .medium, scale: s))
                    .lineLimit(1)
                Spacer()
            }
            HStack(spacing: 8) {
                Button {
                    model.runProbe()
                } label: {
                    Label("Probe", systemImage: "waveform.path.ecg")
                        .font(.sake(12.5, weight: .medium, scale: s))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(model.isBusy || model.isRunning)
                Button {
                    model.refreshStatus(); model.setGame(model.gamePath)
                    model.autoDetectGame(); model.refreshStatusSilently()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .help("Refresh status")
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var detail: some View {
        switch pane ?? .play {
        case .play: playPane
        case .performance: performancePane
        case .status: statusPane
        case .log: logPane
        case .settings: settingsPane
        }
    }

    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(title)
                    .font(.sake(28, weight: .bold, scale: s))
                content()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var playPane: some View {
        page("Play") {
            if model.runningFromDiskImage {
                SectionBlock(title: "Install") {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Sake is running from the disk image")
                                .font(.sake(14, weight: .semibold, scale: s))
                            Text("Install it to Applications to launch it like a normal app.")
                                .font(.sake(12.5, scale: s))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Button("Install to Applications", systemImage: "arrow.down.app") {
                            model.installToApplications()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(model.accentColor)
                        .font(.sake(13, weight: .semibold, scale: s))
                    }
                }
            }
            SectionBlock(title: "Game") {
                HStack(spacing: 10) {
                    Text(model.gamePath.isEmpty ? "No game folder selected" : model.gamePath)
                        .font(.system(size: 12.5 * s, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 12)
                    Button("Choose Game…", systemImage: "folder.badge.plus") { model.chooseGame() }
                        .buttonStyle(.bordered)
                        .font(.sake(13, weight: .medium, scale: s))
                    Button("Auto-detect", systemImage: "sparkle.magnifyingglass") { model.autoDetectGame() }
                        .buttonStyle(.bordered)
                        .font(.sake(13, weight: .medium, scale: s))
                }
                gameStatusLine
            }
            SectionBlock(title: "Preset") {
                Picker("Preset", selection: $model.preset) {
                    ForEach(Preset.allCases) { p in Text(p.rawValue).tag(p) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .font(.sake(13, weight: .medium, scale: s))
                Text(model.preset.summary)
                    .font(.sake(12.5, scale: s))
                    .foregroundStyle(.secondary)
            }
            SectionBlock(title: "Actions") {
                HStack(spacing: 10) {
                    Button {
                        model.play()
                    } label: {
                        Label(model.isRunning ? "Running" : "Play", systemImage: "play.fill")
                            .font(.sake(15, weight: .semibold, scale: s))
                            .frame(minWidth: 150 * s)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(model.accentColor)
                    .controlSize(.large)
                    .disabled(!model.canPlay)

                    Button {
                        model.autoSetup()
                    } label: {
                        Label("Auto Setup", systemImage: "wand.and.stars")
                            .font(.sake(13.5, weight: .medium, scale: s))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(!model.forkReady || !model.gameReady || model.isBusy || model.isRunning)

                    Button {
                        model.stop()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                            .font(.sake(13.5, weight: .medium, scale: s))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(!model.isRunning)

                    Spacer()
                    if model.isBusy || model.isRunning {
                        ProgressView().controlSize(.small)
                        Text(model.taskLabel.isEmpty ? "Working…" : model.taskLabel)
                            .font(.sake(12.5, weight: .medium, scale: s))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var gameStatusLine: some View {
        if model.gameExecutable == nil {
            Label("game_scarlett_master.exe not found. Extract the full Xbox Series 1.0.2.1 build, then click Choose Game….",
                  systemImage: "questionmark.folder")
                .font(.sake(13, weight: .medium, scale: s))
                .foregroundStyle(.orange)
        } else if !model.missingFiles.isEmpty {
            Label("Missing: \(model.missingFiles.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                .font(.sake(13, weight: .medium, scale: s))
                .foregroundStyle(.red)
        } else {
            Label("Game files complete", systemImage: "checkmark.seal.fill")
                .font(.sake(13, weight: .medium, scale: s))
                .foregroundStyle(.green)
        }
    }

    private var performancePane: some View {
        page("Performance") {
            SectionBlock(title: "Preset") {
                Picker("Preset", selection: $model.preset) {
                    ForEach(Preset.allCases) { p in Text(p.rawValue).tag(p) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .font(.sake(13, weight: .medium, scale: s))
                Text(model.preset.summary)
                    .font(.sake(12.5, scale: s))
                    .foregroundStyle(.secondary)
            }
            SectionBlock(title: "Display") {
                optionRow("Output") {
                    Picker("Output", selection: $model.output) {
                        ForEach(OutputSize.allCases) { o in Text(o.rawValue).tag(o) }
                    }.labelsHidden().frame(width: 130 * s)
                }
                Divider()
                optionRow("Frame cap") {
                    Picker("Frame cap", selection: $model.frameCap) {
                        ForEach([20, 30, 40, 60], id: \.self) { v in Text("\(v)").tag(v) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 190 * s)
                }
                Divider()
                optionRow("Upscaler") {
                    Picker("FSR 4", selection: $model.fsr4) {
                        ForEach(FSR4Mode.allCases) { m in Text(m.rawValue).tag(m) }
                    }.labelsHidden().frame(width: 140 * s)
                }
                Divider()
                optionRow("Frame generation") {
                    Picker("Frame generation", selection: $model.frameGeneration) {
                        ForEach(FrameGeneration.allCases) { f in Text(f.label).tag(f) }
                    }.labelsHidden().frame(width: 140 * s)
                }
                Divider()
                optionRow("Graphics API") {
                    Picker("Graphics API", selection: $model.graphicsAPI) {
                        ForEach(GraphicsAPI.allCases) { g in Text(g.rawValue).tag(g) }
                    }.labelsHidden().frame(width: 210 * s)
                }
                Divider()
                optionRow("Pipeline workers") {
                    Picker("Workers", selection: $model.pipelineWorkers) {
                        Text("Auto").tag("")
                        Text("Low").tag("low")
                        Text("Medium").tag("medium")
                        Text("High").tag("high")
                        Text("Max").tag("max")
                    }.labelsHidden().frame(width: 120 * s)
                }
            }
            SectionBlock(title: "Performance") {
                toggleRow("VSync", isOn: $model.vsync)
                Divider()
                toggleRow("Full prewarm", isOn: $model.prewarm)
                Divider()
                toggleRow("Thread QoS", isOn: $model.threadQoS)
                Divider()
                toggleRow("Frame thread priority", isOn: $model.framePriority)
                Divider()
                toggleRow("Keep awake", isOn: $model.keepAwake)
                Divider()
                toggleRow("Performance overlay", isOn: $model.perfOverlay)
                Divider()
                toggleRow("Keep streamed textures", isOn: $model.streamedTextures)
            }
            SectionBlock(title: "Performance boost") {
                toggleRow("Ray tracing", isOn: $model.rayTracing)
                Divider()
                toggleRow("Reduced post-processing", isOn: $model.reducedPostFX)
                Divider()
                optionRow("Texture detail") {
                    Picker("Texture detail", selection: $model.textureDetail) {
                        ForEach(TextureDetailOption.allCases) { v in Text(v.label).tag(v) }
                    }.labelsHidden().frame(width: 160 * s)
                }
                Divider()
                optionRow("Draw distance") {
                    Picker("Draw distance", selection: $model.drawScale) {
                        ForEach(DrawScaleOption.allCases) { v in Text(v.label).tag(v) }
                    }.labelsHidden().frame(width: 160 * s)
                }
                Divider()
                optionRow("Crowd density") {
                    Picker("Crowd density", selection: $model.crowdDensity) {
                        ForEach(DensityOption.allCases) { v in Text(v.label).tag(v) }
                    }.labelsHidden().frame(width: 160 * s)
                }
                Divider()
                optionRow("Traffic density") {
                    Picker("Traffic density", selection: $model.trafficDensity) {
                        ForEach(DensityOption.allCases) { v in Text(v.label).tag(v) }
                    }.labelsHidden().frame(width: 160 * s)
                }
            }
            SectionBlock(title: "Input & Audio") {
                toggleRow("SDL controllers", isOn: $model.sdlController)
                Divider()
                toggleRow("Stereo audio", isOn: $model.stereoAudio)
            }
            SectionBlock(title: "Tips") {
                VStack(alignment: .leading, spacing: 9) {
                    tip("Metal 3 is default; Metal 4 can stop presenting after GPU faults", "cpu")
                    tip("Ray tracing Off skips DXR builds and ray work. Biggest gain in dense city areas", "speedometer")
                    tip("Keep frame generation Off if the GPU hangs; use Max FPS preset for 60 cap at 720p", "flame.fill")
                    tip("Reduced post-processing recompiles shaders once on next start", "camera.filters")
                    tip("F9 cycles performance overlay: Off → Simple → Full", "keyboard")
                    tip("Close other GPU apps (Chrome, Dock Stage Manager) while playing", "memorychip")
                }
            }
        }
    }

    private func optionRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(.sake(14, weight: .medium, scale: s))
            Spacer()
            content()
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.sake(14, weight: .medium, scale: s))
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }

    private func tip(_ text: String, _ symbol: String) -> some View {
        Label {
            Text(text).font(.sake(13, weight: .regular, scale: s))
        } icon: {
            Image(systemName: symbol).symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                .font(.system(size: 14 * s))
        }
    }

    private var statusPane: some View {
        page("Status") {
            SectionBlock(title: "Runtime") {
                StatusRow(ok: model.forkReady, title: "VODKA macOS fork", detail: model.paths.fork.path)
                Divider()
                StatusRow(ok: model.wineReady, title: "MetalSharp-Wine CrossArch", detail: model.paths.wine.path)
                Divider()
                StatusRow(ok: model.toolkitVersion != "missing", title: "Game Porting Toolkit", detail: "D3DMetal \(model.toolkitVersion)")
                Divider()
                StatusRow(ok: model.binaryReady, title: "vodka.exe build", detail: model.binaryReady ? "built" : "run Auto Setup")
                Divider()
                StatusRow(ok: model.fxcReady, title: "d3dcompiler_47.dll", detail: model.fxcReady ? "verified" : "missing")
                Divider()
                StatusRow(ok: model.configReady, title: "Saved game config", detail: model.configReady ? "matches" : "not saved")
                Divider()
                StatusRow(ok: model.probePassed, title: "D3D12 + DXR probe", detail: model.probePassed ? "passed" : "not run")
            }
        }
    }

    private var logPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Log")
                    .font(.sake(28, weight: .bold, scale: s))
                Spacer()
                Button("Export…", systemImage: "square.and.arrow.up") { model.exportDiagnostics() }
                    .buttonStyle(.bordered)
                Button("Benchmark", systemImage: "chart.bar") { model.benchmarkLatest() }
                    .buttonStyle(.bordered)
                Button("Clear", systemImage: "trash") { model.logText = "" }
                    .buttonStyle(.bordered)
                Button("Logs", systemImage: "folder") { model.openLogs() }
                    .buttonStyle(.bordered)
            }
            .font(.sake(13, weight: .medium, scale: s))
            Card {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(model.logText.isEmpty ? "Ready." : model.logText)
                            .font(.system(size: 12 * s, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .id("logBottom")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                    .onChange(of: model.logText) { _, _ in
                        proxy.scrollTo("logBottom", anchor: .bottom)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var settingsPane: some View {
        page("Settings") {
            SectionBlock(title: "Appearance") {
                HStack(spacing: 10) {
                    Text("Accent color").font(.sake(14, weight: .medium, scale: s))
                    Spacer()
                    ForEach(AccentTheme.allCases) { theme in
                        Button {
                            model.accent = theme
                            model.saveSettings()
                        } label: {
                            Circle()
                                .fill(theme.color)
                                .frame(width: 22 * s, height: 22 * s)
                                .overlay(Circle().stroke(.primary.opacity(model.accent == theme ? 0.85 : 0.12),
                                                         lineWidth: model.accent == theme ? 2 : 1))
                                .padding(2)
                        }
                        .buttonStyle(.plain)
                        .help(theme.rawValue)
                    }
                }
                Divider()
                optionRow("Appearance") {
                    Picker("Appearance", selection: Binding(get: { model.appearance }, set: { model.appearance = $0; model.saveSettings() })) {
                        ForEach(AppearanceMode.allCases) { a in Text(a.rawValue).tag(a) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220 * s)
                }
                Divider()
                optionRow("Text & icon size") {
                    Picker("Size", selection: Binding(get: { model.uiScale }, set: { model.uiScale = $0; model.saveSettings() })) {
                        ForEach(UIScale.allCases) { u in Text(u.label).tag(u.rawValue) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 280 * s)
                }
            }
            SectionBlock(title: "Folders") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Runtime folder").font(.sake(14, weight: .medium, scale: s))
                    Text(model.paths.fork.path)
                        .font(.system(size: 12 * s, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    HStack(spacing: 8) {
                        Button("Choose…", systemImage: "folder.badge.plus") { model.chooseFork() }
                        Button("Auto-detect", systemImage: "sparkle.magnifyingglass") { model.resetFork() }
                    }
                    .buttonStyle(.bordered)
                    .font(.sake(13, weight: .medium, scale: s))
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Game folder").font(.sake(14, weight: .medium, scale: s))
                    Text(model.gamePath.isEmpty ? "Not selected" : model.gamePath)
                        .font(.system(size: 12 * s, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    HStack(spacing: 8) {
                        Button("Choose Game…", systemImage: "folder.badge.plus") { model.chooseGame() }
                        Button("Auto-detect", systemImage: "sparkle.magnifyingglass") { model.autoDetectGame() }
                    }
                    .buttonStyle(.bordered)
                    .font(.sake(13, weight: .medium, scale: s))
                }
            }
            SectionBlock(title: "Setup & Dependencies") {
                HStack {
                    Text(model.missingDependencies.isEmpty ? "All dependencies ready" : "\(model.missingDependencies.count) missing")
                        .font(.sake(13, weight: .semibold, scale: s))
                        .foregroundStyle(model.missingDependencies.isEmpty ? Color.green : Color.orange)
                    Spacer()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 235 * s), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 10) {
                    ForEach(model.dependencies) { dep in
                        HStack(spacing: 8) {
                            Image(systemName: dep.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(dep.ok ? Color.green : Color.orange)
                                .font(.system(size: 14 * s))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(dep.name).font(.sake(13, weight: .medium, scale: s))
                                Text(dep.detail)
                                    .font(.system(size: 11 * s, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    Button {
                        model.fetchDependencies()
                    } label: {
                        Label("Fetch Dependencies", systemImage: "arrow.down.circle")
                            .font(.sake(13.5, weight: .medium, scale: s))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(model.isBusy || model.isRunning)

                    Button {
                        model.autoSetup()
                    } label: {
                        Label("Run Auto Setup", systemImage: "wand.and.stars")
                            .font(.sake(13.5, weight: .semibold, scale: s))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(model.accentColor)
                    .controlSize(.large)
                    .disabled(model.isBusy || model.isRunning || !model.forkReady)
                    Spacer()
                }
            }
            SectionBlock(title: "Updates") {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sake v\(model.appVersion)")
                            .font(.sake(14, weight: .semibold, scale: s))
                        Text(model.updateStatus.isEmpty ? "Checks GitHub Releases on launch." : model.updateStatus)
                            .font(.sake(12.5, scale: s))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    if let version = model.updateAvailable {
                        Button("Update to v\(version)", systemImage: "arrow.down.circle.fill") {
                            model.installUpdate()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(model.accentColor)
                        .disabled(model.isRunning || model.isBusy)
                        .font(.sake(13, weight: .semibold, scale: s))
                    }
                    Button("Check for Updates", systemImage: "arrow.triangle.2.circlepath") {
                        model.checkForUpdates(silent: false)
                    }
                    .buttonStyle(.bordered)
                    .font(.sake(13, weight: .medium, scale: s))
                }
            }
            SectionBlock(title: "Maintenance") {
                HStack(spacing: 8) {
                    Button("Runtime", systemImage: "folder") { model.openFork() }
                    Button("Logs", systemImage: "folder") { model.openLogs() }
                    Button("Cache", systemImage: "shippingbox") { model.openCache() }
                    Button("Clear Log", systemImage: "trash") { model.logText = "" }
                    Spacer()
                    Button("Reset Settings", systemImage: "arrow.counterclockwise", role: .destructive) { confirmReset = true }
                }
                .buttonStyle(.bordered)
                .font(.sake(13, weight: .medium, scale: s))
            }
        }
        .alert("Reset settings to defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Appearance, launch options and saved folders return to defaults.")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = image
        }
    }
}

struct SakeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = LauncherModel()

    var body: some Scene {
        WindowGroup("Sake") {
            ContentView(model: model)
                .onDisappear { model.saveSettings() }
        }
        .defaultSize(width: 1060, height: 740)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

@main
struct SakeMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--status") {
            let paths = RuntimePaths()
            let fm = FileManager.default
            let fork = fm.isExecutableFile(atPath: paths.fork.appendingPathComponent("start-macos.sh").path)
            let wine = fm.isExecutableFile(atPath: paths.wine.path)
            let binary = fm.isExecutableFile(atPath: paths.binary.path)
            let toolkit = readableGTKVersion(paths)
            print("fork=\(fork ? "ok" : "missing") at \(paths.fork.path)")
            print("wine=\(wine ? "ok" : "missing")")
            print("toolkit=\(toolkit)")
            print("binary=\(binary ? "ok" : "missing")")
            print("fxc=\(fm.fileExists(atPath: paths.fxc.path) ? "ok" : "missing")")
            print("savedGame=\(savedGamePath(paths) ?? "none")")
            return
        }
        SakeApp.main()
    }
}
