# 延长交易时段对照

对照安卓源码快照 `c15b25f`。美股时段以纽约时间计算，交易日历负责
节假日和提前收市。行情时间与请求时间分别保存。

## 代码路径

| 范围 | 安卓入口 | macOS 入口 |
| --- | --- | --- |
| 时段与休市 | `ExtendedSession.java`、`MarketCalendar.java` | `ExchangeCalendar.swift`、`WeekendMarket.swift` |
| 常规与扩展行情 | `TencentQuotes`、`ExtendedQuotes.kt`、`ExtendedQuoteSource.kt` | `MarketService.swift`、`ExtendedMarket.swift` |
| 夜盘 | `BaiduSession`、`EastmoneySession`、`OvernightQuotes`、`ValuationQuotes` | `ExtendedMarket.swift`、`PortfolioStore.swift` |
| 周末 | `WeekendQuotes.kt`、`ValuationQuotes.java` | `WeekendMarket.swift` |
| 刷新与缓存 | `PortfolioRefresh.kt`、`PortfolioQuoteBook.kt` | `PortfolioStore.swift`、`ExtendedArchive` |
| 热力图 | `HeatmapData.kt`、`HeatmapScreen.kt` | `HeatmapQuoteBook.swift`、`HeatmapBatchQuotes.swift`、`HeatmapPage.swift` |
| 展示与分享 | `MainActivity.kt`、`QuoteSessionLabels.kt`、`WatchlistShare` | `SessionBadge.swift`、`WatchlistCard.swift`、`WatchlistSymbolDetail.swift`、`DetailPages.swift`、`PortfolioCards.swift` |

## 核对规则

- 常规报价、盘前、盘后、夜盘和周末分别判断，不仅凭当前时钟给报价贴标签。
- 周末现货与永续标记价分开。永续用于组合表现，现货估值保留真实来源和时间。
- 自选和持仓行可显示新鲜永续标记价。过期时回退到有时间的盘后参考。
  总资产估值继续使用现货参考。分享与详情沿用相应选价。
- 自选、持仓及近期卖出标的均进入行情范围。仅自选标的也需要周末报价。
- 只看盘中时不选扩展报价。历史周期的涨跌计算与实时价格是否到达分开。
- 切换模式后丢弃旧请求结果。缺失与快照不应显示为新成交。
- 分享卡片的时段取自实际选用的报价来源。

## 本轮实现与剩余差异

- 夜盘优先检查百度的品种与来源候选，再检查东财和 BOATS。
  BOATS 批量请求验证会话、成交量和时间。请求有并发及截止限制。
- 周末全市场来源共享请求缓存。缺少现货参考时补请求盘后快照，
  同一标的失败后延迟重试。快照保留快照标识。
- 热力图保留独立的现货回退和永续标记。非 1D 历史周期不依赖实时标记到达。
- 自选长按可拖动，支持单列、双列、筛选和边缘滚动，抬手后保存。
- 夜盘按来源记录成交、快照、无成交、无夜盘和不可用。只有百度、东财和 BOATS
  均明确返回无成交才显示「夜盘暂未成交」，其余缺失显示「夜盘暂未获取报价」。
  报告限当前夜盘窗口且有效期为 120 秒，模式切换丢弃旧请求结果。
- 公网 QQQ 周末标记和盘后快照可单独实测。实际夜盘 BOATS 往返须在
  夜盘时段验证。

## 验证

运行 `bash scripts/test-session-clock-parity.sh /path/to/AndroidLangLiCai`
会直接编译安卓交易日历和时段代码，对比 2026 至 2027 年的 10950 个边界采样。
运行 `bash scripts/test-night-quote-parity.sh /path/to/AndroidLangLiCai`
使用安卓夜盘选价代码生成对照样本。
运行 `swift test -j 4` 检查离线回归。公网测试需设置
`NATIVE_LITE_NETWORK_TESTS=1`。周末 QQQ 测试只在美股休市窗口运行，
数据源不可用时可能失败。

不同供应商的可用性、延迟和覆盖范围会变化。实时报价成功不等于成交，
无法从离线测试推断所有时段和标的均有有效报价。
