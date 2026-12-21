# Sake

A native macOS launcher for Apple silicon that runs the game on [WinMac](https://github.com/sahib453/WinMac)
(its own Metal backend, the default) or the [VODKA](https://github.com/mathiash98/vodka-macos) runtime.
Sake sets up the engine, launches your game, reads every play session's log and tunes the settings toward
the frame rate you want.

![Play](docs/play.png)

## Install

1. Download `Sake-0.9.1.dmg` from [Releases](https://github.com/silent9669/sake/releases/latest) and drag
   **Sake** to **Applications**. A zip is attached too.
2. First launch only: open Sake, click **Done** when macOS says it cannot verify the app, then go to
   **System Settings → Privacy & Security → Open Anyway**.
3. Download Apple's [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/) `.dmg`
   (4.0 beta 3 or newer, free Apple account) and leave it unopened in **Downloads**.
4. In **Setup**, click **Install WinMac**. Sake downloads the latest release, checks it against GitHub's
   SHA-256 and builds it with WinMac's own `setup.sh`: about an hour and 15 GB the first time.
5. Choose your own unpacked game folder, then **Play**. The first start builds every Metal pipeline (about
   5 minutes) so they don't compile mid-drive.

For VODKA instead, pick it as **Engine** in Setup, click **Fetch Dependencies**, then **Run Auto Setup**.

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
- **Live Liquid Glass overlay:** Details shows FPS shown and rendered, frame time, 1% low, longest frame, GPU time
  against the frame budget, upload and present time, memory, heat, session time and stutters. Compact shows the
  FPS, its health and the 1% low.
- Presets use WinMac's measured defaults: Metal 4 and 2× MetalFX frame generation. The frame-rate goal counts
  the frames you see, so a doubled 37 FPS meets a 30 FPS goal.
- Sessions, tuning and Game Settings (WinMac's `settings.ini`, the same file its F10 menu writes) work as with VODKA.

**Play**
- One Play button, a frame-rate goal (20, 30, 40 or 60 FPS) and the controls that matter most:
  render scale, upscaler, ray tracing and the FPS overlay.
- Presets: **For This Mac**, Balanced, Max FPS, Fast Launch, FSR 4 and Custom.
- **For This Mac** reads your chip, GPU cores and memory. Smaller GPUs, such as an M3 Pro, get a Balanced render
  scale and 75% draw distance. Every tier keeps ray tracing on (with it off the game skips its lighting and the
  picture goes dark), Metal 3, frame generation off and full shader prewarm, the most stable combination.
- A Liquid Glass FPS overlay over the game. **⌘O** cycles Details, Compact and Hide.
- The game shows its own icon in the Dock, made from the logo in your game folder, instead of Wine's.

**Sessions**

![Sessions](docs/sessions.png)

- Each play log becomes a report after you quit: gameplay FPS, 1% low, stutters, worst hitch, GPU busy time,
  submission wait, draws per frame and free memory, with an FPS-over-time chart.
- Sake names the bottleneck (GPU, submission, shader stutter or GPU hang) and suggests the fewest changes
  expected to reach your goal, with the FPS they should give. When the goal is out of reach on your Mac it says
  so and keeps only changes worth their cost to the picture. Ray tracing stays on.
- Besides launch settings, the tuner can lower the game's own shadow and grass detail, where most of a frame
  goes on Apple GPUs.
- Predictions start from typical values and switch to your Mac's own results once two sessions differ in one
  setting. After a tuning, the next session checks it: if it gained under 3%, Sake suggests undoing it.
- **Apply** and **Undo** take one click, or turn on **Tune automatically after each session**.
- Generated frames don't count toward the goal, so frame generation can't hide a slow GPU.

**Game Settings**

![Game Settings](docs/settings.png)

- One page laid out like VODKA 0.8's in-game menu: **Graphics**, **Display**, **Controls** and **Advanced** tabs,
  short groups, ‹ › steppers and a help panel that shows what the setting under the pointer does, when it
  applies and its default.
- The top line names what limited your last session and the next change to try.
- Launch settings (upscaler, render scale, ray tracing, detail, output) and the game's own options file, the one
  F10 edits in game, live side by side. Rows that need another option, such as HDR brightness, appear only
  when that option is on.
- The 81 untested engine overrides sit in closed groups on **Advanced**, next to **16-bit shader math**: an
  experiment that runs the game's half-precision math natively on the Apple GPU.
- Controllers: keyboard, mouse and controller work together and the game's prompts follow the last one used.
  A DualSense gets rumble, adaptive triggers and light bar (and haptics over USB). Sake adds SDL3 so other
  controllers XInput misses work too.
- **Performance** keeps the technical switches: Metal 3 or 4, async compute, submit ahead, thread priority,
  pipeline workers, shader prewarm, skipping geometry that is still compiling.

**Mac app**
- SwiftUI with SF Symbols. The window sizes itself to your display and every settings page fits one screen.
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

- [sahib453/WinMac](https://github.com/sahib453/WinMac): the default engine (GPL-3.0). Sake's Exit Game module
  for it is adapted from earlier GPL-3.0-or-later projects and keeps that licence.
- [mathiash98/vodka-macos](https://github.com/mathiash98/vodka-macos): the VODKA engine
- [skuza-oss/vodka](https://github.com/skuza-oss/vodka): the upstream project
- [MetalSharp Wine](https://github.com/metalsharp/MetalSharp-Wine) and Apple's Game Porting Toolkit

This repository contains no game files, keys or proprietary binaries. Sake is not affiliated with or endorsed
by any game developer, publisher or platform holder.
