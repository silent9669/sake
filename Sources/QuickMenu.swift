import AppKit
import SwiftUI

/// ⌘, over a WinMac game: Sake's own Game Settings page in a Liquid Glass panel, on the same store, so the two
/// always agree. While WinMac runs each change reaches it live through its signal file.
@MainActor
final class QuickMenuController {
    private var panel: QuickMenuPanel?
    private var game: NSRunningApplication?

    func toggle(model: LauncherModel) {
        if panel != nil { close() } else { show(model: model) }
    }

    private func show(model: LauncherModel) {
        game = NSWorkspace.shared.frontmostApplication
        let size = NSSize(width: 1040, height: 680)
        let view = QuickMenuView(model: model, close: { [weak self] in self?.close() }).frame(width: size.width, height: size.height)
        let panel = QuickMenuPanel(contentRect: NSRect(origin: .zero, size: size),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: view)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
        }
        // Sake is in the background while the game plays: bring the panel forward anyway, then take the keys.
        panel.orderFrontRegardless()
        panel.makeKey()
        self.panel = panel
    }

    func close() {
        guard let panel else { return }
        panel.orderOut(nil)
        self.panel = nil
        game?.activate()
        game = nil
    }
}

final class QuickMenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct QuickMenuView: View {
    @ObservedObject var model: LauncherModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Game Settings", systemImage: "slider.horizontal.3")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Done", action: close)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.cancelAction)
            }
            .padding([.horizontal, .top], 20)
            GameSettingsView(model: model, store: model.gameOptions, sessions: model.sessions)
        }
        .padding(.bottom, 12)
        .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}
