# Sake

A native macOS launcher for the [VODKA](https://github.com/mathiash98/vodka-macos) runtime on Apple silicon.
Sake sets up the runtime, launches your game, reads every play session's log and tunes the settings toward
the frame rate you want.

![Play](docs/play.png)

## Install

1. Download `Sake-0.8.3.dmg` from [Releases](https://github.com/silent9669/sake/releases/latest) and drag
   **Sake** to **Applications**. A zip is attached too.
2. First launch only: open Sake, click **Done** when macOS says it cannot verify the app, then go to
   **System Settings → Privacy & Security → Open Anyway**.
3. In **Setup**, click **Fetch Dependencies**. Sake downloads the VODKA runtime, MetalSharp Wine and a
   checksum-verified `d3dcompiler_47.dll`, and installs missing Homebrew tools. Wine is about 1.5 GB.
4. Choose your own unpacked game folder, click **Run Auto Setup** once, then **Play**.

Game files are not included. Sake never downloads them.

## Features

**Play**
- One Play button, a frame-rate goal (20, 30, 40 or 60 FPS) and the controls that matter most:
  render scale, upscaler, ray tracing and the FPS overlay.
- Presets: **For This Mac**, Balanced, Max FPS, Fast Launch, FSR 4 and Custom.
- **For This Mac** reads your chip, GPU cores and memory. Smaller GPUs, such as an M3 Pro, get a Balanced render
  scale and 75% draw distance. Every tier keeps ray tracing on (with it off the game skips its lighting and the
  picture goes dark), Metal 3, frame generation off and full shader prewarm, the most stable combination.
- A Liquid Glass FPS overlay over the game. **⌘O** cycles Details, Compact and Hide, and **⌘,** opens the game's settings menu.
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

- [mathiash98/vodka-macos](https://github.com/mathiash98/vodka-macos): the macOS runtime Sake launches
- [skuza-oss/vodka](https://github.com/skuza-oss/vodka): the upstream project
- [MetalSharp Wine](https://github.com/metalsharp/MetalSharp-Wine) and Apple's Game Porting Toolkit

This repository contains no game files, keys or proprietary binaries. Sake is not affiliated with or endorsed
by any game developer, publisher or platform holder.
