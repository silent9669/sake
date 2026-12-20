# Sake

A small native macOS launcher for the community macOS VODKA fork. Named after sake, the wine of Japan.

## Target machine

- Apple Silicon (verified on M3 Pro, 36 GB unified memory), macOS 26+
- CrossArch ARM64 Wine: MetalSharp-Wine 15.0 (bundled GPTK 4.0b4 / D3DMetal 4.0b4)
- VODKA macOS fork: `mathiash98/vodka-macos` quick-start build
- Series S profile: 720p internal, 1080p output, 30 FPS cap, Metal 3, frame generation Off by default for stability

## Download & play

1. Download `Sake-0.6.1.dmg` from [Releases](https://github.com/silent9669/sake/releases),
   open it, and drag `Sake.app` to Applications. If you open it straight from the disk image,
   click **Install to Applications** on the Play screen.
   First launch only: open `Sake.app`, click **Done** when macOS says it cannot verify the app,
   then go to **System Settings → Privacy & Security → Open Anyway** and confirm **Open**.
   `Sake-0.6.1.zip` is also attached if you prefer a zip.
2. Open Sake. In Settings → Setup & Dependencies, click **Fetch Dependencies**.
   This downloads the VODKA macOS runtime, MetalSharp-Wine 15.0, `d3dcompiler_47.dll` (checksum verified)
   and installs missing Homebrew packages (LLVM, LLD, MinGW-w64, Rustup). It can take a while
   (Wine is about 1.5 GB); progress is shown in the Log tab.
3. Choose your unpacked Xbox Series 1.0.2.1 game folder in Play → **Choose Game…**
   (game files are not included and not downloadable).
4. Click **Auto Setup** once. It builds `vodka.exe` and runs the D3D12 + DXR probe.
5. Click **Play**.

## Features

- One-window SwiftUI launcher with Play, Performance, Status, Log and Settings tabs
- Custom app icon, accent color, System/Light/Dark appearance, text/icon size (Normal, Large, XL, Huge)
- Presets: Balanced, Max FPS, Fast Launch, FSR 4 and Custom
- Launch options: output size, frame cap, upscaler, graphics API (Metal 3 default, Metal 4 experimental),
  frame generation, pipeline workers, VSync, prewarm, thread QoS, frame thread priority, keep awake,
  performance overlay (Liquid Glass, F9 cycles Off → Simple → Full), keep streamed textures, SDL controllers and stereo audio
- Performance boost controls: ray tracing, reduced post-processing, texture detail, draw distance,
  crowd density and traffic density
- Auto-update: checks GitHub Releases on launch, asks before installing a newer build, verifies the
  release SHA-256 digest and code signature, and has a manual Check for Updates button in Settings
- Liquid Glass FPS HUD floats over the game with live FPS, render FPS, frame time, 1% low and graph
- Fetch Dependencies: one-click download of the runtime, Wine, compiler DLL and toolchain packages
- Auto Setup: checks the dependency list, builds `vodka.exe` and runs the D3D12 + DXR probe
- Log tab: Export Logs & Benchmark (zip with report, session log and latest play log) and Benchmark
- Auto-detects the runtime folder and game folder; both can be picked manually in Settings
- `./Sake.app/Contents/MacOS/Sake --status` prints a quick readiness report

## Build from source

```sh
./build.sh
open Sake.app
```

Requires macOS 26+ and Xcode Command Line Tools. The runtime defaults to
`~/Sake/Runtime/vodka-macos-crossarch-quick-start` when fetched by the app.

## Runtime requirements

1. The unpacked Xbox Series 1.0.2.1 build, selectable from the app.
   Required beside `game_scarlett_master.exe`: `MicrosoftGame.config`, `XboxBvhBuilder.dll`,
   `amd_fidelityfx_loader_xbox.dll`, `libHttpClient.GDK.dll`, `Bink2Scarlett.dll`, `common.rpf`.
2. The VODKA macOS fork checkout (`start-macos.sh`, `tools/macos/translator.py`) and
   `MetalSharp-Wine.app` inside it. Found automatically under the home folder or set `SAKE_FORK`.
3. Xcode Command Line Tools, Homebrew, Rosetta 2, `llvm`, `lld`, `mingw-w64`, `rustup`,
   Rust toolchain from `rust-toolchain.toml` with the Windows targets.
4. Verified `d3dcompiler_47.dll` at `~/.cache/vodka-macos/bin/d3dcompiler_47.dll`.

Auto Setup handles the toolchain items through `start-macos.sh --setup-crossarch`.

## Verified on this Mac

Probe passed:

```
CPU translator: crossarch (VirtualApple @ 2.50GHz)
4 KiB write watch passed
D3D12 device created (FL 12_0)
DXR tier: 1.1
D3D12 copy, fence and readback passed
```

## Alternative

`sahib453/WinMac` is a separate native Metal layer that may offer higher FPS. It needs
Apple's Game Porting Toolkit `.dmg` from developer.apple.com and about an hour for `./setup.sh`.
Not installed here.

## Upstream

- `https://github.com/mathiash98/vodka-macos`
- `https://github.com/metalsharp/MetalSharp-Wine`
- `https://github.com/skuza-oss/vodka`

This repo contains no game files or proprietary binaries.
