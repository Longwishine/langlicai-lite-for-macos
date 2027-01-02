# 浪理财Lite for macOS

> **双技术路线并行**：本仓库同时维护两条 macOS 实现路线，分别对应不同分支，互不干扰、独立安装与存储数据。

## 下载与版本

| 版本 | 当前发布 | 适用环境 |
| --- | --- | --- |
| 纯原生 macOS | [下载 0.10.196 DMG](https://github.com/Longwishine/langlicai-lite-for-macos/releases/download/native-v0.10.196/LangLiCai-Lite-Native-0.10.196-macOS.dmg) · [发布详情](https://github.com/Longwishine/langlicai-lite-for-macos/releases/tag/native-v0.10.196) | macOS 14+，Apple Silicon / Intel，无需 Android 沙盒 |
| Android 沙盒容器 | [2.0.0-alpha.8 发布](https://github.com/Longwishine/langlicai-lite-for-macos/releases/tag/v2.0.0-alpha.8) | Apple Silicon，需配置 Android Runtime |

两个版本独立安装、独立保存账本。原生版的 ZIP 与校验文件也在对应发布页，供应用内更新使用。

## 两条技术路线

| 分支 | 技术路线 | 核心实现 | 适用场景 | 发布标签 |
| --- | --- | --- | --- | --- |
| [`mac`](https://github.com/Longwishine/langlicai-lite-for-macos/tree/mac) | **Android 沙盒容器版** | Android 运行时 + 投屏与增量更新外壳 | 与 Android 端行为完全一致、快速同步 | 原有发布规则 |
| [`mac-native`](https://github.com/Longwishine/langlicai-lite-for-macos/tree/mac-native) | **纯原生 macOS 版** | SwiftUI + AppKit + Swift Charts（最低 macOS 14） | 原生性能、动态窗口布局、独立本地账本 | `native-v*`（含 `.dmg` / `.zip`） |

---

## 当前分支：纯原生 macOS 版（`mac-native`）

使用 SwiftUI、AppKit、Swift Charts 和系统框架实现。最低支持 macOS 14。可通过“浪理财 → 窗口尺寸”切换对照、桌面和宽屏布局。底部导航支持拖动选择。菜单中的示例预览只在内存中生效。应用与 Android 容器独立运行，使用独立的应用标识与本地账本。

## 构建

安装 Xcode 命令行工具后，在本目录执行：

```bash
swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone
bash scripts/package.sh
open "dist/浪理财Lite 原生.app"
```

公网数据测试可通过 `NATIVE_LITE_NETWORK_TESTS=1 swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone` 启用。打包脚本使用本机临时签名，适用于本机测试。正式对外分发需自行配置 Developer ID 签名及公证。

## 原生更新

运行 `bash scripts/release-assets.sh` 会生成原生 ZIP、SHA-256 和 `native-manifest.json`，位于 `dist/release`。将三件资源附加到同一仓库的 `native-v版本号` 正式发布后，应用可检查并下载安装。此脚本不会上传或创建发布。

应用每天最多自动检查一次，也可在数据页手动检查。安装前核对来源、大小、SHA-256、应用标识、版本与代码签名，用户确认后辅助程序替换应用并重启。签名验证能发现内容损坏。临时签名的发布来源仍依赖 GitHub 仓库的访问控制。正式分发应使用 Developer ID 和公证。

构建后可运行 `bash scripts/test-update.sh`，在临时目录验证归档、校验、版本保护和替换流程。此测试不会修改已安装应用。

打包默认生成 arm64 和 x86_64 通用应用。修改 `VERSION` 和 `BUILD_NUMBER` 可设置版本。仓库的 `.github/workflows/native-macos.yml` 在推送到 `mac-native` 时自动构建。手动发布选项默认关闭，GitHub 需要在默认分支注册该工作流后才可从网页手动触发。源码压缩包内的 `ci/native-macos.yml` 是同一工作流的副本。

打包会校验圆角应用图标，以及资源包内代币、ETF 和证券徽标的清单与文件校验值。也可用 `python3 scripts/verify-badge-assets.py --bundle /path/to/NativeLite_NativeLite.bundle` 单独检查资源包。

## 实现范围

- 总览、明细、市场、热力图、市场消息、数据六个页面，支持窗口动态调整、深浅色与独立示例预览。
- 动态标的徽标、资产与盈亏、组合走势图、持仓分布和天气、市场指数与地图、热力图行业下钻、分组、面积设置、自选高亮、历史周期、缩放和平移、全屏。
- 交易录入、账本重放、证券名称与代码搜索、自选、行情及汇率刷新、交易时段与周末估值、新闻筛选与收藏、应用内新闻阅读、新闻归档与关注词和屏蔽设置、国内多源新闻、外媒标题翻译、指数历史图、天气详情及指数选择、分享图复制到剪贴板。
- 本地快照备份、Android 账本交换格式、OneDrive 授权和应用文件夹备份入口。理财师支持 DeepSeek 联网检索与系统语音输入。

## 数据与权限

本机账本保存在 `~/Library/Application Support/LangLiCaiLiteNative/portfolio.json`。示例预览不写入真实账本。OneDrive 令牌和 DeepSeek API Key 存放在钥匙串。语音输入需用户授权麦克风及语音识别权限。发送持仓给理财师前会显示确认提示。

本地完整快照包含外观、行情和新闻设置，导出时使用密码加密。导入兼容旧版未加密 JSON。账本交换使用 Android 的 CSV/llbackup 格式。安卓旧版加密备份可使用原密码恢复。云端备份目前没有独立密码加密。跨端交换已用 Android Java 实现与 Swift 实现进行双向格式测试。可运行 `bash scripts/test-interop.sh /path/to/android-repository` 和 `bash scripts/test-backup-crypto.sh /path/to/android-repository` 复验，需要 JDK。

OneDrive 上传会同步安卓格式的自选与新闻规则文件。上传成功后清理七天前的旧流水备份，至少保留最新一份。原生配对快照仅在对应流水删除成功后清理。恢复共享设置需单独确认，账本保持不变。真实账号往返仍需验收。

上传时还会发布 `portfolio-holdings-v1.json`，供兼容应用读取证券数量、分币种现金和参考估值。缺失行情或汇率时参考估值为空。示例预览禁止上传。

## 对照与验证

参考 Android 仓库提交 `69c6b3bf5bae24555578cd5fbeca3fa8a8dbf344`，以及 macOS 容器仓库提交 `b6847618718a4e8088c1f8f6043d6eeb5a30a8d4`。本目录为独立原生实现，未更改原容器运行方式。

已验证 Swift 测试、公开行情及新闻接口、应用签名、安装启动、窗口缩放与主要页面。行情依赖外部数据源，可能延迟或缺失。OneDrive、DeepSeek 及语音功能仍需使用真实账号和系统权限进行端到端验收。界面以 Android 实现及截图为参照，已完成部分区域的逐像素差异比较，仍需完成同数据全页比较和边缘交互验收。
