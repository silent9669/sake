import Foundation

/// Which program runs the game. WinMac encodes the game's GPU work for Metal itself; VODKA hands it to D3DMetal.
enum Engine: String, CaseIterable, Identifiable {
    case sake = "sake"
    case winmac = "winmac"
    case vodka = "vodka"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .sake: return "Sake"
        case .winmac: return "WinMac"
        case .vodka: return "VODKA"
        }
    }

    var about: String {
        switch self {
        case .sake: return "WinMac's fixes plus Sake's own: a sharper, brighter picture and in-game graphics options."
        case .winmac: return "The original WinMac release."
        case .vodka: return "The older D3DMetal runtime, with FSR 4 and more texture options."
        }
    }

    /// Sake and WinMac both run WinMac's code; Sake is the fork, WinMac the upstream release.
    var isWinMac: Bool { self != .vodka }
}

/// A WinMac checkout (release ZIP or git) that its own setup.sh has built.
struct WinMac {
    static let releaseAPI = "https://api.github.com/repos/sahib453/WinMac/releases/latest"
    /// Sake Engine is the branch `sake-engine` here.
    static let sakeRepository = "https://github.com/silent9669/sake.git"
    static let saves = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/WinMac/Saves")

    /// The upstream release install, apart from the Sake Engine fork in `~/WinMac`.
    static let upstream = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("WinMac-Release")

    let root: URL

    var launcher: URL { root.appendingPathComponent("tools/macos/repro-native.sh") }
    var setup: URL { root.appendingPathComponent("setup.sh") }
    var logs: URL { root.appendingPathComponent("bench-logs") }
    var prefix: URL { root.appendingPathComponent("target/wineprefix-play") }
    var wineserver: URL { root.appendingPathComponent("target/wine-cx/bin/wineserver") }
    /// The file whose creation opens WinMac's menu (`WINMAC_MENU_SIGNAL`).
    var menuSignal: URL { root.appendingPathComponent("target/sake-menu-signal") }
    private var built: [URL] {
        ["target/wine-cx/bin/wine", "target/wine-cx/lib/external/D3DMetal.framework",
         "target/x86_64-pc-windows-gnullvm/release/winmac.exe", "target/metal/x86_64-windows/winmac_metal.dll"]
            .map { root.appendingPathComponent($0) }
    }

    var installed: Bool { FileManager.default.isExecutableFile(atPath: launcher.path) }
    var ready: Bool { installed && built.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } }

    /// Sake's engine names the WinMac release inside it too: a new one needs its pipelines built again.
    var version: String? {
        guard let text = try? String(contentsOf: root.appendingPathComponent("Cargo.toml"), encoding: .utf8),
              let line = text.split(separator: "\n").first(where: { $0.hasPrefix("version = \"") }),
              let release = line.split(separator: "\"").dropFirst().first else { return nil }
        guard let own = try? String(contentsOf: root.appendingPathComponent("sake-engine-version.txt"), encoding: .utf8)
        else { return String(release) }
        return "\(own.trimmingCharacters(in: .whitespacesAndNewlines)) (WinMac \(release))"
    }

    /// The engine's own version and the WinMac release whose fixes it has (the same one for WinMac itself).
    var versions: (own: String, winmac: String)? {
        guard let parts = version?.split(whereSeparator: { " ()".contains($0) }).map(String.init), let own = parts.first else { return nil }
        return (own, parts.last ?? own)
    }

    static func settingsFile(title: String) -> URL {
        saves.appendingPathComponent(title).appendingPathComponent("settings.ini")
    }

    // MARK: Sake's additions

    /// One anchored edit of a WinMac source file. `marker` is in the file once the edit is in.
    private struct Edit {
        let file: String
        let marker: String
        let anchor: String
        let replacement: String
    }

    /// - Exit Game: the pause menu's Exit Game ends the game instead of loading the last save (module copied in).
    /// - `WINMAC_WINDOW_TITLE`: the window's name, the game's own instead of "WinMac v…".
    /// - `WINMAC_FRAME_RATE_LINE=1`: a frame-rate line every second, for Sake's overlay (the summary is every 5 s).
    /// - `WINMAC_LOADER`, `WINMAC_EXE`: Wine's loader under the game's name and a copy of winmac.exe with its icon,
    ///   so the Dock shows the game instead of "wine".
    /// - `WINMAC_MENU_SIGNAL`: Sake's option changes reach the running game through a file.
    private static let edits: [Edit] = [
        Edit(file: "crates/winmac-hle/src/modules/mod.rs", marker: "pub mod exit_game;",
             anchor: "#[cfg(windows)]\npub mod dstorage;\n",
             replacement: "#[cfg(windows)]\npub mod dstorage;\n#[cfg(windows)]\npub mod exit_game;\n"),
        Edit(file: "apps/winmac/src/run.rs", marker: "modules::exit_game::install",
             anchor: "        unsafe { winmac_hle::modules::title_controls::install(image.base()) };\n    }\n",
             replacement: """
                     unsafe { winmac_hle::modules::title_controls::install(image.base()) };
                 }
                 // The pause menu's Exit Game ends the title (supported build only). No title thread runs yet.
                 // SAFETY: `image` is the mapped title.
                 unsafe { winmac_hle::modules::exit_game::install(image.base()) };

             """),
        Edit(file: "crates/winmac-gpu/src/lib.rs", marker: "WINMAC_WINDOW_TITLE",
             anchor: "    TITLE.get_or_init(|| title_with(std::env::var(\"WINMAC_REVISION\").ok().as_deref()))\n}\n",
             replacement: """
                 // `WINMAC_WINDOW_TITLE`: a launcher's name for the window (the title's own display name).
                 TITLE.get_or_init(|| {
                     named(std::env::var("WINMAC_WINDOW_TITLE").ok().as_deref())
                         .unwrap_or_else(|| title_with(std::env::var("WINMAC_REVISION").ok().as_deref()))
                 })
             }

             fn named(name: Option<&str>) -> Option<String> {
                 let name = name?.trim();
                 (!name.is_empty() && name.chars().count() <= 80 && !name.chars().any(char::is_control))
                     .then(|| name.to_owned())
             }

             """),
        Edit(file: "crates/winmac-gpu/src/metal/mod.rs", marker: "fn frame_rate_line",
             anchor: "const REPORT: Duration = Duration::from_secs(5);\n",
             replacement: """
             const REPORT: Duration = Duration::from_secs(5);

             #[cfg(windows)]
             /// `WINMAC_FRAME_RATE_LINE=1`: the title's frames in each second and its longest frame, for a launcher's
             /// overlay (the frame summary comes every five seconds).
             fn frame_rate_line(now: Instant) {
                 static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
                 if !*ON.get_or_init(|| std::env::var("WINMAC_FRAME_RATE_LINE").as_deref() == Ok("1")) {
                     return;
                 }
                 static SECOND: std::sync::Mutex<Option<(Instant, Instant, u32, u64)>> = std::sync::Mutex::new(None);
                 let mut second = SECOND.lock().unwrap_or_else(|e| e.into_inner());
                 let (since, last, frames, worst) = second.get_or_insert((now, now, 0, 0));
                 *worst = (*worst).max((now - *last).as_nanos() as u64);
                 *last = now;
                 *frames += 1;
                 let elapsed = now - *since;
                 if elapsed >= Duration::from_secs(1) {
                     tracing::info!(
                         fps = format_args!("{:.1}", f64::from(*frames) / elapsed.as_secs_f64()),
                         worst_ms = format_args!("{:.0}", *worst as f64 / 1e6),
                         "frame rate line"
                     );
                     *second = Some((now, now, 0, 0));
                 }
             }

             """),
        Edit(file: "tools/macos/winmac.sh", marker: "WINMAC_EXE",
             anchor: "set --  \"$WINE\" \"$target_dir/$TARGET/release/winmac.exe\" \"$@\"\n",
             replacement: """
             # `WINMAC_LOADER`: Wine's loader under a launcher's name, which the Dock shows for the game. `WINMAC_EXE`: a
             # copy of winmac.exe beside it carrying the game's icon (the build puts winmac.exe itself back as built).
             set --  "${WINMAC_LOADER:-$WINE}" "${WINMAC_EXE:-$target_dir/$TARGET/release/winmac.exe}" "$@"

             """),
        Edit(file: "crates/winmac-hle/src/modules/gameinput.rs", marker: "fn menu_signal",
             anchor: "/// The host actions held before filtering, including the View + Menu chord.\n",
             replacement: """
             /// `WINMAC_MENU_SIGNAL=<file>`: a launcher's requests, looked for every 100 ms and removed when read (it
             /// cannot press F10 without macOS's Accessibility permission). An empty file opens or closes the menu;
             /// `key = value` lines change options as the menu would, as the settings file writes them.
             fn menu_signal() -> bool {
                 use std::time::{Duration, Instant};
                 static PATH: std::sync::OnceLock<Option<std::path::PathBuf>> = std::sync::OnceLock::new();
                 let Some(path) = PATH.get_or_init(|| std::env::var_os("WINMAC_MENU_SIGNAL").map(Into::into)) else {
                     return false;
                 };
                 static LAST: std::sync::Mutex<Option<Instant>> = std::sync::Mutex::new(None);
                 let mut last = LAST.lock().unwrap_or_else(|e| e.into_inner());
                 if last.is_some_and(|t| t.elapsed() < Duration::from_millis(100)) {
                     return false;
                 }
                 *last = Some(Instant::now());
                 let Ok(text) = std::fs::read_to_string(path) else {
                     return false;
                 };
                 let _ = std::fs::remove_file(path);
                 let mut toggle = true;
                 for (key, value) in text.lines().filter_map(|line| line.split_once('=')) {
                     toggle = false;
                     let (key, value) = (key.trim(), value.trim());
                     if !crate::settings::set(key, value) {
                         tracing::warn!(key, value, "launcher: option not changed");
                     }
                 }
                 toggle
             }

             /// The host actions held before filtering, including the View + Menu chord.

             """),
        Edit(file: "crates/winmac-hle/src/modules/gameinput.rs", marker: "if menu_signal()",
             anchor: "        .fold(0, |all, (_, action)| all | action);\n    for pad in pads.iter().flatten() {\n",
             replacement: """
                     .fold(0, |all, (_, action)| all | action);
                 if menu_signal() {
                     held |= menu::TOGGLE;
                 }
                 for pad in pads.iter().flatten() {

             """),
        Edit(file: "crates/winmac-hle/src/settings.rs", marker: "pub(crate) fn set(key: &str, value: &str)",
             anchor: "fn read_settings(path: &Path) -> std::io::Result<Option<String>> {\n",
             replacement: """
             /// Sets option `key` to `value` as the file writes it (`default` too), as the menu would (written to the
             /// file, in effect at once or on the next start, as the option says). False if nothing matched.
             pub(crate) fn set(key: &str, value: &str) -> bool {
                 let mut guard = state();
                 let Some(s) = guard.as_mut() else {
                     return false;
                 };
                 let Some(o) = s.opts.iter().position(|o| o.def.key == key) else {
                     return false;
                 };
                 let Some(to) = parse(&s.opts[o].def, value) else {
                     return false;
                 };
                 menu::change(s, o, to);
                 true
             }

             fn read_settings(path: &Path) -> std::io::Result<Option<String>> {

             """),
        Edit(file: "crates/winmac-gpu/src/metal/mod.rs", marker: "        frame_rate_line(now);\n",
             anchor: "        p.frames += 1;\n        p.cpu_ns += args.cpu_ns;\n",
             replacement: "        p.frames += 1;\n        frame_rate_line(now);\n        p.cpu_ns += args.cpu_ns;\n"),
        // A block whose guard ended while a Metal buffer was made over it was left read-only: a crash (0.1.13, 0.1.15).
        Edit(file: "crates/winmac-gpu/src/metal/memory.rs", marker: "let _open = crate::watch::writing(at, len);",
             anchor: "    let end = at.saturating_add(len);\n    let mut changed = Vec::new();\n    let mut here = at;\n",
             replacement: "    let _open = crate::watch::writing(at, len);\n    let end = at.saturating_add(len);\n    let mut changed = Vec::new();\n    let mut here = at;\n"),
    ]

    private var exitGameFile: URL { root.appendingPathComponent("crates/winmac-hle/src/modules/exit_game.rs") }

    /// Whether every one of Sake's additions is in the checkout.
    var patched: Bool {
        FileManager.default.fileExists(atPath: exitGameFile.path) && Self.edits.allSatisfy { edit in
            (try? String(contentsOf: root.appendingPathComponent(edit.file), encoding: .utf8))?.contains(edit.marker) == true
        }
    }

    /// Puts Sake's additions into the checkout. Every anchor is checked before anything is written; a checkout that
    /// moved on is left as it was.
    func addSakePatches(exitGame source: URL) throws {
        var texts: [String: String] = [:]
        for edit in Self.edits {
            let text = try texts[edit.file] ?? String(contentsOf: root.appendingPathComponent(edit.file), encoding: .utf8)
            if text.contains(edit.marker) { continue }
            guard text.contains(edit.anchor) else {
                throw NSError(domain: "Sake", code: 1, userInfo: [NSLocalizedDescriptionKey:
                    "this WinMac version moved the code Sake adds to (\(edit.file))"])
            }
            texts[edit.file] = text.replacingOccurrences(of: edit.anchor, with: edit.replacement)
        }
        // Untouched files keep their dates, so WinMac's build doesn't start again for nothing.
        if (try? Data(contentsOf: exitGameFile)) != (try? Data(contentsOf: source)) {
            try? FileManager.default.removeItem(at: exitGameFile)
            try FileManager.default.copyItem(at: source, to: exitGameFile)
        }
        for (file, text) in texts {
            try text.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
        }
    }
}
