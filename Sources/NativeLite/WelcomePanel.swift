import SwiftUI

extension Notification.Name {
    static let showNativeWelcome=Notification.Name("LangLiCai.showWelcome")
}
@MainActor enum WelcomeLaunch {
    private static var shown=false
    static func claim() -> Bool {
        guard !shown else { return false }
        shown=true
        return true
    }
}
struct WelcomePanel:View {
    let maxHeight:CGFloat
    let dismiss:()->Void
    @Environment(\.colorScheme) private var scheme
    private struct Highlight {
        let title:String
        let detail:String
        let chart:Bool
    }
    private let releases:[(String,[Highlight])]=[
        ("0.10.196",[
            .init(title:"流水编辑字段",detail:"保留未填写的证券名称，并统一清理备注和名称两端空白。",chart:false)]),
        ("0.10.195",[
            .init(title:"流水管理弹层",detail:"修复短弹层顶部留白，使卡片随内容收缩。",chart:false)]),
        ("0.10.194",[
            .init(title:"组合图选点",detail:"精简浮动提示，分时显示时间与估值，K 线保留开高低收。",chart:true)]),
        ("0.10.193",[
            .init(title:"组合分时口径",detail:"全天标题使用完整实时估值，短周期提示按历史覆盖显示绘制方向。",chart:true)]),
        ("0.10.192",[
            .init(title:"行情设置同步",detail:"持仓与自选共用的时段选择会保存，切换行情模式时补发刷新。",chart:false)]),
        ("0.10.191",[
            .init(title:"持仓分享拼图",detail:"对齐双列持仓卡、单行金额和文字截断，统一分享图字体。",chart:false)]),
        ("0.10.190",[
            .init(title:"紧凑分时图",detail:"对齐曲线边距、末端圆点及无行情时的虚线占位。",chart:true)]),
        ("0.10.189",[
            .init(title:"组合图表刻度",detail:"对齐图表坐标轴字体及金额刻度宽度。",chart:true)]),
        ("0.10.188",[
            .init(title:"新闻自动关注",detail:"同步安卓持仓新闻别名和英文代码匹配规则。",chart:false)]),
        ("0.10.187",[
            .init(title:"热力图双指缩放",detail:"使用 macOS 原生缩放事件，连续缩放围绕当前指针位置。",chart:false)]),
        ("0.10.186",[
            .init(title:"安卓字体字重",detail:"修正流水时间和图表提示的常规字重选择。",chart:false)]),
        ("0.10.185",[
            .init(title:"流水列表字体",detail:"流水标题、金额及时间使用更接近安卓的字形。",chart:false)]),
        ("0.10.184",[
            .init(title:"组合图表标题",detail:"对齐安卓标题栏，回填来源保留在图表底部。",chart:true)]),
        ("0.10.183",[
            .init(title:"分享卡片样式",detail:"对齐自选分享标题、筛选标签及各分享卡的渐变描边。",chart:false)]),
        ("0.10.182",[
            .init(title:"自选分享统计",detail:"表现分布与排名使用未格式化的涨跌幅，保留微小涨跌的方向。",chart:false)]),
        ("0.10.181",[
            .init(title:"标的详情分享",detail:"详情页分享同步显示另一时间口径的涨跌幅。",chart:false)]),
        ("0.10.180",[
            .init(title:"自选分享对照",detail:"单标的分享补充另一时间口径的涨跌幅及对应标签。",chart:false)]),
        ("0.10.179",[
            .init(title:"单标的分享",detail:"分享持仓与自选时保留原币单位价格及参考价，盈亏金额继续遵循分享设置。",chart:false)]),
        ("0.10.178",[
            .init(title:"图表提示字体",detail:"组合图提示使用内置 Roboto 字体，进一步对齐沙盒文字宽度。",chart:true)]),
        ("0.10.177",[
            .init(title:"组合图提示",detail:"缩小悬浮提示，币种在收盘估值处标注一次，开高低共用该币种。",chart:true)]),
        ("0.10.176",[
            .init(title:"流水弹层",detail:"对齐沙盒弹层宽度、圆角、表单字号与深浅色背景。",chart:false)]),
        ("0.10.175",[
            .init(title:"K 线选点",detail:"价格轴也可选取最近的蜡烛，同周期更新时保留钉选。",chart:true)]),
        ("0.10.174",[
            .init(title:"组合图悬浮金额",detail:"分时和 K 线提示显示所选币种，K 线标注收盘、开盘、最高和最低。",chart:true)]),
        ("0.10.173",[
            .init(title:"组合图表性能",detail:"首次绘制与悬停复用同一份图表投影，数据或汇率变化时重新计算。",chart:true)]),
        ("0.10.172",[
            .init(title:"2027 全年交易日历",detail:"明确录入美股全年休市与提前收市日期，核对 A 股和港股全年安排。",chart:false)]),
        ("0.10.171",[
            .init(title:"旧版自选备份",detail:"兼容缺省字段和重复标的，保留首条自选及原顺序。",chart:false),
            .init(title:"自选天数",detail:"缺少加入时间时不显示错误的持有天数。",chart:false)]),
        ("0.10.170",[
            .init(title:"2027 交易日历",detail:"确认 A 股、港股和美股休市与半日市边界，校验跨年基准日。",chart:false),
            .init(title:"热力图显示设置",detail:"调整分组、面积和个股开关弹层，取消时保留原设置。",chart:false),
            .init(title:"外观与行情设置",detail:"外观切换从点击位置展开，暂停自动刷新时切换行情模式不主动请求。",chart:false),
            .init(title:"组合分享图",detail:"补齐分时与 K 线分享图的价格轴和基准线样式。",chart:true)]),
        ("0.10.169",[
            .init(title:"组合 K 线",detail:"缺期行情沿用完整 OHLC，保留观测时间。日、周、月 K 已与安卓源码逐根对照。",chart:true),
            .init(title:"分享图排版",detail:"调整持仓、收益、天气、市场和自选分享图，补齐地图、参考价与时段信息。",chart:false),
            .init(title:"数据与新闻设置",detail:"调整流水管理和数据页布局，支持分别管理关注词与屏蔽词。",chart:false)]),
        ("0.10.168",[
            .init(title:"组合历史覆盖",detail:"完善历史缺期估值和来源标识，调整分时与 K 线提示。",chart:true),
            .init(title:"数据页与分享卡",detail:"调整流水管理、数据页和持仓分享图的布局。",chart:false)]),
        ("0.10.141",[
            .init(title:"持仓热力图面积",detail:"按当前选用的现货价格分配面积，周末永续标记价仅用于涨跌着色。",chart:false)]),
        ("0.10.140",[
            .init(title:"热力图宽屏筛选",detail:"范围、周期和报价时段按比例铺满筛选栏，智能时段显示当前市场图标。",chart:false)]),
        ("0.10.139",[
            .init(title:"热力图灰色占位",detail:"切换时段时保留矩形布局，未获取的行情以灰色显示。",chart:false)]),
        ("0.10.138",[
            .init(title:"图表悬停状态",detail:"切换 K 线周期后，鼠标移动时才显示图表提示。",chart:true)]),
        ("0.10.137",[
            .init(title:"底栏阴影降载",detail:"底栏使用固定轮廓绘制阴影，缩放时暂停阴影与模糊。",chart:false)]),
        ("0.10.136",[
            .init(title:"热力图返回体验",detail:"切换标签后保留已获取的行情快照，返回时校验时段并继续刷新。",chart:false)]),
        ("0.10.135",[
            .init(title:"导航重复点按",detail:"恢复市场消息标签的重复点按操作。",chart:false)]),
        ("0.10.134",[
            .init(title:"底栏点击过渡",detail:"点击标签时光泽胶囊沿弹簧曲线移动，拖动时继续跟随指针。",chart:false)]),
        ("0.10.133",[
            .init(title:"底栏光泽层修正",detail:"调整系统材质与选中光泽的叠放，保留拖动和缩放时的轻量更新。",chart:false)]),
        ("0.10.132",[
            .init(title:"底栏玻璃动效",detail:"使用单层系统材质与独立光泽图层，优化拖动和窗口缩放时的底栏更新。",chart:false)]),
        ("0.10.131",[
            .init(title:"汇率缺失处理",detail:"估值、热力图和已实现收益仅校验所需币种汇率，缺失时保留未知状态。",chart:false)]),
        ("0.10.130",[
            .init(title:"天气卡布局验证",detail:"使用固定行情时间的隔离样本验证单列天气布局。",chart:false)]),
        ("0.10.129",[
            .init(title:"单列持仓天气",detail:"单列天气卡也展示涨跌分布与仓位指标。",chart:false)]),
        ("0.10.128",[
            .init(title:"组合全天实时尾点",detail:"有效盘中报价更新组合曲线尾点，保留历史覆盖范围。",chart:true)]),
        ("0.10.127",[
            .init(title:"组合全天变化口径",detail:"盘中变化使用计入交易和资金流的收益计算，其他时段保留昨收参考。",chart:true)]),
        ("0.10.126",[
            .init(title:"持仓天气空行情状态",detail:"宽屏无有效样本时保留分布和指标位置，以横线标示缺失数据。",chart:false)]),
        ("0.10.125",[
            .init(title:"组合 K 线金额",detail:"光标中的开盘、最高和最低估值显示当前币种符号。",chart:true)]),
        ("0.10.124",[
            .init(title:"全球指数分时轴",detail:"按实际当地交易分钟跨度分配多日分时间距。",chart:true)]),
        ("0.10.123",[
            .init(title:"指数分时参考线",detail:"指数详情使用行情源昨收价绘制参考线，K 线标题显示来源和收盘价。",chart:true)]),
        ("0.10.122",[
            .init(title:"持仓分享时段",detail:"持仓分享图显示对应交易时段，单一持仓组合分享保留持仓天数。",chart:false)]),
        ("0.10.121",[
            .init(title:"持仓天气宽屏布局",detail:"宽屏展示涨跌分布、最弱样本、走势分化和最大单一仓位。",chart:false)]),
        ("0.10.120",[
            .init(title:"分享徽标清晰度",detail:"大型金属徽章直接使用全幅原始标志，减少重复缩放。",chart:false)]),
        ("0.10.119",[
            .init(title:"分享图徽标",detail:"分享图的金属徽章使用安卓渲染标志，缺失标志时保留清晰的代码。",chart:false)]),
        ("0.10.118",[
            .init(title:"流水徽标与间距",detail:"流水行优先显示安卓渲染徽标，并校准标题、日期与金额间距。",chart:false)]),
        ("0.10.117",[
            .init(title:"热力图行情文字",detail:"按行情快照预先格式化涨跌幅，减少缩放时的重复工作。",chart:false)]),
        ("0.10.116",[
            .init(title:"热力图文字绘制",detail:"缩放时复用细粒度字号和文字测量，减少字体重建。",chart:false)]),
        ("0.10.115",[
            .init(title:"热力图徽标缓存",detail:"重绘复用徽标路径和缺失结果，减少缩放时的文件系统查询。",chart:false)]),
        ("0.10.114",[
            .init(title:"宽屏数据页",detail:"快捷入口、收益和管理与行情、股票池和外观分栏排列。",chart:false)]),
        ("0.10.113",[
            .init(title:"分时与分享图细节",detail:"保留分时孤立数据点，校准分享图日期标签和持平颜色。",chart:true)]),
        ("0.10.112",[
            .init(title:"组合图价格轴",detail:"按价格标签实际宽度分配图表空间，窄窗口自动压缩长金额。",chart:true)]),
        ("0.10.111",[
            .init(title:"组合图提示金额",detail:"组合分时和 K 线提示金额显示当前币种符号。",chart:true)]),
        ("0.10.110",[
            .init(title:"报价状态复用",detail:"列表与组合复用同一报价快照，减少逐行交易时段计算。",chart:true)]),
        ("0.10.109",[
            .init(title:"分钟行情解析",detail:"按交易所日期批量解析分钟时间，减少日期格式器开销。",chart:true)]),
        ("0.10.108",[
            .init(title:"交易日历性能",detail:"复用交易所每日开市判断与收盘时间，减少分时解析和行情刷新开销。",chart:true)]),
        ("0.10.107",[
            .init(title:"原生圆角应用图标",detail:"打包采用项目图标包中的 macOS 深色圆角多尺寸图标。",chart:false)]),
        ("0.10.106",[
            .init(title:"分时缩放性能",detail:"缓存紧凑图价格范围和指数归一化数据，缩放时减少重复扫描。",chart:true)]),
        ("0.10.105",[
            .init(title:"指数分时参考价",detail:"紧凑指数图显示来源提供的昨收线，全球指数详情采用行情源时区。",chart:true)]),
        ("0.10.104",[
            .init(title:"指数详情排版",detail:"周期选择铺满详情面板，报价与涨跌幅并排显示。",chart:true)]),
        ("0.10.103",[
            .init(title:"指数详情图表",detail:"指数分时和 K 线支持光标查看，全球指数按交易所时区标注。",chart:true)]),
        ("0.10.102",[
            .init(title:"紧凑分时交易时间轴",detail:"分时按交易分钟排布，缺失区间断线，昨收参考线校验交易日。",chart:true)]),
        ("0.10.101",[
            .init(title:"紧凑分时加载",detail:"列表按需创建，限制分时请求并发并合并重复标的请求。",chart:true)]),
        ("0.10.100",[
            .init(title:"流水列表性能",detail:"流水筛选结果按账本变化更新，复用金额格式器以减少滚动开销。",chart:false)]),
        ("0.10.99",[
            .init(title:"个股图表光标",detail:"校准 K 线十字光标与分时标记，复用交易所时间格式。",chart:true)]),
        ("0.10.98",[
            .init(title:"个股 K 线细节",detail:"校准密集 K 线的影线宽度和极薄实体。",chart:true)]),
        ("0.10.97",[
            .init(title:"紧凑列表分时宽度",detail:"持仓、自选和指数列表随窗口扩展分时，长名称超过上限时显示省略号。",chart:true)]),
        ("0.10.96",[
            .init(title:"代币池随窗口铺满",detail:"单列和双列均根据窗口宽度展示滚动标志，双列金额与走势卡片等高。",chart:true)]),
        ("0.10.95",[
            .init(title:"总览动态排版",detail:"双列时金额与组合图在代币池下方并排。",chart:true),
            .init(title:"热力图圆形标志",detail:"热力图和分享图使用安卓渲染标志，减少宽词标裁切。",chart:false)]),
        ("0.10.94",[
            .init(title:"宽屏总览",detail:"代币池与资产摘要位于左侧，组合图使用右侧空间。",chart:true)]),
        ("0.10.93",[
            .init(title:"滚动代币池",detail:"校准四列间距、滚动速度和全部标的标志。",chart:false)]),
        ("0.10.92",[
            .init(title:"本地全量备份",detail:"支持自选恢复及安卓自选配置文件导入。",chart:false)]),
        ("0.10.91",[
            .init(title:"热力图数据状态",detail:"数据状态分别显示常规、延长时段与历史行情的请求结果。",chart:false)]),
        ("0.10.90",[
            .init(title:"标志与 K 线",detail:"更新港股与 SpaceX 标志，调整组合 K 线实体和悬浮提示。",chart:true),
            .init(title:"分享与开仓收益",detail:"补齐分享时段标识，展示热力图开仓收益的来源与时间。",chart:false)]),
        ("0.10.89",[
            .init(title:"分享卡片标识",detail:"持仓与自选单标的分享图使用对应的徽标和双色字标。",chart:false)]),
        ("0.10.88",[
            .init(title:"热力图手势",detail:"按住图块时保持位置稳定，松开后继续按最新行情排列。",chart:false)]),
        ("0.10.87",[
            .init(title:"桌面卡片排列",detail:"中等宽度下持仓和自选按两列排列，资产指标保持两行。",chart:false),
            .init(title:"组合图与滚动性能",detail:"校准组合图主市场时间轴，后台加载滚动标志并复用图层。",chart:true)]),
        ("0.10.86",[
            .init(title:"双列卡片等高",detail:"总览、持仓、自选和市场双列卡片按行对齐高度。",chart:false),
            .init(title:"四列滚动代币",detail:"标的池在所有窗口宽度保持四条滚动列。",chart:false)]),
        ("0.10.85",[
            .init(title:"跨市场分时",detail:"按主市场交易时段排列组合历史，保留其他市场已知价格的来源时间。",chart:true),
            .init(title:"热力图刷新与分享",detail:"修复面积和汇率变更后的即时更新，补齐分享图时段徽章。",chart:false)]),
        ("0.10.84",[
            .init(title:"宽屏布局",detail:"调整总览图表、行情时段切换和宽屏页面的卡片排列。",chart:true),
            .init(title:"热力图标志与分享",detail:"补充 ETF 和网络安全标的标志，校准分享图排版。",chart:false),
            .init(title:"导航与流水",detail:"减少窗口缩放时导航高光的重绘，校准流水筛选。",chart:false)]),
        ("0.10.83",[
            .init(title:"热力图排版",detail:"按安卓图块尺寸计算名称、涨跌幅与标志的取舍和基线位置。",chart:false),
            .init(title:"折叠全屏工具",detail:"悬停展开缩放和退出工具，移开后收起。",chart:false)]),
        ("0.10.82",[
            .init(title:"热力图刷新进度",detail:"切换报价模式和周期时先显示灰色图块，收到新模式数据后逐批着色。",chart:false),
            .init(title:"全屏点击与图表提示",detail:"扩大热力图全屏按钮的点击区域，组合图提示随深浅主题调整。",chart:true)]),
        ("0.10.81",[
            .init(title:"组合图与悬浮提示",detail:"组合图支持窗口内展开和退出，悬浮信息按日期、估值和开高低分层展示。",chart:true),
            .init(title:"热力图全屏操作",detail:"全屏保留清晰的退出、缩放和复位入口，支持 Esc 返回。",chart:false),
            .init(title:"自绘选择与关闭",detail:"周期选择、热力图选项和常用关闭按钮采用应用内绘制。",chart:false)]),
        ("0.10.80",[
            .init(title:"宽屏数据与持仓",detail:"数据页和持仓概览按窗口宽度并排展示，窄窗口保持原有顺序。",chart:false),
            .init(title:"原生绘制优化",detail:"标的池滚动复用图层，图表光标独立绘制，流水按需加载。",chart:false),
            .init(title:"流水与分享校验",detail:"保留迁移市场标记与时间精度，持仓分享使用列表所选报价时段。",chart:true)]),
        ("0.10.79",[
            .init(title:"组合历史覆盖",detail:"查看各持仓的历史覆盖与继承价格。覆盖变化时，区间变化按最近连续的同范围数据计算。",chart:true)]),
        ("0.10.78",[
            .init(title:"桌面宽屏布局",detail:"宽屏总览并排展示资产与组合图。单列桌面窗口扩展分时图和资产指标，保留窄窗口布局。",chart:false),
            .init(title:"K 线与运行性能",detail:"按安卓周期密度展示 K 线，复用估值快照，拖动热力图窗口时减少布局重算。",chart:true),
            .init(title:"持仓与组合图",detail:"补齐持仓卡片、分享入口与持仓天数。组合图标明历史覆盖范围，避免把缺失行情计入完整估值。",chart:true),
            .init(title:"热力图绘制优化",detail:"热力图改用单画布和缓存布局，缩放、平移与长按复用图块位置。",chart:true),
            .init(title:"行情批量更新",detail:"合并报价刷新，后台解码图标，减少持仓和行业图的重复计算。",chart:false)]),
        ("0.10.77",[
            .init(title:"个股与组合图表",detail:"统一个股周期选择与 K 线显示，跨市场休市时按上次收盘价延续估值。",chart:true),
            .init(title:"自选与流水面板",detail:"调整自选速览、数据设置和流水列表的布局及操作。",chart:false)]),
        ("0.10.76",[
            .init(title:"组合图与 K 线校准",detail:"调整七种周期的坐标、蜡烛与宽窗口布局，补充美股分时回退及来源标记。",chart:true),
            .init(title:"流水与分享图",detail:"校准流水筛选、管理弹层及分享图，完善新闻关注词编辑。",chart:false)]),
        ("0.10.75",[
            .init(title:"新闻排版校准",detail:"对照安卓调整头条、快讯行距和标的标签。",chart:false),
            .init(title:"云备份保留策略",detail:"上传成功后清理七天前的旧流水备份，至少保留最新一份。",chart:true)]),
        ("0.10.74",[
            .init(title:"持仓天气与报价校验",detail:"天气仅使用符合交易时段和日期的行情，缺少分时数据时保留空图。",chart:true),
            .init(title:"收益详情底部面板",detail:"对齐按标的汇总、逐笔明细和交割单的面板与操作。",chart:false)]),
        ("0.10.73",[
            .init(title:"云备份校验",detail:"完善云端分页上限和异常处理，验证备份、恢复及部分失败流程。",chart:false),
            .init(title:"分享控件校准",detail:"统一分享图标的线条与数据页快捷入口的边框。",chart:true)]),
        ("0.10.72",[
            .init(title:"分享图品牌统一",detail:"收益、持仓、市场、天气与新闻分享图使用安卓项目的品牌图标。",chart:false),
            .init(title:"品牌文字校准",detail:"统一分享图中的浪理财与 Langlicai 标识。",chart:true)]),
        ("0.10.71",[
            .init(title:"原生更新检查",detail:"沙盒发布较多时继续查找后页的原生版本。",chart:false),
            .init(title:"账本回放对照",detail:"用多币种流水验证现金、持仓成本和逐笔收益。",chart:true)]),
        ("0.10.70",[
            .init(title:"中文标题与新闻排版",detail:"校准新闻页头、频道标签和快讯标题，使用随包附带的中文字体。",chart:false),
            .init(title:"页面标题校准",detail:"调整数据、市场与持仓页标题及资产分布标题。",chart:true)]),
        ("0.10.69",[
            .init(title:"列表与卡片切换",detail:"持仓、自选和指数列表使用双图标滑块，调整资产分布标题与图例。",chart:true),
            .init(title:"时段标记与周末估值",detail:"补充紧凑列表时段图标，保留周末回退价格的来源时间。",chart:false)]),
        ("0.10.68",[
            .init(title:"热力图行业标题",detail:"按标题实际宽度显示省略号和箭头，优化窄图块的文字绘制。",chart:true),
            .init(title:"图块布局校验",detail:"使用安卓源码样本验证多种窗口尺寸下的图块坐标。",chart:false)]),
        ("0.10.67",[
            .init(title:"热力图深色校准",detail:"根据安卓实机画面对齐深色图块与图例的显示颜色。",chart:true),
            .init(title:"分享配色保持",detail:"热力图导出继续使用原始色板。",chart:false)]),
        ("0.10.66",[
            .init(title:"热力图紧凑标签",detail:"调整小图块的标的名称、涨跌幅和图标尺寸，更贴近安卓显示。",chart:true),
            .init(title:"热力图标签布局",detail:"按窗口尺寸动态计算文字与图标，保留窄图块的涨跌幅。",chart:false)]),
        ("0.10.65",[
            .init(title:"界面布局校准",detail:"对照安卓调整总览、市场、热力图和数据页的卡片、画布与外观预览。",chart:true),
            .init(title:"新闻标的与排序",detail:"补齐新闻相关标的和国家入口，保持同一时间新闻的来源顺序。",chart:false)]),
        ("0.10.64",[
            .init(title:"更新记录修正",detail:"修正欢迎页重复的版本记录，保留最近版本的更新说明。",chart:false)]),
        ("0.10.63",[
            .init(title:"常规报价轮询",detail:"前台每 5 秒检查持仓与自选报价，避免并发重复请求。",chart:true),
            .init(title:"采样来源校验",detail:"请求失败或报价倒退时不记录新的组合采样。",chart:false)]),
        ("0.10.62",[
            .init(title:"盘中组合采样",detail:"按 5 秒记录有效常规行情估值，短周期曲线结合本机采样和历史行情。",chart:true),
            .init(title:"采样校验与隔离",detail:"校验报价时间、交易时段及汇率，示例预览不会写入真实采样。",chart:false)]),
        ("0.10.61",[
            .init(title:"组合曲线卡片对齐",detail:"补充区间变化、币种、行情时间与右侧坐标轴，优化曲线卡片布局。",chart:true),
            .init(title:"示例曲线一致性",detail:"示例曲线方向与示例收益保持一致。",chart:false)]),
        ("0.10.60",[
            .init(title:"组合曲线更新",detail:"现金、持仓和汇率变化后重新计算曲线，定时检查历史行情。",chart:true),
            .init(title:"曲线缺失提示",detail:"所选周期无数据时可重试，刷新失败时标记保留的上次曲线。",chart:false)]),
        ("0.10.59",[
            .init(title:"持仓分享图更新",detail:"调整品牌、仓位色条、标的卡片和长尾汇总，支持选择总收益或今日盘中收益。",chart:true),
            .init(title:"分享面板更新",detail:"使用贴底收益口径选择面板，缺少前收盘价的标的不计入盘中收益。",chart:false)]),
        ("0.10.58",[
            .init(title:"持仓明细布局校准",detail:"调整资产分布、天气卡、持仓走势与行情列的比例。",chart:true),
            .init(title:"持仓报价与盈亏",detail:"报价保留所需小数位，紧凑列表的盈亏按显示币种折算。",chart:false)]),
        ("0.10.57",[
            .init(title:"热力图键盘操作",detail:"修复周期菜单在未聚焦输入框时无法用 Esc 关闭的问题。",chart:false),
            .init(title:"热力图布局更新",detail:"保留紧凑图例和可随窗口宽度变化的工具栏。",chart:true)]),
        ("0.10.56",[
            .init(title:"热力图工具栏校准",detail:"调整显示范围、周期、时段及紧凑图例的布局。",chart:false),
            .init(title:"周期选择菜单",detail:"周期菜单在图表上方展开，支持点击选择和按 Esc 关闭。",chart:false)]),
        ("0.10.55",[
            .init(title:"市场页布局校准",detail:"对照安卓调整市场时段选择器、天气卡和涨跌比例条的位置。",chart:true),
            .init(title:"动态窗口布局",detail:"市场页控件随窗口宽度调整，保留桌面和宽屏布局。",chart:false)]),
        ("0.10.54",[
            .init(title:"快讯布局校准",detail:"调整标题换行、最新卡片和新闻列表的留白。",chart:false),
            .init(title:"新闻操作",detail:"右键新闻可复制分享卡片或删除单条新闻。删除前需要确认。",chart:false)]),
        ("0.10.53",[
            .init(title:"数据页收益卡校准",detail:"调整已实现收益卡的分组切换、盈亏比例条、统计块和页面间距。",chart:false),
            .init(title:"跨端持仓快照",detail:"云备份支持发布安卓兼容的持仓快照。",chart:false)]),
        ("0.10.52",[
            .init(title:"持仓快照跨端同步",detail:"上传云备份时发布安卓兼容的证券数量、分币种现金和参考估值。缺失行情或汇率时保留空估值。",chart:false),
            .init(title:"云备份确认",detail:"上传前说明共享设置与持仓快照将被替换。示例预览禁止上传。",chart:false)]),
        ("0.10.51",[
            .init(title:"安卓自选与新闻规则互通",detail:"OneDrive 支持导出和恢复安卓自选与新闻规则，上传前确认共享设置替换。",chart:false),
            .init(title:"迁移页与导航校准",detail:"对照沙盒截图调整卡片、背景、开关和底部导航的尺寸与间距。",chart:false)]),
        ("0.10.50",[
            .init(title:"本地全量备份加密",detail:"导出时设置密码，导入时解密并确认替换。支持读取旧版未加密备份。",chart:false),
            .init(title:"旧版加密备份恢复",detail:"支持使用原密码解密安卓旧版备份。云备份页面注明独立密码加密状态。",chart:false)]),
        ("0.10.49",[
            .init(title:"恢复前自动保存快照",detail:"替换流水或全量恢复前保存并校验本机快照，可在迁移页回退。",chart:false),
            .init(title:"CSV 合并与云备份面板",detail:"导入前显示新增和跳过数量，检查重复与冲突，调整贴底操作面板。",chart:false)]),
        ("0.10.48",[
            .init(title:"流水管理面板对齐",detail:"编辑、作废和恢复使用贴底面板，作废前再次确认。",chart:false),
            .init(title:"流水列表布局优化",detail:"调整返回按钮、筛选栏、时间格式及买卖标记。",chart:false)]),
        ("0.10.47",[
            .init(title:"后台市场与新闻刷新",detail:"前台运行时每分钟检查公开数据，合并并发新闻请求。",chart:true),
            .init(title:"数据状态时间对齐",detail:"请求时间使用固定的时分秒格式。",chart:false)]),
        ("0.10.46",[
            .init(title:"交易表单自适应",detail:"入金与出金面板随内容收缩，买卖表单可滚动，标的速览与流水编辑复用面板。",chart:false),
            .init(title:"数据状态开关与金额预估",detail:"调整自动刷新开关和时间显示，预估成交总额最多显示八位小数。",chart:false)]),
        ("0.10.45",[
            .init(title:"贴底面板高度修正",detail:"交易录入根据内容和窗口高度调整，长表单可滚动。",chart:false),
            .init(title:"数据状态分组",detail:"贴底展示刷新开关、行情时段和各新闻来源的实际请求状态。",chart:false)]),
        ("0.10.44",[
            .init(title:"交易录入面板对齐",detail:"贴底显示分组输入、币种选择和实时金额预估，支持键盘输入。",chart:false),
            .init(title:"流水输入校验",detail:"按本机时区校验时间及正数精度，保留账本重放检查。",chart:false)]),
        ("0.10.43",[
            .init(title:"数据页快捷入口对齐",detail:"使用与安卓一致的线条图标，调整标题与入口卡间距。",chart:false),
            .init(title:"行情标签与胜率优化",detail:"时段标签随卡片宽度排列，收益胜率按整数显示。",chart:false)]),
        ("0.10.42",[
            .init(title:"高级行情卡对齐安卓",detail:"恢复不对称卡片、点阵标题、流动星环与交易时段提示。",chart:false),
            .init(title:"行情模式动态状态",detail:"按当前时段高亮对应标签，切换模式时更新行情。",chart:true)]),
        ("0.10.41",[
            .init(title:"市场地图缩放绘制优化",detail:"放大时重新绘制地图点阵与网格，平移时保持线条清晰。",chart:true),
            .init(title:"天气图标与新闻来源恢复",detail:"市场及持仓天气使用对应图标，同花顺暂时无结果时自动重试。",chart:false)]),
        ("0.10.40",[
            .init(title:"市场天气卡与交易时钟对齐",detail:"使用安卓天气图标，调整卡片比例和交易时段徽标。",chart:false),
            .init(title:"全球地图支持缩放和平移",detail:"调整地图与涨跌统计布局，支持双击、触控板缩放和拖动。",chart:true)]),
    ]
    private var current:String { NativeUpdateService.installed.description }
    private var accent:Color { scheme == .dark ? Color(red:0.906,green:0.737,blue:0.588) : Color(red:0.54,green:0.40,blue:0.24) }
    var body:some View {
        VStack(spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
            Text("欢迎回来，看看我们的新功能！")
                .font(.system(size:19,weight:.bold)).foregroundStyle(Ink.text)
                .frame(maxWidth:.infinity,alignment:.leading)
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:5) {
                    Text("当前版本 v"+current).font(.system(size:11,weight:.bold)).foregroundStyle(accent)
                        .padding(.horizontal,9).padding(.vertical,3)
                        .background(accent.opacity(0.14),in:Capsule())
                    Text("最近 2 个版本更新一览").font(.system(size:14.5,weight:.bold)).foregroundStyle(Ink.text)
                    Text("v"+current+" · v"+releases[1].0)
                        .font(.system(size:11.5)).foregroundStyle(Ink.muted)
                }
                Spacer(minLength:0)
                WelcomeChart().frame(width:68,height:48)
            }.padding(12).background(Ink.pill,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(Array(releases.enumerated()),id:\.offset) { index,release in
                        HStack(spacing:8) {
                            Text("v"+(index==0 ? current : release.0)).font(.system(size:11.5,weight:.bold))
                                .foregroundStyle(index==0 ? Ink.background : Ink.text)
                                .padding(.horizontal,8).padding(.vertical,3)
                                .background(index==0 ? Ink.text : Ink.pill,in:Capsule())
                            Text(index==0 ? "最新升级" : "上版回顾").font(.system(size:12,weight:.bold))
                                .foregroundStyle(index==0 ? Ink.text : Ink.muted)
                        }.padding(.top,index==0 ? 0 : 6)
                        ForEach(Array(release.1.enumerated()),id:\.offset) { _,item in
                            HStack(spacing:11) {
                                WelcomeSchematic(chart:item.chart).frame(width:62,height:46)
                                VStack(alignment:.leading,spacing:3) {
                                    Text(item.title).font(.system(size:13.5,weight:.bold)).foregroundStyle(Ink.text)
                                    Text(item.detail).font(.system(size:11.8)).foregroundStyle(Ink.muted)
                                        .fixedSize(horizontal:false,vertical:true)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.padding(10).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.stroke,lineWidth:1))
                        }
                    }
                }
            }.frame(height:max(100,min(300,maxHeight-228)))
            Button(action:dismiss) {
                Text("开始体验").font(.system(size:15,weight:.bold)).foregroundStyle(Ink.background)
                    .frame(maxWidth:.infinity,minHeight:44)
                    .background(Ink.text,in:RoundedRectangle(cornerRadius:15))
            }.buttonStyle(.plain)
        }.padding(18)
            .background(Ink.card,in:RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).strokeBorder(Ink.stroke,lineWidth:1))
            .shadow(color:.black.opacity(0.3),radius:18,y:4)
            .onExitCommand(perform:dismiss)
    }
}
private struct WelcomeChart:View {
    var body:some View {
        Canvas { context,size in
            let w=size.width,h=size.height
            for y in [0.35,0.72] {
                var grid=Path(); grid.move(to:CGPoint(x:4,y:h*y)); grid.addLine(to:CGPoint(x:w-4,y:h*y))
                context.stroke(grid,with:.color(Ink.muted.opacity(0.25)),lineWidth:1)
            }
            let points=[CGPoint(x:4,y:h*0.78),CGPoint(x:w*0.24,y:h*0.62),CGPoint(x:w*0.44,y:h*0.70),
                        CGPoint(x:w*0.68,y:h*0.36),CGPoint(x:w-9,y:h*0.20)]
            var line=Path(); line.addLines(points)
            var area=line; area.addLine(to:CGPoint(x:w-9,y:h)); area.addLine(to:CGPoint(x:4,y:h)); area.closeSubpath()
            context.fill(area,with:.linearGradient(Gradient(colors:[Ink.up.opacity(0.22),.clear]),
                startPoint:.zero,endPoint:CGPoint(x:0,y:h)))
            context.stroke(line,with:.color(Ink.up),style:StrokeStyle(lineWidth:2.1,lineCap:.round,lineJoin:.round))
            if let end=points.last {
                context.fill(Path(ellipseIn:CGRect(x:end.x-5,y:end.y-5,width:10,height:10)),with:.color(Ink.up.opacity(0.2)))
                context.fill(Path(ellipseIn:CGRect(x:end.x-2.6,y:end.y-2.6,width:5.2,height:5.2)),with:.color(Ink.up))
            }
            context.draw(Text("✦").font(.system(size:10)).foregroundStyle(.orange),at:CGPoint(x:w*0.22,y:h*0.22))
        }
    }
}
private struct WelcomeSchematic:View {
    let chart:Bool
    var body:some View {
        RoundedRectangle(cornerRadius:10).fill(Ink.background)
            .overlay {
                if chart { WelcomeChart().padding(6) }
                else {
                    VStack(alignment:.leading,spacing:4) {
                        Capsule().fill(Ink.muted.opacity(0.5)).frame(width:17,height:3)
                        Capsule().fill(Ink.text).frame(width:26,height:5)
                        Capsule().fill(Ink.up).frame(width:16,height:3)
                        Capsule().fill(Ink.muted.opacity(0.4)).frame(width:43,height:3)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(7)
                }
            }
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Ink.stroke,lineWidth:1))
    }
}
