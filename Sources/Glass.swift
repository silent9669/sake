import SwiftUI
import Charts

// MARK: - Shared glass pieces

/// Night sky with a low sun, from the app icon. Static: nothing animates while a game shares the GPU.
struct AmbientBackground: View {
    var strength: Double = 1
    @Environment(\.colorScheme) private var scheme

    private static let night: [Color] = [
        Color(red: 0.05, green: 0.07, blue: 0.16), Color(red: 0.09, green: 0.10, blue: 0.23), Color(red: 0.13, green: 0.09, blue: 0.29),
        Color(red: 0.06, green: 0.10, blue: 0.21), Color(red: 0.17, green: 0.12, blue: 0.30), Color(red: 0.29, green: 0.13, blue: 0.27),
        Color(red: 0.04, green: 0.07, blue: 0.14), Color(red: 0.23, green: 0.12, blue: 0.21), Color(red: 0.64, green: 0.28, blue: 0.16),
    ]
    private static let day: [Color] = [
        Color(red: 0.93, green: 0.94, blue: 0.98), Color(red: 0.92, green: 0.92, blue: 0.98), Color(red: 0.94, green: 0.91, blue: 0.97),
        Color(red: 0.92, green: 0.94, blue: 0.98), Color(red: 0.94, green: 0.91, blue: 0.97), Color(red: 0.98, green: 0.91, blue: 0.92),
        Color(red: 0.94, green: 0.95, blue: 0.98), Color(red: 0.98, green: 0.92, blue: 0.92), Color(red: 1.00, green: 0.84, blue: 0.74),
    ]

    var body: some View {
        MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.62, 0.42], [1, 0.5],
            [0, 1], [0.45, 1], [1, 1],
        ], colors: scheme == .dark ? Self.night : Self.day)
        .opacity(strength)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 28, tint: Color? = nil) -> some View {
        padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(tint.map { Glass.regular.tint($0) } ?? .regular, in: .rect(cornerRadius: cornerRadius))
    }

    /// Grouped forms over the ambient backdrop, which also reaches under the floating sidebar.
    func ambientForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background { AmbientBackground(strength: 0.55).backgroundExtensionEffect() }
    }
}

/// Two grouped forms side by side over the ambient backdrop, so settings fit on one screen.
struct TwoColumnForm<Left: View, Right: View>: View {
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Form { left }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            Form { right }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: 1280)
        .frame(maxWidth: .infinity)
        .background { AmbientBackground(strength: 0.55).backgroundExtensionEffect() }
    }
}

struct PanelHeader<Trailing: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .font(.headline)
                .symbolRenderingMode(.hierarchical)
            Spacer()
            trailing
        }
    }
}

extension PanelHeader where Trailing == EmptyView {
    init(_ title: String, symbol: String) {
        self.init(title: title, symbol: symbol) { EmptyView() }
    }
}

func fpsColor(_ fps: Double, goal: Int) -> Color {
    if fps >= Double(goal) * 0.95 { return .green }
    return fps >= Double(goal) * 0.75 ? .yellow : .orange
}

struct FPSRing: View {
    let value: Double
    let goal: Int
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(value / Double(goal), 0), 1))
                .stroke(fpsColor(value, goal: goal).gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -2) {
                Text(value > 0 ? "\(Int(value.rounded()))" : "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("of \(goal) FPS")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.smooth, value: value)
    }
}

struct Chip: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.fill.tertiary, in: Capsule())
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 16))
    }
}

// MARK: - Home

struct HomeView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var sessions: SessionStore
    let issues: [ReadinessCheck]
    let scale: CGFloat
    let openSessions: () -> Void
    let openSetup: () -> Void

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 18) {
                VStack(spacing: 18) {
                    hero
                    if model.runningFromDiskImage { installBanner }
                    if !model.canPlay && !model.isRunning && !model.isBusy && !issues.isEmpty { setupBanner }
                    HStack(alignment: .top, spacing: 18) {
                        goalPanel
                        if model.isRunning {
                            LivePanel(stats: model.fps, goal: model.frameCap) { model.setHUDMode($0) }
                        } else {
                            SessionPanel(model: model, report: sessions.latest, analyzing: sessions.analyzing,
                                         openSessions: openSessions)
                        }
                    }
                    presets
                    thisMac
                }
                .padding(28)
                .frame(maxWidth: 1120)
            }
            .frame(maxWidth: .infinity)
        }
        .background { AmbientBackground().backgroundExtensionEffect() }
    }

    private var title: String {
        if model.isRunning { return "Playing" }
        if model.isBusy { return model.taskLabel.isEmpty ? "Working…" : model.taskLabel }
        return model.statusSummary
    }

    private var hero: some View {
        HStack(spacing: 22) {
            if let icon = appIconImage() {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 96 * scale, height: 96 * scale)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.system(size: 32 * scale, weight: .bold))
                    .contentTransition(.opacity)
                HStack(spacing: 8) {
                    Chip(text: model.output.label, symbol: "display")
                    Chip(text: model.renderResolution, symbol: "square.resize")
                    Chip(text: "\(model.frameCap) FPS", symbol: "speedometer")
                    if model.rayTracing { Chip(text: "Ray tracing", symbol: "light.beacon.max") }
                }
            }
            Spacer(minLength: 16)
            playButton
        }
        .glassPanel(cornerRadius: 34)
    }

    @ViewBuilder
    private var playButton: some View {
        if model.isRunning {
            Button { model.stop() } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.title2.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glass)
            .controlSize(.extraLarge)
        } else if model.isBusy {
            ProgressView().controlSize(.large)
        } else {
            Button { model.play() } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.title2.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .disabled(!model.canPlay)
            .help("Play (⌘↩)")
        }
    }

    private var installBanner: some View {
        HStack {
            Label("Sake is running from the disk image", systemImage: "arrow.down.app")
                .font(.headline)
            Spacer()
            Button("Install to Applications") { model.installToApplications() }
                .buttonStyle(.glassProminent)
        }
        .glassPanel(cornerRadius: 24)
    }

    private var setupBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Finish setup to play").font(.headline)
                Text(issues.map(\.title).joined(separator: ", "))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Open Setup", action: openSetup)
                .buttonStyle(.glass)
            Button("Run Auto Setup") { model.autoSetup() }
                .buttonStyle(.glassProminent)
                .disabled(!model.forkReady || !model.gameReady)
        }
        .glassPanel(cornerRadius: 24, tint: .orange.opacity(0.18))
    }

    private func option<T>(_ keyPath: ReferenceWritableKeyPath<LauncherModel, T>) -> Binding<T> {
        Binding(get: { model[keyPath: keyPath] }, set: { model.setOption(keyPath, $0) })
    }

    private func row<Content: View>(_ title: String, _ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Label(title, systemImage: symbol)
                .symbolRenderingMode(.hierarchical)
            Spacer()
            content()
        }
    }

    private var goalPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            PanelHeader("Frame-Rate Goal", symbol: "target")
            Picker("Goal", selection: option(\.frameCap)) {
                ForEach([20, 30, 40, 60], id: \.self) { Text("\($0) FPS").tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            Divider()
            row("Render scale", "square.resize") {
                Picker("Render scale", selection: option(\.renderScale)) {
                    ForEach(RenderScale.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            row("Upscaler", "wand.and.stars") {
                Picker("Upscaler", selection: option(\.fsr4)) {
                    ForEach(FSR4Mode.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            row("Ray tracing", "light.beacon.max") {
                Toggle("Ray tracing", isOn: option(\.rayTracing)).labelsHidden().toggleStyle(.switch)
            }
            row("FPS overlay", "gauge.with.needle") {
                Toggle("FPS overlay", isOn: option(\.perfOverlay)).labelsHidden().toggleStyle(.switch)
            }
        }
        .glassPanel()
    }

    private var thisMac: some View {
        let mac = MachineInfo.current
        return HStack(spacing: 14) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 26, weight: .medium))
                .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 8) {
                Text(mac.chip).font(.headline)
                HStack(spacing: 8) {
                    Chip(text: mac.gpuLabel, symbol: "cpu")
                    Chip(text: "\(mac.memoryGB) GB", symbol: "memorychip")
                    if let display = mac.display { Chip(text: display, symbol: "display") }
                }
            }
            Spacer()
            if model.preset == .recommended {
                Label("Using settings for this Mac", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button { withAnimation(.smooth) { model.preset = .recommended } } label: {
                    Label("Use Settings for This Mac", systemImage: "wand.and.sparkles")
                }
                .buttonStyle(.glassProminent)
                .help(Preset.recommended.summary)
                .disabled(model.isRunning)
            }
        }
        .glassPanel(cornerRadius: 24)
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Preset")
                .font(.headline)
                .padding(.leading, 6)
            HStack(spacing: 12) {
                ForEach(Preset.allCases) { p in
                    let selected = model.preset == p
                    Button { model.preset = p } label: {
                        VStack(spacing: 8) {
                            Image(systemName: p.symbol)
                                .font(.system(size: 22, weight: .semibold))
                                .symbolRenderingMode(.hierarchical)
                            Text(p.rawValue).font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 84)
                        .contentShape(.rect(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .glassEffect(selected ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                                 in: .rect(cornerRadius: 22))
                    .help(p.summary)
                }
            }
        }
    }
}

// MARK: - Last session and suggestions

struct SuggestionsBlock: View {
    @ObservedObject var model: LauncherModel
    let report: SessionReport

    var body: some View {
        let plan = model.plan(for: report)
        let steps = plan.steps
        VStack(alignment: .leading, spacing: 10) {
            if let note = plan.note {
                Label(note, systemImage: plan.undo ? "arrow.uturn.backward.circle" : "info.circle")
                    .foregroundStyle(plan.undo ? Color.orange : Color.secondary)
            }
            if !steps.isEmpty {
                Text(plan.reachable
                     ? "Suggested for \(model.frameCap) FPS, expect about \(Int(plan.expected.rounded()))"
                     : "\(model.frameCap) FPS is out of reach here. These get about \(Int(plan.expected.rounded()))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(steps) { step in
                    Label(step.title, systemImage: step.symbol)
                        .symbolRenderingMode(.hierarchical)
                }
                Button {
                    withAnimation(.smooth) { model.applyTuning(steps) }
                } label: {
                    Label(steps.count == 1 ? "Apply Change" : "Apply \(steps.count) Changes", systemImage: "wand.and.sparkles")
                }
                .buttonStyle(.glassProminent)
                .disabled(model.isRunning)
            }
            if let tune = model.lastTune {
                HStack {
                    Label("\(tune.automatic ? "Auto-tuned" : "Tuned") \(tune.date.formatted(.relative(presentation: .named)))",
                          systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .help(tune.steps.map(\.title).joined(separator: "\n"))
                    Spacer()
                    let undo = Button("Undo") { withAnimation(.smooth) { model.undoTuning() } }.disabled(model.isRunning)
                    if plan.undo { undo.buttonStyle(.glassProminent) } else { undo.buttonStyle(.glass) }
                }
            }
            Toggle("Tune automatically after each session", isOn: Binding(
                get: { model.autoTune }, set: { model.setOption(\.autoTune, $0, custom: false) }))
                .toggleStyle(.switch)
        }
    }
}

struct SessionPanel: View {
    @ObservedObject var model: LauncherModel
    let report: SessionReport?
    let analyzing: Bool
    let openSessions: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PanelHeader(title: "Last Session", symbol: "chart.xyaxis.line") {
                if analyzing { ProgressView().controlSize(.small) }
                if report != nil { Button("History", action: openSessions).buttonStyle(.glass) }
            }
            if let report {
                let goal = model.frameCap
                let bottleneck = report.bottleneck(goal: goal)
                HStack(spacing: 18) {
                    FPSRing(value: report.realFPS, goal: goal)
                        .frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 5) {
                        Label(bottleneck.title, systemImage: bottleneck.symbol)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(bottleneck == .onTarget ? Color.green : bottleneck == .notEnoughData ? Color.secondary : Color.orange)
                        Text(bottleneck.detail)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(report.date.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                Divider()
                SuggestionsBlock(model: model, report: report)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("Play a session and Sake reports how it ran, then tunes for your goal.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
            }
        }
        .glassPanel()
    }
}

// MARK: - Live

struct LivePanel: View {
    @ObservedObject var stats: FPSStats
    let goal: Int
    let onMode: (HUDMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PanelHeader(title: "Live", symbol: "dot.radiowaves.left.and.right") {
                Circle().fill(.red).frame(width: 8, height: 8)
            }
            HStack(spacing: 20) {
                FPSRing(value: stats.presentFPS, goal: goal)
                    .frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 10) {
                    stat(stats.frameMs > 0 ? String(format: "%.1f ms", stats.frameMs) : "—", "Frame time")
                    stat(stats.low1Percent > 0 ? String(format: "%.0f FPS", stats.low1Percent) : "—", "1% low")
                }
            }
            Chart(Array(stats.history.enumerated()), id: \.offset) { item in
                AreaMark(x: .value("Second", item.offset), y: .value("FPS", item.element))
                    .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Second", item.offset), y: .value("FPS", item.element))
                    .foregroundStyle(Color.accentColor)
                    .interpolationMethod(.catmullRom)
                RuleMark(y: .value("Goal", goal))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis(.hidden)
            .chartYScale(domain: 0...Double(max(goal + 10, Int(stats.history.max() ?? 0) + 5)))
            .frame(height: 90)
            Picker("Overlay", selection: Binding(get: { stats.mode }, set: onMode)) {
                ForEach(HUDMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("⌘O also cycles the overlay while playing.")
            if stats.gpuHang {
                Label("The GPU stopped responding.", systemImage: "exclamationmark.octagon.fill")
                    .foregroundStyle(.orange)
            }
        }
        .glassPanel()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Sessions

struct SessionsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var store: SessionStore
    @State private var selection: String?

    private var selected: SessionReport? {
        store.reports.first { $0.id == selection } ?? store.latest
    }

    var body: some View {
        Group {
            if store.reports.isEmpty {
                ContentUnavailableView {
                    Label(store.analyzing ? "Reading Sessions…" : "No Sessions Yet", systemImage: "chart.xyaxis.line")
                } description: {
                    Text("Each time you play, Sake reads the game's log and reports how it ran.")
                }
            } else {
                GlassEffectContainer(spacing: 18) {
                    HStack(alignment: .top, spacing: 18) {
                        ScrollView {
                            VStack(spacing: 12) {
                                trend
                                ForEach(store.reports) { row($0) }
                            }
                            .padding(.vertical, 24)
                        }
                        .scrollIndicators(.never)
                        .frame(width: 330)
                        ScrollView {
                            if let selected {
                                SessionDetail(model: model, report: selected, isLatest: selected.id == store.latest?.id)
                                    .padding(.vertical, 24)
                            }
                        }
                        .scrollIndicators(.never)
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: 1280)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .background { AmbientBackground().backgroundExtensionEffect() }
    }

    private var trend: some View {
        let recent = Array(store.reports.prefix(12).reversed())
        return VStack(alignment: .leading, spacing: 14) {
            PanelHeader("FPS by Session", symbol: "chart.bar.xaxis")
            Chart {
                ForEach(recent) { r in
                    BarMark(x: .value("Session", r.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())),
                            y: .value("FPS", r.realFPS), width: .ratio(0.55))
                        .foregroundStyle(fpsColor(r.realFPS, goal: model.frameCap).gradient)
                        .cornerRadius(6)
                        .opacity(r.id == selected?.id ? 1 : 0.65)
                }
                RuleMark(y: .value("Goal", model.frameCap))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis(.hidden)
            .frame(height: 110)
        }
        .glassPanel()
    }

    private func row(_ r: SessionReport) -> some View {
        let isSelected = r.id == selected?.id
        let bottleneck = r.bottleneck(goal: r.settings?.frameCap ?? model.frameCap)
        return Button { withAnimation(.smooth) { selection = r.id } } label: {
            HStack(spacing: 12) {
                Image(systemName: bottleneck.symbol)
                    .font(.title3)
                    .foregroundStyle(bottleneck == .onTarget ? Color.green : bottleneck == .notEnoughData ? Color.secondary : Color.orange)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                    Text("\(Int(r.minutes.rounded())) min, \(bottleneck.title.lowercased())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(r.realFPS > 0 ? "\(Int(r.realFPS.rounded()))" : "—")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .padding(14)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .glassEffect(isSelected ? .regular.tint(.accentColor.opacity(0.35)).interactive() : .regular.interactive(),
                     in: .rect(cornerRadius: 20))
        .contextMenu {
            Button("Remove from History", role: .destructive) { store.remove(r) }
        }
    }
}

struct SessionDetail: View {
    @ObservedObject var model: LauncherModel
    let report: SessionReport
    let isLatest: Bool

    private var goal: Int { report.settings?.frameCap ?? model.frameCap }

    var body: some View {
        let bottleneck = report.bottleneck(goal: goal)
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text(report.date.formatted(date: .complete, time: .shortened))
                    .font(.title2.weight(.bold))
                Spacer()
                Label(bottleneck.title, systemImage: bottleneck.symbol)
                    .font(.headline)
                    .foregroundStyle(bottleneck == .onTarget ? Color.green : bottleneck == .notEnoughData ? Color.secondary : Color.orange)
            }
            Text(bottleneck.detail).foregroundStyle(.secondary)

            if !report.samples.isEmpty {
                Chart {
                    ForEach(report.samples, id: \.self) { s in
                        AreaMark(x: .value("Minute", s.minute), y: .value("FPS", s.fps))
                            .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Minute", s.minute), y: .value("FPS", s.fps))
                            .foregroundStyle(Color.accentColor)
                            .interpolationMethod(.monotone)
                    }
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartXAxisLabel("Minutes")
                .chartYAxisLabel("FPS")
                .frame(height: 170)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                MetricTile(title: "Gameplay FPS", value: report.frameGeneration
                    ? String(format: "%.1f (%.0f shown)", report.realFPS, report.fps) : String(format: "%.1f", report.fps),
                    symbol: "speedometer")
                MetricTile(title: "1% low", value: String(format: "%.0f", report.low), symbol: "arrow.down.to.line")
                MetricTile(title: "Stutters", value: "\(report.stutters)", symbol: "waveform.path.ecg")
                MetricTile(title: "Worst hitch", value: String(format: "%.0f ms", report.worstHitchMs), symbol: "exclamationmark.triangle")
                MetricTile(title: "GPU busy", value: report.frameMs > 0 ? String(format: "%.0f of %.0f ms", report.gpuBusyMs, report.frameMs) : "—", symbol: "cpu")
                MetricTile(title: "Submit wait", value: String(format: "%.1f ms", report.submitWaitMs), symbol: "arrow.triangle.branch")
                MetricTile(title: "Draws a frame", value: String(format: "%.0f", report.draws), symbol: "square.stack.3d.up")
                MetricTile(title: "Memory free", value: report.minHeadroomMB.map { String(format: "%.0f GB", $0 / 1024) } ?? "—", symbol: "memorychip")
            }

            HStack(spacing: 8) {
                if let s = report.settings {
                    Chip(text: OutputSize(rawValue: s.output)?.label ?? s.output, symbol: "display")
                    Chip(text: RenderScale(rawValue: s.renderScale)?.label ?? "Auto", symbol: "square.resize")
                    Chip(text: s.rayTracing ? "Ray tracing" : "No ray tracing", symbol: "light.beacon.max")
                    Chip(text: s.graphicsAPI, symbol: "cpu")
                } else {
                    Chip(text: report.metal4 == true ? "Metal 4" : "Metal 3", symbol: "cpu")
                    Text("Older session: launch settings not recorded.").font(.caption).foregroundStyle(.secondary)
                }
                if report.frameGeneration { Chip(text: "Frame generation", symbol: "rectangle.stack") }
                if report.crashed { Chip(text: "Crashed", symbol: "xmark.octagon") }
            }

            if isLatest {
                Divider()
                SuggestionsBlock(model: model, report: report)
            }
        }
        .glassPanel()
    }
}
