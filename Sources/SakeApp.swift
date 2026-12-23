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
    var sdl: URL { cache.appendingPathComponent("bin/SDL3.dll") }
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
/// The fork's CrossArch first-launch setup (its crossarch-quick-start branch), which `main` does not have yet.
let forkSetupPatchURL = "https://github.com/mathiash98/vodka-macos/commit/71d6936c84338ef16f55035902a914313fc50d73.patch"
let forkSetupPatchSHA256 = "3badcd5fd778d0c09cdc698baa528b954e4acaa97a41c345c86539bf66bd6dd9"
/// Written into the runtime folder once Sake has installed exactly this build.
let runtimeStamp = "ea9df825+71d6936c+title1"
let runtimeStampFile = ".sake-runtime"

/// Lets VODKA_WINDOW_TITLE replace the live numbers the runtime writes into the game window's title.
let windowTitlePatch = """
import pathlib, sys
host = pathlib.Path(sys.argv[1]) / "crates/larp-gpu/src/host.rs"
old = '''        let text = format!(" | larp {fps:.0} fps {ms:.1} ms/frame {draws:.0} draws/frame");
        let mut text: Vec<u16> = caption.iter().copied().chain(text.encode_utf16()).collect();
'''
new = '''        // Sake: VODKA_WINDOW_TITLE names the window once, in place of the live numbers.
        static NAMED: std::sync::OnceLock<Option<String>> = std::sync::OnceLock::new();
        static NAMED_HWND: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let named = NAMED.get_or_init(|| std::env::var("VODKA_WINDOW_TITLE").ok().filter(|t| !t.is_empty()));
        let mut text: Vec<u16> = match named {
            Some(_) if NAMED_HWND.swap(hwnd.0 as usize, Ordering::Relaxed) == hwnd.0 as usize => return,
            Some(name) => name.encode_utf16().collect(),
            None => {
                let text = format!(" | larp {fps:.0} fps {ms:.1} ms/frame {draws:.0} draws/frame");
                caption.iter().copied().chain(text.encode_utf16()).collect()
            }
        };
'''
source = host.read_text()
if source.count(old) == 1:
    host.write_text(source.replace(old, new))
    print("Window title patch applied.")
else:
    print("Window title patch skipped: the runtime's caption code changed.")
"""

/// True when Sake installed the pinned runtime, or the folder is the user's own git checkout.
func runtimeIsCurrent(_ fork: URL) -> Bool {
    if FileManager.default.fileExists(atPath: fork.appendingPathComponent(".git").path) { return true }
    let stamp = try? String(contentsOf: fork.appendingPathComponent(runtimeStampFile), encoding: .utf8)
    return stamp?.trimmingCharacters(in: .whitespacesAndNewlines) == runtimeStamp
}

let wineArchiveURL = "https://github.com/metalsharp/MetalSharp-Wine/releases/download/v15.0/MetalSharp-Wine-15.0-arm64.zip"
let wineArchiveSHA256 = "c2b65452380dd50d2d62070a2a8423149a654b9fb319d5901d19bde6b846ae24"
/// The SDL3 build and DLL checksum the runtime's own downloader pins (scripts/get-runtimes.ps1).
let sdlArchiveURL = "https://github.com/libsdl-org/SDL/releases/download/release-3.4.20/SDL3-3.4.20-win32-x64.zip"
let sdlSHA256 = "66844f10251cc1c10619ed5d8e4e3224f564900ee6d69ba87d63de782addae40"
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
    case recommended = "For This Mac"
    case picture = "Best Picture"
    case balanced = "Balanced"
    case performance = "Max FPS"
    case fastStart = "Fast Launch"
    case fsr4 = "FSR 4"
    case custom = "Custom"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .recommended: return "laptopcomputer"
        case .picture: return "photo"
        case .balanced: return "scalemass"
        case .performance: return "hare"
        case .fastStart: return "bolt"
        case .fsr4: return "wand.and.sparkles"
        case .custom: return "slider.horizontal.3"
        }
    }

    /// The presets that differ on the engine: Best Picture is WinMac's 2K, FSR 4 is VODKA's.
    static func choices(winmac: Bool) -> [Preset] { allCases.filter { $0 != (winmac ? .fsr4 : .picture) } }

    var summary: String {
        switch self {
        case .recommended: return "The sharpest picture your Mac can keep smooth, from its GPU and your own sessions. It is worked out again before each Play."
        case .picture: return "2K at Quality."
        case .balanced: return "A steady picture and frame rate."
        case .performance: return "Fewer pixels, no ray tracing, shorter draw distance, fewer people and cars."
        case .fastStart: return "Starts sooner, with more stutters the first time you see things."
        case .fsr4: return "FSR 4 upscaling instead of MetalFX."
        case .custom: return "Your own settings."
        }
    }
}

enum OutputSize: String, CaseIterable, Identifiable {
    case p720 = "720p"
    case p936 = "936p"
    case p1080 = "1080p"
    case p1440 = "1440p"
    case p4k = "4k"
    var id: String { rawValue }

    /// The sizes the VODKA runtime takes.
    static let vodka: [OutputSize] = [.p720, .p1080, .p4k]

    var size: (width: Int, height: Int) {
        switch self {
        case .p720: return (1280, 720)
        case .p936: return (1664, 936)
        case .p1080: return (1920, 1080)
        case .p1440: return (2560, 1440)
        case .p4k: return (3840, 2160)
        }
    }

    var label: String { self == .p4k ? "4K" : self == .p1440 ? "1440p (2K)" : rawValue }
}

enum FSR4Mode: String, CaseIterable, Identifiable {
    case off = "off"
    case full = "full"
    case lossy = "lossy"
    case fullRG = "full-rg"
    case lite = "lite"
    case liteRG = "lite-rg"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "MetalFX"
        case .full: return "FSR 4 Full"
        case .lossy: return "FSR 4 Lossy"
        case .fullRG: return "FSR 4 Full RG"
        case .lite: return "FSR 4 Lite"
        case .liteRG: return "FSR 4 Lite RG"
        }
    }
}

enum RenderScale: String, CaseIterable, Identifiable {
    case auto = ""
    case native = "1.0"
    case ultraQuality = "0.77"
    case quality = "0.66666667"
    case balanced = "0.58"
    case performance = "0.5"
    case ultraPerformance = "0.33333334"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .native: return "Native"
        case .ultraQuality: return "Ultra Quality"
        case .quality: return "Quality"
        case .balanced: return "Balanced"
        case .performance: return "Performance"
        case .ultraPerformance: return "Ultra Performance"
        }
    }

    func factor(for output: OutputSize) -> Double {
        if let v = Double(rawValue) { return v }
        switch output {
        case .p720: return 1.0
        case .p936, .p1080, .p1440: return 2.0 / 3.0
        case .p4k: return 1.0 / 3.0
        }
    }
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

/// How many mip levels finer Sake's engine reads surface textures.
enum SurfaceDetail: String, CaseIterable, Identifiable {
    case standard = "0"
    case high = "0.5"
    case ultra = "1"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "Standard"
        case .high: return "High"
        case .ultra: return "Ultra"
        }
    }
}

enum DrawScaleOption: String, CaseIterable, Identifiable {
    case standard = ""
    case p30 = "0.3"
    case p50 = "0.5"
    case p60 = "0.6"
    case p75 = "0.75"
    case p90 = "0.9"
    case p100 = "1.0"
    case p125 = "1.25"
    case p150 = "1.5"
    var id: String { rawValue }

    var label: String { self == .standard ? "Default" : "\(Int((Double(rawValue) ?? 1) * 100))%" }
}

enum DensityOption: String, CaseIterable, Identifiable {
    case standard = ""
    case p0 = "0.0"
    case p25 = "0.25"
    case p50 = "0.5"
    case p75 = "0.75"
    case p100 = "1.0"
    case p125 = "1.25"
    case p150 = "1.5"
    var id: String { rawValue }

    var label: String { self == .standard ? "Default" : "\(Int((Double(rawValue) ?? 1) * 100))%" }
}

/// ⌘O (or F9) cycles Details → Compact → Hide.
enum HUDMode: CaseIterable {
    case full
    case simple
    case off

    var label: String {
        switch self {
        case .full: return "Details"
        case .simple: return "Compact"
        case .off: return "Hide"
        }
    }

    var next: HUDMode {
        switch self {
        case .full: return .simple
        case .simple: return .off
        case .off: return .full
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
    /// WinMac: its summaries give the GPU's time per frame and its hitch lines the stutters.
    @Published var winmac = false
    @Published var gpuMs: Double = 0
    @Published var gpuClock: Double = 0
    @Published var gpuWatts: Double = 0
    @Published var uploadMs: Double = 0
    @Published var presentMs: Double = 0
    @Published var metalMiB: Double = 0
    @Published var drawable = ""
    @Published var memoryGB: Double = 0
    @Published var stutters = 0
    /// The frame-rate limit the game started with, for the HUD's health colour and GPU budget.
    @Published var cap = 0
    var frameGeneration = false
    var started = Date()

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
        winmac = false
        gpuMs = 0
        gpuClock = 0
        gpuWatts = 0
        uploadMs = 0
        presentMs = 0
        metalMiB = 0
        drawable = ""
        memoryGB = 0
        stutters = 0
        frameGeneration = false
        started = Date()
    }
}

/// Session log kept apart from the model so streaming output only redraws the log view, a few times a second.
@MainActor
final class LogStore: ObservableObject {
    @Published private(set) var revision = 0
    private(set) var text = ""
    /// Bumped whenever `text` is replaced rather than appended to.
    private(set) var generation = 0
    private var flushScheduled = false

    func append(_ chunk: String) {
        if text.utf16.count > 240_000 {
            text = String(text.suffix(160_000))
            generation += 1
        }
        text += chunk
        scheduleFlush()
    }

    func clear() {
        text = ""
        generation += 1
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            self.revision &+= 1
        }
    }
}

// MARK: - Game options (the runtime's settings.ini)

struct GameOption: Identifiable {
    let key: String
    let label: String
    let about: String
    let values: [String]
    let untested: Bool
    let line: Int
    let applies: String
    let gameDefault: String?
    var value: String
    var id: String { key }

    /// Group for the untested engine overrides on the Advanced tab.
    var category: String {
        if key.hasPrefix("water") || key.contains("reflection") || key.contains("mirror") || key.hasPrefix("ssro") {
            return "Water and reflections"
        }
        if key.contains("shadow") || key.hasPrefix("rt_") || key.hasPrefix("bvh") { return "Shadows and ray tracing" }
        if key.contains("tex") || key.contains("mip") || key.hasPrefix("decoration") || key.contains("lod")
            || key.hasPrefix("grass") || key.contains("cull") || key.hasPrefix("imposter") || key.hasPrefix("sharpen") {
            return "Textures and distance"
        }
        if ["tree", "vehicle", "ped_", "fur", "hair", "damage", "deepsurface", "pom", "decal", "tessellation",
            "particle", "weapon"].contains(where: key.contains) { return "World, vehicles and people" }
        return "Lighting and fog"
    }
}

/// Reads and edits the runtime's per-title settings.ini, the same file F10 writes in game.
/// Options Sake launches with its own controls, and NVIDIA-only options, are left out.
@MainActor
final class GameOptionsStore: ObservableObject {
    nonisolated static let untestedCategories = ["Shadows and ray tracing", "Lighting and fog", "Water and reflections",
                                     "Textures and distance", "World, vehicles and people"]
    private static let hidden: Set<String> = [
        "resolution", "display_mode", "frame_rate", "upscaler", "upscaler_mode", "frame_generation",
        "texture_detail", "draw_scale", "crowd_density", "traffic_density", "depth_of_field", "heat_haze",
        "upscaler_sharpener", "ray_reconstruction", "neural_rendering", "neural_rendering_scale",
        "frame_generator", "reflex", "frame_warp", "frame_warp_reach", "macos_upscaler",
        "output_size", "render_quality", "ray_tracing", "metal_api", "draw_distance", "crowd_density",
        "traffic_density", "prepare_pipelines", "scenery_fix",
    ]

    @Published private(set) var options: [GameOption] = []
    @Published private(set) var exists = false
    @Published var error: String?
    private(set) var url: URL
    private var lines: [String] = []

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        url = home.appendingPathComponent(".cache/vodka-macos/data/7952987A/settings.ini")
        load()
    }

    /// Edits another engine's file (each keeps its own beside its saves).
    func use(_ file: URL) {
        guard file != url else { return }
        url = file
        load()
    }

    var modifiedCount: Int { options.filter { $0.value != "default" }.count }

    func load() {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            exists = false
            options = []
            lines = []
            return
        }
        exists = true
        lines = text.components(separatedBy: "\n")
        var parsed: [GameOption] = []
        var comments: [String] = []
        var untested = false
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(";") {
                comments.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            defer { comments = [] }
            if line.hasPrefix("[") {
                untested = line == "[untested]"
                continue
            }
            guard let eq = line.firstIndex(of: "="), let head = comments.first else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !Self.hidden.contains(key),
                  let valuesLine = comments.first(where: { $0.hasPrefix("Values: ") }) else { continue }
            var list = String(valuesLine.dropFirst("Values: ".count))
            var applies = "Right away"
            if let end = list.range(of: ". Takes effect") {
                let when = list[end.upperBound...]
                if when.hasPrefix(" at the next start") { applies = "Next launch" }
                else if when.contains("resources again") { applies = "Right away, after a short pause" }
                list.removeSubrange(end.lowerBound...)
            }
            let values = list.components(separatedBy: ", ").flatMap(Self.expand)
            let split = head.range(of: ". ")
            let label = split.map { String(head[..<$0.lowerBound]) } ?? head
            let about = split.map { String(head[$0.upperBound...]) } ?? ""
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            var standard: String?
            if let r = about.range(of: #"default is ([^.)]+)"#, options: .regularExpression) {
                standard = String(about[r].dropFirst("default is ".count))
            }
            parsed.append(GameOption(key: key, label: label, about: about, values: values, untested: untested,
                                     line: index, applies: applies, gameDefault: standard,
                                     value: value.isEmpty ? "default" : value))
        }
        options = parsed
    }

    /// "70 to 120" in a Values list stands for every whole number between.
    private static func expand(_ item: String) -> [String] {
        let parts = item.components(separatedBy: " to ")
        if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]), a < b { return (a...b).map(String.init) }
        return [item]
    }

    /// Set while WinMac runs: it owns the file then, and takes each change live (and writes the file itself).
    var live: ((String, String) -> Void)?

    func set(_ key: String, to value: String) {
        guard let i = options.firstIndex(where: { $0.key == key }) else { return }
        options[i].value = value
        lines[options[i].line] = "\(key) = \(value)"
        if let live { live(key, value) } else { save() }
    }

    func resetAll() {
        for i in options.indices where options[i].value != "default" {
            options[i].value = "default"
            lines[options[i].line] = "\(options[i].key) = default"
        }
        save()
    }

    private func save() {
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            error = nil
        } catch {
            self.error = "Could not save game options: \(error.localizedDescription)"
        }
    }
}

// Patches the runtime translator's SETTINGS in-process so launcher controls reach the game.
enum RuntimeLauncher {
    /// Adds an icon group to a PE file that has no resources (Wine's Dock icon is the running executable's first).
    static let iconFunction = """
def sake_icon(exe, ico):
    # Wine's Dock icon is the first icon group of the running executable. Add one, as a new
    # .rsrc section, to the private copy the translator has just verified and put in place.
    import struct
    b = bytearray(open(exe, "rb").read())
    pe = struct.unpack_from("<I", b, 0x3C)[0]
    nsec, = struct.unpack_from("<H", b, pe + 6)
    opt = pe + 24
    if struct.unpack_from("<H", b, opt)[0] != 0x20B or struct.unpack_from("<II", b, opt + 112 + 16) != (0, 0):
        return
    salign, falign = struct.unpack_from("<II", b, opt + 32)
    table = opt + struct.unpack_from("<H", b, pe + 20)[0]
    raws = [struct.unpack_from("<I", b, table + 40 * i + 20)[0] for i in range(nsec)]
    header = table + 40 * nsec
    if header + 40 > min([r for r in raws if r] + [struct.unpack_from("<I", b, opt + 60)[0]]) or any(b[header:header + 40]):
        return
    icon = open(ico, "rb").read()
    count = struct.unpack_from("<H", icon, 4)[0]
    images = []
    for i in range(count):
        w, h, _, _, planes, bits, size, offset = struct.unpack_from("<BBBBHHII", icon, 6 + 16 * i)
        images.append((w, h, planes, bits, icon[offset:offset + size]))
    group = struct.pack("<HHH", 0, 1, count) + b"".join(
        struct.pack("<BBBBHHIH", w, h, 0, 0, planes, bits, len(data), i + 1) for i, (w, h, planes, bits, data) in enumerate(images))
    end = max(struct.unpack_from("<I", b, table + 40 * i + 12)[0] + struct.unpack_from("<I", b, table + 40 * i + 8)[0] for i in range(nsec))
    va = (end + salign - 1) // salign * salign
    # Directories: root (2 types), RT_ICON names, RT_GROUP_ICON name, one language each, then data entries.
    root, icons_dir, group_dir = 0, 32, 32 + 16 + 8 * count
    langs = group_dir + 24
    entries = langs + 24 * (count + 1)
    blobs = entries + 16 * (count + 1)
    rsrc = bytearray(blobs)
    def directory(at, items):
        struct.pack_into("<IIHHHH", rsrc, at, 0, 0, 0, 0, 0, len(items))
        for n, (ident, target) in enumerate(items):
            struct.pack_into("<II", rsrc, at + 16 + 8 * n, ident, target)
    directory(root, [(3, 0x80000000 | icons_dir), (14, 0x80000000 | group_dir)])
    directory(icons_dir, [(i + 1, 0x80000000 | (langs + 24 * i)) for i in range(count)])
    directory(group_dir, [(1, 0x80000000 | (langs + 24 * count))])
    for i, data in enumerate([img[4] for img in images] + [group]):
        directory(langs + 24 * i, [(0x409, entries + 16 * i)])
        while len(rsrc) % 8:
            rsrc.append(0)
        struct.pack_into("<IIII", rsrc, entries + 16 * i, va + len(rsrc), len(data), 0, 0)
        rsrc += data
    raw = (len(b) + falign - 1) // falign * falign
    size = (len(rsrc) + falign - 1) // falign * falign
    b += bytes(raw - len(b)) + rsrc + bytes(size - len(rsrc))
    b[header:header + 40] = struct.pack("<8sIIIIIIHHI", b".rsrc", len(rsrc), va, size, raw, 0, 0, 0, 0, 0x40000040)
    struct.pack_into("<H", b, pe + 6, nsec + 1)
    struct.pack_into("<I", b, opt + 8, struct.unpack_from("<I", b, opt + 8)[0] + size)
    struct.pack_into("<I", b, opt + 56, (va + len(rsrc) + salign - 1) // salign * salign)
    struct.pack_into("<II", b, opt + 112 + 16, va, len(rsrc))
    open(exe, "wb").write(b)
"""

    static let script = """
import importlib.util, json, os, sys
path = sys.argv[1]
spec = importlib.util.spec_from_file_location("sake_translator", path)
mod = importlib.util.module_from_spec(spec)
sys.path.insert(0, os.path.dirname(path))
spec.loader.exec_module(mod)
mod.SETTINGS.update(json.loads(os.environ.get("SAKE_RUNTIME_SETTINGS", "{}")))
mod.setup.SERIES_S_SCALES.update(json.loads(os.environ.get("SAKE_RENDER_SCALES", "{}")))

\(iconFunction)
if os.environ.get("SAKE_GAME_ICON"):
    import pathlib
    _replace = pathlib.Path.replace
    def _with_icon(self, target):
        result = _replace(self, target)
        if pathlib.Path(target).name == "vodka.exe":
            try:
                sake_icon(str(target), os.environ["SAKE_GAME_ICON"])
            except Exception as exc:
                print(f"Sake: game icon not added: {exc}", flush=True)
        return result
    pathlib.Path.replace = _with_icon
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
    @Published var sceneryFix: Bool = false
    /// Sake Engine: overhead wires drawn again at full resolution, pooled depth planes, clean-up on its own thread,
    /// and indirect dispatches without the bounds pass ahead of each.
    @Published var wireOverlay = true
    @Published var smoothMemory = true
    @Published var backgroundReap = true
    @Published var directDispatch = false
    @Published var surfaceDetail: SurfaceDetail = .high
    @Published var gameMode = true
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
    @Published var renderScale: RenderScale = .auto
    @Published var asyncCompute: Bool = true
    @Published var submitAhead: Bool = false
    @Published var autoTune: Bool = false
    @Published var fullscreen: Bool = false
    @Published var engine: Engine = .sake {
        didSet {
            if !engine.isWinMac && !OutputSize.vodka.contains(output) { output = .p1080 }
            gameOptions.use(engine.isWinMac ? WinMac.settingsFile(title: "7952987A")
                : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/vodka-macos/data/7952987A/settings.ini"))
        }
    }
    @Published var winmacPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Sake/Engine").path
    var winmac: WinMac { WinMac(root: engine == .winmac ? WinMac.upstream : URL(fileURLWithPath: winmacPath)) }
    /// Where the running engine writes its play logs.
    var playLogs: URL { engine.isWinMac ? winmac.logs : paths.playLogs }
    @Published var metalHUD: Bool = false
    @Published var textureMemory: String = ""
    @Published var lightTileFix: Bool = false
    @Published var skipLateGeometry: Bool = false
    @Published private(set) var lastTune: TuneRecord?
    @Published var pipelineWorkers: String = ""
    @Published var streamedTextures: Bool = false
    @Published var sdlController: Bool = false
    @Published var nativeHalf: Bool = false
    @Published var stereoAudio: Bool = false
    @Published var uiScale: Double = UIScale.large.rawValue
    @Published var accent: AccentTheme = .blue
    @Published var appearance: AppearanceMode = .system

    @Published var forkReady = false
    @Published var runtimeCurrent = false
    @Published var wineReady = false
    @Published var toolkitVersion = "missing"
    @Published var binaryReady = false
    @Published var fxcReady = false
    @Published var configReady = false
    @Published var probePassed = false
    @Published var gameExecutable: URL?
    @Published var missingFiles: [String] = []
    @Published var dependencies: [ToolCheck] = []

    let log = LogStore()
    let gameOptions = GameOptionsStore()
    let sessions = SessionStore()
    private var sessionSettings: SessionSettings?
    @Published var isBusy = false
    @Published var isRunning = false
    @Published var taskLabel = ""
    @Published var updateStatus = ""
    @Published var updateAvailable: String?
    @Published var engineUpdateResult: String?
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
    private var tailTimer: Timer?
    private var gpuTimer: Timer?
    private var gpuMeter: GPUMeter?
    private var gpuReadings: [GPUMeter.Reading] = []
    private var tailHandle: FileHandle?
    private var tailStart = Date()
    private var gameActivity: NSObjectProtocol?
    private var hotKeys: [EventHotKeyRef] = []
    private var hotKeyHandler: EventHandlerRef?

    var runningFromDiskImage: Bool { Bundle.main.bundlePath.hasPrefix("/Volumes/") }

    init() {
        loadSettings()
        paths = RuntimePaths(forkOverride: forkPath)
        refreshStatus()
        if gamePath.isEmpty { autoDetectGame() } else { setGame(gamePath) }
        probePassed = UserDefaults.standard.bool(forKey: "probePassed")
        refreshDependencies()
        installHotKeyHandler()
        sessions.scan(paths.playLogs)
        sessions.scan(winmac.logs)
        if engine.isWinMac { absorbWinMacLaunchChoices() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.checkForUpdates(silent: true)
            self?.previewHUD()
        }
    }

    /// `-hudPreview full` (`simple`, `stress`) as launch arguments shows the overlay with sample numbers (screenshots).
    private func previewHUD() {
        guard let preview = UserDefaults.standard.string(forKey: "hudPreview") else { return }
        (fps.winmac, fps.cap, fps.presentFPS, fps.renderFPS, fps.generatedFPS) = (true, 30, 42, 21, 21)
        (fps.p99Ms, fps.longestMs, fps.gpuMs, fps.gpuClock, fps.gpuWatts, fps.memoryGB) = (52, 74, 47, 0.62, 14, 23)
        fps.history = (0..<40).map { 40 + 6 * sin(Double($0) / 3) }
        fps.mode = preview == "simple" ? .simple : .full
        hud = FPSHUDController(stats: fps)
        hud?.show()
        // `-hudPreview stress`: every size the overlay takes, fast. It once closed the app.
        guard preview == "stress" else { return }
        Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let fps = self?.fps else { return }
                fps.mode = Double.random(in: 0...1) < 0.2 ? HUDMode.allCases.randomElement()! : fps.mode
                fps.presentFPS = .random(in: 0...240)
                fps.generatedFPS = Bool.random() ? 20 : 0
                fps.p99Ms = Bool.random() ? 50 : 0
                fps.gpuHang = Bool.random()
                fps.winmac = Double.random(in: 0...1) < 0.9
            }
        }
    }

    private func installHotKeyHandler() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), sakeHotKeyHandler, 1, &type,
                            Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
    }

    /// Game keys, held only while the game runs so other apps keep ⌘O and F9.
    private func setGameHotKeys(_ on: Bool) {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys = []
        guard on else { return }
        let keys: [(UInt32, UInt32, UInt32)] = [
            (UInt32(kVK_ANSI_O), UInt32(cmdKey), HotKey.overlay),
            (UInt32(kVK_F9), 0, HotKey.overlay),
        ]
        for (code, modifiers, action) in keys {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x53414B45), id: action)
            if RegisterEventHotKey(code, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                hotKeys.append(ref)
            }
        }
    }

    func handleHotKey(_ action: UInt32) {
        guard isRunning else { return }
        cyclePerformanceHUD()
    }

    var winmacSettingsFile: URL { WinMac.settingsFile(title: "7952987A") }

    /// One option change for WinMac, applied as its menu would. Lines WinMac has not read yet are kept.
    /// The engine's F10 Graphics page: Sake's start-up options under the names its settings file gives them.
    var winmacLaunchValues: [(key: String, value: String)] {
        let quality: String
        switch renderScale {
        case .auto, .balanced: quality = "balanced"
        case .native, .ultraQuality, .quality: quality = "quality"
        case .performance, .ultraPerformance: quality = "performance"
        }
        return [
            ("output_size", output.rawValue), ("render_quality", quality), ("texture_detail", surfaceDetail.label.lowercased()), ("ray_tracing", rayTracing ? "on" : "off"),
            ("metal_api", graphicsAPI == .metal4 ? "metal4" : "metal3"),
            ("draw_distance", drawScale == .standard ? "" : drawScale.label),
            ("crowd_density", crowdDensity == .standard ? "" : crowdDensity.label),
            ("traffic_density", trafficDensity == .standard ? "" : trafficDensity.label),
            ("prepare_pipelines", prewarm ? "on" : "off"), ("scenery_fix", sceneryFix ? "on" : "off"),
        ]
    }

    /// Takes a value chosen on F10's Graphics page into Sake's settings. False if the key or value is not one of them.
    private func applyWinMacLaunch(_ key: String, _ value: String) -> Bool {
        func percent<T: CaseIterable & RawRepresentable>(_: T.Type) -> T? where T.RawValue == String {
            guard let n = Double(value.replacingOccurrences(of: "%", with: "")) else { return nil }
            return T.allCases.first { Double($0.rawValue).map { abs($0 - n / 100) < 0.001 } ?? false }
        }
        switch key {
        case "output_size": guard let v = OutputSize(rawValue: value) else { return false }; output = v
        case "render_quality":
            switch value {
            case "quality": renderScale = .quality
            case "balanced": renderScale = .balanced
            case "performance": renderScale = .performance
            default: return false
            }
        case "texture_detail":
            guard let v = SurfaceDetail.allCases.first(where: { $0.label.lowercased() == value }) else { return false }
            surfaceDetail = v
        case "ray_tracing": rayTracing = value == "on"
        case "metal_api": graphicsAPI = value == "metal4" ? .metal4 : .metal3
        case "draw_distance": guard let v = percent(DrawScaleOption.self) else { return false }; drawScale = v
        case "crowd_density": guard let v = percent(DensityOption.self) else { return false }; crowdDensity = v
        case "traffic_density": guard let v = percent(DensityOption.self) else { return false }; trafficDensity = v
        case "prepare_pipelines": prewarm = value == "on"
        case "scenery_fix": sceneryFix = value == "on"
        default: return false
        }
        return true
    }

    /// Choices made on F10's Graphics page become Sake's own (the preset turns Custom); the file goes back to
    /// `default`, which shows what Sake starts with. Only while the game is not running: the engine owns the file then.
    func absorbWinMacLaunchChoices() {
        guard !isRunning, let text = try? String(contentsOf: winmacSettingsFile, encoding: .utf8) else { return }
        let keys = Set(winmacLaunchValues.map(\.key))
        var lines = text.components(separatedBy: "\n")
        var changed: [String] = []
        for (i, line) in lines.enumerated() {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, keys.contains(parts[0]), parts[1] != "default" else { continue }
            if applyWinMacLaunch(parts[0], parts[1]) { changed.append("\(parts[0]) = \(parts[1])") }
            lines[i] = "\(parts[0]) = default"
        }
        guard lines.joined(separator: "\n") != text else { return }
        try? lines.joined(separator: "\n").write(to: winmacSettingsFile, atomically: true, encoding: .utf8)
        guard !changed.isEmpty else { return }
        if preset != .custom {
            applyingPreset = true
            preset = .custom
            applyingPreset = false
        }
        saveSettings()
        appendLog("Taken from the game's Graphics menu: \(changed.joined(separator: ", ")).")
    }

    func changeWinMacOption(_ key: String, _ value: String) {
        let pending = (try? String(contentsOf: winmac.menuSignal, encoding: .utf8)) ?? ""
        try? (pending + "\(key) = \(value)\n").write(to: winmac.menuSignal, atomically: true, encoding: .utf8)
        appendLog("Game setting: \(key) = \(value)")
    }

    var accentColor: Color { accent.color }
    var missingDependencies: [ToolCheck] { dependencies.filter { !$0.ok } }

    var gameReady: Bool {
        gameExecutable != nil && missingFiles.isEmpty
    }

    var canPlay: Bool {
        gameReady && engineReady && !isBusy && !isRunning
    }

    var engineReady: Bool {
        engine.isWinMac ? winmac.ready : forkReady && wineReady && binaryReady
    }

    var statusSummary: String {
        if engine.isWinMac {
            if !winmac.installed { return "\(engine.label) engine not installed" }
            if !winmac.ready { return "\(engine.label) engine not built" }
            if gameExecutable == nil { return "Game not found" }
            return missingFiles.isEmpty ? "Ready to play" : "Game files incomplete"
        }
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
        let savedPreset = d.string(forKey: "preset").flatMap(Preset.init(rawValue:)) ?? .recommended
        output = d.string(forKey: "output").flatMap(OutputSize.init(rawValue:)) ?? .p1080
        vsync = d.object(forKey: "vsync") as? Bool ?? true
        prewarm = d.object(forKey: "prewarm") as? Bool ?? true
        fsr4 = d.string(forKey: "fsr4").flatMap(FSR4Mode.init(rawValue:)) ?? .off
        threadQoS = d.object(forKey: "threadQoS") as? Bool ?? true
        keepAwake = d.object(forKey: "keepAwake") as? Bool ?? true
        sceneryFix = d.bool(forKey: "sceneryFix")
        wireOverlay = d.object(forKey: "wireOverlay") as? Bool ?? true
        smoothMemory = d.object(forKey: "smoothMemory") as? Bool ?? true
        backgroundReap = d.object(forKey: "backgroundReap") as? Bool ?? true
        directDispatch = d.bool(forKey: "directDispatch")
        surfaceDetail = d.string(forKey: "surfaceDetail").flatMap(SurfaceDetail.init(rawValue:)) ?? .high
        gameMode = d.object(forKey: "gameMode") as? Bool ?? true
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
        renderScale = d.string(forKey: "renderScale").flatMap(RenderScale.init(rawValue:)) ?? .auto
        asyncCompute = d.object(forKey: "asyncCompute") as? Bool ?? true
        submitAhead = d.object(forKey: "submitAhead") as? Bool ?? false
        autoTune = d.object(forKey: "autoTune") as? Bool ?? false
        fullscreen = d.object(forKey: "fullscreen") as? Bool ?? false
        // The engine lived in ~/WinMac before it had its own name.
        if let path = d.string(forKey: "winmacPath"), !path.hasSuffix("/WinMac") { winmacPath = path }
        engine = d.string(forKey: "engine").map { $0 == "winmac" ? "sake" : $0 }.flatMap(Engine.init) ?? (winmac.installed ? .sake : .vodka)
        metalHUD = d.object(forKey: "metalHUD") as? Bool ?? false
        textureMemory = d.string(forKey: "textureMemory") ?? ""
        lightTileFix = d.object(forKey: "lightTileFix") as? Bool ?? false
        skipLateGeometry = d.object(forKey: "skipLateGeometry") as? Bool ?? false
        lastTune = d.data(forKey: "lastTune").flatMap { try? JSONDecoder().decode(TuneRecord.self, from: $0) }
        streamedTextures = d.object(forKey: "streamedTextures") as? Bool ?? false
        sdlController = d.object(forKey: "sdlController") as? Bool ?? false
        nativeHalf = d.object(forKey: "nativeHalf") as? Bool ?? false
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
        d.set(sceneryFix, forKey: "sceneryFix")
        d.set(wireOverlay, forKey: "wireOverlay")
        d.set(smoothMemory, forKey: "smoothMemory")
        d.set(backgroundReap, forKey: "backgroundReap")
        d.set(directDispatch, forKey: "directDispatch")
        d.set(surfaceDetail.rawValue, forKey: "surfaceDetail")
        d.set(gameMode, forKey: "gameMode")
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
        d.set(renderScale.rawValue, forKey: "renderScale")
        d.set(asyncCompute, forKey: "asyncCompute")
        d.set(submitAhead, forKey: "submitAhead")
        d.set(autoTune, forKey: "autoTune")
        d.set(fullscreen, forKey: "fullscreen")
        d.set(engine.rawValue, forKey: "engine")
        d.set(winmacPath, forKey: "winmacPath")
        d.set(metalHUD, forKey: "metalHUD")
        d.set(textureMemory, forKey: "textureMemory")
        d.set(lightTileFix, forKey: "lightTileFix")
        d.set(skipLateGeometry, forKey: "skipLateGeometry")
        d.set(lastTune.flatMap { try? JSONEncoder().encode($0) }, forKey: "lastTune")
        d.set(pipelineWorkers, forKey: "pipelineWorkers")
        d.set(streamedTextures, forKey: "streamedTextures")
        d.set(sdlController, forKey: "sdlController")
        d.set(nativeHalf, forKey: "nativeHalf")
        d.set(stereoAudio, forKey: "stereoAudio")
        d.set(uiScale, forKey: "uiScale")
        d.set(accent.rawValue, forKey: "accent")
        d.set(appearance.rawValue, forKey: "appearance")
        d.set(probePassed, forKey: "probePassed")
    }

    func resetSettings() {
        let d = UserDefaults.standard
        for key in ["gamePath", "forkPath", "preset", "output", "vsync", "prewarm", "fsr4", "threadQoS",
                    "keepAwake", "sceneryFix", "wireOverlay", "smoothMemory", "backgroundReap", "directDispatch", "surfaceDetail", "gameMode", "frameCap", "perfOverlay", "frameGeneration", "textureDetail",
                    "drawScale", "crowdDensity", "trafficDensity", "graphicsAPI", "rayTracing",
                    "framePriority", "reducedPostFX", "renderScale", "asyncCompute", "submitAhead", "autoTune", "lastTune", "fullscreen", "metalHUD", "textureMemory", "lightTileFix", "skipLateGeometry", "pipelineWorkers", "streamedTextures",
                    "sdlController", "nativeHalf", "stereoAudio", "uiScale", "accent", "appearance",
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
        case .recommended, .picture, .balanced:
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
        // VODKA's frame generation hung the GPU; WinMac's is its measured default.
        frameGeneration = engine.isWinMac ? .x2 : .off
        textureDetail = .standard
        drawScale = .standard
        crowdDensity = .standard
        trafficDensity = .standard
        graphicsAPI = engine.isWinMac ? .metal4 : .metal3
        rayTracing = true
        framePriority = true
        reducedPostFX = false
        threadQoS = true
        renderScale = .auto
        asyncCompute = true
        submitAhead = false
        if p == .performance {
            textureDetail = .level1
            drawScale = .p75
            crowdDensity = .p50
            trafficDensity = .p50
            reducedPostFX = true
            if engine.isWinMac {
                output = .p1080
                prewarm = true
                renderScale = .performance
                rayTracing = false
                drawScale = .p50
                crowdDensity = .p25
                trafficDensity = .p25
            }
        }
        if p == .picture { output = .p1440; renderScale = .quality; reducedPostFX = true }
        if p == .balanced && engine.isWinMac { output = .p1440; renderScale = .balanced; reducedPostFX = true }
        if p == .recommended && engine.isWinMac {
            reducedPostFX = true
            let reports = sessions.reports
            (output, renderScale) = TuneModel(from: reports, winmac: true).pick(from: settingsSnapshot, reports: reports)
        } else if p == .recommended {
            let tier = MachineInfo.current.tier
            if tier != .high {
                renderScale = .balanced
                reducedPostFX = true
            }
            if tier == .entry {
                drawScale = .p75
                crowdDensity = .p75
                trafficDensity = .p75
            }
        }
        saveSettings()
    }

    /// The window's start-up options by the name F10's Graphics page gives them.
    private static let launchKeys: [AnyKeyPath: String] = [
        \LauncherModel.output: "output_size", \LauncherModel.renderScale: "render_quality",
        \LauncherModel.surfaceDetail: "texture_detail", \LauncherModel.rayTracing: "ray_tracing", \LauncherModel.graphicsAPI: "metal_api",
        \LauncherModel.drawScale: "draw_distance", \LauncherModel.crowdDensity: "crowd_density",
        \LauncherModel.trafficDensity: "traffic_density", \LauncherModel.prewarm: "prepare_pipelines",
        \LauncherModel.sceneryFix: "scenery_fix",
    ]

    /// Writes one launch option from the UI: a manual change turns the preset into Custom.
    func setOption<T>(_ keyPath: ReferenceWritableKeyPath<LauncherModel, T>, _ value: T, custom: Bool = true) {
        self[keyPath: keyPath] = value
        // The two launch options WinMac also has live: the running game follows at once.
        if isRunning && engine.isWinMac {
            if keyPath == \LauncherModel.frameCap { changeWinMacOption("frame_rate", "\(frameCap)") }
            if keyPath == \LauncherModel.frameGeneration { changeWinMacOption("frame_generation", frameGeneration == .off ? "off" : "on") }
            if keyPath == \LauncherModel.frameCap { fps.cap = frameCap }
            if let key = Self.launchKeys[keyPath], let value = winmacLaunchValues.first(where: { $0.key == key })?.value {
                changeWinMacOption(key, value.isEmpty ? "default" : value)
            }
        }
        if custom && preset != .custom {
            applyingPreset = true
            preset = .custom
            applyingPreset = false
        }
        saveSettings()
    }

    // MARK: Tuning from session history

    /// WinMac's Default for draw distance and density is 70% and 50%, not the game's own 100%.
    var settingsSnapshot: SessionSettings {
        SessionSettings(preset: preset.rawValue, output: output.rawValue, renderScale: renderScale.rawValue,
                        frameCap: frameCap, rayTracing: rayTracing, reducedPostFX: reducedPostFX,
                        textureDetail: textureDetail.rawValue,
                        drawScale: engine.isWinMac && drawScale == .standard ? "0.7" : drawScale.rawValue,
                        crowdDensity: engine.isWinMac && crowdDensity == .standard ? "0.5" : crowdDensity.rawValue,
                        trafficDensity: engine.isWinMac && trafficDensity == .standard ? "0.5" : trafficDensity.rawValue,
                        frameGeneration: frameGeneration.rawValue, graphicsAPI: graphicsAPI.rawValue,
                        asyncCompute: asyncCompute, submitAhead: submitAhead, prewarm: prewarm,
                        gameOptions: Dictionary(uniqueKeysWithValues: TuneStep.gameKeys.compactMap { key in
                            gameOptions.options.first { $0.key == key }.map { (key, $0.value) }
                        }),
                        directDispatch: directDispatch,
                        extras: engine.isWinMac ? "\(wireOverlay)\(smoothMemory)\(backgroundReap)\(sceneryFix)\(surfaceDetail.rawValue)" : nil)
    }

    func restore(_ s: SessionSettings) {
        applyingPreset = true
        preset = Preset(rawValue: s.preset) ?? .custom
        applyingPreset = false
        output = OutputSize(rawValue: s.output) ?? output
        renderScale = RenderScale(rawValue: s.renderScale) ?? .auto
        frameCap = s.frameCap
        rayTracing = s.rayTracing
        reducedPostFX = s.reducedPostFX
        textureDetail = TextureDetailOption(rawValue: s.textureDetail) ?? .standard
        drawScale = DrawScaleOption(rawValue: s.drawScale) ?? .standard
        crowdDensity = DensityOption(rawValue: s.crowdDensity) ?? .standard
        trafficDensity = DensityOption(rawValue: s.trafficDensity) ?? .standard
        frameGeneration = FrameGeneration(rawValue: s.frameGeneration) ?? .off
        graphicsAPI = GraphicsAPI(rawValue: s.graphicsAPI) ?? .metal3
        asyncCompute = s.asyncCompute
        submitAhead = s.submitAhead
        prewarm = s.prewarm
        directDispatch = s.directDispatch ?? directDispatch
        for key in TuneStep.gameKeys where gameOptions.options.contains(where: { $0.key == key }) {
            gameOptions.set(key, to: s.gameOptions?[key] ?? "default")
        }
        saveSettings()
    }

    /// The fewest changes expected to reach the goal, predicted with what this Mac's sessions showed.
    /// Nothing while the settings differ from the session's: the next session measures them first.
    func plan(for report: SessionReport) -> TunePlan {
        var plan = TunePlan(expected: report.realFPS)
        let now = settingsSnapshot
        if let played = report.settings, played.measured != now.measured {
            plan.note = "Settings changed since. Play to measure them."
            return plan
        }
        if let tune = lastTune, tune.date > report.date {
            plan.note = "Settings changed since. Play to measure them."
            return plan
        }
        if let tune = lastTune, let before = sessions.reports.first(where: {
            $0.date < tune.date && $0.gameplaySeconds >= 45 && $0.winmac == report.winmac }),
           before.realFPS > 0 {
            let change = Int(((report.realFPS / before.realFPS - 1) * 100).rounded())
            if change < 3 {
                plan.undo = true
                plan.note = "The last changes \(change < 0 ? "cost \(-change)%" : "added only \(change)%") FPS. Undo them to get the picture back."
                return plan
            }
            plan.note = "The last changes added \(change)% FPS."
        }
        let bottleneck = report.bottleneck(goal: frameCap)
        let pending = TuneStep.ladder(for: bottleneck, winmac: report.winmac).filter { !$0.isApplied(self) }
        guard bottleneck == .gpu || bottleneck == .submission else {
            plan.steps = Array(pending.prefix(1))
            return plan
        }
        let model = TuneModel(from: sessions.reports, winmac: report.winmac)
        let gpu = bottleneck == .gpu
        let goal = Double(frameCap) * 0.97
        let best = pending.reduce((report.realFPS, now)) { acc, step in
            (acc.0 * model.gain(acc.1, acc.1.applying(step), gpuLimited: gpu), acc.1.applying(step))
        }.0
        plan.reachable = best >= goal
        var fps = report.realFPS
        var settings = now
        for step in pending where fps < goal {
            let gain = model.gain(settings, settings.applying(step), gpuLimited: gpu)
            // Out of reach, a change has to be worth its cost to the picture.
            guard gain >= (plan.reachable ? 1.015 : 1.04) else { continue }
            fps *= gain
            settings = settings.applying(step)
            plan.steps.append(step)
        }
        plan.expected = fps
        return plan
    }

    func suggestions(for report: SessionReport) -> [TuneStep] { plan(for: report).steps }

    func applyTuning(_ steps: [TuneStep], automatic: Bool = false) {
        guard !steps.isEmpty else { return }
        let previous = settingsSnapshot
        steps.forEach { $0.apply(self) }
        lastTune = TuneRecord(date: Date(), steps: steps, previous: previous, automatic: automatic)
        saveSettings()
        appendLog("\(automatic ? "Auto-tuned" : "Tuned") for \(frameCap) FPS: \(steps.map(\.title).joined(separator: ", ")).")
    }

    func undoTuning() {
        guard let tune = lastTune else { return }
        restore(tune.previous)
        lastTune = nil
        saveSettings()
        appendLog("Tuning undone.")
    }

    var renderResolution: String {
        let f = renderScale.factor(for: output)
        // Sake's and WinMac's engines draw no more above 1080p; they scale further.
        let (w, h) = engine.isWinMac && output.size.height > 1080 ? OutputSize.p1080.size : output.size
        return "\(Int((Double(w) * f).rounded())) × \(Int((Double(h) * f).rounded()))"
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
        runtimeCurrent = forkReady && runtimeIsCurrent(paths.fork)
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
            ToolCheck(id: "sdl", name: "SDL3 (controllers)", ok: fm.fileExists(atPath: paths.sdl.path),
                      detail: fm.fileExists(atPath: paths.sdl.path) ? "verified" : "fetched by Fetch"),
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
        log.append(cleaned.hasSuffix("\n") ? cleaned : cleaned + "\n")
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
            } else if line.contains("frame rate line") {
                guard let rate = metricValue(line, " fps=") else { continue }
                fps.renderFPS = rate
                fps.presentFPS = fps.frameGeneration ? rate * 2 : rate
                fps.generatedFPS = fps.frameGeneration ? rate : 0
                if let v = metricValue(line, "worst_ms=") { fps.longestMs = v }
                fps.history.append(rate)
                if fps.history.count > 48 { fps.history.removeFirst(fps.history.count - 48) }
                if let low = fps.history.suffix(30).min(), low > 0 { fps.p99Ms = 1000 / low }
            } else if line.contains("metal frame summary") {
                if let v = metricValue(line, "gpu_ms="), v > 0 { fps.gpuMs = v }
                if let v = metricValue(line, "upload_ms=") { fps.uploadMs = v }
                if let v = metricValue(line, "present_ms=") { fps.presentMs = v }
                if let v = metricValue(line, "wrapped_mib=") { fps.metalMiB = v }
                if let r = line.range(of: "drawable=") { fps.drawable = String(line[r.upperBound...].prefix { !$0.isWhitespace }) }
                fps.memoryGB = MachineInfo.memoryInUseGB()
            } else if line.contains("metal hitch:") {
                fps.stutters += 1
            } else if line.contains("Frame Generation active") {
                fps.frameGeneration = true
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

    func setHUDMode(_ mode: HUDMode) {
        fps.mode = mode
        updateHUDVisibility()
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
        directory: URL? = nil,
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
        if let directory {
            proc.currentDirectoryURL = directory
        } else if FileManager.default.fileExists(atPath: paths.fork.path) {
            proc.currentDirectoryURL = paths.fork
        }
        proc.environment = environment ?? baseEnvironment()
        if markRunning { proc.qualityOfService = .userInteractive }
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
                if markRunning {
                    self.isRunning = false
                    self.stopGameSession()
                }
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
            if markRunning { stopGameSession() }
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
        let mark = log.text.count
        run(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: args, label: "Probe") { [weak self] status in
            guard let self = self else { return }
            let fresh = String(self.log.text.dropFirst(min(mark, self.log.text.count)))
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
        STAMP="$(cat "$FORK/\(runtimeStampFile)" 2>/dev/null || true)"
        if [ ! -x "$FORK/start-macos.sh" ] || [ ! -f "$FORK/tools/macos/translator.py" ] ||
           { [ ! -d "$FORK/.git" ] && [ "$STAMP" != "\(runtimeStamp)" ]; }; then
            echo "Downloading runtime fork..."
            mkdir -p "$(dirname "$FORK")"
            curl -fL --retry 3 --progress-bar -o "$TMP/fork.tar.gz" "\(forkArchiveURL)"
            verify_sha "$TMP/fork.tar.gz" "\(forkArchiveSHA256)"
            curl -fL --retry 3 -s -o "$TMP/setup.patch" "\(forkSetupPatchURL)"
            verify_sha "$TMP/setup.patch" "\(forkSetupPatchSHA256)"
            mkdir -p "$TMP/fork"
            tar -xzf "$TMP/fork.tar.gz" -C "$TMP/fork"
            SRC="$(find "$TMP/fork" -maxdepth 1 -mindepth 1 -type d | head -n 1)"
            [ -n "$SRC" ]
            (cd "$SRC" && git apply --exclude=README.md "$TMP/setup.patch")
            /usr/bin/python3 - "$SRC" <<'PY'
        \(windowTitlePatch)
        PY
            if [ -d "$FORK" ]; then
                # Keep Wine; set the old runtime aside. Its build folder stays there: build scripts
                # record absolute paths, so a moved cache fails to build.
                if [ -e "$FORK/MetalSharp-Wine.app" ]; then mv "$FORK/MetalSharp-Wine.app" "$SRC/MetalSharp-Wine.app"; fi
                mv "$FORK" "$FORK.previous-$(date +%Y%m%d-%H%M%S)"
            fi
            mv "$SRC" "$FORK"
            printf '%s\\n' "\(runtimeStamp)" > "$FORK/\(runtimeStampFile)"
            echo "Runtime \(runtimeStamp) installed."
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
        if [ ! -f "$CACHE/bin/SDL3.dll" ]; then
            echo "Downloading SDL3 for PlayStation controllers..."
            mkdir -p "$CACHE/bin"
            curl -fL --retry 3 -s -o "$TMP/sdl.zip" "\(sdlArchiveURL)"
            unzip -o -q "$TMP/sdl.zip" SDL3.dll -d "$TMP"
            verify_sha "$TMP/SDL3.dll" "\(sdlSHA256)"
            mv "$TMP/SDL3.dll" "$CACHE/bin/SDL3.dll"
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
        let wasCurrent = runtimeCurrent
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
                if self.gameReady && (!self.binaryReady || (!wasCurrent && self.runtimeCurrent)) {
                    self.appendLog("Game found. Running Auto Setup to build the runtime...")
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
        if engine.isWinMac { return playWinMac() }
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
        // SDL3.dll beside the private vodka.exe (LARP_SDL_PATH would change the shader cache's identity) reads
        // controllers XInput misses. PlayStation pads stay on the native reader for rumble, triggers and light bar
        // unless the SDL switch moves them.
        if FileManager.default.fileExists(atPath: paths.sdl.path) {
            let bin = paths.playLogs.appendingPathComponent("bin")
            try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: bin.appendingPathComponent("SDL3.dll"))
            try? FileManager.default.copyItem(at: paths.sdl, to: bin.appendingPathComponent("SDL3.dll"))
            if sdlController { env["LARP_DS_SDL"] = "1" }
        }
        if stereoAudio { env["LARP_MACOS_STEREO"] = "1" }
        var runtime: [String: String] = [
            "D3DM_MTL4": graphicsAPI == .metal4 ? "1" : "0",
            // Off, the game skips its lighting on this runtime and the picture goes dark.
            "LARP_RT": "hardware",
            "LARP_FRAME_GENERATION": frameGeneration.rawValue,
            "LARP_MACOS_FRAME_PRIORITY": framePriority ? "1" : "0",
            "LARP_PERF_OVERLAY": "0",
        ]
        if let name = GameIcon.displayName(for: exe) { runtime["VODKA_WINDOW_TITLE"] = name }
        if reducedPostFX {
            runtime["LARP_DEPTH_OF_FIELD"] = "off"
            runtime["LARP_HEAT_HAZE"] = "off"
        }
        if renderScale != .auto && !runtimeCurrent {
            appendLog("Render scale \(renderScale.label) needs the runtime update (older runtimes crash at sizes other than 720p). Using 720p.")
        } else if renderScale != .auto {
            runtime["LARP_UPSCALER_SCALE"] = renderScale.rawValue
            env["SAKE_RENDER_SCALES"] = settingsJSON([output.rawValue: renderScale.rawValue])
        }
        if !asyncCompute { runtime["LARP_ASYNC_COMPUTE"] = "0" }
        if fullscreen { runtime["LARP_DISPLAY_MODE"] = "borderless" }
        if metalHUD { runtime["MTL_HUD_ENABLED"] = "1" }
        if !textureMemory.isEmpty { runtime["LARP_KEPT_MIPS_MB"] = textureMemory }
        if lightTileFix { runtime["LARP_CONSERVATIVE"] = "3" }
        if nativeHalf { runtime["LARP_MACOS_NATIVE_F16"] = "1" }
        if skipLateGeometry { runtime["LARP_WAIT_PIPELINES"] = "0" }
        if submitAhead { runtime["LARP_SUBMIT_AHEAD"] = "1" }
        if textureDetail != .standard { runtime["LARP_TEXTURE_DETAIL"] = textureDetail.rawValue }
        if drawScale != .standard { runtime["LARP_DRAW_SCALE"] = drawScale.rawValue }
        if crowdDensity != .standard { runtime["LARP_CROWD_DENSITY"] = crowdDensity.rawValue }
        if trafficDensity != .standard { runtime["LARP_TRAFFIC_DENSITY"] = trafficDensity.rawValue }
        env["SAKE_RUNTIME_SETTINGS"] = settingsJSON(runtime)
        if let icon = GameIcon.prepare(for: exe) { env["SAKE_GAME_ICON"] = icon.path }
        fps.reset()
        fps.mode = perfOverlay ? .full : .off
        fps.cap = frameCap
        metricsBuffer = ""
        appendLog("Launching \(exe.lastPathComponent) with \(preset.rawValue) preset.")
        startGameSession()
        run(executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-B", "-c", RuntimeLauncher.script, translator.path] + args,
            environment: env, label: "Game", markRunning: true) { [weak self] status in
            self?.appendLog(status == 0 ? "Game exited normally." : "Game exited with code \(status).")
        }
    }

    // MARK: WinMac

    /// Sake's settings as WinMac switches. Unset ones keep WinMac's measured defaults.
    private var winmacEnvironment: [String: String] {
        var env = baseEnvironment()
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["WINMAC_GPU"] = "metal"
        // Every Wine start of a prefix must agree on msync: the server the version check leaves running for a few
        // seconds otherwise refuses the game, which then quits before it opens. Wine says so on the sync channel.
        env["WINEMSYNC"] = "1"
        env["WINEDEBUG"] = "-all,err+sync"
        if !wireOverlay { env["WINMAC_WIRE_OVERLAY"] = "0" }
        // Measured on Apple family 9 (M3, M4): frames over 100 ms 3.5 to 0, the longest 246 to 100 ms.
        if smoothMemory { env["WINMAC_DEPTH_TWIN_POOL"] = "1"; env["WINMAC_METAL_EVICT_IDLE_WRAPS"] = "1" }
        if backgroundReap { env["WINMAC_METAL_ASYNC_REAP"] = "1" }
        if surfaceDetail != .standard { env["WINMAC_TEXTURE_DETAIL"] = surfaceDetail.rawValue }
        if directDispatch { env["WINMAC_METAL_DIRECT_INDIRECT_COMPUTE"] = "1" }
        env["RAYS"] = rayTracing ? "1" : "0"
        if rayTracing { env["RAYS_PLUS"] = "1" }
        env["WINMAC_OUTPUT"] = "\(output.size.width)x\(output.size.height)"
        // The engine's own default repeats pixels to fill the window, which looks blocky on a Retina display.
        env["WINMAC_METAL_PRESENT_FILTER"] = "metalfx"
        // The window fills the screen at any output size (Sake Engine); the picture is scaled to it.
        env["WINMAC_WINDOW_FILL"] = "1"
        switch renderScale {
        case .auto, .balanced: break
        // Above 1280 x 720 the game's render memory is full: 77% and 100% of 1080p both stop it at the start.
        case .native, .ultraQuality, .quality: env["WINMAC_UPSCALER_MODE"] = "quality"
        case .performance, .ultraPerformance: env["WINMAC_UPSCALER_MODE"] = "50%"
        }
        if output.size.height > 1080 {
            // The same pixels drawn as at 1080p, scaled further: the engine then keeps the light Series S profile.
            env["WINMAC_UPSCALER"] = "metalfx"
            env["WINMAC_RENDER_SIZE"] = switch renderScale {
            case .auto, .balanced: "1120x630"
            case .native, .ultraQuality, .quality: "1280x720"
            case .performance, .ultraPerformance: "960x540"
            }
        }
        env["WINMAC_METALFX_FG"] = frameGeneration == .off ? "0" : "1"
        if graphicsAPI == .metal3 { env["WINMAC_METAL4_CMD"] = "0" }
        if sceneryFix { env["WINMAC_WAIT_FOR_CULL"] = "1" }
        env["WINMAC_FRAME_RATE"] = String(frameCap)
        // Sake's overlay replaces WinMac's counter (same corner), fed by a line a second.
        env["WINMAC_METAL_FPS_OVERLAY"] = "0"
        env["WINMAC_FRAME_RATE_LINE"] = "1"
        try? FileManager.default.removeItem(at: winmac.menuSignal)
        env["WINMAC_MENU_SIGNAL"] = "Z:" + winmac.menuSignal.path.replacingOccurrences(of: "/", with: "\\")
        if reducedPostFX { env["WINMAC_DEPTH_OF_FIELD"] = "0"; env["WINMAC_HEAT_HAZE"] = "0" }
        if drawScale != .standard { env["WINMAC_DRAW_SCALE"] = drawScale.rawValue }
        if crowdDensity != .standard { env["WINMAC_CROWD_DENSITY"] = crowdDensity.rawValue }
        if trafficDensity != .standard { env["WINMAC_TRAFFIC_DENSITY"] = trafficDensity.rawValue }
        if let folder = gameExecutable?.deletingLastPathComponent().path {
            env["WINMAC_GAME_DIR"] = "Z:" + folder.replacingOccurrences(of: "/", with: "\\")
        }
        // WinMac reads a DualSense natively only when asked: without it the pad still moves the player, but the
        // prompts stay key caps and there is no grip vibration or trigger feel. Prompts then follow the last
        // device used; other pads get Wine's rumble.
        env["WINMAC_DUALSENSE"] = "1"
        env["WINMAC_PROMPTS"] = "auto"
        env["WINMAC_PAD_RUMBLE"] = "1"
        // Frames over 100 ms get a line naming where the time went: what the session report counts as stutters.
        env["WINMAC_METAL_HITCH_MS"] = "100"
        // Every five seconds, where the CPU's and the GPU's time went: whether the GPU waits for work.
        env["WINMAC_METAL_CPU_TIMES"] = "1"
        env["WINMAC_METAL_STATS"] = "1"
        // What this run starts with, for the defaults F10's Graphics page shows.
        for (key, value) in winmacLaunchValues where !value.isEmpty {
            env["SAKE_LAUNCH_" + key.uppercased()] = value
        }
        return env
    }

    private func playWinMac() {
        guard winmac.ready, gameReady, let exe = gameExecutable, !isBusy, !isRunning else {
            appendLog("Cannot play: \(statusSummary)")
            return
        }
        absorbWinMacLaunchChoices()
        if preset == .recommended { applyPreset(.recommended) }
        saveSettings()
        if !winmac.patched, let patch = Bundle.main.url(forResource: "exit_game", withExtension: "rs") {
            do {
                try winmac.addSakePatches(exitGame: patch)
                appendLog("Adding Exit Game, the game's name and icon and the live frame rate to \(engine.label), then building it (a few minutes)...")
            } catch {
                appendLog("Sake's additions not added: \(error.localizedDescription).")
            }
        }
        // WinMac's launcher builds winmac.exe when its sources changed; build first, so the icon added after stays.
        run(executable: winmac.root.appendingPathComponent("tools/macos/winmac.sh"), arguments: ["--version"],
            environment: winmacEnvironment, label: "Check \(engine.label) engine", directory: winmac.root) { [weak self] status in
            guard let self else { return }
            if status == 0 { self.startWinMac(exe) } else { self.appendLog("\(self.engine.label) engine build failed with exit \(status).") }
        }
    }

    /// The Dock names a process after its executable and draws the running .exe's first icon. Sake gives WinMac a
    /// copy of Wine's loader named after the game and adds the game's icon to winmac.exe (which has none).
    private func winmacIdentity(_ exe: URL, into env: inout [String: String]) {
        guard let name = GameIcon.displayName(for: exe) else { return }
        env["WINMAC_WINDOW_TITLE"] = name
        let words = name.split(separator: " ")
        let numeral = { (w: Substring) in w.allSatisfy { "IVXLCDM0123456789".contains($0) } }
        let short = words.count >= 3
            ? words.filter { !numeral($0) }.compactMap(\.first).map(String.init).joined() + " " + words.filter(numeral).joined(separator: " ")
            : name
        let dir = winmac.root.appendingPathComponent("target/wine-cx/lib/wine/x86_64-unix")
        let wine = dir.appendingPathComponent("wine")
        let loader = dir.appendingPathComponent(short.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: " "))
        let fm = FileManager.default
        func modified(_ url: URL) -> Date? { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date }
        if modified(loader) != modified(wine) {
            try? fm.removeItem(at: loader)
            guard (try? fm.copyItem(at: wine, to: loader)) != nil else { return }
        }
        env["WINMAC_LOADER"] = loader.path
        env["WINELOADER"] = loader.path
        let built = winmac.root.appendingPathComponent("target/x86_64-pc-windows-gnullvm/release/winmac.exe")
        let copy = built.deletingLastPathComponent().appendingPathComponent(loader.lastPathComponent + ".exe")
        if let icon = GameIcon.prepare(for: exe) {
            if modified(copy).map({ $0 < (modified(built) ?? .distantFuture) }) ?? true {
                try? fm.removeItem(at: copy)
                guard (try? fm.copyItem(at: built, to: copy)) != nil else { return }
                _ = capture(executable: "/usr/bin/python3",
                            arguments: ["-B", "-c", RuntimeLauncher.iconFunction + "\nimport sys\nsake_icon(sys.argv[1], sys.argv[2])", copy.path, icon.path])
            }
            env["WINMAC_EXE"] = copy.path
        }
    }

    /// What WinMac's Metal pipelines were last built for: a new version, lighting or output size needs them again.
    private var winmacPipelineKey: String { "\(engine.rawValue)|\(winmac.version ?? "")|rays=\(rayTracing)|\(output.rawValue)" }

    private func startWinMac(_ exe: URL) {
        try? FileManager.default.createDirectory(at: winmac.logs, withIntermediateDirectories: true)
        var env = winmacEnvironment
        winmacIdentity(exe, into: &env)
        // WinMac's own start prepares shaders but leaves most graphics pipelines to be compiled the first time the
        // game draws with them, a stutter each. Building all of them once before play (about 5 minutes) took a
        // drive from 40-80 stutters over 100 ms in 4 minutes to 12.
        let key = winmacPipelineKey
        let prepare = prewarm && UserDefaults.standard.string(forKey: "winmacPipelines") != key
        if prepare {
            env["WINMAC_PREWARM"] = "full"
            appendLog("Building every Metal pipeline before play (about 5 minutes, once per engine version and setting).")
        }
        let log = winmac.logs.appendingPathComponent("play-\(engine.rawValue)-\(Int(Date().timeIntervalSince1970)).log")
        fps.reset()
        fps.winmac = true
        gameOptions.live = { [weak self] key, value in self?.changeWinMacOption(key, value) }
        fps.mode = perfOverlay ? .full : .off
        fps.cap = frameCap
        metricsBuffer = ""
        appendLog("Launching \(exe.lastPathComponent) on the \(engine.label) engine \(winmac.version ?? "") with \(preset.rawValue) preset.")
        startGameSession()
        run(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "exec \"$0\" \"$1\" > \"$2\" 2>&1", winmac.launcher.path, exe.path, log.path],
            environment: env, label: "Game", directory: winmac.root, markRunning: true) { [weak self] status in
            self?.endWinMacWine()
            DispatchQueue.main.async { self?.absorbWinMacLaunchChoices() }
            if prepare, status == 0 { UserDefaults.standard.set(key, forKey: "winmacPipelines") }
            self?.appendLog(status == 0 ? "Game exited normally." : "Game exited with code \(status).")
        }
    }

    /// Downloads WinMac's latest release (checked against GitHub's SHA-256), lays it over the checkout while
    /// keeping its builds, logs and config, adds Exit Game, then runs its setup.sh (only changed parts rebuild).
    func installWinMac() {
        // Sake Engine: the checkout is a git repository carrying Sake's own engine commits, which a release would
        // overwrite.
        if FileManager.default.fileExists(atPath: winmac.root.appendingPathComponent(".git").path) {
            appendLog("\(winmac.root.path) is Sake Engine (git, with Sake's engine changes): update it with git, not a WinMac release.")
            return
        }
        let script = """
        set -e
        ROOT="$1"; TMP=$(mktemp -d)
        trap 'rm -rf "$TMP"' EXIT
        curl -fsSL "\(WinMac.releaseAPI)" > "$TMP/release.json"
        set -- $(/usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); a=[x for x in d["assets"] if x["name"].endswith("-macOS-arm64.zip")][0]; print(d["tag_name"], a["browser_download_url"], a["digest"].split(":")[1])' "$TMP/release.json") "$ROOT"
        TAG="$1"; URL="$2"; SUM="$3"; ROOT="$4"
        echo "Downloading WinMac $TAG..."
        curl -fL --progress-bar -o "$TMP/winmac.zip" "$URL"
        echo "$SUM  $TMP/winmac.zip" | shasum -a 256 -c
        ditto -x -k "$TMP/winmac.zip" "$TMP/x"
        mkdir -p "$ROOT"
        rsync -a --exclude /target --exclude /bench-logs --exclude /winmac.toml "$TMP/x/WinMac/" "$ROOT/"
        xattr -dr com.apple.quarantine "$ROOT" 2>/dev/null || true
        """
        appendLog("Install WinMac: download, verify, then build (about an hour the first time).")
        run(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script, "sh", winmac.root.path],
            label: "Install WinMac", directory: FileManager.default.homeDirectoryForCurrentUser) { [weak self] status in
            guard let self else { return }
            guard status == 0 else { return self.appendLog("WinMac download failed with exit \(status).") }
            if let patch = Bundle.main.url(forResource: "exit_game", withExtension: "rs") {
                do { try self.winmac.addSakePatches(exitGame: patch) } catch { self.appendLog("Sake's WinMac additions not added: \(error.localizedDescription)") }
            }
            self.run(executable: URL(fileURLWithPath: "/bin/zsh"), arguments: [self.winmac.setup.path],
                     environment: self.winmacEnvironment, label: "WinMac setup", directory: self.winmac.root) { [weak self] status in
                self?.refreshStatusSilently()
                self?.appendLog(status == 0 ? "WinMac is ready." : "WinMac setup failed with exit \(status). See the log above.")
            }
        }
    }

    /// Setup's Update Sake: a new Sake app if there is one, else the newest Sake Engine.
    func updateSake() {
        if updateAvailable != nil { return installUpdate() }
        checkForUpdates(silent: true)
        updateSakeEngine()
    }

    /// Installs Sake Engine from its branch of Sake's repository, or brings it up to that branch, and builds it. An
    /// update that does not build goes back to the engine there was.
    func updateSakeEngine() {
        guard !isBusy, !isRunning else { return }
        let script = """
        set -e
        ROOT="$1"; READY="$2"; REPO="\(WinMac.sakeRepository)"; BRANCH=sake-engine
        if [ ! -d "$ROOT/.git" ]; then
            echo "Downloading Sake Engine..."
            git clone -q --single-branch -b "$BRANCH" "$REPO" "$ROOT"
            cd "$ROOT"
            exec ./setup.sh
        fi
        cd "$ROOT"
        [ -z "$(git status --porcelain)" ] || { echo "The engine has changes that are not committed. Commit them first."; exit 1; }
        BEFORE=$(git rev-parse HEAD)
        git fetch -q "$REPO" "$BRANCH"
        if git merge-base --is-ancestor FETCH_HEAD HEAD; then
            [ "$READY" = 0 ] || { echo "Sake Engine $(cat sake-engine-version.txt) is the newest."; exit 0; }
        else
            git merge -q --ff-only FETCH_HEAD || { echo "The engine has commits of its own, so it was left as it is."; exit 1; }
        fi
        echo "Building Sake Engine $(cat sake-engine-version.txt)..."
        ./setup.sh && exit 0
        [ "$BEFORE" != "$(git rev-parse HEAD)" ] || exit 1
        echo "It did not build. Going back to the engine you had..."
        git reset -q --hard "$BEFORE"
        ./setup.sh || true
        exit 1
        """
        var env = winmacEnvironment
        env["WINEDEBUG"] = "-all"
        env["WINMAC_SKIP_LAUNCHER_BUILD"] = "1"
        if !winmac.installed { appendLog("Install Sake: download, then build (about an hour the first time).") }
        run(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script, "sh", winmac.root.path, winmac.ready ? "1" : "0"],
            environment: env, label: "Update Sake engine", directory: FileManager.default.homeDirectoryForCurrentUser) { [weak self] status in
            self?.refreshStatusSilently()
            self?.engineUpdateResult = status == 0 ? "Up to date" : "Not updated, see Log"
            if status != 0 { self?.appendLog("The Sake engine was not updated. The reason is above.") }
        }
    }

    /// Ends what WinMac's Wine still runs in its prefix (closing the window leaves helpers behind).
    private func endWinMacWine() {
        let kill = Process()
        kill.executableURL = winmac.wineserver
        kill.arguments = ["-k"]
        kill.environment = ["WINEPREFIX": winmac.prefix.path]
        try? kill.run()
    }

    /// The game writes its frame-rate lines to its own play log, not to our pipe: follow that file
    /// for the HUD, and keep Sake out of App Nap so it stays responsive while the game has focus.
    private func startGameSession() {
        refreshStatusSilently()
        tailStart = Date()
        sessionSettings = settingsSnapshot
        gameActivity = ProcessInfo.processInfo.beginActivity(
            options: keepAwake ? [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled] : [.userInitiated, .latencyCritical],
            reason: "Game running")
        setGameHotKeys(true)
        if gameMode { setGameMode("on") }
        gpuMeter = GPUMeter()
        gpuReadings = []
        gpuTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readGPU() }
        }
        tailTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollPlayLog() }
        }
    }

    private func readGPU() {
        guard let r = gpuMeter?.read() else { return }
        fps.gpuClock = r.clock
        fps.gpuWatts = r.watts
        // Menus and loading leave the GPU mostly off: only the world counts for the session.
        if fps.gpuMs >= 15 { gpuReadings.append(r) }
    }

    /// macOS turns Game Mode on by itself only for a full-screen game bundle, which Wine's process is not.
    /// `gamepolicyctl` comes with Xcode; without it nothing changes.
    private func setGameMode(_ policy: String) {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        tool.arguments = ["gamepolicyctl", "game-mode", "set", policy]
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        try? tool.run()
    }

    private func stopGameSession() {
        setGameHotKeys(false)
        if gameMode { setGameMode("auto") }
        gpuTimer?.invalidate()
        gpuTimer = nil
        gpuMeter = nil
        pollPlayLog()
        tailTimer?.invalidate()
        tailTimer = nil
        try? tailHandle?.close()
        tailHandle = nil
        if let activity = gameActivity { ProcessInfo.processInfo.endActivity(activity) }
        gameActivity = nil
        gameOptions.live = nil
        gameOptions.load()
        gameOptions.load()
        guard let played = sessionSettings else { return }
        sessionSettings = nil
        sessions.scan(playLogs, settings: played, since: tailStart) { [weak self] made in
            guard let self, let report = made.first else { return }
            if !self.gpuReadings.isEmpty {
                let n = Double(self.gpuReadings.count)
                self.sessions.record(report, gpuClock: self.gpuReadings.map(\.clock).reduce(0, +) / n,
                                     gpuWatts: self.gpuReadings.map(\.watts).reduce(0, +) / n)
            }
            self.appendLog("Session: \(Int(report.realFPS.rounded())) FPS in gameplay, \(report.bottleneck(goal: self.frameCap).title).")
            guard self.autoTune else { return }
            let plan = self.plan(for: report)
            if plan.undo { self.undoTuning() } else { self.applyTuning(plan.steps, automatic: true) }
        }
    }

    private func pollPlayLog() {
        if tailHandle == nil {
            guard let url = latestPlayLog(),
                  let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  created >= tailStart.addingTimeInterval(-5),
                  let handle = try? FileHandle(forReadingFrom: url) else { return }
            tailHandle = handle
        }
        guard let data = try? tailHandle?.readToEnd(), !data.isEmpty else { return }
        let text = String(decoding: data, as: UTF8.self)
        ingestMetrics(text)
        log.append(stripANSI(text))
    }

    func stop() {
        guard let proc = process, proc.isRunning else { return }
        appendLog("Stopping...")
        proc.terminate()
        if engine.isWinMac { endWinMacWine() }
    }

    func openLogs() {
        try? FileManager.default.createDirectory(at: playLogs, withIntermediateDirectories: true)
        NSWorkspace.shared.open(playLogs)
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
            at: playLogs, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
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
            try self.log.text.write(to: folder.appendingPathComponent("session.log"), atomically: true, encoding: .utf8)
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

// MARK: - Liquid Glass FPS HUD

enum HotKey {
    static let overlay: UInt32 = 1
}

private func sakeHotKeyHandler(_ call: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let userData, let event else { return noErr }
    var id = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                      MemoryLayout<EventHotKeyID>.size, nil, &id)
    let model = Unmanaged<LauncherModel>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async { model.handleHotKey(id.id) }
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
    private var statsSink: AnyCancellable?

    init(stats: FPSStats) {
        hosting = NSHostingView(rootView: FPSHUDView(stats: stats))
        hosting.layoutSubtreeIfNeeded()
        var size = hosting.fittingSize
        if size.width < 1 || size.height < 1 { size = NSSize(width: 300, height: 164) }
        let panel = HUDWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        // As the window's own content view the hosting view resizes the window during layout, which AppKit ends the
        // app for when it repeats.
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        self.panel = panel
        statsSink = stats.objectWillChange.debounce(for: .milliseconds(50), scheduler: DispatchQueue.main).sink { [weak self] in
            guard stats.mode != .off else { return }
            self?.fit()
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
            place()
        }
    }

    func show() {
        fit()
        place()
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
            case .off: EmptyView()
            case .simple: compact
            case .full: details
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var fpsText: String { stats.presentFPS > 0 ? "\(Int(stats.presentFPS.rounded()))" : "—" }

    /// Green at the limit, yellow a quarter under it, orange below.
    private var health: Color {
        let goal = Double(stats.cap > 0 ? stats.cap : 30)
        let real = stats.renderFPS > 0 ? stats.renderFPS : stats.presentFPS
        guard real > 0 else { return .white.opacity(0.4) }
        return real >= goal * 0.93 ? .green : real >= goal * 0.75 ? .yellow : .orange
    }

    private var fgFactor: Int? {
        guard stats.generatedFPS > 0.5 else { return nil }
        return max(2, Int((stats.presentFPS / max(stats.renderFPS, 0.1)).rounded()))
    }

    /// Clear glass keeps the game visible behind it; the dark tint keeps white text readable over a bright sky.
    private var glass: Glass { .clear.tint(.black.opacity(0.42)) }

    // MARK: Compact

    private var compact: some View {
        HStack(spacing: 12) {
            rate(size: 26)
            if stats.low1Percent > 0 {
                Text("\(Int(stats.low1Percent.rounded())) low").foregroundStyle(.white.opacity(0.8))
            }
            if stats.gpuHang {
                Label("GPU hang", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else if let fg = fgFactor {
                Label("\(fg)×", systemImage: "square.stack.3d.forward.dottedline").foregroundStyle(.white.opacity(0.8))
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(height: 46)
        .glassEffect(glass, in: .capsule)
    }

    private func rate(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(fpsText)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundStyle(health)
                .contentTransition(.numericText())
            Text("FPS").font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.75))
        }
        .monospacedDigit()
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                rate(size: 46)
                Spacer()
                if stats.gpuHang {
                    Label("GPU hang", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else if stats.renderFPS > 0, fgFactor != nil {
                    Text("\(Int(stats.renderFPS.rounded())) rendered").foregroundStyle(.white.opacity(0.8))
                }
            }
            FPSGraph(values: stats.history, goal: Double(stats.cap)).frame(height: 40)
            if stats.winmac { gpuBudget }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: 12) {
                metric("1% low", stats.low1Percent > 0 ? String(format: "%.0f", stats.low1Percent) : "—")
                metric("Longest", stats.longestMs > 0 ? String(format: "%.0f ms", stats.longestMs) : "—")
                if stats.winmac {
                    metric("Stutters", "\(stats.stutters)")
                    metric("GPU clock", stats.gpuClock > 0 ? String(format: "%.0f%%", stats.gpuClock * 100) : "—")
                    metric("GPU power", stats.gpuWatts > 0 ? String(format: "%.0f W", stats.gpuWatts) : "—")
                    metric("Memory", stats.memoryGB > 0 ? String(format: "%.0f GB", stats.memoryGB) : "—")
                } else {
                    metric("PSO wait", stats.psoMs > 0 ? String(format: "%.2f ms", stats.psoMs) : "—")
                    metric("Prepare", stats.prepMs > 0 ? String(format: "%.2f ms", stats.prepMs) : "—")
                    metric("Wait", stats.frameWaitMs > 0 ? String(format: "%.1f ms", stats.frameWaitMs) : "—")
                    metric("Draws", stats.drawsPerFrame > 0 ? String(format: "%.0f", stats.drawsPerFrame) : "—")
                }
            }
            HStack {
                Label(elapsed, systemImage: "clock")
                Spacer()
                Label(thermal, systemImage: "thermometer.medium")
                Spacer()
                Text("⌘O")
            }
            .foregroundStyle(.white.opacity(0.75))
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(20)
        .frame(width: 310)
        .glassEffect(glass, in: .rect(cornerRadius: 30))
    }

    /// GPU time per rendered frame against the time the frame-rate limit allows.
    private var gpuBudget: some View {
        let budget = 1000 / Double(stats.cap > 0 ? stats.cap : 30)
        let share = stats.gpuMs / budget
        return VStack(spacing: 6) {
            HStack {
                Text("GPU").foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(stats.gpuMs > 0 ? String(format: "%.0f of %.0f ms", stats.gpuMs, budget) : "—")
            }
            Capsule().fill(.white.opacity(0.18))
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule().fill(share > 1 ? Color.orange : share > 0.85 ? Color.yellow : Color.green)
                            .frame(width: geo.size.width * min(max(share, 0), 1))
                    }
                }
                .frame(height: 6)
        }
    }

    private var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Cool"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Throttling"
        @unknown default: return "—"
        }
    }

    private var elapsed: String {
        let seconds = Int(Date().timeIntervalSince(stats.started))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 16, weight: .bold, design: .rounded))
            Text(label).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75))
        }
    }
}

struct FPSGraph: View {
    let values: [Double]
    var goal: Double = 0
    var color: Color = .white

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let upper = max(values.max() ?? 60, 60)
            if goal > 0 {
                let y = size.height * (1 - CGFloat(goal / upper))
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                               with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            var path = Path()
            for (index, value) in values.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
                let y = size.height * (1 - CGFloat(value / upper))
                let point = CGPoint(x: x, y: min(max(y, 0), size.height))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(color.opacity(0.85)),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Main window

enum Pane: String, CaseIterable, Identifiable, Hashable {
    case home = "Home"
    case settings = "Settings"
    case sessions = "Sessions"
    case setup = "Setup"
    case log = "Log"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house"
        case .settings: return "slider.horizontal.3"
        case .sessions: return "chart.xyaxis.line"
        case .setup: return "wrench.and.screwdriver"
        case .log: return "text.alignleft"
        }
    }
}

struct ReadinessCheck: Identifiable {
    let ok: Bool
    let title: String
    let detail: String
    var id: String { title }
}

struct StatusRow: View {
    let check: ReadinessCheck

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: check.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(check.ok ? Color.green : Color.orange)
            Text(check.title)
            Spacer(minLength: 16)
            Text(check.detail)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

func appIconImage() -> NSImage? {
    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    return NSImage(named: "AppIcon")
}

struct ContentView: View {
    @ObservedObject var model: LauncherModel
    /// `-pane Settings` as a launch argument opens that page (screenshots).
    @State private var pane = UserDefaults.standard.string(forKey: "pane").flatMap(Pane.init) ?? .home
    @StateObject private var art = SplashArt()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.controlActiveState) private var active
    @Namespace private var selection

    private var s: CGFloat { CGFloat(model.uiScale) }

    var body: some View {
        page
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Room for the window's buttons, which float over the art.
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 36) }
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            // Light text over the art in either appearance.
            .environment(\.colorScheme, pane == .home ? .dark : scheme)
            .background { SplashBackground(art: art, clear: pane == .home, playing: model.isRunning) }
            .ignoresSafeArea(edges: .top)
            .font(.system(size: 13 * s))
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .tint(model.accentColor)
            .preferredColorScheme(model.appearance.colorScheme)
            .frame(minWidth: 1020, minHeight: 680)
            .onAppear { art.load(for: model.gameExecutable) }
            .onChange(of: model.gameExecutable) { art.load(for: model.gameExecutable) }
    }

    // MARK: Navigation bar

    private var bar: some View {
        ZStack {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(Pane.allCases) { tab($0) }
                }
                .padding(5)
                .glassEffect(.regular, in: .capsule)
            }
            HStack(spacing: 10) {
                Spacer()
                if pane != .home { playControl }
                SettingsLink { Image(systemName: "gearshape").font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 46).contentShape(.circle)
                        .glassEffect(.regular.interactive(), in: .circle) }
                    .buttonStyle(.plain)
                    .help("App settings")
                    .accessibilityLabel("App settings")
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 28)
        .padding(.top, 10)
        .padding(.bottom, 18)
    }

    private func tab(_ p: Pane) -> some View {
        Button { withAnimation(.smooth(duration: 0.28)) { pane = p } } label: {
            Label(p.rawValue, systemImage: p.icon)
                .symbolVariant(pane == p ? .fill : .none)
                .font(.system(size: 13 * s, weight: .semibold))
                .padding(.horizontal, 16)
                .frame(height: 42)
                .overlay(alignment: .topTrailing) {
                    if p == .setup && !playIssues.isEmpty {
                        Circle().fill(.orange).frame(width: 7, height: 7).offset(x: -5, y: 5)
                    }
                }
                .background {
                    if pane == p {
                        Color.clear
                            .glassEffect(.regular.tint(.accentColor.opacity(0.75)).interactive(), in: .capsule)
                            .matchedGeometryEffect(id: "tab", in: selection)
                    }
                }
                .foregroundStyle(pane == p && active != .inactive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(Pane.allCases.firstIndex(of: p)! + 1)")), modifiers: .command)
        .accessibilityAddTraits(pane == p ? .isSelected : [])
    }

    @ViewBuilder
    private var playControl: some View {
        if model.isRunning {
            Button("Stop", systemImage: "stop.fill") { model.stop() }.buttonStyle(.glass)
        } else {
            Button("Play", systemImage: "play.fill") { model.play() }
                .buttonStyle(.glassProminent)
                .disabled(!model.canPlay)
        }
    }

    @ViewBuilder
    private var page: some View {
        switch pane {
        case .home:
            HomeView(model: model, sessions: model.sessions, issues: playIssues, scale: s,
                     openSessions: { pane = .sessions }, openSetup: { pane = .setup })
        case .settings: GameSettingsView(model: model, store: model.gameOptions, sessions: model.sessions)
        case .sessions: SessionsView(model: model, store: model.sessions)
        case .setup: SetupView(model: model, checks: checks)
        case .log: LogPage(model: model, fontSize: 12 * s)
        }
    }

    private var checks: [ReadinessCheck] {
        if model.engine.isWinMac {
            let w = model.winmac
            let sake = model.engine == .sake
            // Sake's engine has the additions built in.
            let additions = sake
                ? ReadinessCheck(ok: w.installed, title: "WinMac fixes", detail: w.versions.map { "Included up to \($0.winmac)" } ?? "")
                : ReadinessCheck(ok: w.patched, title: "Sake's additions", detail: w.patched ? "Exit Game, window name, live frame rate" : "Added on next Play")
            return [
                ReadinessCheck(ok: w.installed, title: "\(model.engine.label) engine", detail: w.installed ? (w.versions?.own ?? "Installed") : (model.engine == .winmac ? "Install below" : "Missing")),
                ReadinessCheck(ok: w.ready, title: "Wine, D3DMetal and Metal bridge", detail: w.ready ? "Built" : "Needs Apple's Game Porting Toolkit .dmg in Downloads, then Install"),
                additions,
                ReadinessCheck(ok: model.gameReady, title: "Game files",
                               detail: model.gameExecutable == nil ? "Not found"
                                   : model.missingFiles.isEmpty ? "Complete" : "Missing \(model.missingFiles.joined(separator: ", "))"),
            ]
        }
        return [
            ReadinessCheck(ok: model.forkReady, title: "VODKA runtime", detail: model.paths.fork.path),
            ReadinessCheck(ok: model.runtimeCurrent, title: "Runtime version",
                           detail: model.runtimeCurrent ? "Current" : "Update with Fetch Dependencies (fixes a crash)"),
            ReadinessCheck(ok: model.wineReady, title: "MetalSharp-Wine", detail: model.paths.wine.path),
            ReadinessCheck(ok: model.toolkitVersion != "missing", title: "Game Porting Toolkit",
                           detail: "D3DMetal \(model.toolkitVersion)"),
            ReadinessCheck(ok: model.binaryReady, title: "vodka.exe", detail: model.binaryReady ? "Built" : "Run Auto Setup"),
            ReadinessCheck(ok: model.fxcReady, title: "d3dcompiler_47.dll", detail: model.fxcReady ? "Verified" : "Missing"),
            ReadinessCheck(ok: model.gameReady, title: "Game files",
                           detail: model.gameExecutable == nil ? "Not found"
                               : model.missingFiles.isEmpty ? "Complete" : "Missing \(model.missingFiles.joined(separator: ", "))"),
            ReadinessCheck(ok: model.configReady, title: "Saved game config", detail: model.configReady ? "Matches" : "Saved on first Play"),
            ReadinessCheck(ok: model.probePassed, title: "D3D12 and DXR probe", detail: model.probePassed ? "Passed" : "Not run"),
        ]
    }

    private var playIssues: [ReadinessCheck] {
        checks.filter { !$0.ok && !["D3D12 and DXR probe", "Saved game config", "Sake's additions"].contains($0.title) }
    }

}

// MARK: - Setup

struct SetupView: View {
    @ObservedObject var model: LauncherModel
    let checks: [ReadinessCheck]

    private var busy: Bool { model.isBusy || model.isRunning }

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 16) {
                VStack(spacing: 16) {
                    HStack(spacing: 16) { ForEach(Engine.allCases) { engineCard($0) } }.fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 16) {
                        enginePanel
                        VStack(spacing: 16) {
                            gamePanel
                            macPanel
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
                .frame(maxWidth: 1180)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    private func engineCard(_ e: Engine) -> some View {
        let on = model.engine == e
        return Button {
            guard !on else { return }
            withAnimation(.smooth) {
                model.engine = e
                model.applyPreset(model.preset)
                model.saveSettings()
                model.refreshStatusSilently()
            }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                EngineIcon(engine: e, size: 38)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.label).font(.title3.weight(.semibold))
                    Text(e.about)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 104, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(.accentColor.opacity(0.28)).interactive() : .regular.interactive(), in: .rect(cornerRadius: 24))
        .disabled(busy)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var enginePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelHeader(title: model.engine.label, engine: model.engine) {
                if model.isBusy {
                    ProgressView().controlSize(.small)
                    Text(model.taskLabel).foregroundStyle(.secondary)
                } else if checks.allSatisfy(\.ok) {
                    let note = model.engine == .sake ? model.engineUpdateResult : nil
                    Text(note ?? "Ready").foregroundStyle(note?.hasPrefix("Not") == true ? .orange : .green)
                }
            }
            ForEach(checks) { StatusRow(check: $0) }
            if model.engine == .vodka {
                Divider()
                ForEach(model.dependencies) { StatusRow(check: ReadinessCheck(ok: $0.ok, title: $0.name, detail: $0.detail)) }
            }
            HStack {
                switch model.engine {
                case .winmac:
                    Button(model.winmac.installed ? "Update WinMac" : "Install WinMac", systemImage: "arrow.down.circle") {
                        model.installWinMac()
                    }
                    .buttonStyle(.borderedProminent)
                case .vodka:
                    Button("Run Auto Setup", systemImage: "wand.and.stars") { model.autoSetup() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.forkReady)
                    Button("Fetch Dependencies", systemImage: "arrow.down.circle") { model.fetchDependencies() }
                    Button("Run Probe", systemImage: "waveform.path.ecg") { model.runProbe() }
                case .sake:
                    if model.winmac.installed {
                        Button(model.updateAvailable.map { "Update Sake to \($0)" } ?? "Update Sake", systemImage: "arrow.down.circle") { model.updateSake() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Install Sake", systemImage: "arrow.down.circle") { model.updateSakeEngine() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") {
                    model.setGame(model.gamePath)
                    model.refreshStatus()
                }
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(busy)
        }
        .glassPanel(cornerRadius: 24)
    }

    private var gamePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelHeader("Game", symbol: "gamecontroller")
            HStack(spacing: 14) {
                if let exe = model.gameExecutable, let logo = GameIcon.logo(for: exe), let image = NSImage(contentsOf: logo) {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: 60, height: 60)
                        .clipShape(.rect(cornerRadius: 14))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.gameExecutable.map { GameIcon.displayName(for: $0) ?? $0.lastPathComponent } ?? "No game selected")
                        .font(.headline)
                    if !model.gamePath.isEmpty {
                        Text(model.gamePath)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
            }
            HStack {
                Button("Choose…", systemImage: "folder") { model.chooseGame() }
                Button("Find Automatically", systemImage: "magnifyingglass") { model.autoDetectGame() }
                Button("Splash Pictures", systemImage: "photo.on.rectangle.angled") {
                    try? FileManager.default.createDirectory(at: SplashArt.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(SplashArt.folder)
                }
                .help("Pictures in this folder join the Home background the next time Sake opens.")
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(busy)
        }
        .glassPanel(cornerRadius: 24)
    }

    private var macPanel: some View {
        let mac = MachineInfo.current
        return VStack(alignment: .leading, spacing: 10) {
            PanelHeader("This Mac", symbol: "laptopcomputer")
            FactRow(title: "Chip", value: mac.chip)
            FactRow(title: "Cores", value: "\(mac.gpuLabel), \(mac.cpuLabel)")
            FactRow(title: "Memory", value: "\(mac.memoryGB) GB")
            if let display = mac.display { FactRow(title: "Display", value: display) }
        }
        .glassPanel(cornerRadius: 24)
    }
}

// MARK: - Log page

struct LogPage: View {
    @ObservedObject var model: LauncherModel
    let fontSize: CGFloat

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Summarize Last Play", systemImage: "chart.bar") { model.benchmarkLatest() }
                Button("Export…", systemImage: "square.and.arrow.up") { model.exportDiagnostics() }
                Button("Open Folder", systemImage: "folder") { model.openLogs() }
                Spacer()
                Button("Clear", systemImage: "trash") { model.log.clear() }
            }
            .buttonStyle(QuietButtonStyle())
            LogView(store: model.log, fontSize: fontSize)
                .background(.background.opacity(0.45))
                .clipShape(.rect(cornerRadius: 24))
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }
}

// MARK: - Log

struct LogView: View {
    @ObservedObject var store: LogStore
    let fontSize: CGFloat

    var body: some View {
        LogTextView(text: store.text, generation: store.generation, fontSize: fontSize)
            .overlay {
                if store.text.isEmpty {
                    ContentUnavailableView("No Activity", systemImage: "text.alignleft",
                                           description: Text("Setup, probe and game output appear here."))
                }
            }
    }
}

/// AppKit text view that appends only the new part of the log, with the standard find bar (Command-F).
struct LogTextView: NSViewRepresentable {
    let text: String
    let generation: Int
    let fontSize: CGFloat

    final class Coordinator {
        var generation = -1
        var length = 0
        var fontSize: CGFloat = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.usesFindBar = true
            view.isIncrementalSearchingEnabled = true
            view.isRichText = false
            view.textContainerInset = NSSize(width: 14, height: 12)
            view.drawsBackground = false
            scroll.drawsBackground = false
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, let storage = view.textStorage else { return }
        let state = context.coordinator
        let full = text as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ]
        let atBottom = view.visibleRect.maxY >= view.bounds.maxY - 48
        if state.generation != generation || state.fontSize != fontSize || full.length < state.length {
            storage.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        } else if full.length > state.length {
            storage.append(NSAttributedString(string: full.substring(from: state.length), attributes: attributes))
        } else {
            return
        }
        state.generation = generation
        state.length = full.length
        state.fontSize = fontSize
        if atBottom { view.scrollToEndOfDocument(nil) }
    }
}

// MARK: - Settings window

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @State private var confirmReset = false

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { general }
            Tab("Folders", systemImage: "folder") { folders }
            Tab("Updates", systemImage: "arrow.triangle.2.circlepath") { updates }
        }
        .frame(width: 600, height: 380)
        .tint(model.accentColor)
        .preferredColorScheme(model.appearance.colorScheme)
        .alert("Reset settings to defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Appearance, launch options and saved folders return to defaults. Game options are kept.")
        }
    }

    private func preference<T>(_ keyPath: ReferenceWritableKeyPath<LauncherModel, T>) -> Binding<T> {
        Binding(get: { model[keyPath: keyPath] }, set: { model.setOption(keyPath, $0, custom: false) })
    }

    private var general: some View {
        Form {
            Section("Appearance") {
                LabeledContent("Accent color") {
                    HStack(spacing: 8) {
                        ForEach(AccentTheme.allCases) { theme in
                            Button {
                                model.setOption(\.accent, theme, custom: false)
                            } label: {
                                Circle()
                                    .fill(theme.color)
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(.primary.opacity(model.accent == theme ? 0.8 : 0), lineWidth: 2).padding(-3))
                            }
                            .buttonStyle(.plain)
                            .help(theme.rawValue)
                        }
                    }
                }
                Picker("Appearance", selection: preference(\.appearance)) {
                    ForEach(AppearanceMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Text size", selection: preference(\.uiScale)) {
                    ForEach(UIScale.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            Section("Maintenance") {
                HStack {
                    Button("Runtime Folder") { model.openFork() }
                    Button("Logs Folder") { model.openLogs() }
                    Button("Cache Folder") { model.openCache() }
                    Spacer()
                    Button("Reset Settings…", role: .destructive) { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func folderRow(_ title: String, path: String, choose: @escaping () -> Void, detect: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            Text(path)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            HStack {
                Button("Choose…", action: choose)
                Button("Auto-detect", action: detect)
            }
        }
        .padding(.vertical, 2)
    }

    private var folders: some View {
        Form {
            Section {
                folderRow("Runtime", path: model.paths.fork.path, choose: model.chooseFork, detect: model.resetFork)
                folderRow("Game", path: model.gamePath.isEmpty ? "Not selected" : model.gamePath,
                          choose: model.chooseGame, detect: model.autoDetectGame)
            }
        }
        .formStyle(.grouped)
    }

    private var updates: some View {
        Form {
            Section {
                LabeledContent("Sake \(model.appVersion)") {
                    Text(model.updateStatus.isEmpty ? "Checks GitHub Releases on launch" : model.updateStatus)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    if let version = model.updateAvailable {
                        Button("Update to \(version)") { model.installUpdate() }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.isRunning || model.isBusy)
                    }
                    Button("Check for Updates") { model.checkForUpdates(silent: false) }
                }
            }
        }
        .formStyle(.grouped)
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
        WindowGroup("Sake", id: "main") {
            ContentView(model: model)
                .onDisappear { model.saveSettings() }
        }
        .defaultSize(width: 1480, height: 1000)
        .defaultWindowPlacement { _, context in
            let screen = context.defaultDisplay.visibleRect
            return WindowPlacement(.center, size: CGSize(width: min(1560, screen.width - 72),
                                                         height: min(1080, screen.height - 24)))
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Game") {
                Button("Play") { model.play() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canPlay)
                Button("Stop") { model.stop() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!model.isRunning)
                Divider()
                Button("Cycle FPS Overlay") { model.cyclePerformanceHUD() }
                    .disabled(!model.isRunning)
                Divider()
                Button("Run Auto Setup") { model.autoSetup() }
                    .disabled(model.isBusy || model.isRunning || !model.forkReady)
                Button("Export Logs…") { model.exportDiagnostics() }
            }
        }
        Settings {
            SettingsView(model: model)
        }
    }
}

@main
struct SakeMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--check-tuner") {
            TuneModel.check()
            return print("tuner ok")
        }
        if args.contains("--status") {
            let paths = RuntimePaths()
            let fm = FileManager.default
            let fork = fm.isExecutableFile(atPath: paths.fork.appendingPathComponent("start-macos.sh").path)
            let wine = fm.isExecutableFile(atPath: paths.wine.path)
            let binary = fm.isExecutableFile(atPath: paths.binary.path)
            let toolkit = readableGTKVersion(paths)
            print("fork=\(fork ? "ok" : "missing") at \(paths.fork.path)")
            print("runtime=\(fork && runtimeIsCurrent(paths.fork) ? "current" : "outdated")")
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
