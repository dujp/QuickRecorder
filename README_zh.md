<p align="center">
  <img src="./app/Resources/AppIcon.png" width="128" height="128" alt="QuickRecorder RS Icon" />
</p>

# QuickRecorder RS

基于 **Rust 核心引擎** 与原生 **ScreenCaptureKit + AVFoundation** 桥接重构的轻量级 macOS 录屏工具，原生适配 **Intel (`x86_64`)** 和 **Apple Silicon (`arm64` / M 系列)** 芯片。

> 本项目 Fork 并重构自 [lihaoyun6/QuickRecorder](https://github.com/lihaoyun6/QuickRecorder)（AGPL-3.0）。

[English README](./README.md)

## 核心特性

- **双架构原生适配**：同时支持 **Intel (`x86_64`)** 与 **Apple Silicon (`arm64`)** Mac，内置芯片架构与硬件编码能力检测（`qr-rs arch-info`）。
- **Rust 核心引擎**：采用 `qr-core`、`qr-capture`、`qr-cli` 模块化 Workspace，并通过轻量 Objective-C 原生桥接调用 Apple 官方 `ScreenCaptureKit`、`AVAssetWriter` 与 `VideoToolbox`。
- **完整录制模式**：
  - 全屏录制（Display）
  - 单窗口录制（Window）
  - 应用录制（Application）
  - 区域框选录制（Area）
  - 纯系统音频内录（Audio-Only，`.m4a`）
- **编码与容器**：
  - `H.264`（Intel 默认首选，兼容 VideoToolbox 硬件编码）
  - `HEVC` / H.265（Apple M 系列默认首选，高压缩比）
  - `HEVC with Alpha`（带透明通道 `.mov`）
  - `Apple ProRes 422` / `ProRes 4444`（`.mov`）
- **免驱动系统音频内录**：直接通过 ScreenCaptureKit 捕获系统声音，并在 macOS 15+ 支持原生麦克风录制。
- **暂停 / 继续无缝拼接**：基于 `CMTime` PTS 偏移自动剔除暂停片段。
- **CLI + JSON IPC + SwiftUI 菜单栏应用**：既可在命令行直接使用 `qr-rs`，也可打开 `QuickRecorder RS.app` 图形界面操作。

## 目录结构

```text
├── crates/
│   ├── qr-core/       # 配置、模型、架构检测、文件命名、IPC 协议
│   ├── qr-capture/    # Rust FFI 与 Objective-C ScreenCaptureKit/AVFoundation 桥接
│   └── qr-cli/        # 独立命令行工具与 JSON-line IPC 服务 (`qr-rs`)
├── app/               # 轻量原生 SwiftUI + 菜单栏桌面端
├── scripts/
│   └── build-app.sh   # 打包与签名 .app（支持当前架构或 --universal 通用二进制）
└── .github/workflows/ # GitHub Actions 双架构 CI（Intel x86_64 + Apple Silicon arm64）
```

## 从源码构建

环境要求：
- macOS 12.3 及以上
- Xcode / Command Line Tools（`clang`、`swift`）
- Rust 工具链（stable）

```bash
# 运行 Rust 单元测试
cargo test

# 为当前 Mac 架构（Intel 或 Apple Silicon）构建并打包 .app
./scripts/build-app.sh

# 如已安装双架构 target，可构建 Universal 通用二进制
./scripts/build-app.sh --universal
```

构建产物位于 `dist/QuickRecorder RS.app`。

## 命令行使用

```bash
# 查看当前芯片架构与编码器支持情况
./target/release/qr-rs arch-info

# 检测 / 请求系统权限
./target/release/qr-rs permissions
./target/release/qr-rs permissions --request

# 列出显示器、窗口、应用与麦克风设备
./target/release/qr-rs list displays
./target/release/qr-rs list windows
./target/release/qr-rs list apps
./target/release/qr-rs list audio

# 录制主屏 10 秒（H.264 60fps）
./target/release/qr-rs record --codec h264 --fps 60 --duration 10

# 仅录制系统音频 15 秒
./target/release/qr-rs record --audio --duration 15
```

## 开源许可

本项目遵循 **GNU Affero General Public License v3.0 (AGPL-3.0)** 开源协议，详见 [LICENSE](./LICENSE)。
致谢原项目 [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) 及作者 `@lihaoyun6`。
