# 浪理财Lite · macOS (Android App Runtime)

<p align="center">
  <img src="Sources/LangLiCai/Resources/LiteWave.png" width="128" height="128" alt="浪理财Lite Logo" />
</p>

<p align="center">
  <strong>基于 Apple Silicon Hypervisor.framework 的 macOS 14+ 原生级 Android 运行时外壳</strong>
  <br />
  M4 零指令翻译 ｜ 2核 2GB 轻量无头沙箱 ｜ scrcpy + Metal 60fps 视窗 ｜ 100% 兼容 <code>.llpatch</code> 热升级 ｜ 无极自由缩放
</p>

<p align="center">
  <a href="https://github.com/Longwishine/langlicai-lite-for-macos/actions/workflows/macos.yml"><img src="https://github.com/Longwishine/langlicai-lite-for-macos/actions/workflows/macos.yml/badge.svg" alt="macOS checks" /></a>
  <a href="https://github.com/Longwishine/langlicai-lite-for-macos/releases/latest"><img src="https://img.shields.io/github/v/release/Longwishine/langlicai-lite-for-macos?label=Release&color=3478F6" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%2014.0%2B-blue" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Architecture-Apple%20Silicon%20(arm64)-success" alt="Apple Silicon arm64" />
  <img src="https://img.shields.io/badge/Runtime-Android%2014%20%2B%20scrcpy-34C759" alt="Android 14 + scrcpy" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-orange" alt="Swift 5.9+" />
</p>

---

## 📥 获取应用

| 安装包 | 适用架构 | 运行环境 | 下载通道 |
| --- | --- | --- | --- |
| **`浪理财Lite-1.3.13-macOS.dmg`**<br />`LangLiCai-Lite-1.3.13-macOS.dmg` | Apple Silicon（M1 ~ M4） | macOS 14.0 (Sonoma) 及以上 | [**GitHub Releases 立即下载**](https://github.com/Longwishine/langlicai-lite-for-macos/releases/latest) |

> **安装提示**：双击打开 DMG 磁盘镜像，将 `浪理财Lite.app` 拖入 `/Applications`（应用程序目录）即可使用。首次启动时，若宿主尚未安装 Android SDK / `scrcpy`，应用内置环境自检面板会引导一键执行 `setup-runtime.sh` 完成环境初始化。

---

## 核心架构与特性

详细技术设计请参阅 [架构设计文档 (`docs/runtime-architecture.md`)](docs/runtime-architecture.md)。

| 模块 | 能力概览 |
| --- | --- |
| **M4 硬件虚拟化零翻译** | 依托 Apple Silicon `Hypervisor.framework` 直接运行 ARM64 (`arm64-v8a`) Android 14 镜像，零二进制指令翻译损耗；`-gpu host` 直通 Apple GPU / Metal，配合 `scrcpy` + `VideoToolbox` 实现 60fps 流畅渲染。 |
| **2核 / 2GB 轻量无头沙箱** | 采用 `-no-window -no-audio -cores 2 -memory 2048` 极简配置，彻底去除传统模拟器的冗余 Qt 窗体与高内存占用，支持 **Quick Boot 快照** 秒级唤醒与合盖休眠挂起。 |
| **无极窗口自由调节** | 去除固定最大/最小尺寸死锁，支持鼠标拖拽窗口边缘**无极自由缩放**（最小 320×568，无上限）与 **9:16 比例锁定**一键切换，配合 `WindowAccessor` 自动记忆上次窗口宽高与位置。 |
| **三种网络模式秒级切换** | 原生支持 **直连网络（NAT）**、**Clash / Mihomo 代理（`10.0.2.2:7890`）** 以及 **自定义受控代理（Host:Port）**，无需修改宿主机局域网绑定即可在沙箱内安全分流。 |
| **双通道 `.llpatch` 热升级** | **通道 A**：启动自动执行 `appops set ... REQUEST_INSTALL_PACKAGES allow` 预授权，100% 兼容浪理财应用内 `.llpatch` 增量热更新。<br />**通道 B**：宿主直连 `langlicai-lite-releases` 检测 `latest.json`，一键静默覆盖安装（`adb install -r -d`），完整保留 SQLite 账本与登录态。 |
| **极简冷灰 / 钛金属控制台** | 沿用浪理财 Lite 标志性的中性冷灰调色板（`LitePalette`），支持 macOS 深浅外观自适应；集成环境自检灯、一键截屏分享、Quick Boot 快照管理与 Apple Unified Logging (`RuntimeLog`) 实时诊断。 |

---

## 仓库结构

```text
langlicai-lite-for-macos/
├── Config/
│   └── Info.plist                  # macOS App Bundle 配置 (CFBundleName: 浪理财Lite, LSMinimumSystemVersion: 14.0)
├── Sources/
│   ├── RuntimeCore/                # Android App Runtime 核心引擎 (Swift Package Library)
│   │   ├── RuntimeConfig.swift         # VMProfile / DisplayProfile / NetworkMode / WindowGeometry / HotUpdatePolicy
│   │   ├── ToolchainLocator.swift      # ARM64 / Hypervisor / ADB / Emulator / scrcpy / AVD 自动探测
│   │   ├── ProcessRunner.swift         # 异步子进程执行器、实时日志流与优雅终止
│   │   ├── EmulatorController.swift    # 无头 AVD 启停、Quick Boot 快照与休眠唤醒
│   │   ├── HotUpdateEngine.swift       # 应用内 .llpatch 预授权与宿主静默覆盖升级
│   │   ├── ScrcpyController.swift      # 动态虚拟显示 (--new-display) 与 60fps 投屏控制
│   │   └── RuntimeDiagnostics.swift    # Apple Unified Logging (RuntimeLog)
│   └── LangLiCaiApp/               # macOS SwiftUI / AppKit 外壳
│       ├── LangLiCaiRuntimeApp.swift   # @main 入口、无极窗口管理与 WindowAccessor
│       ├── RuntimeViewModel.swift      # @MainActor 沙箱生命周期、网络模式、热升级与窗口状态管理
│       └── ContentView.swift           # 中性冷灰控制台、StageView 运行舞台与 ToolchainCheckView 自检面板
├── Tests/
│   └── RuntimeCoreTests/           # RuntimeCore 单元测试套件
├── scripts/
│   ├── setup-runtime.sh            # 一键探测/安装 Homebrew 依赖、创建 LangLiCaiRuntime AVD 与拉取最新 APK
│   ├── launch-runtime.sh           # CLI 一键验证启动脚本 (--direct / --clash / --size)
│   └── package-dmg.sh              # 构建 LangLiCai.app 并封装 DMG 与 .sha256
├── docs/
│   ├── runtime-architecture.md     # Android App Runtime for macOS 完整架构设计文档
│   └── android-parity.md           # 历史原生移植对照记录
├── .github/workflows/
│   ├── macos.yml                   # CI 编译与单元测试
│   └── release.yml                 # 自动化打包并发布 GitHub Release
└── Package.swift                   # Swift Package Manager 工程清单
```

---

## 快速上手与本地验证

### 1. 初始化运行时依赖与 AVD（首次运行）
```bash
./scripts/setup-runtime.sh --auto-install
```
脚本将自动检查 Apple Silicon 环境、`adb`、`emulator`、`scrcpy`，创建 2核/2GB 的 `LangLiCaiRuntime` (Android 14 ARM64) 虚拟设备，并缓存官方最新 APK。

### 2. CLI 一键启动验证
```bash
# 直连模式启动，默认无极尺寸
./scripts/launch-runtime.sh --direct

# 启用宿主机 Clash 代理 (默认 7890) 并指定初始窗口尺寸
./scripts/launch-runtime.sh --clash 7890 --size 450x800
```

### 3. 运行单元测试与构建应用
```bash
swift test
swift run LangLiCai
```

### 4. 查看系统级诊断日志
```bash
log stream --predicate 'subsystem == "com.longwishine.langlicai.runtime"'
```

### 5. 打包 DMG 镜像
```bash
./scripts/package-dmg.sh
```
打包产物位于 `dist/` 目录，包含 `浪理财Lite-<ver>-macOS.dmg`、`LangLiCai-Lite-<ver>-macOS.dmg` 及 `.sha256` 校验文件。

---

## 许可证

Copyright © Longwishine. All rights reserved.
