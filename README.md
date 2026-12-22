<p align="center">
  <img src="./app/Resources/AppIcon.png" width="128" height="128" alt="QuickRecorder RS Icon" />
</p>

# QuickRecorder RS

A lightweight, modernized screen recorder for macOS rewritten with a **Rust core engine** and native **ScreenCaptureKit + AVFoundation** capture bridge — built to run natively on both **Intel (`x86_64`)** and **Apple Silicon (`arm64`)** Macs.

> Inspired by and forked from [lihaoyun6/QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) (AGPL-3.0).

[中文文档](./README_zh.md)

## Features

- **Dual Architecture Native Support**: Runs natively on **Intel (`x86_64`)** and **Apple Silicon (`arm64`)** Macs, with automatic CPU/encoder capability detection (`qr-rs arch-info`).
- **Rust Core Engine (`qr-core`, `qr-capture`, `qr-cli`)**: Zero-overhead configuration, naming, IPC protocol, and native macOS `ScreenCaptureKit` + `AVAssetWriter` capture bridge.
- **Capture Modes**:
  - Full **Display** recording
  - Single **Window** recording
  - **Application** recording
  - Interactive **Area** selection recording
  - **Audio-Only** system audio recording (`.m4a`)
- **Codecs & Containers**:
  - `H.264` (default on Intel for maximum VideoToolbox compatibility)
  - `HEVC` / H.265 (default on Apple Silicon for high efficiency)
  - `HEVC with Alpha` (`.mov`)
  - `Apple ProRes 422` / `ProRes 4444` (`.mov`)
- **Driver-free Audio Capture**: System audio loopback via ScreenCaptureKit, plus optional microphone recording on macOS 15+.
- **Pause / Resume**: Clean `CMTime` PTS offset adjustment so paused segments are seamlessly cut.
- **CLI + JSON-line IPC + Native SwiftUI App**: Use `qr-rs` directly from the terminal or through the lightweight `QuickRecorder RS.app` menu-bar desktop app.

## Project Structure

```text
├── crates/
│   ├── qr-core/       # Config, models, arch detection, filename templates, IPC protocol
│   ├── qr-capture/    # Rust FFI + Objective-C ScreenCaptureKit/AVFoundation bridge
│   └── qr-cli/        # Standalone CLI & JSON-line IPC server (`qr-rs`)
├── app/               # Lightweight native SwiftUI + Menu Bar shell
├── scripts/
│   └── build-app.sh   # Build & sign macOS .app bundle (host or --universal)
└── .github/workflows/ # CI matrix for Intel (x86_64) & Apple Silicon (arm64)
```

## Build from Source

Requirements:
- macOS 12.3 or later
- Xcode / Command Line Tools (`clang`, `swift`)
- Rust toolchain (stable)

```bash
# Run Rust tests
cargo test

# Build & package the macOS app for your host architecture (Intel or Apple Silicon)
./scripts/build-app.sh

# Or build a Universal Binary (requires both rustup targets installed)
./scripts/build-app.sh --universal
```

The packaged app is written to `dist/QuickRecorder RS.app`.

## CLI Usage

```bash
# Show detected CPU architecture & encoder capabilities
./target/release/qr-rs arch-info

# Check or request macOS capture permissions
./target/release/qr-rs permissions
./target/release/qr-rs permissions --request

# List displays, windows, apps, and microphones
./target/release/qr-rs list displays
./target/release/qr-rs list windows
./target/release/qr-rs list apps
./target/release/qr-rs list audio

# Record main display for 10 seconds as H.264 @ 60 fps
./target/release/qr-rs record --codec h264 --fps 60 --duration 10

# Record system audio only
./target/release/qr-rs record --audio --duration 15

# Run JSON-line stdio IPC daemon (used by the SwiftUI app)
./target/release/qr-rs serve
```

## Intel vs Apple Silicon Optimization

| Capability | Intel (`x86_64`) | Apple Silicon (`arm64`) |
| --- | --- | --- |
| Default codec | `H.264` | `HEVC` |
| Bitrate headroom | `+15%` calibrated | Native Media Engine |
| HEVC with Alpha | Available (software fallback) | Hardware accelerated |
| ProRes 422 / 4444 | Software encode | Hardware accelerated |
| System Audio Loopback | ScreenCaptureKit (macOS 12.3+) | ScreenCaptureKit (macOS 12.3+) |

## License

Licensed under **GNU Affero General Public License v3.0 (AGPL-3.0)** — see [LICENSE](./LICENSE).
Credits to the original [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) project by `@lihaoyun6`.
