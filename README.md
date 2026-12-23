# Sake

A native macOS launcher for Apple silicon that runs the game on [WinMac](https://github.com/sahib453/WinMac)
(its own Metal backend, the default) or the [VODKA](https://github.com/mathiash98/vodka-macos) runtime.
Sake sets up the engine, launches your game, reads every play session's log and tunes the settings toward
the frame rate you want.

![Settings](docs/settings.png)

## Install

1. Download `Sake-0.10.0.dmg` from [Releases](https://github.com/silent9669/sake/releases/latest) and drag
   **Sake** to **Applications**. A zip is attached too.
2. First launch only: open Sake, click **Done** when macOS says it cannot verify the app, then go to
   **System Settings → Privacy & Security → Open Anyway**.
3. Download Apple's [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/) `.dmg`
   (4.0 beta 3 or newer, free Apple account) and leave it unopened in **Downloads**.
4. In **Setup**, choose **WinMac**, then click **Install WinMac**. Sake downloads the latest release, checks it against GitHub's
   SHA-256 and builds it with WinMac's own `setup.sh`: about an hour and 15 GB the first time.
5. Choose your own unpacked game folder, then **Play**. The first start builds every Metal pipeline (about
   5 minutes) so they don't compile mid-drive.

For VODKA instead, choose it in Setup, click **Fetch Dependencies**, then **Run Auto Setup**.

Game files are not included. Sake never downloads them.

## Features

**WinMac engine**
- Sake passes its settings to WinMac as launch switches: ray tracing (hardware rays), output size, render
  quality, frame generation, frame-rate limit, Metal 4 or 3, draw distance, crowds, traffic and screen effects.
- **Build all pipelines before play**: WinMac's own start leaves most graphics pipelines to compile the first
  time they draw, a stutter each. Sake builds all of them once per WinMac version, lighting and output size.
  On an M3 Pro, a 4-minute drive went from 40–80 frames over 100 ms to 12.
- **Exit Game in the pause menu**: Sake adds a small module to WinMac (`Resources/WinMac/exit_game.rs`) so
  Pause → Game → Exit Game quits instead of loading the last save. Sake ends WinMac's leftover Wine processes
  when the game closes.
- **DualSense**: read natively, so the button prompts follow the last device used, with grip vibration and
  trigger feel. Other controllers get vibration too.
- **Sake Engine F10 menu** (fn F10, or a pad's View and Menu together): a Graphics page with Sake's start-up options
  (output resolution, render quality, ray tracing, Metal version, draw distance, densities, pipelines, scenery fix)
  beside the engine's Picture, Controls, Keys and DualSense pages. Left/Right or the d-pad change a value in place,
  Q/E or LB/RB change page. Graphics choices apply on the next start and Sake takes them as its own.
- **The game window fills the screen** at any output size.
- **The game's name and icon:** the window is titled with the game's own name, and the Dock shows its short name
  and logo instead of "wine".
- **Live Liquid Glass overlay:** Details shows FPS shown and rendered, 1% low, longest frame, stutters, GPU time against
  the frame budget, GPU clock and power, memory, heat and session time. Compact shows the FPS, the 1% low and frame
  generation. ⌘O cycles Details, Compact and Hide.
- Presets use WinMac's measured defaults: Metal 4 and 2× MetalFX frame generation. The frame-rate goal counts
  the frames you see, so a doubled 37 FPS meets a 30 FPS goal.
- Sessions, tuning and Game Settings (WinMac's `settings.ini`, the same file its F10 menu writes) work as with VODKA.

**Sake engine**
- Sake's own build of WinMac (GPL-3.0) in `~/Sake/Engine`, with crash fixes and a Graphics tab in the game's Settings.
  **Update Sake** in Setup installs a new Sake if there is one, else merges the newest WinMac release under Sake's changes; one that clashes or does not
  build leaves the engine as it was. The engine is not part of this download: without it, use WinMac.

**Home**
- The splash picture from your own game folder fills the window and moves to another scene every five seconds. Your own
  pictures join it (Setup → **Splash Pictures**). It holds still while you play.
- Play, the preset, the frame-rate limit, ray tracing and the overlay are one click away.
- Presets: **For This Mac**, Balanced, Max FPS, Fast Launch, FSR 4 and Custom.

**Settings**
- Performance, Picture, Display, Controls and Advanced. Each setting explains what it does, what it can do for speed
  and stutters, and what it can take from the picture. Once your sessions tried a setting both ways, it shows the gain
  on your Mac.
- VODKA keeps ray tracing on: without it the game skips its lighting and goes dark.

**Sessions**

![Sessions](docs/sessions.png)

- Each play log becomes a report after you quit: gameplay FPS, 1% low, stutters, worst hitch, GPU busy time,
  submission wait, draws per frame and free memory, with an FPS-over-time chart.
- Sake names the bottleneck (GPU, submission, shader stutter or GPU hang) and suggests the fewest changes
  expected to reach your goal, with the FPS they should give. When the goal is out of reach on your Mac it says
  so and keeps only changes worth their cost to the picture. Ray tracing stays on.
- Besides launch settings, the tuner can lower the game's own shadow and grass detail, where most of a frame
  goes on Apple GPUs.
- **Resolution** goes from 720p to 1440p (2K) and 4K. 2K draws the same pixels as 1080p and scales them further, for about
  4 ms a frame on an M3 Pro. **Texture detail** and **Shadow brightness** (Sake engine) sharpen surfaces and lift dark areas.
- Predictions start from typical values and move to your Mac's own results as sessions add up, also when several settings
  changed at once. After a tuning, the next session checks it: if it gained under 3%, Sake suggests undoing it.
- **Apply** and **Undo** take one click, or turn on **Tune automatically after each session**.
- Generated frames don't count toward the goal, so frame generation can't hide a slow GPU.

**Mac app**
- SwiftUI, Liquid Glass and SF Symbols. The window sizes itself to your display; ⌘1 to ⌘5 change page.
- **Game** menu shortcuts: ⌘↩ Play, ⌘. Stop. Settings open with ⌘,.
- The game runs at the highest scheduling priority and Sake stays out of App Nap while you play.
- Updates come from GitHub Releases. Sake checks the SHA-256 and code signature before installing.
- `Sake.app/Contents/MacOS/Sake --status` prints a readiness report.

## Requirements

- Apple silicon with hardware ray tracing (M3 or newer) and macOS 26 or later. 24 GB of memory or more is
  recommended.
- Xcode Command Line Tools, Homebrew and Rosetta 2. **Fetch Dependencies** installs the rest.
- Your own unpacked copy of the game, version 1.0.2.1.

Tested on a MacBook Pro with an M3 Pro (18-core GPU, 36 GB) on macOS 27.

## Build from source

```sh
./build.sh          # builds Sake.app
./package.sh        # builds dist/Sake-<version>.dmg and .zip
```

The runtime goes to `~/Sake/Runtime/vodka-macos-crossarch-quick-start` when fetched by the app.
Set `SAKE_FORK` to use another checkout.

## Credits

- [sahib453/WinMac](https://github.com/sahib453/WinMac): the engine Sake's own is built on (GPL-3.0). Sake's Exit Game module
  for it is adapted from earlier GPL-3.0-or-later projects and keeps that licence.
- [mathiash98/vodka-macos](https://github.com/mathiash98/vodka-macos): the VODKA engine
- [skuza-oss/vodka](https://github.com/skuza-oss/vodka): the upstream project
- [MetalSharp Wine](https://github.com/metalsharp/MetalSharp-Wine) and Apple's Game Porting Toolkit

This repository contains no game files, keys or proprietary binaries. Sake is not affiliated with or endorsed
by any game developer, publisher or platform holder.
