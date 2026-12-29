# Android App Runtime for macOS 架构设计

> **浪理财Lite · macOS** 采用 **Android App Runtime for macOS** 架构：以原生 SwiftUI 外壳为控制中心，底层依托 Apple Silicon `Hypervisor.framework` 硬件虚拟化运行轻量无头 Android 14（ARM64）沙箱，并通过 `scrcpy` + `VideoToolbox` / `Metal` 实现 60fps 低延迟视窗呈现与键鼠交互，从而在 macOS 上 100% 原生级运行官方 Android 端全部功能（含账本、行情、热力图、DeepSeek 理财师及 `.llpatch` 热升级）。

---

## 1. 总体分层架构

```text
┌───────────────────────────────────────────────────────────────────────┐
│                    macOS SwiftUI 外壳 (LangLiCaiApp)                   │
│  • 中性冷灰 / 钛金属控制台 (深浅外观自适应)                             │
│  • 无极窗口缩放 (WindowAccessor / 自由缩放 & 9:16 比例锁)               │
│  • 运行舞台区 (StageView) / 环境自检 (ToolchainCheckView) / 诊断日志   │
└───────────────────────────────┬───────────────────────────────────────┘
                                │ Swift Concurrency (async/await)
┌───────────────────────────────▼───────────────────────────────────────┐
│                    RuntimeCore 核心引擎 (Swift Package)                 │
│  • RuntimeConfig      (VMProfile / DisplayProfile / NetworkMode)       │
│  • ToolchainLocator   (ARM64 / Hypervisor / ADB / Emulator / scrcpy)   │
│  • ProcessRunner      (异步进程管理 / 实时日志流 / 优雅终止)            │
│  • EmulatorController (无头 AVD 启停 / Quick Boot / 休眠唤醒)           │
│  • HotUpdateEngine    (应用内 .llpatch 预授权 + 宿主静默覆盖升级)       │
│  • ScrcpyController   (动态虚拟显示 / 60fps 硬件编解码投屏)             │
│  • RuntimeLog         (Apple Unified Logging os.Logger 诊断)          │
└───────────┬───────────────────────────────────────────┬───────────────┘
            │ ADB / QEMU Control                        │ VideoToolbox / Metal
┌───────────▼───────────────────────────┐   ┌───────────▼───────────────┐
│   Android 14 ARM64 轻量沙箱 (AVD)      │   │     scrcpy 视窗渲染引擎    │
│  • Hypervisor.framework 零指令翻译     │◄──┤  • --new-display 动态适配  │
│  • 2 vCPU / 2048 MB RAM / -gpu host   │   │  • --max-fps=60           │
│  • -no-window -no-audio (纯后台运行)   │   │  • --no-vd-system-decor   │
│  • com.langlicai.portfolio            │   │  • 键鼠透传 / 截屏 / 拖拽  │
└───────────────────────────────────────┘   └───────────────────────────┘
```

---

## 2. Apple Silicon (M4) 硬件虚拟化优势

### 2.1 零指令翻译（Zero Binary Translation）
在搭载 M1–M4 系列芯片的 Apple Silicon Mac 上，宿主 CPU 与 Android 14 ARM64 (`arm64-v8a`) 沙箱共享同一指令集架构。借助 macOS 原生 `Hypervisor.framework`：
- **CPU 指令直通**：无需 x86↔ARM 二进制翻译（无 Rosetta / QEMU TCG 性能损耗），计算密集型任务（如全市场热力图渲染、SQLite 账本重放、K 线计算）接近真机原生速度。
- **GPU 宿主机直通（`-gpu host`）**：Android 内部 OpenGL ES / Vulkan 调用直接映射至 macOS Metal 与 Apple GPU 管线，配合 `scrcpy` 的 `VideoToolbox` 硬件 H.264/H.265 解码，实现流畅的 60fps 交互体验。

### 2.2 2核 / 2GB 轻量资源配置
针对单应用运行时（Single-App Runtime）场景，沙箱默认采用极简资源配额：
- **计算资源**：`cores = 2`，`memoryMB = 2048`，避免传统全功能模拟器动辄 4–8GB 内存的冗余占用。
- **无头后台运行**：强制附加 `-no-window -no-audio`，消除 Android Emulator 自带的 Qt 窗口与音频开销，所有画面统一由轻量级 `scrcpy` 承接。
- **Quick Boot 快照与休眠控制**：支持通过 `adb emu` 与 Quick Boot 快照实现秒级冷启动与 macOS 合盖休眠挂起/唤醒恢复。

---

## 3. 三种网络模式

`RuntimeConfig.NetworkMode` 提供三种清晰可控的网络拓扑：

| 模式 | 配置形式 | 底层实现 | 适用场景 |
| --- | --- | --- | --- |
| **直连网络（NAT）** | `.direct` | QEMU/Hypervisor 用户态 NAT 直连 | 日常直连腾讯/东方财富/百度公开行情与财经快讯 |
| **Clash 代理模式** | `.clash(port: 7890)` | 注入 `-http-proxy http://10.0.2.2:<port>` | 通过宿主机 Clash / Mihomo 代理访问海外行情或 GitHub Releases |
| **自定义受控代理** | `.custom(host, port)` | 注入 `-http-proxy http://<host>:<port>` | 企业内网代理、本地抓包调试代理或受控网络出口 |

> 注：在 Android Emulator 虚拟网络中，`10.0.2.2` 固定映射至 macOS 宿主机的 `127.0.0.1` 回环地址，因此无需修改 Clash 局域网绑定即可在沙箱内安全复用宿主机代理。

---

## 4. 双通道热升级机制（100% 兼容 `.llpatch`）

浪理财Lite 运行时在升级体验上与 Android 真机保持 100% 一致，并提供“应用内增量 + 宿主静默覆盖”双通道保障：

1. **通道 A：应用内 `.llpatch` 增量热升级预授权**
   - 沙箱启动并完成 `sys.boot_completed == 1` 检测后，`HotUpdateEngine` 自动执行：
     ```bash
     adb shell appops set com.langlicai.portfolio REQUEST_INSTALL_PACKAGES allow
     ```
   - 提前授予 `REQUEST_INSTALL_PACKAGES` 权限，彻底消除 Android 14 首次触发应用内热升级时弹出系统设置页阻断流程的问题，确保 `.llpatch` 补丁可无缝拉取并生效。
2. **通道 B：宿主静默覆盖升级**
   - `HotUpdateEngine` 请求官方发布清单：
     `https://github.com/Longwishine/langlicai-lite-releases/releases/latest/download/latest.json`
   - 与沙箱内 `adb shell dumpsys package com.langlicai.portfolio` 解析得到的 `versionName` / `versionCode` 比对。
   - 当发现新版本时，用户在控制台一键触发，宿主下载 APK 后执行 `adb install -r -d <apk>` 静默覆盖安装，**完整保留沙箱内 SQLite 账本数据、自选股与登录状态**。

---

## 5. 无极窗口调节与比例锁定

传统的固定窗口尺寸容易在不同分辨率屏幕（MacBook Air 内建屏 vs 外接 4K/5K 显示器）下造成操作受限。本架构采用**无极自由调节**设计：

- **解除尺寸死锁**：`WindowGroup("浪理财Lite")` 不设置固定上限或死锁宽高，最小仅保留 `320×568` 可用底线，支持向任意宽高无极拖拽缩放。
- **窗口几何记忆**：通过 `WindowAccessor` 桥接 `NSWindow`（监听 `NSWindow.didResizeNotification` 与 `didMoveNotification`），实时持久化 `WindowGeometry`（宽、高、坐标），下次启动自动还原上次布局。
- **双模式切换**：
  - **无极自由缩放（`freeform`）**：窗口与视窗随边缘拖拽自由铺展，适合多任务分屏与宽屏热力图浏览。
  - **9:16 比例锁定（`aspectLocked`）**：一键锁定经典竖屏比例，配合 `scrcpy --new-display` 动态分辨率重流与 `--no-vd-system-decorations`，还原纯粹的移动端视觉比例。
