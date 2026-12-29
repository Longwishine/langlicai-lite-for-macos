# 浪理财Lite · macOS

<p align="center">
  <img src="Sources/LangLiCai/Resources/LiteWave.png" width="128" height="128" alt="浪理财Lite Logo" />
</p>

<p align="center">
  <strong>独立的原生 Swift + SwiftUI macOS 14+ 投资组合看板</strong>
  <br />
  零自建后端 ｜ 客户端直连公开行情 ｜ SQLite 独立账本 ｜ 双市场 500/500 高清热力图 ｜ OneDrive 云备份
</p>

<p align="center">
  <a href="https://github.com/Longwishine/langlicai-lite-for-macos/actions/workflows/macos.yml"><img src="https://github.com/Longwishine/langlicai-lite-for-macos/actions/workflows/macos.yml/badge.svg" alt="macOS checks" /></a>
  <a href="https://github.com/Longwishine/langlicai-lite-for-macos/releases/latest"><img src="https://img.shields.io/github/v/release/Longwishine/langlicai-lite-for-macos?label=Release&color=3478F6" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%2014.0%2B-blue" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Architecture-Universal%20(arm64%20%2B%20x86__64)-success" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-orange" alt="Swift 5.9+" />
</p>

---

## 📥 获取应用

| 安装包 | 适用架构 | 运行环境 | 下载通道 |
| --- | --- | --- | --- |
| **`浪理财Lite-1.3.13-macOS.dmg`**<br />`LangLiCai-Lite-1.3.13-macOS.dmg` | Universal（Apple Silicon M1~M4 / Intel） | macOS 14.0 (Sonoma) 及以上 | [**GitHub Releases 立即下载**](https://github.com/Longwishine/langlicai-lite-for-macos/releases/latest) |

> **安装提示**：双击打开 DMG 磁盘镜像，将 `浪理财Lite.app` 拖入 `/Applications`（应用程序目录）即可完成安装。已包含通用架构（Universal Binary）优化与 Ad-hoc 签名支持。

---

## 核心特性

| 模块 | 能力概览 |
| --- | --- |
| **全市场高清热力图** | 完整覆盖 **标普 500** 与 **沪深全 A 前 500** 及 **我的持仓**；全量内置 **1135 张品牌圆标**，达成双市场 **500/500** 品牌圆标全覆盖；支持 `当天 / 5分钟 / 5日 / 10日 / 年初至今` 多周期直读秒切，后台平滑 **4 秒自动实时刷新**；统一方块自适应压缩层级，A 股永不回退为 6 位数字代码。 |
| **多时段行情引擎** | 常规盘中直连腾讯行情；美股延长时段遵循 **百度股市通 → 东方财富 → TradingView** 智能接力链条，同轮低优先级报价绝不覆盖高优先级；休市窗口无缝接入 **Trade.xyz → Binance TradFi → Polymarket** 周末永续参考行情，现货与永续清晰分隔。 |
| **本地独立账本与估值** | 基于独立 SQLite 数据库，全量资产与交易流水（买入/卖出/分红/入金/出金/编辑/作废）本地持久化，严格保证重启无损与幂等重放；支持以 CNY / HKD / USD 统一折算全账户估值采样与折线/K 线组合走势，提供原币历史入口。 |
| **1080×1920 视觉分享卡** | 遵循 Android Lite 标志性设计语言，支持按 9:16 原生渲染并导出 1080×1920 竖版高清分享 PNG：包含 **我的持仓、MyPicks 自选、市场热力图、已实现收益汇总卡、逐笔交割单以及市场快讯**（默认隐藏持仓与盈亏敏感数字，保护隐私安全）。 |
| **财经快讯 & 环球市场** | 并发聚合华尔街见闻与财联社快讯，支持持仓标的智能匹配、历史快讯索引与应用内阅读；全球六大洲核心指数行情与市场天气九级健康度评分。 |
| **OneDrive 端到端云备份** | 支持导出与恢复 `.llbackup` 安全备份包，提供密码加密与签名校验，全面兼容 Android Lite 备份格式，支持跨端账本迁移与同步。 |
| **理财师与系统原生语音** | 集成 DeepSeek 两阶段公网合规检索理财咨询（仅检索公开证券，绝不出境用户敏感资产与账本信息）；支持 macOS 原生离线语音听写，智能解析交易流水草稿并供用户核对确认入账。 |
| **设计品味与极致性能** | 忠实还原 Android Lite 极简中性冷灰视觉（零刺眼高亮色），完美适配 macOS 原生深浅外观；集成 **Apple Unified Logging (`LiteLog`)** 统一诊断引擎，秒查网络与账本事件；内存级静态数据缓存，确保 60fps 流畅手势缩放与平移。 |

---

## 视觉与交互品味

> *"What matters most is the taste."*

浪理财 Lite macOS 客户端秉持对专业投资者视觉品味的极致追求：
- **中性低饱和调色板**：采用中性银灰与钛金属质感边框（`LitePalette`），舍弃俗气刺眼的荧光色系，在长时间盯盘时提供克制、专注的视觉体验。
- **Canvas 原生高性能方块**：热力图基于 SwiftUI `Canvas` 与 `Treemap` 算法直接栅格化绘制，支持无级滚轮缩放、双指捏合（MagnificationGesture）与阻尼平移拖拽。
- **系统级诊断追踪**：通过 `LiteLog` 与 macOS `os.Logger` 深度绑定。在终端执行：
  ```bash
  log stream --predicate 'subsystem == "com.longwishine.langlicai.lite"'
  ```
  即可实时观察各行情源的并发耗时、时段接力状态与 SQLite 事务流水，问题定位透明直观。

---

## 仓库结构

```text
langlicai-lite-for-macos/
├── Config/
│   └── Info.plist                  # macOS App Bundle 核心配置 (CFBundleName: 浪理财Lite)
├── Sources/
│   ├── LedgerCore/                 # 跨平台核心业务逻辑 (Swift Package Library)
│   │   ├── ExtendedQuotePriority.swift # 延长时段报价优先级链条 (百度 > 东财 > TV)
│   │   ├── HeatmapTileLayout.swift     # 热力图方块自适应压缩排版规范
│   │   ├── TencentPeriodMetrics.swift  # 腾讯行情多周期直读模型
│   │   ├── TradingViewBatchParser.swift# TradingView 美股批量报价解析器
│   │   ├── Ledger.swift                # SQLite 账本底座与流水重放
│   │   ├── LedgerCSV.swift             # CSV 导入导出与冲突比对
│   │   ├── MarketCalendar.swift        # 全球交易所日历与交易时段判定
│   │   ├── PortfolioTrend.swift        # 全账户盘中资产估值与趋势采样
│   │   └── LiteLog.swift               # Apple Unified Logging 统一系统诊断引擎
│   └── LangLiCai/                  # macOS 客户端界面与交互实现 (SwiftUI)
│       ├── App.swift                   # 应用主入口、窗口配置与全局路由
│       ├── HeatmapView.swift           # 全市场热力图、多周期秒切与 4 秒后台刷新
│       ├── OverviewView.swift          # 资产总览、持仓走势折线/K 线看板
│       ├── HoldingsView.swift          # 真实持仓盈亏明细与逐笔交割单
│       ├── PicksTable.swift            # MyPicks 自选股看板与详情联动
│       ├── GlobalMarketView.swift      # 全球市场指数与天气晴雨表
│       ├── NewsView.swift              # 华尔街见闻与财联社快讯聚合
│       ├── AdvisorView.swift           # DeepSeek 两阶段联网理财师
│       ├── OneDriveView.swift          # OneDrive 端到端云备份与快照恢复
│       └── Resources/                  # 1135 枚高清圆标、标的池与品牌原料
├── Tests/
│   └── LedgerCoreTests/            # 完整单元回归测试套件 (与 Android 对照)
├── scripts/
│   └── package-dmg.sh              # 智能出包脚本 (Universal 二进制 + 图标生成 + DMG 封装)
├── docs/
│   └── android-parity.md           # 与 Android Lite 1.3.13 逐项功能对照与验收记录
├── .github/workflows/
│   ├── macos.yml                   # 日常推送测试、Universal 编译与分享卡验证
│   └── release.yml                 # 纯云端一键自动化打包与 GitHub Release 发布
└── Package.swift                   # Swift Package Manager 工程清单
```

---

## 本地构建与验证

### 1. 运行完整单元测试集
```bash
swift test
```

### 2. 本地以 Debug 模式启动客户端
```bash
swift run LangLiCai
```

### 3. 本地一键打包 DMG 镜像
```bash
./scripts/package-dmg.sh
```
打包成功后，可在 `dist/` 目录下找到生成的 `浪理财Lite-1.3.13-macOS.dmg` 及其 `.sha256` 校验和文件。

---

## 许可证

Copyright © Longwishine. All rights reserved.
