# Sake

A native macOS launcher for Apple silicon. It sets up an engine, starts the game from your own copy, and turns every
play session into a report that shows what to change for more speed or a better picture.

![Settings](docs/settings.png)

## Engines

| Engine | What it is | How you get it |
|---|---|---|
| **WinMac** | The original [WinMac](https://github.com/sahib453/WinMac) release, with its own Metal backend | **Install WinMac** in Setup |
| **Sake** | WinMac's fixes plus Sake's own: a sharper, brighter picture and graphics options inside the game | **Install Sake** in Setup |
| **VODKA** | The older [VODKA](https://github.com/mathiash98/vodka-macos) runtime on Apple's D3DMetal, with FSR 4 | **Fetch Dependencies**, then **Run Auto Setup** |

## Install

1. Download the `.dmg` from [Releases](https://github.com/silent9669/sake/releases/latest) and drag **Sake** to
   **Applications**.
2. First launch only: open Sake, click **Done** when macOS says it cannot verify the app, then go to
   **System Settings → Privacy & Security → Open Anyway**.
3. Download Apple's [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/) `.dmg`
   (4.0 beta 3 or newer, free Apple account) and leave it unopened in **Downloads**.
4. In **Setup**, choose **Sake** and click **Install Sake** (or **WinMac** and **Install WinMac**). It takes about an hour and 15 GB the first time.
5. Choose your own unpacked game folder, then **Play**. The first start builds every graphics pipeline (about
   5 minutes), so they do not stutter later.

Game files are not included. Sake never downloads them.

## Picture

These work with the Sake and WinMac engines unless noted.

- **Presets**: For This Mac picks resolution and render scale from your GPU and your own sessions, and again before each
  Play. Best Picture is 2K Quality, Balanced is 2K Balanced, Max FPS turns ray tracing off and draws less.
- **Resolution**: 720p, 936p, 1080p, 2K and 4K. Above 1080p the game draws the same pixels and MetalFX scales them further,
  so 2K took only about 4 ms more a frame than 1080p on an M3 Pro.
- **Render scale**: Performance, Balanced or Quality.
- **Window scaling**: a sharp bicubic fits the picture to a Retina window on M1 to M4, MetalFX on M5. F10 changes it.
- **Texture detail** (Sake engine): sharper roads, walls and clothes.
- **Shadow brightness** (Sake engine): lifts dark areas and leaves the sun and sky alone. It changes while you play.
- **Ray tracing**, draw distance, crowds, traffic, and switches for motion blur, vignette and other effects.

Every setting says what it does, what it can do for speed, and what it can take from the picture.

## While you play

<img src="docs/overlay.png" width="300" alt="The overlay, with sample values">

- **⌘O** cycles the overlay: Details, Compact, Hide. The large number is what you see; "rendered" is what the game
  really draws, before frame generation.
- **Frame generation** is 2×: MetalFX makes one frame between every two.
- **Exit Game** in the pause menu quits the game.
- A **DualSense** works natively, with matching button prompts, vibration and trigger feel. Other controllers work too.
- With the Sake engine, the game's own Settings screen has a **Graphics** tab. Rows marked "Next Start" wait for a restart.

## Sessions

![Sessions](docs/sessions.png)

After you quit, Sake reads the play log: FPS, 1% low, stutters, GPU time, clock and power. It names what held the game back
and suggests the fewest changes to reach your frame rate. Generated frames do not count toward that goal. **Undo** takes
a tuning back.

## What to expect

Measured on a MacBook Pro with an M3 Pro (18-core GPU, 36 GB), ray tracing on:

| | Rendered FPS | Shown with frame generation |
|---|---|---|
| 1080p Quality, a 46-minute session | 18 | 37 |
| 2K Quality, one heavy night scene | about 14 | about 28 |
| 2K Performance, the same scene | about 17 | about 34 |

The GPU is the limit in all of them.

## Updates

- **Sake** checks GitHub Releases, and verifies the SHA-256 and code signature before installing.
- **Update Sake** in Setup also updates the Sake engine from this repository's `sake-engine` branch. If the new one does
  not build, the engine goes back to the one you had.
- **Update WinMac** updates the WinMac engine on its own.

## Requirements

- Apple silicon with hardware ray tracing (M3 or newer) and macOS 26 or later. 24 GB of memory or more is recommended.
- Xcode Command Line Tools, Homebrew and Rosetta 2.
- Your own unpacked copy of the game, version 1.0.2.1.

## Build from source

```sh
./build.sh          # builds Sake.app
./package.sh        # builds dist/Sake-<version>.dmg and .zip
```

`Sake.app/Contents/MacOS/Sake --status` prints a readiness report. `SAKE_FORK` points at another VODKA checkout.

## Credits

- [sahib453/WinMac](https://github.com/sahib453/WinMac) (GPL-3.0): the engine Sake's own is built on. Sake's Exit Game module
  is adapted from earlier GPL-3.0-or-later projects and keeps that licence.
- [mathiash98/vodka-macos](https://github.com/mathiash98/vodka-macos) and
  [skuza-oss/vodka](https://github.com/skuza-oss/vodka): the VODKA engine.
- [MetalSharp Wine](https://github.com/metalsharp/MetalSharp-Wine) and Apple's Game Porting Toolkit.

This repository contains no game files, keys or proprietary binaries. Sake is not affiliated with or endorsed by any game
developer, publisher or platform holder.
