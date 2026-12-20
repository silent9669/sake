import SwiftUI
import AppKit
import Combine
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

// MARK: - Settings

let accentDefaultsKey = "accent"
let uiScaleDefaultsKey = "uiScale"

enum Preset: String, CaseIterable, Identifiable {
    case balanced = "Balanced"
    case performance = "Max FPS"
    case fastStart = "Fast Launch"
    case fsr4 = "FSR 4"
    case custom = "Custom"

    var id: String { rawValue }

    var summary: String {
        switch self {
        case .balanced: return "Series S, 720p -> 1080p, VSync, full prewarm, MetalFX 2x, 30 FPS cap."
        case .performance: return "Series S native 720p, no VSync, 60 FPS cap, selective prewarm. Highest FPS."
        case .fastStart: return "Series S, 720p -> 1080p, VSync, selective prewarm. Faster launch."
        case .fsr4: return "Series S, 720p -> 1080p, VSync, FSR 4 Full RG upscaling, full prewarm."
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

enum AccentTheme: String, CaseIterable, Identifiable {
    case sun = "Orange"
    case cyan = "Cyan"
    case gold = "Gold"
    case pink = "Pink"
    case green = "Green"
    case violet = "Violet"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .sun: return .orange
        case .cyan: return .cyan
        case .gold: return Color(red: 0.96, green: 0.76, blue: 0.30)
        case .pink: return .pink
        case .green: return .green
        case .violet: return .purple
        }
    }
}

enum UIScale: Double, CaseIterable, Identifiable {
    case normal = 1.0
    case large = 1.15
    case extraLarge = 1.3
    case huge = 1.45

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
    @Published var perfOverlay: Bool = true
    @Published var pipelineWorkers: String = ""
    @Published var streamedTextures: Bool = false
    @Published var sdlController: Bool = false
    @Published var stereoAudio: Bool = false
    @Published var uiScale: Double = UIScale.large.rawValue
    @Published var accent: AccentTheme = .sun
    @Published var backgroundGlow: Bool = true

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

    private var process: Process?
    private var autoInput: Pipe?
    private var applyingPreset = false

    init() {
        loadSettings()
        paths = RuntimePaths(forkOverride: forkPath)
        refreshStatus()
        if gamePath.isEmpty { autoDetectGame() } else { setGame(gamePath) }
        probePassed = UserDefaults.standard.bool(forKey: "probePassed")
        refreshDependencies()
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
        if !forkReady { return "Runtime folder missing" }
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
        perfOverlay = d.object(forKey: "perfOverlay") as? Bool ?? true
        streamedTextures = d.object(forKey: "streamedTextures") as? Bool ?? false
        sdlController = d.object(forKey: "sdlController") as? Bool ?? false
        stereoAudio = d.object(forKey: "stereoAudio") as? Bool ?? false
        uiScale = d.object(forKey: uiScaleDefaultsKey) as? Double ?? UIScale.large.rawValue
        accent = d.string(forKey: accentDefaultsKey).flatMap(AccentTheme.init(rawValue:)) ?? .sun
        backgroundGlow = d.object(forKey: "backgroundGlow") as? Bool ?? true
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
        d.set(perfOverlay, forKey: "perfOverlay")
        d.set(pipelineWorkers, forKey: "pipelineWorkers")
        d.set(streamedTextures, forKey: "streamedTextures")
        d.set(sdlController, forKey: "sdlController")
        d.set(stereoAudio, forKey: "stereoAudio")
        d.set(uiScale, forKey: uiScaleDefaultsKey)
        d.set(accent.rawValue, forKey: accentDefaultsKey)
        d.set(backgroundGlow, forKey: "backgroundGlow")
        d.set(probePassed, forKey: "probePassed")
    }

    func resetSettings() {
        let d = UserDefaults.standard
        for key in ["gamePath", "forkPath", "preset", "output", "vsync", "prewarm", "fsr4", "threadQoS",
                    "keepAwake", "frameCap", "perfOverlay", "pipelineWorkers", "streamedTextures",
                    "sdlController", "stereoAudio", uiScaleDefaultsKey, accentDefaultsKey,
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
        threadQoS = true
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
            ToolCheck(id: "rosetta", name: "Rosetta 2", ok: rosetta, detail: rosetta ? "installed" : "installed by setup"),
            ToolCheck(id: "brew", name: "Homebrew", ok: brew != nil, detail: brew == nil ? "brew.sh" : "arm64"),
            ToolCheck(id: "llvm", name: "LLVM compiler", ok: llvm, detail: llvm ? "Homebrew" : "brew install llvm"),
            ToolCheck(id: "lld", name: "LLD linker", ok: lld, detail: lld ? "Homebrew" : "brew install lld"),
            ToolCheck(id: "mingw", name: "MinGW-w64", ok: mingw, detail: mingw ? "Homebrew" : "brew install mingw-w64"),
            ToolCheck(id: "rustup", name: "Rustup", ok: rustup != nil, detail: rustup == nil ? "brew install rustup" : "installed"),
            ToolCheck(id: "rust", name: "Rust \(channel) targets", ok: rustOK, detail: rustDetail),
            ToolCheck(id: "fxc", name: "d3dcompiler_47.dll", ok: fxc, detail: fxc ? "verified" : "fetched by setup"),
            ToolCheck(id: "wine", name: "MetalSharp-Wine", ok: wine, detail: wine ? "arm64" : "missing"),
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
            let exe = top.appendingPathComponent("game_scarlett_master.exe")
            if fm.fileExists(atPath: exe.path), consider(exe) { return }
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
        proc.currentDirectoryURL = paths.fork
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
                self.appendLog("\n[\(label) exited \(finished.terminationStatus)]")
                completion(finished.terminationStatus)
            }
        }
        taskLabel = label
        if markRunning { isRunning = true } else { isBusy = true }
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

    func autoSetup() {
        guard forkReady, !isBusy, !isRunning else {
            appendLog("Auto Setup needs the runtime folder. Choose it in Settings.")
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
        var args = ["-B", translator.path, "crossarch", "--output", output.rawValue]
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
        env["LARP_PERF_OVERLAY"] = perfOverlay ? "1" : "0"
        if !pipelineWorkers.isEmpty { env["LARP_PIPELINE_WORKERS"] = pipelineWorkers }
        if streamedTextures { env["LARP_STREAMED_DISCARD"] = "0" }
        if sdlController { env["LARP_DS_SDL"] = "1" }
        if stereoAudio { env["LARP_MACOS_STEREO"] = "1" }
        appendLog("Launching \(exe.lastPathComponent) with \(preset.rawValue) preset.")
        run(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: args, environment: env, label: "Game", markRunning: true) { [weak self] status in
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
}

// MARK: - UI

private struct UIScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.15
}

extension EnvironmentValues {
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
}

extension Font {
    static func sake(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .rounded, scale: CGFloat) -> Font {
        .system(size: size * scale, weight: weight, design: design)
    }
}

struct SectionTitle: View {
    let title: String
    let symbol: String
    var tint: Color = .white
    @Environment(\.uiScale) private var scale

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.sake(12.5, weight: .bold, scale: scale))
            .tracking(1.4)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint.opacity(0.92))
    }
}

struct GlassCard<Content: View>: View {
    var tint: Color?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(tint.map { Glass.regular.tint($0) } ?? Glass.regular,
                         in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
                .font(.system(size: 16 * scale, weight: .semibold))
            Text(title).font(.sake(14.5, weight: .medium, scale: scale))
            Spacer(minLength: 8)
            Text(detail)
                .font(.system(size: 12.5 * scale, design: .monospaced))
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
        case .play: return "play.circle.fill"
        case .performance: return "speedometer"
        case .status: return "cpu"
        case .log: return "terminal.fill"
        case .settings: return "gearshape.fill"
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
                        .symbolRenderingMode(.hierarchical)
                        .padding(.vertical, 6)
                        .tag(p)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 230, ideal: 255, max: 310)
            .safeAreaInset(edge: .top, spacing: 0) { sidebarHeader }
            .safeAreaInset(edge: .bottom, spacing: 0) { sidebarFooter }
        } detail: {
            ZStack {
                background
                detail
                    .padding(24)
            }
        }
        .environment(\.uiScale, s)
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 1080, minHeight: 740)
        .preferredColorScheme(.dark)
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.05, blue: 0.08),
                         Color(red: 0.09, green: 0.07, blue: 0.11),
                         Color(red: 0.03, green: 0.06, blue: 0.09)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            if model.backgroundGlow {
                Circle().fill(model.accentColor.opacity(0.26)).frame(width: 440, height: 440)
                    .blur(radius: 120).offset(x: -290, y: -270)
                Circle().fill(Color.cyan.opacity(0.16)).frame(width: 540, height: 540)
                    .blur(radius: 140).offset(x: 350, y: 250)
                Circle().fill(Color.pink.opacity(0.10)).frame(width: 400, height: 400)
                    .blur(radius: 120).offset(x: 270, y: -330)
            }
        }
        .ignoresSafeArea()
    }

    private var statusColor: Color {
        if model.isRunning || model.canPlay { return .green }
        return model.gameReady && model.binaryReady ? .yellow : .orange
    }

    private var sidebarHeader: some View {
        HStack(spacing: 12) {
            if let icon = appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 58, height: 58)
            } else {
                Image(systemName: "drop.fill")
                    .font(.system(size: 26 * s, weight: .bold))
                    .foregroundStyle(model.accentColor)
                    .frame(width: 58, height: 58)
                    .glassEffect(.regular.tint(model.accentColor.opacity(0.35)),
                                 in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("SAKE")
                    .font(.sake(23, weight: .black, scale: s))
                    .tracking(3)
                Text("Wine of Japan")
                    .font(.sake(12, weight: .medium, scale: s))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var sidebarFooter: some View {
        VStack(spacing: 10) {
            Divider().overlay(.white.opacity(0.08))
            HStack(spacing: 8) {
                Circle().fill(statusColor).frame(width: 9, height: 9)
                    .shadow(color: statusColor.opacity(0.8), radius: 4)
                Text(model.statusSummary)
                    .font(.sake(13, weight: .semibold, scale: s))
                    .lineLimit(1)
                Spacer()
            }
            HStack(spacing: 8) {
                Button {
                    model.runProbe()
                } label: {
                    Label("Probe", systemImage: "waveform.path.ecg")
                        .font(.sake(13, weight: .semibold, scale: s))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .disabled(model.isBusy || model.isRunning)
                Button {
                    model.refreshStatus(); model.setGame(model.gamePath)
                    model.autoDetectGame(); model.refreshStatusSilently()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14 * s, weight: .semibold))
                }
                .buttonStyle(.glass)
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

    private func paneHeader(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.sake(26, weight: .bold, scale: s))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.white)
    }

    private var playPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Play", symbol: "play.circle.fill")
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    gameCard
                    presetCard
                    playCard
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var performancePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Performance", symbol: "speedometer")
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    optionsCard
                    tipsCard
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var statusPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Status", symbol: "cpu")
            GlassEffectContainer(spacing: 14) {
                statusCard
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var logPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Log", symbol: "terminal.fill")
            GlassEffectContainer(spacing: 14) {
                logCard
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var settingsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                paneHeader("Settings", symbol: "gearshape.fill")
                GlassEffectContainer(spacing: 14) {
                    VStack(spacing: 14) {
                        appearanceCard
                        foldersCard
                        setupCard
                        maintenanceCard
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Reset settings to defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Accent, text size, launch options and saved folders return to defaults.")
        }
    }

    private var gameCard: some View {
        GlassCard {
            HStack(spacing: 10) {
                SectionTitle(title: "GAME", symbol: "folder.fill", tint: .orange)
                Spacer()
                Button("Choose Game…", systemImage: "folder.badge.plus") { model.chooseGame() }
                    .buttonStyle(.glass)
                    .font(.sake(13, weight: .semibold, scale: s))
                Button("Auto-detect", systemImage: "sparkle.magnifyingglass") { model.autoDetectGame() }
                    .buttonStyle(.glass)
                    .font(.sake(13, weight: .semibold, scale: s))
            }
            Text(model.gamePath.isEmpty ? "No game folder selected" : model.gamePath)
                .font(.system(size: 12.5 * s, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            gameStatusLine
        }
    }

    @ViewBuilder
    private var gameStatusLine: some View {
        if model.gameExecutable == nil {
            Label("game_scarlett_master.exe not found. Extract the full Xbox Series 1.0.2.1 build, then click Choose Game….",
                  systemImage: "questionmark.folder")
                .font(.sake(13.5, weight: .medium, scale: s))
                .foregroundStyle(.orange)
        } else if !model.missingFiles.isEmpty {
            Label("Missing: \(model.missingFiles.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                .font(.sake(13.5, weight: .medium, scale: s))
                .foregroundStyle(.red)
        } else {
            Label("Game files complete", systemImage: "checkmark.seal.fill")
                .font(.sake(13.5, weight: .medium, scale: s))
                .foregroundStyle(.green)
        }
    }

    private var presetCard: some View {
        GlassCard {
            HStack {
                SectionTitle(title: "PERFORMANCE PRESET", symbol: "speedometer", tint: .cyan)
                Spacer()
                Text(model.preset.summary)
                    .font(.sake(12.5, scale: s))
                    .foregroundStyle(.secondary)
            }
            Picker("Preset", selection: $model.preset) {
                ForEach(Preset.allCases) { p in Text(p.rawValue).tag(p) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .font(.sake(13, weight: .medium, scale: s))
        }
    }

    private var playCard: some View {
        GlassCard(tint: model.accentColor.opacity(0.14)) {
            HStack(spacing: 12) {
                Button {
                    model.play()
                } label: {
                    Label(model.isRunning ? "Running" : "Play", systemImage: "play.fill")
                        .font(.sake(17, weight: .bold, scale: s))
                        .frame(minWidth: 170 * s)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.glassProminent)
                .tint(model.accentColor)
                .controlSize(.large)
                .disabled(!model.canPlay)

                Button {
                    model.autoSetup()
                } label: {
                    Label("Auto Setup", systemImage: "wand.and.stars")
                        .font(.sake(14, weight: .semibold, scale: s))
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(!model.forkReady || !model.gameReady || model.isBusy || model.isRunning)

                Button {
                    model.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.sake(14, weight: .semibold, scale: s))
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(!model.isRunning)

                Spacer()
                if model.isBusy || model.isRunning {
                    ProgressView().controlSize(.small)
                    Text(model.taskLabel.isEmpty ? "Working…" : model.taskLabel)
                        .font(.sake(13, weight: .medium, scale: s))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var optionsCard: some View {
        GlassCard {
            SectionTitle(title: "LAUNCH OPTIONS", symbol: "slider.horizontal.3", tint: .cyan)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 185 * s), spacing: 16, alignment: .leading)], alignment: .leading, spacing: 14) {
                optionBlock("Output", symbol: "rectangle.inset.filled") {
                    Picker("Output", selection: $model.output) {
                        ForEach(OutputSize.allCases) { o in Text(o.rawValue).tag(o) }
                    }.labelsHidden().frame(width: 140 * s)
                }
                optionBlock("Frame cap", symbol: "gauge.with.dots.needle.67percent") {
                    Picker("Frame cap", selection: $model.frameCap) {
                        ForEach([20, 30, 40, 60], id: \.self) { v in Text("\(v)").tag(v) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 165 * s)
                }
                optionBlock("Upscaler", symbol: "wand.and.stars") {
                    Picker("FSR 4", selection: $model.fsr4) {
                        ForEach(FSR4Mode.allCases) { m in Text(m.rawValue).tag(m) }
                    }.labelsHidden().frame(width: 150 * s)
                }
                optionBlock("Pipeline workers", symbol: "cpu") {
                    Picker("Workers", selection: $model.pipelineWorkers) {
                        Text("Auto").tag("")
                        Text("Low").tag("low")
                        Text("Medium").tag("medium")
                        Text("High").tag("high")
                        Text("Max").tag("max")
                    }.labelsHidden().frame(width: 130 * s)
                }
            }
            Divider().overlay(.white.opacity(0.08))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200 * s), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 10) {
                Toggle("VSync", isOn: $model.vsync)
                Toggle("Full prewarm", isOn: $model.prewarm)
                Toggle("Thread QoS", isOn: $model.threadQoS)
                Toggle("Keep awake", isOn: $model.keepAwake)
                Toggle("Perf overlay", isOn: $model.perfOverlay)
                Toggle("Keep streamed textures", isOn: $model.streamedTextures)
                Toggle("SDL controllers", isOn: $model.sdlController)
                Toggle("Stereo audio", isOn: $model.stereoAudio)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.sake(13.5, weight: .medium, scale: s))
        }
    }

    private var tipsCard: some View {
        GlassCard {
            SectionTitle(title: "IN-GAME BOOSTS", symbol: "sparkles", tint: .yellow)
            VStack(alignment: .leading, spacing: 9) {
                tip("F10 → Picture: Depth of field Off, Motion blur 0, Vignette Off", "camera.filters")
                tip("F9: performance overlay · Option+Return: borderless fullscreen", "keyboard")
                tip("Keep shader cache between launches; use Max FPS preset for 60 cap at 720p", "flame.fill")
                tip("Close other GPU apps (Chrome, Dock Stage Manager) while playing", "memorychip")
            }
        }
    }

    private func tip(_ text: String, _ symbol: String) -> some View {
        Label {
            Text(text).font(.sake(13.5, weight: .medium, scale: s))
        } icon: {
            Image(systemName: symbol).symbolRenderingMode(.hierarchical).foregroundStyle(.yellow)
                .font(.system(size: 15 * s))
        }
    }

    private func optionBlock<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.sake(12, weight: .semibold, scale: s))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
            content()
        }
    }

    private var statusCard: some View {
        GlassCard {
            SectionTitle(title: "RUNTIME STATUS", symbol: "cpu", tint: .green)
            StatusRow(ok: model.forkReady, title: "VODKA macOS fork", detail: model.paths.fork.path)
            StatusRow(ok: model.wineReady, title: "MetalSharp-Wine CrossArch", detail: model.paths.wine.path)
            StatusRow(ok: model.toolkitVersion != "missing", title: "Game Porting Toolkit", detail: "D3DMetal \(model.toolkitVersion)")
            StatusRow(ok: model.binaryReady, title: "vodka.exe build", detail: model.binaryReady ? "built" : "run Auto Setup")
            StatusRow(ok: model.fxcReady, title: "d3dcompiler_47.dll", detail: model.fxcReady ? "verified" : "missing")
            StatusRow(ok: model.configReady, title: "Saved game config", detail: model.configReady ? "matches" : "not saved")
            StatusRow(ok: model.probePassed, title: "D3D12 + DXR probe", detail: model.probePassed ? "passed" : "not run")
        }
    }

    private var appearanceCard: some View {
        GlassCard {
            SectionTitle(title: "APPEARANCE", symbol: "paintbrush.fill", tint: model.accentColor)
            HStack(spacing: 10) {
                Label("Accent", systemImage: "paintpalette.fill")
                    .font(.sake(14, weight: .medium, scale: s))
                Spacer()
                ForEach(AccentTheme.allCases) { theme in
                    Button {
                        model.accent = theme
                        model.saveSettings()
                    } label: {
                        Circle()
                            .fill(theme.color)
                            .frame(width: 28 * s, height: 28 * s)
                            .overlay(Circle().stroke(.white.opacity(model.accent == theme ? 0.95 : 0.16),
                                                     lineWidth: model.accent == theme ? 3 : 1))
                            .padding(2)
                    }
                    .buttonStyle(.plain)
                    .help(theme.rawValue)
                }
            }
            HStack(spacing: 10) {
                Label("Text & icon size", systemImage: "textformat.size")
                    .font(.sake(14, weight: .medium, scale: s))
                Spacer()
                Picker("Size", selection: Binding(get: { model.uiScale }, set: { model.uiScale = $0; model.saveSettings() })) {
                    ForEach(UIScale.allCases) { u in Text(u.label).tag(u.rawValue) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 300 * s)
            }
            Toggle("Background glow", isOn: Binding(get: { model.backgroundGlow }, set: { model.backgroundGlow = $0; model.saveSettings() }))
                .toggleStyle(.switch)
                .font(.sake(14, weight: .medium, scale: s))
        }
    }

    private var foldersCard: some View {
        GlassCard {
            SectionTitle(title: "FOLDERS", symbol: "folder.fill", tint: .orange)
            VStack(alignment: .leading, spacing: 8) {
                Label("Runtime folder", systemImage: "shippingbox.fill")
                    .font(.sake(14, weight: .medium, scale: s))
                Text(model.paths.fork.path)
                    .font(.system(size: 12.5 * s, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button("Choose…", systemImage: "folder.badge.plus") { model.chooseFork() }
                    Button("Auto-detect", systemImage: "sparkle.magnifyingglass") { model.resetFork() }
                }
                .buttonStyle(.glass)
                .font(.sake(13, weight: .semibold, scale: s))
            }
            Divider().overlay(.white.opacity(0.08))
            VStack(alignment: .leading, spacing: 8) {
                Label("Game folder", systemImage: "gamecontroller.fill")
                    .font(.sake(14, weight: .medium, scale: s))
                Text(model.gamePath.isEmpty ? "Not selected" : model.gamePath)
                    .font(.system(size: 12.5 * s, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button("Choose Game…", systemImage: "folder.badge.plus") { model.chooseGame() }
                    Button("Auto-detect", systemImage: "sparkle.magnifyingglass") { model.autoDetectGame() }
                }
                .buttonStyle(.glass)
                .font(.sake(13, weight: .semibold, scale: s))
            }
        }
    }

    private var setupCard: some View {
        GlassCard(tint: model.accentColor.opacity(0.10)) {
            HStack {
                SectionTitle(title: "AUTO SETUP", symbol: "wand.and.stars", tint: .cyan)
                Spacer()
                Text(model.missingDependencies.isEmpty ? "All dependencies ready" : "\(model.missingDependencies.count) missing")
                    .font(.sake(13, weight: .semibold, scale: s))
                    .foregroundStyle(model.missingDependencies.isEmpty ? Color.green : Color.orange)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 235 * s), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(model.dependencies) { dep in
                    HStack(spacing: 8) {
                        Image(systemName: dep.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(dep.ok ? Color.green : Color.orange)
                            .font(.system(size: 15 * s))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(dep.name)
                                .font(.sake(13.5, weight: .medium, scale: s))
                            Text(dep.detail)
                                .font(.system(size: 11.5 * s, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            Button {
                model.autoSetup()
            } label: {
                Label("Run Auto Setup", systemImage: "wand.and.stars")
                    .font(.sake(15, weight: .bold, scale: s))
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .tint(model.accentColor)
            .controlSize(.large)
            .disabled(model.isBusy || model.isRunning || !model.forkReady)
        }
    }

    private var maintenanceCard: some View {
        GlassCard {
            SectionTitle(title: "MAINTENANCE", symbol: "wrench.and.screwdriver.fill", tint: .gray)
            HStack(spacing: 8) {
                Button("Runtime", systemImage: "folder.badge.gearshape") { model.openFork() }
                Button("Logs", systemImage: "folder") { model.openLogs() }
                Button("Cache", systemImage: "shippingbox") { model.openCache() }
                Button("Clear Log", systemImage: "trash") { model.logText = "" }
                Spacer()
                Button("Reset Settings", systemImage: "arrow.counterclockwise", role: .destructive) { confirmReset = true }
            }
            .buttonStyle(.glass)
            .font(.sake(13, weight: .semibold, scale: s))
        }
    }

    private var logCard: some View {
        GlassCard {
            HStack(spacing: 8) {
                SectionTitle(title: "LOG", symbol: "terminal.fill", tint: .gray)
                Spacer()
                Button("Clear", systemImage: "trash") { model.logText = "" }.buttonStyle(.glass)
                Button("Logs", systemImage: "folder") { model.openLogs() }.buttonStyle(.glass)
                Button("Cache", systemImage: "shippingbox") { model.openCache() }.buttonStyle(.glass)
                Button("Runtime", systemImage: "folder.badge.gearshape") { model.openFork() }.buttonStyle(.glass)
            }
            .font(.sake(13, weight: .semibold, scale: s))
            ScrollViewReader { proxy in
                ScrollView {
                    Text(model.logText.isEmpty ? "Ready." : model.logText)
                        .font(.system(size: 12.5 * s, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .id("logBottom")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.32)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
                .onChange(of: model.logText) { _, _ in
                    proxy.scrollTo("logBottom", anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

struct SakeApp: App {
    @StateObject private var model = LauncherModel()

    var body: some Scene {
        WindowGroup("Sake") {
            ContentView(model: model)
                .onDisappear { model.saveSettings() }
        }
        .defaultSize(width: 1120, height: 780)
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
