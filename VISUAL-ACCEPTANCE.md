# 界面与行为验收记录

基准为 Android 1.3.15fix，提交 69c6b3bf5bae24555578cd5fbeca3fa8a8dbf344。原生应用使用独立账本。示例预览只在内存中生效，可通过 macOS 菜单“浪理财 → 示例预览”开启或关闭。

## 已观察的状态

| 页面 | 原生实现 | 验证范围 |
| --- | --- | --- |
| 总览 | Overview、PortfolioTrend、DockNavigation、Design | 安装版观察动态标的池、资产卡、币种、自选列表和导航。示例曲线与分享图尺寸有测试。 |
| 明细 | Overview、PortfolioCards、HoldingsArtwork | 调整持仓列表和排序，验证宽窄窗口。分享图对跨币种排序和缺失行情有测试。收益与自选单标的、自选列表使用竖版分享布局。 |
| 市场 | MarketPages、MarketIndexPanel、IndexDetail、WeatherDetail | 重启 Android 沙盒后直接对照市场页，调整天气卡、时钟和地图间距。原生地图支持双击缩放、拖动平移，安装版已检查放大绘制。指数接口和补充指数测试通过。 |
| 热力图 | HeatmapPage、HeatmapHierarchy、HeatmapStockDetail | 以 Android 对照尺寸直接观察全屏半导体分组的主要矩形、标识与文字。两端实时行情和面积权重可能不同。已补充缩放时屏幕尺寸间隙、周期历史回退与定时刷新；几何和行情合并有单元测试。 |
| 市场消息 | NewsPage、NewsReader、NewsArtwork | 安装版检查快讯、外媒翻译与原文切换、固定页头和滚动。长标题翻译使用真实公开标题测试。 |
| 数据 | DataPages、RealizedAnalysis、AdvisorPage | 安装版使用内存示例检查收益汇总和交割详情、数据状态、理财师输入框。流水编辑与回滚使用临时目录测试。 |
| 标的速览 | DetailPages | 安装版打开未持有的 AON、ABT，观察真实报价、来源、走势与盘口。 |
| 交易录入与状态 | EntryPanel、EntryEditor、StatusPage | 对照安卓买入与入金字段，检查原生输入切换；调试版验证面板高度、买卖滚动、入金收缩、实时金额预估及状态分组。标的速览与流水编辑复用贴底面板。 |
| 数据设置 | QuoteModeCard、DataGlyph、RealizedCard | 沙盒与安装版对照高级行情卡，验证星环、点阵、时段高亮、模式切换及桌面尺寸。内存示例检查收益卡，胜率按安卓规则显示整数。 |
| 流水管理 | LedgerPage、LedgerActionPanel | 安卓和非持久示例对照筛选、管理、编辑回填与作废确认；验证桌面宽度，未修改真实流水。 |
| 迁移与备份 | LocalRecovery、CloudActionPanel、LedgerImportReview | 对照安卓迁移页和云菜单，验证贴底面板。使用内存示例实际导入 CSV，再次导入提示无需导入。临时目录测试快照损坏、权限和恢复前留档。未登录真实 OneDrive。 |
| 全量备份加密 | BackupCipher、SnapshotPage | 使用内存示例在原生界面导出加密文件，解密至覆盖确认后取消。Java 与 Swift 双向互通及损坏文件测试通过。 |
| 迁移页同宽截图 | DataPages、Design、DockNavigation | Android 截图为 682×1538，原生截图为 682×1480。两端窗口装饰和系统底部区域不同，按内容起点对照并调整卡片间距、背景、开关和导航。尚未完成全页像素一致性验证。 |
| 迁移页局部像素比较 | compare-visual.py | 首张卡片选取 638×190 区域，按内容起点对齐。校准前后 RGB 平均绝对差为 18.415 和 12.941，最大通道差超过 16 的像素占比为 14.18% 和 7.19%。截图为 JPEG，结果受压缩和字体渲染影响。 |
| 数据页 | RealizedCard、DataPage | 使用隔离的同账本合成样本对照安卓，校准快捷入口、收益卡、分组切换、比例条和统计块。真实账本的全页对照仍需验收。 |
| 快讯页 | NewsPage、NewsTickerDirectory、CountryIndexMatcher | 对照公开新闻标题、卡片与列表，检查右键分享、删除和标的速览。补齐国家及标的识别，保留同时间来源顺序，测试覆盖匹配和排序。 |
| 市场页 | MarketPage、TradingClock | 对照同宽的实时市场页面，调整交易日选择器、天气卡留白与涨跌比例条。市场数据可能随时间变化。 |
| 热力图工具栏 | HeatmapPage、tileLayout | 对照安卓调整画布上下间距、范围、周期、时段和图例。实机观察同一时段的主要图块并验证桌面宽度重排。缺失面积按安卓规则在每层布局单独处理。两端行情权重仍可能不同。 |
| 外观预览 | ThemePreview | 使用安卓线框比例和颜色重绘系统、浅色、深色预览，开发版检查窄窗口绘制。 |
| 持仓明细 | AllocationCard、HoldingsWeather、HoldingRow、ViewModeToggle | 使用非持久化示例对照安卓卡片、环图、走势和价格列，验证桌面双列重排。列表与卡片切换使用双图标滑块，补充时段标记与单标的盘中切换。两端数据不同，融资说明行随余额条件显示。 |
| 导航 | DockNavigation | 安装版测试从总览拖到新闻、从数据拖到热力图，检查选中页与透镜。 |

## 尚未完成的验收

- Android 沙盒曾停留在全屏热力图，现已通过沙箱菜单重启恢复导航。已直接观察总览、明细、市场、新闻和数据页面，并对总览、新闻、市场及热力图进行对照。仍需在同一数据、同一主题和同等尺寸下逐屏比较。
- 已完成总览、市场及迁移页的局部像素差异报告。系统字体、控件、地图、分享图、触摸与鼠标反馈仍可能有可见差异。
- 尚未用真实 OneDrive 账号、DeepSeek 密钥或麦克风权限完成端到端验收。
- 未在 Intel Mac 上运行通用二进制，已验证其包含 x86_64 和 arm64 架构并通过签名检查。
- GitHub 原生正式发布、应用内远端下载安装和 Developer ID 公证尚未验收。

## 可重复执行

```bash
NATIVE_LITE_NETWORK_TESTS=1 swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone
bash scripts/test-update.sh
bash scripts/test-interop.sh /path/to/android-repository
bash scripts/test-session-parity.sh /path/to/android-repository
bash scripts/test-backup-crypto.sh /path/to/android-repository
KOTLINC=/path/to/kotlinc bash scripts/test-heatmap-parity.sh /path/to/android-repository
```

在菜单“浪理财 → 窗口尺寸”中切换 Android 对照尺寸、桌面布局和宽屏布局。也可以直接拖动窗口边缘。公网行情与新闻可能受上游可用性影响。

截图可用 Pillow 按同尺寸区域比较。先分别定位内容区域，避免把系统标题栏与导航留白混入计算。

```bash
python3 scripts/compare-visual.py android.jpg mac.jpg \
  --android-region 22,275,638,190 --mac-region 22,255,638,190

python3 scripts/compare-visual.py android.png mac.png \
  --regions scripts/visual-regions/overview.json
python3 scripts/compare-visual.py android.png mac.png \
  --regions scripts/visual-regions/market.json
python3 scripts/compare-visual.py android.png mac.png \
  --regions scripts/visual-regions/heatmap.json
python3 scripts/compare-visual.py android.png mac.png \
  --regions scripts/visual-regions/holdings.json
python3 scripts/compare-visual.py android.png mac.png \
  --regions scripts/visual-regions/news.json
python3 scripts/compare-visual.py android.png mac.png \
  --regions scripts/visual-regions/data.json
python3 scripts/sync-news-aliases.py /path/to/android-repository --check
```

总览资产卡校准前后 RGB 平均绝对差由 12.843 降至 9.503，首个指标块背景由 8.045 降至 0.084。市场天气、时钟和筛选区域校准后的平均绝对差分别为 10.634、16.069 和 9.912。两端实时数据与字体不同，这些数值仅用于已对齐区域的迭代比较。

热力图安装版 0.10.65 的画布区域平均绝对差为 26.409，超过 16 的像素占比为 30.74%。局部放大对照发现窄图块缺少涨跌幅，0.10.66 按安卓逻辑调整字体、图标与标签阈值。安装后画布平均绝对差为 24.668，苹果图块由 21.628 降至 16.101。截图由电脑操作工具压缩，图块权重与徽标也可能不同，需继续检查。

深色画布按实机截图校准显示色后，开发版画布平均绝对差降至 21.294，苹果图块降至 11.416。导出图保留原始色板。该结果受实时数据及截图压缩影响。

热力图布局额外使用安卓 Kotlin 源码生成对照样本，覆盖窄窗、宽屏、正方形、相同权重和缺失权重。Swift 测试逐块验证顺序及坐标，误差容限为百万分之一。重新生成样本需使用脚本的 `--write` 参数，并复核差异。

持仓页区域比较使用安卓真实数据和原生隔离示例，环图及卡片高度随数据变化。标题、列表切换控件和时段图标已继续校准。周末估值测试检查实时标记与继承价格的原始时间。

新闻页头校准后，按内容起点对齐的区域 RGB 平均绝对差从 28.308 降至 17.043。新闻标题与页面标题使用随包附带的 Noto Sans CJK SC Bold。字体来源、校验值和 OFL 许可见 `Sources/NativeLite/Resources/Fonts`。新闻标题比较须选择同一条新闻。

持仓分享面板已用隔离示例实机验证。分享图使用合成持仓渲染并检查结构，尚未取得两端同账本的逐像素结果。

分享图页头现使用 Android 项目中的 `share_brand_logo_dark.png`，并统一浪理财、分隔线和 Langlicai 字标。已渲染合成持仓分享图检查品牌与布局。原图 SHA-256 为 `9e430428eff8a322672fddb90439be1e1fd971ce9017ae74124c3b39ec7ee656`。

## 同账本合成对照

在独立 Android 模拟器和独立 macOS 测试应用中使用相同的合成流水及报价，禁用模拟器的网络刷新，避免影响实际账本。对比持仓天气、资产分布、持仓行、收益卡和收益详情面板。天气样本排除过期的延长时段报价，缺失分时行情时显示空状态。

`data-synthetic.json` 和 `holdings-synthetic.json` 保存对齐后的截图区域。数据页校准后的快捷入口、收益标题、分组切换区域 RGB 平均绝对差分别为 13.138、18.450、19.361。收益比例条按截图位置上移并改为独立圆角端点后，比例条区域由 61.732 降至 14.171，统计块为 11.074。持仓天气区域一次对照的平均绝对差为 11.211。截图经过 JPEG 压缩，系统字体与窗口装饰也会产生差异。这些数值仅代表所选区域和当时的构建。

```bash
python3 scripts/compare-visual.py android.jpg mac.jpg --regions scripts/visual-regions/data-synthetic.json
python3 scripts/compare-visual.py android.jpg mac.jpg --regions scripts/visual-regions/holdings-synthetic.json
python3 scripts/compare-visual.py android.jpg mac.jpg --regions scripts/visual-regions/news-synthetic.json
```

新闻页使用同内容合成样本复核。校准列表行距后，第二条快讯区域的 RGB 平均绝对差由 48.850 降至 20.404，第三条由 37.999 降至 13.579。头条字体、标签和摘要间距也按截图校准。更新时刻和系统字体仍会影响局部比较。

总览组合曲线已对照安卓实机画面补充区间变化、币种、行情时间及右侧坐标轴。开发版验证卡片与周期切换。示例数据为合成数据。

## 0.10.76 组合图与数据页复核

使用独立 Android 模拟器和独立原生应用，以同一组合行情样本切换 5 分钟、1 小时、全天、5 日、日 K、周 K 和月 K。核对蜡烛实体、影线、坐标、成本线、区间变化和日期标签。样本用于视觉对照，公网行情另行测试。窗口尺寸通过菜单切换验证，宽布局使用独立图表高度。

流水列表和管理弹层已对照安卓调整行距、筛选间距和弹层高度。分享图使用独立渲染测试检查深浅色及导出尺寸。设置词条编辑支持分组、恢复和取消。系统字体与窗口装饰仍存在差异，分享图尚未完成所有类型的逐像素比较。

数据页市场选择器和外观卡已在窄窗口对照。关注词面板验证了展开、移除草稿和取消后恢复。公开 AAPL 数据验证七个组合周期，港股半日市与百度分时回退另有离线测试。图表悬停复用投影，混合市场按已观察到的分钟价格加权。

图表日期分组可通过安卓 Java 源码重新验证。

```bash
bash scripts/test-trend-parity.sh /path/to/android-repository
```

## 0.10.77 个股与组合复核

自选速览使用独立底部面板，核对标题、报价、指标、周期选择、日 K 和盘口滚动。热力图个股与通用详情共用蜡烛绘制和周期选择，支持对应市场的额外周期。窗口宽度变化时图表重新投影。分享金额继续受现有隐私开关控制。

组合 K 线跨市场缺少当期数据时，使用已知收盘价作平价贡献，避免重复上一根蜡烛的涨跌和影线。这与安卓旧版沿用整根 OHLC 的计算有意不同，且有回归测试。合成对照使用独立测试应用，实际行情另行验证。系统字体和窗口装饰仍有差异，未完成所有分享图的逐像素比对。

混合市场分时使用已观察到的各市场价格，保留继承价格的来源时间。全天窗口以最新活跃市场的交易日为准，短周期以最新完整估值为终点。固定游标在刷新后重新匹配时间，数据滚出窗口时解除。新增流水校验精确成交金额，输入错误在操作按钮上方显示。公开个股行情已验证美股日、周、月、季、年 K 和 A 股日、周、月及六种分钟 K。

收益、自选、天气、新闻分享图使用相同合成内容对照安卓原始位图与 Swift 渲染。深色样本归一化后的 RGB 平均绝对差分别为 5.61、7.89、3.08、6.25。字体栅格、金属边缘和品牌细节仍存在差异。交割单的私密金额继续受分享开关控制。

业务弹层使用主窗口内底部叠层，尺寸随主窗口约束，支持嵌套和 Escape。系统文件导入与导出仍使用 macOS 文件选择器。热力图全屏在主窗口内容区内切换，保留导航与缩放状态，缩放视口随窗口尺寸重算。

热力图支持触控板捏合缩放、双指滚动平移、修饰键滚动缩放，以及窗口内放大、缩小、复位和退出按钮。已通过对照应用验证按钮、窗口尺寸变化、详情优先关闭与全屏 Escape 退出。物理触控板捏合和平移仍需设备手势验收。
