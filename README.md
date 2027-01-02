# 浪理财Lite · macOS (Android App Runtime)

<p align="center">
  <img src="Sources/LangLiCaiApp/Resources/LiteWave.png" width="128" height="128" alt="浪理财Lite Logo" />
</p>

<p align="center">
  <strong>基于 Apple Silicon Hypervisor.framework 与 scrcpy + VideoToolbox 的 macOS 14+ 原生级 Android 运行时外壳</strong>
  <br />
  ARM64 硬件虚拟化 ｜ 4核 4GB 轻量无头沙箱 ｜ 原生单窗口 60fps 投屏 ｜ 共用宽高无极缩放 ｜ Mac 键盘 / 中文输入法 ｜ AI 日志诊断
</p>

<p align="center">
  <a href="https://github.com/Longwishine/langlicai-lite-for-macos/actions/workflows/macos.yml"><img src="https://github.com/Longwishine/langlicai-lite-for-macos/actions/workflows/macos.yml/badge.svg" alt="macOS checks" /></a>
  <a href="https://github.com/Longwishine/langlicai-lite-for-macos/releases/tag/v2.0.0-alpha.8"><img src="https://img.shields.io/github/v/release/Longwishine/langlicai-lite-for-macos?include_prereleases&label=Release&color=3478F6" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%2014.0%2B-blue" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Architecture-Apple%20Silicon%20(arm64)-success" alt="Apple Silicon arm64" />
  <img src="https://img.shields.io/badge/Runtime-Android%2014%20%2B%20scrcpy%205.2-34C759" alt="Android 14 + scrcpy 5.2" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-orange" alt="Swift 5.9+" />
</p>

---

## 下载与版本

| 版本 | 当前发布 | 适用环境 |
| --- | --- | --- |
| 纯原生 macOS | [下载 0.10.196 DMG](https://github.com/Longwishine/langlicai-lite-for-macos/releases/download/native-v0.10.196/LangLiCai-Lite-Native-0.10.196-macOS.dmg) · [发布详情](https://github.com/Longwishine/langlicai-lite-for-macos/releases/tag/native-v0.10.196) | macOS 14+，Apple Silicon / Intel，无需 Android 沙盒 |
| Android 沙盒容器 | [2.0.0-alpha.8 发布](https://github.com/Longwishine/langlicai-lite-for-macos/releases/tag/v2.0.0-alpha.8) | Apple Silicon，需配置 Android Runtime |

两个版本独立安装、独立保存账本。原生版的 ZIP 与校验文件也在对应发布页，供应用内更新使用。

## 两条技术路线

本仓库同时维护两条 macOS 实现路线，分别对应不同分支，互不干扰、独立安装与存储数据：

| 分支 | 技术路线 | 核心实现 | 适用场景 | 发布标签 |
| --- | --- | --- | --- | --- |
| [`main`](https://github.com/Longwishine/langlicai-lite-for-macos/tree/main) / [`mac`](https://github.com/Longwishine/langlicai-lite-for-macos/tree/mac) | **Android 沙盒容器版** | Hypervisor.framework + Android 14 + scrcpy 60fps 投屏 | 与 Android 端行为完全一致、快速同步 | `v2.0.0-alpha.8` 沙盒发布 |
| [`mac-native`](https://github.com/Longwishine/langlicai-lite-for-macos/tree/mac-native) | **纯原生 macOS 版** | SwiftUI + AppKit + Swift Charts（最低 macOS 14） | 原生性能、动态窗口布局、独立本地账本 | `native-v*`（含 `.dmg` / `.zip`） |

---

## 📸 实机演示

<p align="center">
  <img src="docs/screenshots/01-launcher-console.png" width="760" alt="主控台与环境自检" />
  <br />
  <sub><b>主控台与环境自检</b>：Apple Silicon 一键自检、网络分流切换、双通道热升级与原生单窗口运行状态</sub>
</p>

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/02-portfolio-overview.png" width="240" alt="资产总览" />
      <br /><sub><b>资产总览</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/03-holdings-watchlist.png" width="240" alt="持仓明细" />
      <br /><sub><b>持仓明细 & MyHoldings</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/04-global-market.png" width="240" alt="全球市场天气" />
      <br /><sub><b>全球市场天气</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/05-heatmap.png" width="240" alt="高清热力图" />
      <br /><sub><b>高清热力图</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/06-market-news.png" width="240" alt="市场消息" />
      <br /><sub><b>市场消息</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/07-data-center.png" width="240" alt="数据中心与高级行情" />
      <br /><sub><b>数据中心 & 高级行情</b></sub>
    </td>
  </tr>
</table>

---

## 📥 获取应用

| 安装包 | 适用架构 | 运行环境 | 下载通道 |
| --- | --- | --- | --- |
| **`浪理财Lite-*-macOS.dmg`**<br />`LangLiCai-Lite-*-macOS.dmg` | Apple Silicon（ARM64） | macOS 14.0 (Sonoma) 及以上 | [**GitHub Releases 立即下载**](https://github.com/Longwishine/langlicai-lite-for-macos/releases/tag/v2.0.0-alpha.8) |

> **安装提示**：双击打开 DMG 磁盘镜像，将 `浪理财Lite.app` 拖入 `/Applications`（应用程序目录）即可使用。首次启动时，若宿主尚未安装 Android SDK / `scrcpy`，应用内置环境自检面板会引导一键执行 `setup-runtime.sh` 完成依赖安装、AVD 创建与最新 APK 缓存。

---

## 核心架构与特性

详细技术设计请参阅 [架构设计文档 (`docs/runtime-architecture.md`)](docs/runtime-architecture.md)。

| 模块 | 能力概览 |
| --- | --- |
| **Apple Silicon 硬件虚拟化** | 依托 `Hypervisor.framework` 直接运行 ARM64 (`arm64-v8a`) Android 14 镜像，零指令翻译损耗；`gfxstream` + Apple Metal / MoltenVK 硬件渲染加速，默认分配 4 核 / 4096 MB 无头沙箱，支持 Quick Boot 与休眠挂起。 |
| **原生单窗口 60fps 投屏** | `ScrcpyNativeClient` 直连 `scrcpy-server` 5.2 H.264 视频流与控制通道，通过 `VideoToolbox` + `AVSampleBufferDisplayLayer`（`DisplayImmediately` 零延迟上屏）硬解渲染在单个原生 `NSWindow` 内，内置顶部 Toolbar 返回键、置顶与原生最小化/全屏。 |
| **共用宽高 & 无极热缩放** | 窗口与虚拟屏共用一套宽高（pt），拖动边缘时冻结画面、松手后通过 `TYPE_RESIZE_DISPLAY(21)` 原位热生效并自动按 2.0x Retina 同步高清像素；内置 **Fold6 未展开 / 展开** 双预设与自定义 PPI 热生效（`wm density`）。 |
| **Mac 键盘与中文输入法** | `ScrcpyDisplayNSView` 完整实现 `NSTextInputClient` 与 `TYPE_INJECT_TEXT`，支持英文、macOS 中文输入法上屏、`Cmd+V` 粘贴以及退格、回车、Tab、Esc、方向键。 |
| **高可靠 ADB 与原地恢复** | 采用 `adb forward tcp:0` 动态端口分配、默认 `5037` 端口冲突自动隔离兜底（`ANDROID_ADB_SERVER_PORT`），并在断流重连时通过 `am display move-stack` 将现有任务迁回新虚拟屏，保留当前页面。 |
| **双通道 `.llpatch` 热升级** | 启动自动预授权 `REQUEST_INSTALL_PACKAGES` 兼容应用内 `.llpatch` 增量更新；同时支持宿主从 `langlicai-lite-releases` 一键静默覆盖安装或导入本地 APK，完整保留账本与登录态。 |
| **AI 日志诊断 & 一键复制** | 控制台抽屉内置系统级日志流、一键「复制日志」以及可配置 Key 的 DeepSeek AI 诊断入口，结合上下文快速定位启动与运行异常。 |

---

## 仓库结构

```text
langlicai-lite-for-macos/
├── Config/
│   └── Info.plist                  # macOS App Bundle 配置 (CFBundleName: 浪理财Lite, LSMinimumSystemVersion: 14.0)
├── Sources/
│   ├── RuntimeCore/                # Android App Runtime 核心引擎 (Swift Package Library)
│   │   ├── RuntimeConfig.swift         # VMProfile / DisplayProfile / NetworkMode / WindowGeometry / HotUpdatePolicy
│   │   ├── RuntimeSessionState.swift   # 沙箱存活与投屏连接解耦状态机
│   │   ├── ToolchainLocator.swift      # ARM64 / Hypervisor / ADB / Emulator / scrcpy / AVD 自动探测
│   │   ├── ProcessRunner.swift         # 异步子进程执行器、非阻塞管道排空与优雅终止
│   │   ├── EmulatorController.swift    # 无头 AVD 启停、ADB 端口隔离兜底、显示密度与任务栈迁移
│   │   ├── ScrcpyNativeClient.swift    # scrcpy 5.2 二进制协议客户端、动态端口与 H.264 硬解流
│   │   ├── ScrcpyController.swift      # scrcpy 外部启动参数与自适应尺寸辅助
│   │   ├── HotUpdateEngine.swift       # 应用内 .llpatch 预授权与宿主静默覆盖升级
│   │   ├── RuntimeAIDiagnostician.swift# DeepSeek AI 运行日志诊断客户端
│   │   └── RuntimeDiagnostics.swift    # Apple Unified Logging (RuntimeLog)
│   └── LangLiCaiApp/               # macOS SwiftUI / AppKit 外壳
│       ├── LangLiCaiRuntimeApp.swift   # @main 入口与菜单命令
│       ├── RuntimeViewModel.swift      # @MainActor 沙箱生命周期、热升级、尺寸同步与日志管理
│       ├── SandboxNavHUD.swift         # 原生单窗口控制器、VideoToolbox 渲染、触控/键盘/IME 转发
│       ├── ContentView.swift           # 中性冷灰控制台、自检面板、AI 诊断与日志抽屉
│       └── Resources/                  # 应用图标与品牌资源 (LiteWave.png)
├── Tests/
│   └── RuntimeCoreTests/           # RuntimeCore 单元测试套件
├── scripts/
│   ├── setup-runtime.sh            # 一键探测/安装 SDK 与依赖、创建 LangLiCaiRuntime AVD 与拉取最新 APK
│   ├── launch-runtime.sh           # CLI 一键验证启动脚本 (--direct / --clash / --size)
│   └── package-dmg.sh              # 构建 LangLiCai.app 并封装 DMG 与 .sha256
├── docs/
│   ├── runtime-architecture.md     # Android App Runtime for macOS 完整架构设计文档
│   └── android-parity.md           # 历史原生移植对照记录
├── .github/workflows/
│   ├── macos.yml                   # CI 编译、单元测试与候选 DMG 构建
│   └── release.yml                 # 自动化打包并发布 GitHub Release
└── Package.swift                   # Swift Package Manager 工程清单
```

---

## 快速上手与本地验证

### 1. 初始化运行时依赖与 AVD（首次运行）
```bash
./scripts/setup-runtime.sh --auto-install
```
脚本将自动检查 Apple Silicon 环境、`adb`、`emulator`、`scrcpy` 与 `cmdline-tools;latest`，创建 `3 cores / 3072 MB` 的 `LangLiCaiRuntime` (Android 14 ARM64) 虚拟设备，并缓存官方最新 APK。

### 2. CLI 一键启动验证
```bash
# 直连模式启动
./scripts/launch-runtime.sh --direct

# 启用宿主机 Clash 代理 (默认 7890) 并指定初始窗口尺寸
./scripts/launch-runtime.sh --clash 7890 --size 450x800
```

### 3. 运行单元测试与启动应用
```bash
swift test
swift run LangLiCai
```

### 4. 打包 DMG 镜像
```bash
./scripts/package-dmg.sh
```
打包产物位于 `dist/` 目录，包含 `浪理财Lite-<ver>-macOS.dmg`、`LangLiCai-Lite-<ver>-macOS.dmg` 及 `.sha256` 校验文件。

---

## 许可证

Copyright © Longwishine. All rights reserved.
