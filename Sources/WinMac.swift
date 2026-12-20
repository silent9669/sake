import Foundation

/// Which program runs the game. WinMac encodes the game's GPU work for Metal itself; VODKA hands it to D3DMetal.
enum Engine: String, CaseIterable, Identifiable {
    case winmac = "winmac"
    case vodka = "vodka"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .winmac: return "WinMac"
        case .vodka: return "VODKA"
        }
    }
}

/// A WinMac checkout (release ZIP or git) that its own setup.sh has built.
struct WinMac {
    static let releaseAPI = "https://api.github.com/repos/sahib453/WinMac/releases/latest"
    static let saves = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/WinMac/Saves")

    let root: URL

    var launcher: URL { root.appendingPathComponent("tools/macos/repro-native.sh") }
    var setup: URL { root.appendingPathComponent("setup.sh") }
    var logs: URL { root.appendingPathComponent("bench-logs") }
    var prefix: URL { root.appendingPathComponent("target/wineprefix-play") }
    var wineserver: URL { root.appendingPathComponent("target/wine-cx/bin/wineserver") }
    private var built: [URL] {
        ["target/wine-cx/bin/wine", "target/wine-cx/lib/external/D3DMetal.framework",
         "target/x86_64-pc-windows-gnullvm/release/winmac.exe", "target/metal/x86_64-windows/winmac_metal.dll"]
            .map { root.appendingPathComponent($0) }
    }

    var installed: Bool { FileManager.default.isExecutableFile(atPath: launcher.path) }
    var ready: Bool { installed && built.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } }

    var version: String? {
        guard let text = try? String(contentsOf: root.appendingPathComponent("Cargo.toml"), encoding: .utf8),
              let line = text.split(separator: "\n").first(where: { $0.hasPrefix("version = \"") }) else { return nil }
        return line.split(separator: "\"").dropFirst().first.map(String.init)
    }

    static func settingsFile(title: String) -> URL {
        saves.appendingPathComponent(title).appendingPathComponent("settings.ini")
    }

    // MARK: Exit Game

    private var exitGameFile: URL { root.appendingPathComponent("crates/winmac-hle/src/modules/exit_game.rs") }
    private var modules: URL { root.appendingPathComponent("crates/winmac-hle/src/modules/mod.rs") }
    private var run: URL { root.appendingPathComponent("apps/winmac/src/run.rs") }

    var hasExitGame: Bool {
        (try? String(contentsOf: run, encoding: .utf8))?.contains("modules::exit_game::install") == true
    }

    /// Adds Sake's Exit Game module to the checkout: the pause menu's Exit Game ends the game instead of
    /// loading the last save. Each edit checks its anchor first; a checkout that moved on is left alone.
    func addExitGame(source: URL) throws {
        guard !hasExitGame else { return }
        var mods = try String(contentsOf: modules, encoding: .utf8)
        var runText = try String(contentsOf: run, encoding: .utf8)
        let modAnchor = "#[cfg(windows)]\npub mod dstorage;\n"
        let runAnchor = "        unsafe { winmac_hle::modules::title_controls::install(image.base()) };\n    }\n"
        guard mods.contains(modAnchor), runText.contains(runAnchor) else {
            throw NSError(domain: "Sake", code: 1, userInfo: [NSLocalizedDescriptionKey: "this WinMac version moved the code Exit Game hooks into"])
        }
        if !mods.contains("pub mod exit_game;") {
            mods = mods.replacingOccurrences(of: modAnchor, with: modAnchor + "#[cfg(windows)]\npub mod exit_game;\n")
        }
        runText = runText.replacingOccurrences(of: runAnchor, with: runAnchor + """
                // The pause menu's Exit Game ends the title (supported build only). No title thread runs yet.
                // SAFETY: `image` is the mapped title.
                unsafe { winmac_hle::modules::exit_game::install(image.base()) };

            """)
        try? FileManager.default.removeItem(at: exitGameFile)
        try FileManager.default.copyItem(at: source, to: exitGameFile)
        try mods.write(to: modules, atomically: true, encoding: .utf8)
        try runText.write(to: run, atomically: true, encoding: .utf8)
    }
}
