import SwiftUI

// MARK: - Catalog

/// The settings page, organized like VODKA 0.8's F10 menu: a few tabs, short groups, one help panel.
enum SettingsTab: String, CaseIterable, Identifiable {
    case graphics = "Graphics"
    case display = "Display"
    case controls = "Controls"
    case advanced = "Advanced"

    var id: String { rawValue }
}

/// Options Sake passes at launch, next to the game's own options from settings.ini.
enum LaunchSetting: String {
    case upscaler, renderScale, frameCap, vsync, frameGeneration
    case rayTracing, textureDetail, textureMemory, drawScale, crowd, traffic, postFX
    case output, fullscreen, overlay, metalHUD, controllers, stereo, lightTileFix, nativeHalf

    var label: String {
        switch self {
        case .upscaler: return "Upscaler"
        case .renderScale: return "Render scale"
        case .frameCap: return "Frame rate limit"
        case .vsync: return "VSync"
        case .frameGeneration: return "Frame generation"
        case .rayTracing: return "Ray tracing"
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
        }
    }

    var about: String {
        switch self {
        case .upscaler: return "MetalFX rebuilds a sharp picture from fewer pixels. FSR 4 needs its hook installed."
        case .renderScale: return "How many pixels the game draws before upscaling. Lower is faster when the GPU is the limit, and softer."
        case .frameCap: return "A steady lower limit feels smoother than a higher rate that keeps dropping."
        case .vsync: return "Waits for the display before showing a frame, so the picture does not tear."
        case .frameGeneration: return "Adds generated frames between real ones. It has caused GPU hangs on this runtime, so leave it off."
        case .rayTracing: return "Ray-traced lighting and reflections. The largest single GPU cost on Mac, but keep it on: with it off the game skips its lighting passes and the picture goes dark."
        case .textureDetail: return "Each step down halves the resolution of streamed textures."
        case .textureMemory: return "Keeps more sharp texture levels in memory. Costs memory, not GPU time."
        case .drawScale: return "How far away objects and grass keep their detail. Fewer draws help when the GPU is busy."
        case .crowd: return "Fewer pedestrians take load off the CPU and GPU in busy areas."
        case .traffic: return "Fewer moving and parked vehicles take load off the CPU and GPU in busy areas."
        case .postFX: return "Blur outside the camera's focus, mostly in cutscenes, and shimmer above hot surfaces."
        case .output: return "The size of the game window. Higher sizes cost FPS."
        case .fullscreen: return "Starts borderless fullscreen. Option-Return switches while you play."
        case .overlay: return "Sake's FPS overlay. ⌘O cycles Details, Compact and Hide while you play."
        case .metalHUD: return "Apple's own overlay with GPU time, at the top right of the game."
        case .controllers: return "Off, a DualSense uses the native reader: rumble, adaptive triggers and light bar, plus haptics over USB. On reads it through SDL instead, without those effects. Other controllers always work."
        case .stereo: return "Mixes surround sound down to two channels."
        case .lightTileFix: return "Draws light tiles more carefully so lights do not drop out in squares. Costs some GPU time."
        case .nativeHalf: return "Runs the game's half-precision shader math natively; Apple GPUs do it twice as fast. The next launch rebuilds the shader cache (a few minutes). Skin, reflections or particles can look slightly different."
        }
    }

    var standard: String {
        switch self {
        case .upscaler: return "MetalFX"
        case .renderScale: return "Auto"
        case .frameCap: return "30 FPS"
        case .vsync, .rayTracing, .overlay, .postFX: return "On"
        case .frameGeneration, .fullscreen, .metalHUD, .controllers, .stereo, .lightTileFix, .nativeHalf: return "Off"
        case .textureDetail, .textureMemory, .drawScale, .crowd, .traffic: return "Default"
        case .output: return "1080p"
        }
    }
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
        case .graphics:
            return [
                SettingGroup(title: "Image quality", items: [.launch(.upscaler), .launch(.renderScale), .game("upscaler_sharpening")]),
                SettingGroup(title: "Smoothness", items: [.launch(.frameCap), .launch(.vsync), .launch(.frameGeneration)]),
                SettingGroup(title: "Detail", items: [.launch(.rayTracing), .launch(.textureDetail), .launch(.textureMemory),
                                                      .launch(.drawScale), .launch(.crowd), .launch(.traffic)]),
                SettingGroup(title: "Effects", items: [.game("motion_blur"), .launch(.postFX), .game("vignette"),
                                                       .game("aim_vignette"), .game("dark_edges"), .game("rain_fix")]),
            ]
        case .display:
            return [
                SettingGroup(title: "Screen", items: [.launch(.output), .launch(.fullscreen)]),
                SettingGroup(title: "Brightness and HDR", items: ["gamma", "hdr", "hdr_peak_brightness", "hdr_brightness",
                                                                  "hdr_black_level", "hdr_paper_white"].map(SettingItem.game)),
                SettingGroup(title: "Camera", items: [.game("first_person"), .game("first_person_fov")]),
                SettingGroup(title: "Overlays", items: [.launch(.overlay), .launch(.metalHUD), .game("perf_alerts")]),
            ]
        case .controls:
            return [
                SettingGroup(title: "Controller", items: ["left_stick_sensitivity", "left_stick_curve", "right_stick_sensitivity",
                                                          "right_stick_curve"].map(SettingItem.game) + [.launch(.controllers)]),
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

/// ‹ value › with a dot for each choice, like the game's menu.
struct ValueStepper: View {
    let labels: [String]
    let index: Int
    let set: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", to: index - 1)
            VStack(spacing: 2) {
                Text(labels[index])
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                if labels.count <= 9 {
                    HStack(spacing: 3) {
                        ForEach(labels.indices, id: \.self) { i in
                            Capsule()
                                .fill(i == index ? Color.accentColor : Color.secondary.opacity(0.35))
                                .frame(width: i == index ? 12 : 5, height: 3)
                        }
                    }
                } else {
                    ProgressView(value: Double(index), total: Double(labels.count - 1))
                        .progressViewStyle(.linear)
                        .frame(width: 70)
                        .controlSize(.mini)
                }
            }
            .frame(width: 128)
            arrow("chevron.right", to: index + 1)
        }
        .padding(.vertical, 1)
        .background(.fill.tertiary, in: .rect(cornerRadius: 9))
        .animation(.smooth(duration: 0.2), value: index)
    }

    private func arrow(_ symbol: String, to target: Int) -> some View {
        Button { set(target) } label: {
            Image(systemName: symbol)
                .font(.callout.weight(.semibold))
                .frame(width: 28, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(labels.indices.contains(target) ? Color.primary : Color.secondary.opacity(0.3))
        .disabled(!labels.indices.contains(target))
    }
}

// MARK: - Page

struct GameSettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var store: GameOptionsStore
    @ObservedObject var sessions: SessionStore
    @State private var tab: SettingsTab = .graphics
    @State private var focus: SettingItem?
    @State private var query = ""
    @State private var expanded: Set<String> = []

    private var locked: Bool { model.isRunning }

    var body: some View {
        VStack(spacing: 16) {
            Picker("Tab", selection: $tab) {
                ForEach(SettingsTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .frame(maxWidth: 520)
            headline
            HStack(alignment: .top, spacing: 18) {
                Form {
                    if query.isEmpty {
                        ForEach(SettingsCatalog.groups(tab)) { group($0) }
                    } else {
                        Section("Results") { ForEach(results, id: \.self) { row($0) } }
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                VStack(spacing: 14) {
                    stats
                    help
                    Spacer(minLength: 0)
                }
                .frame(width: 330)
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .frame(maxWidth: 1240)
        .frame(maxWidth: .infinity)
        .background { AmbientBackground(strength: 0.55).backgroundExtensionEffect() }
        .searchable(text: $query, placement: .toolbar, prompt: "Search settings")
        .onAppear { store.load() }
        .onChange(of: tab) { focus = nil }
    }

    // MARK: Header

    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let report = sessions.latest {
                let bottleneck = report.bottleneck(goal: model.frameCap)
                Label(bottleneck.title, systemImage: bottleneck.symbol)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(bottleneck == .onTarget ? Color.green : bottleneck == .notEnoughData ? Color.primary : Color.orange)
                Text(advice(report, bottleneck))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Label("No session yet", systemImage: "chart.xyaxis.line")
                    .font(.title2.weight(.bold))
                Text("Play once and Sake shows what limits your FPS here.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func advice(_ report: SessionReport, _ bottleneck: Bottleneck) -> String {
        let plan = model.plan(for: report)
        let steps = plan.steps.map { $0.title.prefix(1).lowercased() + $0.title.dropFirst() }
        let busy = report.frameMs > 0 && bottleneck == .gpu
            ? String(format: "GPU busy %.0f of %.0f ms a frame. ", report.gpuBusyMs, report.frameMs) : ""
        guard let first = steps.first else {
            if let note = plan.note { return busy + note }
            return busy.isEmpty ? bottleneck.detail : busy
        }
        return busy + "Next: " + first + (steps.count > 1 ? ", then " + steps.dropFirst().joined(separator: ", then ") : "")
            + ", about \(Int(plan.expected.rounded())) FPS."
    }

    // MARK: Right column

    private var stats: some View {
        let report = sessions.latest
        let total = Double(MachineInfo.current.memoryGB)
        let free = (report?.minHeadroomMB ?? 0) / 1024
        let live = model.isRunning && model.fps.presentFPS > 0
        let fps = live ? model.fps.presentFPS : report?.realFPS ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(live ? "Now" : "Last session")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(fps > 0 ? "\(Int(fps.rounded()))" : "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("FPS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if report?.minHeadroomMB != nil, total > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Memory in use")
                        Spacer()
                        Text(String(format: "%.0f / %.0f GB", max(total - free, 0), total))
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    ProgressView(value: max(total - free, 0), total: total)
                        .tint(free < 4 ? .orange : .accentColor)
                }
            }
        }
        .glassPanel(cornerRadius: 22)
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = focus, let info = info(item) {
                Text(info.label)
                    .font(.title3.weight(.semibold))
                Text(info.about.isEmpty ? "No description." : info.about)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                LabeledContent("Applies", value: info.applies)
                LabeledContent("Default", value: info.standard)
                if case .game(let key) = item, store.options.first(where: { $0.key == key })?.value != "default" {
                    Button("Reset to Default", systemImage: "arrow.counterclockwise") { store.set(key, to: "default") }
                        .buttonStyle(.glass)
                        .disabled(locked)
                }
            } else {
                Label("Point at a setting to see what it does.", systemImage: "hand.point.up.left")
                    .foregroundStyle(.secondary)
            }
            if locked {
                Label("The game's own options are locked while it runs. Press ⌘, in game.", systemImage: "lock")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout)
        .glassPanel(cornerRadius: 22)
        .animation(.smooth(duration: 0.15), value: focus)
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
            return Info(label: s.label, about: s.about, applies: "Next launch", standard: s.standard)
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
            guard let info = info(item) else { return false }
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
        guard case .game(let key) = item else { return true }
        return store.options.contains { $0.key == key }
            && SettingsCatalog.visible(key) { k in store.options.first { $0.key == k }?.value ?? "default" }
    }

    private func row(_ item: SettingItem) -> some View {
        let label = info(item)?.label ?? item.id
        return HStack {
            Text(label)
                .fontWeight(modified(item) ? .semibold : .regular)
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
        case .renderScale: stepper(RenderScale.allCases, \.renderScale) { $0.label }
        case .frameCap: stepper([20, 30, 40, 60], \.frameCap) { "\($0) FPS" }
        case .vsync: toggle(\.vsync)
        case .frameGeneration: stepper(FrameGeneration.allCases, \.frameGeneration) { $0.label }
        case .rayTracing: toggle(\.rayTracing)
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
        case .output: stepper(OutputSize.allCases, \.output) { $0.label }
        case .fullscreen: toggle(\.fullscreen)
        case .overlay: toggle(\.perfOverlay)
        case .metalHUD: toggle(\.metalHUD)
        case .controllers: toggle(\.sdlController)
        case .stereo: toggle(\.stereoAudio)
        case .lightTileFix: toggle(\.lightTileFix)
        case .nativeHalf: toggle(\.nativeHalf)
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
