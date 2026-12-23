import SwiftUI
import Charts

// MARK: - Shared glass pieces

/// The splash picture from the game's own folder, with the player's own pictures after it.
@MainActor
final class SplashArt: ObservableObject {
    /// One view of a picture: the point it closes in on, and how far.
    struct Slide: Identifiable {
        let id: Int
        let image: NSImage
        let focus: UnitPoint
        let zoom: CGFloat
    }

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sake/Splash")

    @Published private(set) var slides: [Slide] = []
    /// Blurred once, for the pages with text on them.
    @Published private(set) var soft: NSImage?

    /// The splash is a collage: whole first, then its scenes one after the other.
    private nonisolated static let scenes: [(x: CGFloat, y: CGFloat, zoom: CGFloat)] = [
        (0.5, 0.5, 1), (0.22, 0.12, 1.75), (0.8, 0.1, 1.8), (0.14, 0.95, 1.8), (1, 0.2, 1.8), (0.78, 0.95, 1.8), (0, 0.1, 1.8),
    ]

    func load(for exe: URL?) {
        let own = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["png", "jpg", "jpeg", "heic", "webp"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let splash = exe.flatMap(GameIcon.splash)
        guard let first = splash ?? own.first else { return }
        Task.detached(priority: .userInitiated) {
            var made: [Slide] = []
            if let splash, let image = NSImage(contentsOf: splash) {
                made = Self.scenes.enumerated().map {
                    Slide(id: $0.offset, image: image, focus: UnitPoint(x: $0.element.x, y: $0.element.y), zoom: $0.element.zoom)
                }
            }
            for url in own {
                if let image = NSImage(contentsOf: url) { made.append(Slide(id: made.count, image: image, focus: .center, zoom: 1)) }
            }
            var soft: NSImage?
            if let image = CIImage(contentsOf: first) {
                let small = image.transformed(by: .init(scaleX: 0.5, y: 0.5))
                let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 28).cropped(to: small.extent)
                soft = CIContext().createCGImage(blurred, from: blurred.extent).map { NSImage(cgImage: $0, size: blurred.extent.size) }
            }
            await MainActor.run { [made, soft] in (self.slides, self.soft) = (made, soft) }
        }
    }
}

/// Home shows the art, a new view every five seconds; other pages a still, blurred one. Nothing moves while the
/// game runs (it needs the GPU) or with Reduce Motion on.
struct SplashBackground: View {
    @ObservedObject var art: SplashArt
    let clear: Bool
    let playing: Bool
    @State private var index = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var moving: Bool { clear && !playing && !reduceMotion && art.slides.count > 1 }

    var body: some View {
        let shade = scheme == .dark ? Color.black : Color.white
        ZStack {
            shade
            GeometryReader { geo in
                ZStack {
                    if clear {
                        if art.slides.indices.contains(index) {
                            SplashSlide(slide: art.slides[index], size: geo.size, moving: moving)
                                .id(index)
                                .transition(.opacity)
                        }
                    } else if let soft = art.soft {
                        Image(nsImage: soft).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                    }
                }
            }
            if clear {
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .init(x: 0.5, y: 0.55), endPoint: .bottom)
            } else {
                shade.opacity(scheme == .dark ? 0.66 : 0.7)
            }
        }
        .task(id: moving) {
            while moving, (try? await Task.sleep(for: .seconds(5))) != nil {
                withAnimation(.easeInOut(duration: 1.2)) { index = (index + 1) % art.slides.count }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: clear)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct SplashSlide: View {
    let slide: SplashArt.Slide
    let size: CGSize
    let moving: Bool
    @State private var drift = false

    var body: some View {
        Image(nsImage: slide.image)
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .scaleEffect(slide.zoom * (drift ? 1.07 : 1), anchor: slide.focus)
            .clipped()
            .onChange(of: moving, initial: true) {
                guard moving else { return }
                withAnimation(.linear(duration: 6.5)) { drift = true }
            }
    }
}

/// Secondary buttons on a glass panel: light text on a quiet capsule that brightens under the pointer.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(.primary.opacity(configuration.isPressed ? 0.26 : hovering && enabled ? 0.19 : 0.12), in: .capsule)
            .contentShape(.capsule)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering)
    }
}

extension View {
    /// A floating control: 52 points high, glass that answers the pointer.
    func glassCapsule() -> some View {
        padding(.horizontal, 18)
            .frame(height: 52)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    func glassPanel(cornerRadius: CGFloat = 28, tint: Color? = nil) -> some View {
        padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(tint.map { Glass.regular.tint($0) } ?? .regular, in: .rect(cornerRadius: cornerRadius))
    }
}

/// A name on the left, its value on the right (`LabeledContent` only does this inside a form).
struct FactRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PanelHeader<Trailing: View>: View {
    let title: String
    var symbol = ""
    var engine: Engine?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Label {
                Text(title)
            } icon: {
                if let engine { EngineIcon(engine: engine, size: 20) } else { Image(systemName: symbol) }
            }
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

/// The splash art with one glass bar at the bottom: how it ran, what it aims for, Play.
struct HomeView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var sessions: SessionStore
    let issues: [ReadinessCheck]
    let scale: CGFloat
    let openSessions: () -> Void
    let openSetup: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    if model.runningFromDiskImage { installBanner }
                    if !model.canPlay && !model.isRunning && !model.isBusy && !issues.isEmpty { setupBanner }
                    if model.isRunning {
                        LivePanel(stats: model.fps, goal: model.frameCap) { model.setHUDMode($0) }
                            .frame(width: 380)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text(title)
                        .font(.system(size: 34 * scale, weight: .bold))
                        .shadow(color: .black.opacity(0.55), radius: 12, y: 2)
                        .contentTransition(.opacity)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    controls
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
        .frame(maxWidth: 1240)
        .frame(maxWidth: .infinity)
    }

    private var title: String {
        if model.isRunning { return "Playing" }
        if model.isBusy { return model.taskLabel.isEmpty ? "Working…" : model.taskLabel }
        return model.statusSummary
    }

    /// Each control floats over the art as its own piece of glass: glass on a glass panel goes flat.
    private var controls: some View {
        HStack(spacing: 12) {
            if !model.isRunning, let report = sessions.reports.first(where: { $0.gameplaySeconds >= 45 }) {
                Button(action: openSessions) {
                    HStack(spacing: 10) {
                        Text("\(Int(report.realFPS.rounded()))")
                            .font(.system(size: 22 * scale, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(fpsColor(report.fps, goal: model.frameCap))
                        Text("FPS last time")
                    }
                    .glassCapsule()
                }
                .help("Open Sessions")
            }
            Menu {
                Picker("Preset", selection: $model.preset) {
                    ForEach(Preset.choices(winmac: model.engine.isWinMac)) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
            } label: { menuLabel(model.preset.rawValue, model.preset.symbol) }
                .disabled(model.isRunning)
            Menu {
                Picker("Frame-rate limit", selection: option(\.frameCap)) {
                    ForEach([20, 25, 30, 35, 40, 45, 60], id: \.self) { Text("\($0) FPS").tag($0) }
                }
                .pickerStyle(.inline)
            } label: { menuLabel("\(model.frameCap) FPS", "speedometer") }
            if model.engine.isWinMac { switchButton("Ray tracing", "light.beacon.max", \.rayTracing).disabled(model.isRunning) }
            switchButton("FPS overlay", "gauge.with.needle", \.perfOverlay).disabled(model.isRunning)
            Spacer(minLength: 12)
            playButton
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .font(.system(size: 14 * scale, weight: .semibold))
    }

    private func menuLabel(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text).lineLimit(1).fixedSize()
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold)).opacity(0.6)
        }
        .glassCapsule()
    }

    private func switchButton(_ title: String, _ symbol: String, _ keyPath: ReferenceWritableKeyPath<LauncherModel, Bool>) -> some View {
        let on = model[keyPath: keyPath]
        return Button { withAnimation(.smooth) { model.setOption(keyPath, !on) } } label: {
            Label(title, systemImage: symbol)
                .symbolVariant(on ? .fill : .none)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 18)
                .frame(height: 52)
                .contentShape(.capsule)
                .glassEffect(on ? .regular.tint(.accentColor.opacity(0.7)).interactive() : .regular.interactive(), in: .capsule)
        }
        .help("\(title): \(on ? "on" : "off")")
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    private func option<T>(_ keyPath: ReferenceWritableKeyPath<LauncherModel, T>) -> Binding<T> {
        Binding(get: { model[keyPath: keyPath] }, set: { model.setOption(keyPath, $0) })
    }

    @ViewBuilder
    private var playButton: some View {
        if model.isBusy {
            ProgressView().controlSize(.regular).glassCapsule()
        } else {
            let running = model.isRunning, ready = running || model.canPlay
            Button { running ? model.stop() : model.play() } label: {
                Label(running ? "Stop" : "Play", systemImage: running ? "stop.fill" : "play.fill")
                    .font(.system(size: 20 * scale, weight: .bold))
                    .frame(width: 190, height: 60)
                    .contentShape(.capsule)
                    .glassEffect(running || !ready ? .regular.interactive() : .regular.tint(.accentColor).interactive(), in: .capsule)
            }
            .disabled(!ready)
            .opacity(ready ? 1 : 0.6)
        }
    }

    private var installBanner: some View {
        HStack {
            Label("Sake is running from the disk image", systemImage: "arrow.down.app")
                .font(.headline)
            Spacer()
            Button("Install to Applications") { model.installToApplications() }
                .buttonStyle(.borderedProminent)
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
                .buttonStyle(QuietButtonStyle())
            Button("Run Auto Setup") { model.autoSetup() }
                .buttonStyle(.borderedProminent)
                .disabled(!model.forkReady || !model.gameReady)
        }
        .glassPanel(cornerRadius: 24, tint: .orange.opacity(0.18))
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
                .buttonStyle(.borderedProminent)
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
                    if plan.undo { undo.buttonStyle(.borderedProminent) } else { undo.buttonStyle(QuietButtonStyle()) }
                }
            }
            Toggle("Tune automatically after each session", isOn: Binding(
                get: { model.autoTune }, set: { model.setOption(\.autoTune, $0, custom: false) }))
                .toggleStyle(.switch)
        }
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
        store.reports.first { $0.id == selection } ?? store.reports.first { $0.gameplaySeconds >= 45 } ?? store.latest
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
                    .help(bottleneck.detail)
            }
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
                if !report.winmac {
                    MetricTile(title: "Submit wait", value: String(format: "%.1f ms", report.submitWaitMs), symbol: "arrow.triangle.branch")
                }
                if report.draws > 0 {
                    MetricTile(title: "Draws a frame", value: String(format: "%.0f", report.draws), symbol: "square.stack.3d.up")
                }
                if let clock = report.gpuClock, let watts = report.gpuWatts {
                    MetricTile(title: "GPU clock", value: String(format: "%.0f%%", clock * 100), symbol: "metronome")
                    MetricTile(title: "GPU power", value: String(format: "%.0f W", watts), symbol: "bolt")
                }
                if let free = report.minHeadroomMB {
                    MetricTile(title: "Memory free", value: String(format: "%.0f GB", free / 1024), symbol: "memorychip")
                }
            }

            HStack(spacing: 8) {
                Chip(text: report.engineLabel, symbol: "cpu")
                if let s = report.settings {
                    Chip(text: OutputSize(rawValue: s.output)?.label ?? s.output, symbol: "display")
                    Chip(text: RenderScale(rawValue: s.renderScale)?.label ?? "Auto", symbol: "square.resize")
                    Chip(text: s.rayTracing ? "Ray tracing" : "No ray tracing", symbol: "light.beacon.max")
                    Chip(text: s.graphicsAPI.replacingOccurrences(of: " (Experimental)", with: ""), symbol: "cpu")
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
