import SwiftUI

// MARK: - Catalog

/// The settings page: a few tabs, short groups, and a panel that explains the setting under the pointer.
enum SettingsTab: String, CaseIterable, Identifiable {
    case performance = "Performance"
    case picture = "Picture"
    case display = "Display"
    case controls = "Controls"
    case advanced = "Advanced"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .performance: return "gauge.with.dots.needle.67percent"
        case .picture: return "photo"
        case .display: return "display"
        case .controls: return "gamecontroller"
        case .advanced: return "gearshape.2"
        }
    }
}

/// Options Sake passes at launch, next to the game's own options from settings.ini.
enum LaunchSetting: String {
    case upscaler, renderScale, frameCap, vsync, frameGeneration
    case rayTracing, surfaceDetail, textureDetail, textureMemory, drawScale, crowd, traffic, postFX
    case output, fullscreen, overlay, metalHUD, controllers, stereo, lightTileFix, nativeHalf
    case metalAPI, prewarm, gameMode, keepAwake, sceneryFix, wires, smoothMemory, reap, directDispatch
    case asyncCompute, submitAhead, threadQoS, framePriority, workers, skipLate, streamed

    var label: String {
        switch self {
        case .upscaler: return "Upscaler"
        case .renderScale: return "Render scale"
        case .frameCap: return "Frame rate limit"
        case .vsync: return "VSync"
        case .frameGeneration: return "Frame generation"
        case .rayTracing: return "Ray tracing"
        case .surfaceDetail: return "Texture detail"
        case .textureDetail: return "Texture quality"
        case .textureMemory: return "Texture memory"
        case .drawScale: return "Draw distance"
        case .crowd: return "Pedestrian density"
        case .traffic: return "Traffic density"
        case .postFX: return "Depth of field and heat haze"
        case .output: return "Output resolution"
        case .fullscreen: return "Fullscreen"
        case .overlay: return "FPS overlay at launch"
        case .metalHUD: return "Apple Metal HUD"
        case .controllers: return "PlayStation pads through SDL"
        case .stereo: return "Stereo audio"
        case .lightTileFix: return "Fix lights vanishing in tiles"
        case .nativeHalf: return "16-bit shader math (experimental)"
        case .metalAPI: return "Metal version"
        case .prewarm: return "Build pipelines before play"
        case .gameMode: return "Game Mode"
        case .keepAwake: return "Keep Mac awake"
        case .sceneryFix: return "Scenery flicker fix"
        case .wires: return "Smooth power lines"
        case .smoothMemory: return "Pooled GPU memory"
        case .reap: return "Background clean-up"
        case .directDispatch: return "Direct GPU dispatch"
        case .asyncCompute: return "Async compute"
        case .submitAhead: return "Submit ahead (experimental)"
        case .threadQoS: return "Thread priority"
        case .framePriority: return "Frame thread priority"
        case .workers: return "Pipeline workers"
        case .skipLate: return "Skip geometry that is not ready"
        case .streamed: return "Keep streamed textures"
        }
    }

    func about(winmac: Bool) -> String {
        switch self {
        case .upscaler: return "MetalFX rebuilds a sharp picture from fewer pixels. FSR 4 needs its hook installed."
        case .renderScale where winmac: return "How many pixels the game draws before MetalFX scales them to the output size. Quality is the sharpest the game has memory for. In a heavy scene at 2K on an M3 Pro, Performance ran at about 17 FPS and Quality at 14; in light scenes they are close."
        case .renderScale: return "How many pixels the game draws before upscaling. Lower is faster when the GPU is the limit, and softer."
        case .frameCap: return "The most frames the game renders each second. A steady lower limit feels smoother than a higher one that keeps dropping. With frame generation on, the screen shows twice this rate."
        case .vsync: return "Waits for the display before showing a frame, so the picture does not tear."
        case .frameGeneration where winmac: return "MetalFX makes one frame between every two the game renders, so motion looks twice as smooth. Controls still respond at the rendered rate, and fast pans can show streaks at the screen's edge."
        case .frameGeneration: return "Adds generated frames between real ones. It has caused GPU hangs on this runtime, so leave it off."
        case .rayTracing where winmac: return "Lamps, headlights and sky light the scene with traced rays. It is likely the heaviest setting. Off uses an even fill light, so nights and interiors look flatter. Changing it builds pipelines again on the next launch."
        case .rayTracing: return "Always on with VODKA: without it the game skips its lighting and goes dark."
        case .surfaceDetail: return "How fine the textures on roads, walls and clothes are read. The game picks them for its small render size, so they look soft once upscaled. High corrects that and sharpens slanted ground. Ultra goes further and can shimmer in motion."
        case .textureDetail: return "Each step down halves the resolution of streamed textures."
        case .textureMemory: return "Keeps more sharp texture levels in memory. Costs memory, not GPU time."
        case .drawScale where winmac: return "How far away objects and grass keep full detail. Default is 70% of the game's own distance, so 75% and up draw more than Default. Shorter distances help most in the open city and while driving fast."
        case .drawScale: return "How far away objects and grass keep their detail. Fewer draws help when the GPU is busy."
        case .crowd where winmac: return "How many people are on the streets. Default is 50% of the game's own number. Each person adds animation, shadows and ray tracing work, so this helps most downtown."
        case .crowd: return "Fewer pedestrians take load off the CPU and GPU in busy areas."
        case .traffic where winmac: return "How many cars drive and park. Default is 50% of the game's own number. Fewer cars also mean fewer headlights to light and less to stream while driving."
        case .traffic: return "Fewer moving and parked vehicles take load off the CPU and GPU in busy areas."
        case .postFX: return "Blur outside the camera's focus, mostly in cutscenes, and shimmer above hot surfaces. Off is a small saving and a clearer picture."
        case .output where winmac: return "The size of the finished picture; MetalFX then scales it to your window. It changes on the next launch. 2K looks sharper than 1080p for about 4 ms more a frame on an M3 Pro, and 4K takes a few more."
        case .output: return "The size of the finished picture. The window fills the screen at any size, so 1080p stays sharp enough for most displays."
        case .fullscreen: return "Starts borderless fullscreen. Option-Return switches while you play."
        case .overlay: return "Sake's FPS overlay. ⌘O cycles Details, Compact and Hide while you play."
        case .metalHUD: return "Apple's own overlay with GPU time, at the top right of the game."
        case .controllers: return "Off, a DualSense uses the native reader: rumble, adaptive triggers and light bar, plus haptics over USB. On reads it through SDL instead, without those effects. Other controllers always work."
        case .stereo: return "Mixes surround sound down to two channels."
        case .lightTileFix: return "Draws light tiles more carefully so lights do not drop out in squares. Costs some GPU time."
        case .nativeHalf: return "Runs the game's half-precision shader math natively; Apple GPUs do it twice as fast. The next launch rebuilds the shader cache (a few minutes). Skin, reflections or particles can look slightly different."
        case .metalAPI where winmac: return "Which version of Apple's graphics interface the engine speaks. Metal 4 hands work over with fewer calls and loads faster. Choose Metal 3 if the picture freezes or shows errors."
        case .metalAPI: return "Metal 4 can stop presenting after GPU faults."
        case .prewarm where winmac: return "Compiles every graphics pipeline once before the game opens: about 5 minutes for each engine version, lighting mode and output size. In a 4-minute drive it cut stutters from 40–80 to 12."
        case .prewarm: return "Longer start, fewer stutters. Selective startup has caused multi-second freezes."
        case .gameMode: return "Asks macOS to put the game first for the GPU and CPU and hold background work back. macOS does this by itself only for full-screen Mac games, so Sake asks for it while you play. Needs Xcode installed. Its effect on this game is not measured yet."
        case .keepAwake: return "Stops the display from sleeping while you play with a controller."
        case .sceneryFix: return "Distant trees and buildings can blink for a frame on M3 and M4. This makes the engine wait for the visibility check before drawing them, which costs some speed. Turn it on only if you see the blinking."
        case .wires: return "Draws overhead power lines again at full resolution after upscaling. Without it they look thin and dotted against the sky. Off saves one pass a frame."
        case .smoothMemory: return "Reuses depth buffers and lets go of memory the game stopped using, instead of making it again. On an M4 Max it removed frames over 100 ms and cut the longest from 246 to 100 ms. The average frame rate stays the same."
        case .reap: return "Frees old GPU memory on its own thread, so the game's frame does not wait for it. On an M4 Max the slowest 1% of frames got 1.6 ms shorter. On a Mac that runs hot it can do the opposite."
        case .directDispatch: return "Skips a safety pass the engine puts ahead of most of the frame's small GPU jobs. Fewer passes mean less waiting between jobs. Far trees and buildings can blink with it: turn it off if they do."
        case .asyncCompute: return "Runs the game's compute work on its own queue. Try Off if FPS stays low while the GPU is busy."
        case .submitAhead: return "Hands frames to the GPU on a separate thread so the game does not wait for submission."
        case .threadQoS: return "Keeps the game's threads on the performance cores."
        case .framePriority: return "Puts the thread that builds each frame ahead of the game's other threads."
        case .workers: return "How many threads compile shaders during play. More finish sooner and take CPU time from the game."
        case .skipLate: return "Draws without a model that is still compiling instead of waiting: fewer stalls, brief pop-in."
        case .streamed: return "Holds textures that left the view, so looking back does not load them again. Uses more memory."
        }
    }

    func standard(winmac: Bool) -> String {
        switch self {
        case .upscaler: return "MetalFX"
        case .renderScale: return winmac ? "Quality" : "Auto"
        case .frameCap: return "30 FPS"
        case .frameGeneration where winmac: return "2×"
        case .metalAPI: return winmac ? "Metal 4" : "Metal 3"
        case .vsync, .rayTracing, .overlay, .postFX, .prewarm, .gameMode, .keepAwake, .wires, .smoothMemory, .reap,
             .asyncCompute, .threadQoS, .framePriority: return "On"
        case .frameGeneration, .fullscreen, .metalHUD, .controllers, .stereo, .lightTileFix, .nativeHalf, .sceneryFix,
             .directDispatch, .submitAhead, .skipLate, .streamed: return "Off"
        case .drawScale where winmac: return "70%"
        case .crowd where winmac, .traffic where winmac: return "50%"
        case .surfaceDetail: return "High"
        case .textureDetail, .textureMemory, .drawScale, .crowd, .traffic: return "Default"
        case .workers: return "Auto"
        case .output: return "1080p"
        }
    }

    /// What the setting can do for speed, for stutters, and what it can take from the picture: 0 to 3.
    var weight: (speed: Int, stutter: Int, picture: Int)? {
        switch self {
        case .rayTracing: return (3, 1, 3)
        case .drawScale: return (1, 1, 2)
        case .crowd, .traffic: return (1, 1, 1)
        case .renderScale, .output: return (1, 0, 3)
        case .postFX: return (1, 0, 1)
        case .directDispatch: return (1, 0, 1)
        case .wires: return (1, 0, 1)
        case .sceneryFix: return (1, 0, 1)
        case .prewarm: return (0, 3, 0)
        case .smoothMemory: return (0, 2, 0)
        case .reap: return (0, 1, 0)
        case .frameGeneration: return (3, 0, 1)
        case .metalAPI: return (1, 0, 0)
        default: return nil
        }
    }

    /// Options only the VODKA runtime takes, and only WinMac's.
    static let vodkaOnly: Set<LaunchSetting> = [.controllers, .metalHUD, .nativeHalf, .lightTileFix, .vsync, .textureMemory,
        .textureDetail, .fullscreen, .stereo, .upscaler, .asyncCompute, .submitAhead, .threadQoS, .framePriority, .workers,
        .skipLate, .streamed]
    static let winmacOnly: Set<LaunchSetting> = [.surfaceDetail, .rayTracing, .sceneryFix, .wires, .smoothMemory, .reap, .directDispatch]
}

enum SettingItem: Hashable {
    case launch(LaunchSetting)
    case game(String)

    var id: String {
        switch self {
        case .launch(let s): return "launch." + s.rawValue
        case .game(let key): return key
        }
    }
}

struct SettingGroup: Identifiable {
    let title: String
    var note: String? = nil
    let items: [SettingItem]
    var id: String { title }
}

enum SettingsCatalog {
    static func groups(_ tab: SettingsTab) -> [SettingGroup] {
        switch tab {
        case .performance:
            return [
                SettingGroup(title: "Frames", items: [.launch(.frameCap), .launch(.frameGeneration), .launch(.vsync),
                                                      .game("frame_generation_cleanup")]),
                SettingGroup(title: "World", items: [.launch(.rayTracing), .launch(.drawScale), .launch(.crowd), .launch(.traffic)]),
                SettingGroup(title: "GPU", items: [.launch(.metalAPI), .launch(.directDispatch), .launch(.gameMode),
                                                   .launch(.asyncCompute), .launch(.submitAhead)]),
                SettingGroup(title: "Stutters", items: [.launch(.prewarm), .launch(.smoothMemory), .launch(.reap),
                                                        .launch(.skipLate), .launch(.streamed)]),
                SettingGroup(title: "CPU", items: [.launch(.threadQoS), .launch(.framePriority), .launch(.workers)]),
            ]
        case .picture:
            return [
                SettingGroup(title: "Sharpness", items: [.launch(.upscaler), .launch(.renderScale), .launch(.surfaceDetail), .game("upscaler"),
                                                         .game("upscaler_sharpening"), .game("present_filter"), .game("shadow_brightness"),
                                                         .launch(.textureDetail), .launch(.textureMemory)]),
                SettingGroup(title: "Fixes", items: [.launch(.sceneryFix), .launch(.wires), .game("rain_fix")]),
                SettingGroup(title: "Effects", items: [.game("motion_blur"), .launch(.postFX), .game("vignette"),
                                                       .game("aim_vignette"), .game("dark_edges")]),
            ]
        case .display:
            return [
                SettingGroup(title: "Screen", items: [.launch(.output), .launch(.fullscreen), .launch(.keepAwake)]),
                SettingGroup(title: "Brightness and HDR", items: ["gamma", "hdr", "hdr_peak_brightness", "hdr_brightness",
                                                                  "hdr_black_level", "hdr_paper_white"].map(SettingItem.game)),
                SettingGroup(title: "Camera", items: [.game("first_person"), .game("first_person_fov")]),
                SettingGroup(title: "Overlays", items: [.launch(.overlay), .launch(.metalHUD), .game("perf_alerts")]),
            ]
        case .controls:
            return [
                SettingGroup(title: "Controller", items: ["left_stick_sensitivity", "left_stick_curve", "right_stick_sensitivity",
                                                          "right_stick_curve"].map(SettingItem.game) + [.launch(.controllers)]),
                SettingGroup(title: "Mouse and keyboard", items: ["mouse_speed", "aim_speed", "scroll_zoom", "invert_y",
                                                                  "wheel_invert", "keyboard_driving", "vehicle_auto_center",
                                                                  "flying", "click_fights"].map(SettingItem.game)),
                SettingGroup(title: "DualSense", items: ["dualsense_grip", "dualsense_trigger", "dualsense_adaptive",
                                                         "dualsense_resistance", "dualsense_boost", "dualsense_light",
                                                         "dualsense_touchpad", "dualsense_audio", "dualsense_gain"].map(SettingItem.game)),
                SettingGroup(title: "Audio", items: [.launch(.stereo)]),
            ]
        case .advanced:
            return [
                SettingGroup(title: "Rendering", items: ["scaling_mode", "taa", "scene_scale", "motion_blur_limit",
                                                         "motion_blur_scale", "sync_interval"].map(SettingItem.game)
                                                        + [.launch(.lightTileFix), .launch(.nativeHalf)]),
            ] + GameOptionsStore.untestedCategories.map { name in
                SettingGroup(title: name, items: [])
            }
        }
    }

    static let labels: [String: String] = [
        "frame_generation_cleanup": "Frame generation clean-up", "present_filter": "Window scaling", "shadow_brightness": "Shadow brightness",
        "upscaler_sharpening": "Sharpness", "motion_blur": "Motion blur", "vignette": "Vignette",
        "aim_vignette": "Aim and speed vignette", "dark_edges": "Dark screen edges", "rain_fix": "Rain fix",
        "gamma": "Gamma", "hdr": "HDR", "hdr_peak_brightness": "Peak brightness", "hdr_brightness": "HDR brightness",
        "hdr_black_level": "Black level", "hdr_paper_white": "HUD brightness", "first_person": "First-person view",
        "first_person_fov": "First-person field of view", "perf_alerts": "Performance alerts",
        "left_stick_sensitivity": "Left stick sensitivity", "left_stick_curve": "Left stick response",
        "right_stick_sensitivity": "Right stick sensitivity", "right_stick_curve": "Right stick response",
        "scaling_mode": "Game render scale", "taa": "Temporal anti-aliasing", "scene_scale": "Scene scale",
        "motion_blur_limit": "Motion blur length", "motion_blur_scale": "Motion blur strength",
        "sync_interval": "Sync interval",
    ]

    /// Rows that only matter with another option on, as in the game's own menu.
    static func visible(_ key: String, _ value: (String) -> String) -> Bool {
        switch key {
        case "gamma": return value("hdr") != "on"
        case _ where key.hasPrefix("hdr_"): return value("hdr") == "on"
        case "first_person_fov": return value("first_person") == "on"
        case "motion_blur_limit", "motion_blur_scale": return value("motion_blur") != "off"
        default: return true
        }
    }
}

// MARK: - Controls

/// Every choice one click away: side by side when there are two or three, a menu when there are more.
struct ValueStepper: View {
    let labels: [String]
    let index: Int
    let set: (Int) -> Void

    var body: some View {
        let picker = Picker("Value", selection: Binding(get: { index }, set: set)) {
            ForEach(labels.indices, id: \.self) { Text(labels[$0]).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
        if labels.count <= 3 { picker.pickerStyle(.segmented) } else { picker.pickerStyle(.menu).tint(.primary) }
    }
}

// MARK: - Page

struct GameSettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var store: GameOptionsStore
    @ObservedObject var sessions: SessionStore
    @State private var tab: SettingsTab = .performance
    @State private var focus: SettingItem = .launch(.rayTracing)
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var expanded: Set<String> = []

    private var winmac: Bool { model.engine.isWinMac }
    /// VODKA reads its options at start only; WinMac takes them live.
    private var locked: Bool { model.isRunning && !winmac }

    var body: some View {
        VStack(spacing: 14) {
            header
            HStack(alignment: .top, spacing: 16) {
                Form {
                    if query.isEmpty {
                        ForEach(SettingsCatalog.groups(tab)) { group($0) }
                    } else {
                        Section("Results") { ForEach(results, id: \.self) { row($0) } }
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .glassEffect(.regular, in: .rect(cornerRadius: 26))
                .clipShape(.rect(cornerRadius: 26))
                ScrollView {
                    VStack(spacing: 14) {
                        help
                        tuning
                    }
                }
                .scrollIndicators(.never)
                .frame(width: 370)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: 1280)
        .frame(maxWidth: .infinity)
        .onAppear {
            store.load()
            // The window gives the first text field the cursor.
            DispatchQueue.main.async { searching = false }
        }
        .onChange(of: tab) {
            query = ""
            if let first = SettingsCatalog.groups(tab).flatMap(\.items).first(where: available) { focus = first }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Picker("Section", selection: $tab) {
                ForEach(SettingsTab.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search settings", text: $query).textFieldStyle(.plain).focused($searching)
            }
            .padding(.horizontal, 12)
            .frame(width: 200, height: 30)
            .glassEffect(.regular, in: .capsule)
            Menu {
                Picker("Preset", selection: $model.preset) {
                    ForEach(Preset.choices(winmac: winmac)) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Reset Game Options", systemImage: "arrow.counterclockwise") { store.resetAll() }
                    .disabled(model.isRunning || store.modifiedCount == 0)
                Button("Show Settings File", systemImage: "doc.text.magnifyingglass") {
                    NSWorkspace.shared.activateFileViewerSelecting([store.url])
                }
                .disabled(!store.exists)
            } label: { Label(model.preset.rawValue, systemImage: model.preset.symbol) }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .tint(.primary)
                .fixedSize()
        }
        .controlSize(.large)
    }

    // MARK: Right column

    @ViewBuilder
    private var tuning: some View {
        if let report = sessions.reports.first(where: { $0.winmac == winmac && $0.gameplaySeconds >= 45 }) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Tuning").font(.headline)
                    Spacer()
                    Text("\(Int(report.realFPS.rounded()))")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("FPS rendered").foregroundStyle(.secondary)
                }
                if let clock = report.gpuClock, let watts = report.gpuWatts {
                    FactRow(title: "GPU clock", value: String(format: "%.0f%%, %.0f W", clock * 100, watts))
                }
                SuggestionsBlock(model: model, report: report)
            }
            .glassPanel(cornerRadius: 26)
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let info = info(focus) {
                Text(info.label).font(.title2.weight(.semibold))
                Text(info.about.isEmpty ? "The game has no description for this one." : info.about)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if case .launch(let s) = focus, let w = s.weight {
                    VStack(spacing: 8) {
                        meter("Can raise FPS", w.speed, .green)
                        meter("Can cut stutters", w.stutter, .blue)
                        meter("Can change the picture", w.picture, .orange)
                    }
                }
                Divider()
                if let gain = expected { FactRow(title: "Expected on this Mac", value: gain) }
                FactRow(title: "Applies", value: info.applies)
                FactRow(title: "Default", value: info.standard)
                if case .game(let key) = focus, store.options.first(where: { $0.key == key })?.value != "default" {
                    Button("Reset to Default", systemImage: "arrow.counterclockwise") { store.set(key, to: "default") }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(locked)
                }
            }
            if locked {
                Label("The game's own options are locked while it runs. Press fn F10 in game.", systemImage: "lock")
                    .foregroundStyle(.orange)
            }
        }
        .glassPanel(cornerRadius: 26)
        .animation(.smooth(duration: 0.15), value: focus)
    }

    private func meter(_ title: String, _ level: Int, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            ForEach(1...3, id: \.self) { i in
                Capsule().fill(i <= level ? AnyShapeStyle(color.gradient) : AnyShapeStyle(.quaternary)).frame(width: 30, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) effect: \(["none", "small", "medium", "large"][level])")
    }

    /// What the tuner expects from the setting's faster value, from this Mac's sessions.
    private var expected: String? {
        guard case .launch(let s) = focus else { return nil }
        let now = model.settingsSnapshot
        var to = now
        let what: String
        switch s {
        case .rayTracing where winmac: to.rayTracing = false; what = "when off"
        case .directDispatch: to.directDispatch = true; what = "when on"
        case .postFX: to.reducedPostFX = true; what = "when off"
        case .drawScale: to.drawScale = "0.5"; what = "at 50%"
        case .crowd: to.crowdDensity = "0.25"; what = "at 25%"
        case .traffic: to.trafficDensity = "0.25"; what = "at 25%"
        case .renderScale: to.renderScale = RenderScale.performance.rawValue; what = "at Performance"
        default: return nil
        }
        guard to != now else { return nil }
        let tuner = TuneModel(from: sessions.reports, winmac: winmac)
        guard tuner.knows(now, to) else { return "Not measured yet" }
        let gain = (tuner.gain(now, to) - 1) * 100
        return abs(gain) < 1 ? "Under 1% \(what)" : String(format: "%+.0f%% FPS %@", gain, what)
    }

    private struct Info {
        let label: String
        let about: String
        let applies: String
        let standard: String
    }

    private func info(_ item: SettingItem) -> Info? {
        switch item {
        case .launch(let s):
            return Info(label: s.label, about: s.about(winmac: winmac),
                        applies: winmac && [.frameCap, .frameGeneration].contains(s) ? "At once" : "Next launch",
                        standard: s.standard(winmac: winmac))
        case .game(let key):
            guard let option = store.options.first(where: { $0.key == key }) else { return nil }
            return Info(label: SettingsCatalog.labels[key] ?? option.label, about: option.about,
                        applies: option.applies, standard: option.gameDefault ?? "Game's own")
        }
    }

    // MARK: Rows

    private var results: [SettingItem] {
        let q = query.lowercased()
        let all = SettingsTab.allCases.flatMap { SettingsCatalog.groups($0).flatMap { $0.items } }
            + store.options.filter(\.untested).map { SettingItem.game($0.key) }
        return all.filter { item in
            guard available(item), let info = info(item) else { return false }
            return info.label.lowercased().contains(q) || info.about.lowercased().contains(q)
        }
    }

    @ViewBuilder
    private func group(_ group: SettingGroup) -> some View {
        let untested = GameOptionsStore.untestedCategories.contains(group.title)
        let items = untested
            ? store.options.filter { $0.untested && $0.category == group.title }.map { SettingItem.game($0.key) }
            : group.items.filter(available)
        if group.title == GameOptionsStore.untestedCategories.first {
            Section {
            } footer: {
                Label("Engine overrides below are read by the game but untested on Mac. Some do nothing, some can break the picture.",
                      systemImage: "flask")
                    .foregroundStyle(.secondary)
            }
        }
        if untested, !items.isEmpty {
            let changed = store.options.filter { $0.untested && $0.category == group.title && $0.value != "default" }.count
            Section(isExpanded: Binding(get: { expanded.contains(group.title) },
                                        set: { if $0 { expanded.insert(group.title) } else { expanded.remove(group.title) } })) {
                ForEach(items, id: \.self) { row($0) }
            } header: {
                HStack {
                    Text(group.title)
                    Spacer()
                    Text(changed > 0 ? "\(changed) changed" : "\(items.count)")
                        .foregroundStyle(changed > 0 ? Color.accentColor : Color.secondary)
                }
            }
        } else if !items.isEmpty {
            Section(group.title) {
                ForEach(items, id: \.self) { row($0) }
            }
        }
    }

    private func available(_ item: SettingItem) -> Bool {
        if item == .launch(.surfaceDetail), model.engine != .sake { return false }
        if case .launch(let s) = item { return !(winmac ? LaunchSetting.vodkaOnly : LaunchSetting.winmacOnly).contains(s) }
        guard case .game(let key) = item else { return true }
        return store.options.contains { $0.key == key }
            && SettingsCatalog.visible(key) { k in store.options.first { $0.key == k }?.value ?? "default" }
    }

    private func row(_ item: SettingItem) -> some View {
        let label = info(item)?.label ?? item.id
        return HStack {
            Text(label)
                .fontWeight(modified(item) ? .semibold : .regular)
                .foregroundStyle(focus == item ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            Spacer()
            control(item)
        }
        .contentShape(.rect)
        .onHover { if $0 { focus = item } }
        .simultaneousGesture(TapGesture().onEnded { focus = item })
    }

    private func modified(_ item: SettingItem) -> Bool {
        guard case .game(let key) = item else { return false }
        return store.options.first { $0.key == key }?.value != "default"
    }

    @ViewBuilder
    private func control(_ item: SettingItem) -> some View {
        switch item {
        case .launch(let s): launchControl(s)
        case .game(let key):
            if let option = store.options.first(where: { $0.key == key }) {
                gameControl(option)
            }
        }
    }

    private func gameControl(_ option: GameOption) -> some View {
        let index = option.values.firstIndex(of: option.value) ?? 0
        let labels = option.values.map { $0 == "default" ? "Default" : GameSettingsView.display($0) }
        return ValueStepper(labels: labels, index: index) { store.set(option.key, to: option.values[$0]) }
            .disabled(locked)
    }

    static func display(_ value: String) -> String {
        value.prefix(1).uppercased() + value.dropFirst()
    }

    @ViewBuilder
    private func launchControl(_ s: LaunchSetting) -> some View {
        switch s {
        case .upscaler: stepper(FSR4Mode.allCases, \.fsr4) { $0.label }
        case .renderScale: stepper(winmac ? [.performance, .balanced, .quality] : RenderScale.allCases, \.renderScale) { $0.label }
        case .frameCap: stepper([20, 25, 30, 35, 40, 45, 50, 55, 60, 72, 90, 120], \.frameCap) { "\($0) FPS" }
        case .vsync: toggle(\.vsync)
        case .frameGeneration: stepper(winmac ? [.off, .x2] : FrameGeneration.allCases, \.frameGeneration) { $0.label }
        case .rayTracing: toggle(\.rayTracing)
        case .surfaceDetail: stepper(SurfaceDetail.allCases, \.surfaceDetail) { $0.label }
        case .textureDetail: stepper(TextureDetailOption.allCases, \.textureDetail) { $0.label }
        case .textureMemory:
            stepper(["", "1024", "2048", "4096"], \.textureMemory) { $0.isEmpty ? "Auto" : "\((Int($0) ?? 0) / 1024) GB" }
        case .drawScale: stepper(DrawScaleOption.allCases, \.drawScale) { $0.label }
        case .crowd: stepper(DensityOption.allCases, \.crowdDensity) { $0.label }
        case .traffic: stepper(DensityOption.allCases, \.trafficDensity) { $0.label }
        case .postFX:
            Toggle("", isOn: Binding(get: { !model.reducedPostFX }, set: { model.setOption(\.reducedPostFX, !$0) }))
                .labelsHidden()
                .toggleStyle(.switch)
        case .output: stepper(winmac ? OutputSize.allCases : OutputSize.vodka, \.output) { $0.label }
        case .fullscreen: toggle(\.fullscreen)
        case .overlay: toggle(\.perfOverlay)
        case .metalHUD: toggle(\.metalHUD)
        case .controllers: toggle(\.sdlController)
        case .stereo: toggle(\.stereoAudio)
        case .lightTileFix: toggle(\.lightTileFix)
        case .nativeHalf: toggle(\.nativeHalf)
        case .metalAPI: stepper(GraphicsAPI.allCases, \.graphicsAPI) { $0 == .metal4 ? "Metal 4" : "Metal 3" }
        case .prewarm: toggle(\.prewarm)
        case .gameMode: toggle(\.gameMode)
        case .keepAwake: toggle(\.keepAwake)
        case .sceneryFix: toggle(\.sceneryFix)
        case .wires: toggle(\.wireOverlay)
        case .smoothMemory: toggle(\.smoothMemory)
        case .reap: toggle(\.backgroundReap)
        case .directDispatch: toggle(\.directDispatch)
        case .asyncCompute: toggle(\.asyncCompute)
        case .submitAhead: toggle(\.submitAhead)
        case .threadQoS: toggle(\.threadQoS)
        case .framePriority: toggle(\.framePriority)
        case .workers: stepper(["", "low", "medium", "high", "max"], \.pipelineWorkers) { $0.isEmpty ? "Auto" : $0.capitalized }
        case .skipLate: toggle(\.skipLateGeometry)
        case .streamed: toggle(\.streamedTextures)
        }
    }

    private func stepper<T: Hashable>(_ items: [T], _ keyPath: ReferenceWritableKeyPath<LauncherModel, T>,
                                      label: (T) -> String) -> some View {
        ValueStepper(labels: items.map(label), index: items.firstIndex(of: model[keyPath: keyPath]) ?? 0) {
            model.setOption(keyPath, items[$0])
        }
    }

    private func toggle(_ keyPath: ReferenceWritableKeyPath<LauncherModel, Bool>) -> some View {
        Toggle("", isOn: Binding(get: { model[keyPath: keyPath] }, set: { model.setOption(keyPath, $0) }))
            .labelsHidden()
            .toggleStyle(.switch)
    }
}
