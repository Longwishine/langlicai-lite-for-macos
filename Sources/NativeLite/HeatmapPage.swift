import SwiftUI
import AppKit

/// The render inputs are independent of the viewport size. Keep them across
/// SwiftUI body evaluations while AppKit is resizing the window.
final class HeatmapSnapshotCache<Key:Equatable,Value> {
    private var entry:(key:Key,value:Value)?

    func value(for key:Key,build:()->Value) -> Value {
        if let entry, entry.key==key { return entry.value }
        let value=build()
        entry=(key,value)
        return value
    }

    func invalidate() { entry=nil }
}

struct HeatmapCatalogIdentity:Equatable {
    let id:String
    let name:String
    let group:String
    let parent:String
    let leaf:String
    let groupCode:String
    let leafCode:String

    init(_ stock:CatalogStock) {
        id=stock.id; name=stock.name; group=stock.group; parent=stock.parent
        leaf=stock.leaf; groupCode=stock.groupCode; leafCode=stock.leafCode
    }
}

struct HeatmapRenderSnapshotKey:Equatable {
    let scope:String
    let period:String
    let grouping:String
    let area:String
    let precise:Bool
    let route:[String]
    let favorites:[String]
    let holdings:[HeatmapCatalogIdentity]
    var displayMode:String=""
}

struct HeatmapFXIdentity:Equatable {
    let cny:Decimal
    let hkd:Decimal
    let sourceTime:Date

    init(_ fx:FX) {
        cny=fx.cny; hkd=fx.hkd; sourceTime=fx.sourceTime
    }
}

struct HeatmapPortfolioQuoteIdentity:Equatable {
    let name:String
    let price:Decimal

    init(_ quote:Quote) {
        name=quote.name; price=quote.price
    }
}

struct HeatmapFooterStatistics {
    let count:Int
    let priced:Int
    let colored:Int
    let latest:Date?

    init(symbols:[String],quotes:[String:Quote],change:(String)->Double?) {
        count=symbols.count
        var priced=0, colored=0, latest:Date?
        for symbol in symbols {
            if let quote=quotes[symbol] {
                priced+=1
                latest=max(latest ?? quote.sourceTime,quote.sourceTime)
            }
            if change(symbol) != nil { colored+=1 }
        }
        self.priced=priced; self.colored=colored; self.latest=latest
    }
}

private struct HeatmapPageRenderSnapshot {
    let layoutRows:[HeatmapLayoutRow]
    let values:HeatmapRenderValues
    let footer:HeatmapFooterStatistics
}

enum HeatmapHistoryPlan {
    static func selected(_ quotes:[String:Quote],symbols:Set<String>) -> [String:Quote] {
        quotes.filter { symbols.contains($0.key) }
    }
    static func resolvedCount(total:Int,requested:Int,returned:Int) -> Int {
        let size=max(0,total), pending=min(size,max(0,requested))
        return min(size,size-pending+max(0,returned))
    }
}

/// Viewport transforms use screen points. Tile layout is recomputed for the
/// current size before this transform is applied.
enum HeatmapFooterLayout {
    static func isSmall(_ width:CGFloat) -> Bool { width<LiteContentLayout.androidPoints(370) }
    static func buttonWidth(_ width:CGFloat) -> CGFloat { LiteContentLayout.androidPoints(isSmall(width) ? 34 : 40) }
    static func statusWidth(_ width:CGFloat) -> CGFloat { LiteContentLayout.androidPoints(isSmall(width) ? 46 : 74) }
    static func smallPadding(_ width:CGFloat) -> CGFloat { LiteContentLayout.androidPoints(isSmall(width) ? 5 : 8) }
}

enum HeatmapPageViewport {
    static func steppedZoom(_ scale:CGFloat, direction:Int) -> CGFloat {
        guard scale.isFinite, scale>=1 else { return 1 }
        return min(10,max(1,direction>0 ? scale*1.5 : scale/1.5))
    }
    static func stageHeight(available:CGFloat,full:Bool,hasRoute:Bool) -> CGFloat {
        let height=max(0,available)
        return full ? height : max(260,height-(hasRoute ? 213.5 : 190.5))
    }
    static func bounded(_ pan:CGSize,size:CGSize,scale:CGFloat) -> CGSize {
        guard scale.isFinite, scale>=1, size.width>0, size.height>0,
              pan.width.isFinite, pan.height.isFinite else { return .zero }
        return CGSize(width:min(0,max(-size.width*(scale-1),pan.width)),
                      height:min(0,max(-size.height*(scale-1),pan.height)))
    }
    /// AppKit reports magnification as an incremental change, in contrast to
    /// SwiftUI's cumulative gesture scale.
    static func pinchZoom(_ zoom:CGFloat,delta:CGFloat) -> CGFloat {
        guard zoom.isFinite, zoom>=1, delta.isFinite, delta > -1 else { return zoom.isFinite && zoom>=1 ? min(10,zoom) : 1 }
        return min(10,max(1,zoom*(1+delta)))
    }
    static func zoomPan(_ pan:CGSize,from:CGFloat,to:CGFloat,at point:CGPoint,size:CGSize) -> CGSize {
        guard from.isFinite, to.isFinite, from>=1, to>=1 else { return .zero }
        let ratio=to/from
        return bounded(CGSize(width:pan.width*ratio+point.x*(1-ratio),
                              height:pan.height*ratio+point.y*(1-ratio)),size:size,scale:to)
    }
    static func resized(_ pan:CGSize,from old:CGSize,to new:CGSize,scale:CGFloat) -> CGSize {
        guard old.width>0, old.height>0 else { return .zero }
        return bounded(CGSize(width:pan.width*new.width/old.width,
                              height:pan.height*new.height/old.height),size:new,scale:scale)
    }
}

@MainActor final class HeatmapHoverState:ObservableObject {
    @Published private(set) var stock:CatalogStock?
    func show(_ stock:CatalogStock) {
        guard self.stock?.id != stock.id else { return }
        self.stock=stock
    }
    func clear() {
        guard stock != nil else { return }
        stock=nil
    }
}

/// Only this overlay observes long-press movement.
private struct HeatmapHoverOverlay:View {
    @ObservedObject var preview:HeatmapHoverState
    @ObservedObject var book:HeatmapQuoteBook
    var body:some View {
        if let stock=preview.stock, let quote=book.quotes[stock.id] {
            HStack(spacing:10) {
                StockBadge(symbol:stock.id,size:30)
                VStack(alignment:.leading,spacing:2) {
                    Text(stock.name+" · "+stock.id).font(.system(size:13,weight:.bold))
                    Text(stock.group).font(.caption2).foregroundStyle(Ink.muted)
                }
                Spacer()
                Text(money(quote.price,currencyForSymbol(stock.id))).font(.system(size:13,weight:.bold))
                if let n=book.change(for:stock.id) {
                    Text(String(format:"%+.2f%%",n)).foregroundStyle(n>=0 ? Ink.up : Ink.down).font(.caption.bold())
                }
            }.padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
                .padding(8).allowsHitTesting(false)
        }
    }
}

enum HeatmapPalette {
    static let dark:[UInt32]=[0xc73d3a,0xa83e3b,0x863e3c,0x5f3b3c,0x44484e,0x2f5b47,0x257350,0x1d8a59,0x159f62]
    static let light:[UInt32]=[0xc93b35,0xb54742,0x9b5652,0x816260,0x7a828e,0x4d7e67,0x2e8a61,0x1e9962,0x14a867]
    static func band(_ n:Double?) -> Int {
        guard let n, n.isFinite, n != 0 else { return 0 }
        let size=abs(n), b=size<=1 ? 1 : size<=2 ? 2 : size<=3 ? 3 : 4
        return n>0 ? b : -b
    }
    static func color(_ n:Double?,dark:Bool) -> Color {
        let hex:UInt32 = n == nil ? (dark ? 0x33363b : 0x8f96a2) : (dark ? self.dark : light)[4+band(n)]
        return Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
    }
    static func displayColor(_ n:Double?,dark:Bool) -> Color {
        // Calibrated against device screenshots. Exported artwork uses the raw palette.
        guard dark else { return color(n,dark:false) }
        let hex:UInt32 = n == nil ? 0x33363b : self.dark[4+band(n)]
        return Color(red:Double(min(255,((hex>>16)&255)+8))/255,
                     green:Double(min(255,((hex>>8)&255)+8))/255,
                     blue:Double(min(255,(hex&255)+6))/255)
    }
}

/// Android's filter row distributes its remaining width among three controls.
enum HeatmapToolbarLayout {
    static func segmentWidth(_ width:CGFloat,index:Int) -> CGFloat {
        let weights:[CGFloat]=[1.25,0.95,1.2]
        guard weights.indices.contains(index) else { return 0 }
        return max(0,width-1)*weights[index]/3.4
    }
}
enum HeatmapQuoteMerge {
    static func regular(_ incoming:[String:Quote], into existing:[String:Quote], smart:Bool) -> [String:Quote] {
        var merged=existing
        for (symbol,quote) in incoming {
            var next=quote
            if let old=existing[symbol], old.sourceTime>quote.sourceTime {
                if smart {
                    next.price=old.price; next.previousClose=old.previousClose
                    next.sourceTime=old.sourceTime; next.fetchedAt=old.fetchedAt; next.vendor=old.vendor
                } else { continue }
            }
            merged[symbol]=next
        }
        return merged
    }
}
enum HeatmapHistory {
    static func anchor(_ bars:[TrendBar],source:Date,currency:Currency,period:String) -> TrendBar? {
        let cal=ExchangeCalendar.calendar(currency), day=cal.startOfDay(for:source)
        let past=bars.filter {$0.date<day && $0.close.isFinite && $0.close>0}.sorted {$0.date<$1.date}
        switch period {
        case "5D","10D":
            let count=period=="5D" ? 5 : 10
            return past.count>=count ? past[past.count-count] : nil
        case "本周":
            var week=cal; week.firstWeekday=2
            guard let start=week.dateInterval(of:.weekOfYear,for:day)?.start else { return nil }
            return past.last {$0.date<start}
        case "本月","年初至今":
            let component:Calendar.Component=period=="本月" ? .month : .year
            guard let start=cal.dateInterval(of:component,for:day)?.start else { return nil }
            return past.last {$0.date<start}
        default: return nil
        }
    }
    static func change(_ quote:Quote,period:String) async -> Double? {
        if period=="5分钟" {
            if let n=quote.fiveMinute { return n }
            let bars=await PortfolioHistory.minutes(quote.symbol,five:false)
            guard let last=bars.last, let anchor=bars.last(where:{$0.date <= last.date.addingTimeInterval(-300)}),
                  last.date.timeIntervalSince(anchor.date)<=360, anchor.close>0,
                  ExchangeCalendar.calendar(currencyForSymbol(quote.symbol)).isDate(last.date,inSameDayAs:anchor.date) else { return nil }
            return (last.close/anchor.close-1)*100
        }
        let bars=await HeatmapDailyCache.shared.bars(quote,days:period=="年初至今" ? 270 : 40)
        guard let anchor=anchor(bars,source:quote.sourceTime,currency:currencyForSymbol(quote.symbol),period:period),
              anchor.close>0 else { return nil }
        return (NSDecimalNumber(decimal:quote.price).doubleValue/anchor.close-1)*100
    }
    static func fetch(_ quotes:[String:Quote],period:String,progress:@MainActor ([String:Double])->Void) async -> [String:Double] {
        await withTaskGroup(of:(String,Double?).self,returning:[String:Double].self) { group in
            let list=Array(quotes.values)
            var next=0, result:[String:Double]=[:]
            func start(_ i:Int) {
                let q=list[i]
                group.addTask { (q.symbol,await change(q,period:period)) }
            }
            while next<min(16,list.count) { start(next); next += 1 }
            for await (symbol,value) in group {
                if Task.isCancelled { group.cancelAll(); break }
                if let value, value.isFinite {
                    result[symbol]=value
                    if result.count%20==0 { await progress(result) }
                }
                if next<list.count { start(next); next += 1 }
            }
            return result
        }
    }
}
struct HeatmapPage: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var book:HeatmapQuoteBook
    @Binding var full: Bool
    var availableHeight: CGFloat
    var availableWidth: CGFloat
    var open: (String)->Void
    var openStock:((CatalogStock,HeatmapQuoteBook)->Void)?=nil
    var interactionsBlocked=false
    @AppStorage("mapScope") private var scope="美股"
    @AppStorage("mapPeriod") private var period="1D"
    @AppStorage("mapRoute") private var savedRoute=""
    @AppStorage("mapGrouping") private var grouping="二级行业"
    @AppStorage("mapArea") private var area="总市值"
    @AppStorage("mapPrecise") private var precise=true
    @AppStorage("mapHighlight") private var highlight=false
    @AppStorage("mapSmart") private var smart=false
    @State private var route:[String]=[]
    private var quotes:[String:Quote] {
        get { book.quotes }
        nonmutating set { book.quotes=newValue }
    }
    private var returns:[String:Double] {
        get { book.returns }
        nonmutating set { book.returns=newValue }
    }
    @State private var loading=false
    private var status:String {
        get { book.status }
        nonmutating set { book.status=newValue }
    }
    @State private var failedBatches=0
    @State private var generation=UUID()
    @State private var lastRequest=""
    private var regularQuotes:[String:Quote] {
        get { book.regularQuotes }
        nonmutating set { book.regularQuotes=newValue }
    }
    private var regularScope:String {
        get { book.cachedRegularScope }
        nonmutating set { book.cachedRegularScope=newValue }
    }
    private var regularAt:Date? {
        get { book.cachedRegularAt }
        nonmutating set { book.cachedRegularAt=newValue }
    }
    @State private var smartTask:Task<Void,Never>?
    @State private var smartGeneration=UUID()
    @State private var smartKey=""
    @State private var smartAt:Date?
    @State private var smartBatchTask:Task<Void,Never>?
    @State private var smartBatchAt:Date?
    @State private var historyTask:Task<Void,Never>?
    @State private var historyGeneration=UUID()
    @State private var historyAt:Date?
    @AppStorage("mapSmartExplained") private var smartExplained=false
    @State private var explainSmart=false
    @State private var panel:MapPanel?
    // Store the reference without observing it in the page.
    @State private var hoverState=HeatmapHoverState()
    @State private var zoom:CGFloat=1
    @State private var zoomStart:CGFloat=1
    @State private var pan:CGSize = .zero
    @State private var panStart:CGSize = .zero
    @State private var zoomPanStart:CGSize = .zero
    @State private var magnifying=false
    @State private var fullscreenToolsExpanded=false
    @State private var renderLayout:HeatmapRenderLayout?
    @State private var gestureLayout=HeatmapGestureSnapshot<HeatmapRenderLayout>()
    @State private var renderCache=HeatmapSnapshotCache<HeatmapRenderSnapshotKey,HeatmapPageRenderSnapshot>()
    @State private var liveResizing=false
    @State private var holdingsEntries:[Entry]?
    @State private var holdingsIndex:[String:Position]=[:]
    @State private var holdingsCatalog:[CatalogStock]=[]
    @State private var shareNotice:String?
    @State private var shareReset:Task<Void,Never>?
    @State private var periodMenu=false
    enum MapPanel:Identifiable {
        case settings,list,stars,industry(String),stock(CatalogStock)
        var id:String {
            switch self {
            case .settings: return "settings"
            case .list: return "list"
            case .stars: return "stars"
            case .industry(let code): return "industry-"+code
            case .stock(let stock): return "stock-"+stock.id
            }
        }
    }
    private let scopes=["美股","沪深","持仓"]
    private var periods:[String] {
        ["1D","5D","10D","5分钟","本周","本月","年初至今"]+(scope=="持仓" ? ["开仓至今"] : [])
    }
    private func syncBook() {
        if holdingsEntries != store.data.entries {
            let holdings=store.state.holdings
            holdingsIndex=Dictionary(holdings.map {($0.symbol,$0)},uniquingKeysWith:{first,_ in first})
            holdingsCatalog=HeatmapHoldingCatalog.make(positions:holdings,regular:book.regularQuotes,
                                                       portfolio:store.data.quotes)
            holdingsEntries=store.data.entries
        }
        if scope=="持仓" {
            let updated=HeatmapHoldingCatalog.make(positions:Array(holdingsIndex.values),regular:book.regularQuotes,
                                                     portfolio:store.data.quotes)
            if updated.map(\.name) != holdingsCatalog.map(\.name) { holdingsCatalog=updated }
        }
        let positions=scope=="持仓" ? holdingsIndex : [:]
        let fx=store.data.fx, enabled=supportsSmart && smart
        book.updateContext(scope:scope,period:period,smart:enabled,positions:positions,fx:fx,weights:book.weights)
        book.refresh()
        // Keep tile geometry stable while the new mode is loading.
        let regular=book.regularQuotes
        let display=book.quotes
        let realWeekend=scope=="持仓" && WeekendMarket.isRealWeekend(Date())
        let weights=Dictionary(catalog.map { stock -> (String,Double) in
            if scope=="持仓", let position=positions[stock.id] {
                // The layout can use the last known portfolio price while
                // colors wait for the new mode. Cost is a layout fallback only.
                let unit=HeatmapHoldingWeight.unitPrice(display:display[stock.id],regular:regular[stock.id],
                    portfolio:store.data.quotes[stock.id],average:position.average,realWeekend:realWeekend)
                let amount=position.shares*unit
                let usd:Decimal?
                if position.currency == .usd { usd=amount }
                else if let fx { usd=fx.safeConvert(amount,from:position.currency,to:.usd) }
                else { usd=nil }
                return (stock.id,max(0,usd.map {NSDecimalNumber(decimal:$0).doubleValue} ?? 0))
            }
            let q=display[stock.id] ?? regular[stock.id]
            let n=area=="成交额" ? q?.turnover : q?.capitalization
            return (stock.id,max(0,n ?? 0))
        },uniquingKeysWith:{first,_ in first})
        book.updateContext(scope:scope,period:period,smart:enabled,positions:positions,fx:fx,weights:weights)
    }
    private func publishSmart(_ quotes:[String:Quote]) {
        book.applySmart(quotes)
    }
    var supportsSmart:Bool {
        scope != "沪深" && (period=="1D" || (scope=="持仓" && period=="开仓至今")) &&
            (scope=="持仓" || precise || grouping=="不分行业" || (route.last?.count ?? 0)>=6)
    }
    var catalog:[CatalogStock] {
        if scope=="持仓" { return holdingsCatalog }
        return scope=="美股" ? CatalogStock.us : CatalogStock.cn
    }
    var visible:[CatalogStock] {
        guard let code=route.last else { return catalog }
        return catalog.filter { $0.leafCode.hasPrefix(code) }
    }
    var flat:Bool { scope=="持仓" || grouping=="不分行业" || (route.last?.count ?? 0)>=6 }
    func section(_ s:CatalogStock) -> String? {
        guard !flat else { return nil }
        switch route.last?.count ?? 0 {
        case 2: return s.groupCode
        case 4: return s.leafCode
        default: return grouping=="一级行业" ? s.parentCode : s.groupCode
        }
    }
    func title(_ code:String) -> String {
        guard let s=catalog.first(where:{$0.leafCode.hasPrefix(code)}) else { return code }
        switch code.count {
        case 2: return s.parent
        case 4: return s.group
        default: return s.leaf
        }
    }
    func navigate(_ code:String) {
        route=HeatmapHierarchy.path(to:code)
        hoverState.clear()
    }
    func change(_ s:String) -> Double? {
        book.change(for:s)
    }
    private func coloredCount(_ symbols:[String]) -> Int {
        symbols.reduce(0) { $0 + (book.change(for:$1) == nil ? 0 : 1) }
    }
    func weight(_ s:CatalogStock) -> Double {
        if scope=="持仓", let p=holdingsIndex[s.id], let q=quotes[s.id] {
            let value=p.shares*q.price
            let usd=p.currency == .usd ? value : store.data.fx?.safeConvert(value,from:p.currency,to:.usd)
            return max(0,usd.map {NSDecimalNumber(decimal:$0).doubleValue} ?? 0)
        }
        return max(0,(area=="成交额" ? quotes[s.id]?.turnover : quotes[s.id]?.capitalization) ?? 0)
    }
    var weighted:[(CatalogStock,Double)] {
        visible.compactMap { stock in
            let value=weight(stock)
            if scope=="持仓" && (!value.isFinite || value<=0) { return nil }
            return (stock,value)
        }
    }
    func average(_ rows:[(CatalogStock,Double)]) -> Double? {
        let valid=rows.compactMap { row -> (Double,Double)? in
            guard let n=change(row.0.id), n.isFinite,
                  let cap=quotes[row.0.id]?.capitalization, cap.isFinite, cap>0 else { return nil }
            return (n,cap)
        }
        let total=valid.reduce(0) {$0+$1.1}
        return total>0 ? valid.reduce(0) {$0+$1.0*$1.1}/total : nil
    }
    var stageHeight:CGFloat {
        HeatmapPageViewport.stageHeight(available:availableHeight,full:full,hasRoute:!route.isEmpty)
    }
    var mapContent:some View {
        VStack(alignment:.leading,spacing:5) {
            if !full { mapToolbar }
            mapStage.padding(.top,full ? 0 : 3)
            if !full { mapFooter.padding(.top,6) }
        }.frame(maxWidth:.infinity,alignment:.topLeading)
        .overlay(alignment:.topLeading) {
            if periodMenu && !full {
                ZStack(alignment:.topLeading) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { periodMenu=false }.accessibilityHidden(true)
                    periodPicker
                        .offset(x:min(max(0,availableWidth*0.25),max(0,availableWidth-180)),y:44)
                }
            }
        }
    }
    private var periodPicker:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("涨跌幅周期").font(.system(size:13,weight:.bold)).foregroundStyle(Ink.muted)
            ScrollView {
                AndroidChoiceList(options:periods,selection:period,title:{$0}) { p in
                    period=p; periodMenu=false
                }
            }.frame(maxHeight:max(80,min(CGFloat(periods.count)*62,availableHeight-110)))
        }.padding(10).frame(width:min(212,max(100,availableWidth-12)))
            .controlSurface(radius:14).shadow(color:.black.opacity(0.25),radius:8,y:4)
    }
    var requestKey:String {
        let held=scope=="持仓" ? catalog.map(\.id).sorted().joined(separator:",") : ""
        return [scope,period,supportsSmart && smart ? "smart" : "regular",route.joined(separator:","),held,
                store.preview ? "preview" : "live"].joined(separator:"|")
    }
    private var displayModeKey:String {
        [scope,period,supportsSmart && smart ? "smart" : "regular",store.preview ? "preview" : "live"].joined(separator:"|")
    }
    private var shareScopeTitle:String {
        switch scope {
        case "持仓": return "我的持仓"
        case "沪深": return "沪深A股"
        default: return "全部美股"
        }
    }
    private func shareSessionLabel(now:Date) -> String {
        guard supportsSmart && smart else { return "盘中" }
        return "智能时段 · 当前生效："+SessionBadgeKind.marketClock(now:now).rawValue
    }
    private func prepareDisplayMode() {
        guard book.beginDisplayMode(displayModeKey,smart:supportsSmart && smart,preview:store.preview) else { return }
        // In-flight work belongs to the old mode, even if the user switches
        // back before SwiftUI has started the next task.
        generation=UUID(); smartGeneration=UUID(); historyGeneration=UUID()
        smartTask?.cancel(); smartTask=nil
        smartBatchTask?.cancel(); smartBatchTask=nil
        historyTask?.cancel(); historyTask=nil
        smartKey=""; smartAt=nil; smartBatchAt=nil; historyAt=nil; regularAt=nil
        hoverState.clear()
        syncBook()
    }
    @ViewBuilder private func panelContent(_ p:MapPanel) -> some View {
                switch p {
                case .settings:
                    HeatmapSettings(grouping:$grouping,area:$area,precise:$precise)
                case .list,.stars:
                    HeatmapList(stocks:visible,manage:p.id=="stars",book:book,
                        openStock:{ stock in panel=nil; showStock(stock) }).environmentObject(store)
                case .industry(let code):
                    HeatmapList(stocks:catalog.filter {$0.leafCode.hasPrefix(code)},manage:false,
                        title:title(code),focus:{ navigate(code); panel=nil },book:book,
                        openStock:{ stock in panel=nil; showStock(stock) }).environmentObject(store)
                case .stock(let stock):
                    GeometryReader { geo in
                        HeatmapStockDetail(stock:stock,book:book,panelHeight:max(0,geo.size.height-120))
                            .environmentObject(store)
                    }
                }
    }
    private var portfolioQuoteIdentities:[String:HeatmapPortfolioQuoteIdentity] {
        guard scope=="持仓" else { return [:] }
        return store.data.quotes.mapValues { HeatmapPortfolioQuoteIdentity($0) }
    }
    private var fxIdentity:HeatmapFXIdentity? { store.data.fx.map { HeatmapFXIdentity($0) } }

    private var loadedMap:some View {
        mapContent
            // The book publishes before mutation. Invalidate synchronously,
            // so the next body evaluation reads the new quote snapshot.
            .onReceive(book.objectWillChange) { _ in renderCache.invalidate() }
            .task(id:requestKey+"|"+String(store.autoRefresh)) {
                await reload()
                while store.autoRefresh && !store.preview && !Task.isCancelled {
                    try? await Task.sleep(for:.seconds(4))
                    if !Task.isCancelled { await reload() }
                }
            }
            .windowSheet(isPresented:$explainSmart,width:420,height:260) {
                WindowNoticeContent(title:"智能时段",
                    message:"盘前、盘后及夜盘优先使用百度股市通，缺价时使用东方财富。夜盘可回退 TradingView BOATS。周末优先使用 Trade.xyz、Binance TradFi 与 Polymarket 标记价。",
                    actions:[("知道了",{ explainSmart=false })])
            }
            .windowSheet(item:$panel,width:panel?.id=="settings" ? 440 : 520,
                         height:panel?.id=="settings" ? 360 : 640) { panelContent($0) }
    }
    private var synchronizedMap:some View {
        loadedMap
            .onChange(of:grouping) { _,_ in route=[]; resetZoom() }
            .onChange(of:precise) { _,value in
                if !value && grouping != "不分行业" && scope != "持仓" { smart=false }
            }
            .onChange(of:scope) { _,value in
                if value != "持仓" && period=="开仓至今" { period="1D" }
                resetZoom()
            }
            .onChange(of:store.data.entries) { _,_ in syncBook() }
            .onChange(of:area) { _,_ in syncBook() }
            .onChange(of:fxIdentity) { _,_ in syncBook() }
            .onChange(of:portfolioQuoteIdentities) { _,_ in syncBook() }
            .onChange(of:displayModeKey,initial:true) { _,_ in prepareDisplayMode() }
            .onDisappear {
                // Invalidate coalesced deliveries before another view uses the book.
                generation=UUID()
                smartTask?.cancel(); smartTask=nil; smartGeneration=UUID(); smartKey=""; smartAt=nil
                smartBatchTask?.cancel(); smartBatchTask=nil; smartBatchAt=nil
                historyTask?.cancel(); historyTask=nil; historyGeneration=UUID(); historyAt=nil
            }
    }
    var body:some View {
        synchronizedMap
            .onAppear {
                let codes=savedRoute.split(separator:"|").map(String.init)
                if codes == HeatmapHierarchy.path(to:codes.last ?? ""),
                   let last=codes.last, catalog.contains(where:{$0.leafCode.hasPrefix(last)}) { route=codes }
            }
            .onChange(of:route) { _,value in hoverState.clear(); savedRoute=value.joined(separator:"|"); resetZoom() }
            .onChange(of:full) { _,value in
                hoverState.clear()
                periodMenu=false
                fullscreenToolsExpanded=false
                if !value { resetZoom() }
            }
            .background {
                if full {
                    WindowPanelEscape {
                        if !interactionsBlocked && panel==nil { full=false }
                    }
                }
            }
            .onChange(of:panel?.id) { _,_ in hoverState.clear() }
            .onExitCommand {
                if periodMenu { periodMenu=false }
                else if full { full=false }
                else if zoom>1 { resetZoom() }
                else if !route.isEmpty { route.removeLast() }
            }
    }
    var mapToolbar:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:5) {
              GeometryReader { geo in
                HStack(spacing:0) {
                    Button {
                        periodMenu=false
                        let next=((scopes.firstIndex(of:scope) ?? 0)+1)%scopes.count
                        scope=scopes[next]; route=[]
                    } label:{
                        filterText(scope,icon:"arrow.clockwise").frame(width:HeatmapToolbarLayout.segmentWidth(geo.size.width,index:0),height:41)
                            .contentShape(Rectangle())
                    }.help("显示范围，点击轮换").accessibilityLabel("显示范围 · " + scope)
                    Rectangle().fill(Ink.stroke).frame(width:0.5,height:18)
                    Button { periodMenu.toggle() } label:{
                        filterText(period=="年初至今" ? "今年" : period,icon:"chevron.down")
                            .frame(width:HeatmapToolbarLayout.segmentWidth(geo.size.width,index:1),height:41).contentShape(Rectangle())
                    }.help("涨跌幅周期").accessibilityLabel("涨跌幅周期 · " + period)
                    Rectangle().fill(Ink.stroke).frame(width:0.5,height:18)
                    Button {
                        if supportsSmart {
                            smart.toggle()
                            if smart && !smartExplained { smartExplained=true; explainSmart=true }
                        }
                    } label:{
                        Group {
                            if supportsSmart && smart {
                                TimelineView(.everyMinute) { context in
                                    filterText("智能",icon:"arrow.clockwise",badge:.marketClock(now:context.date))
                                }
                            } else { filterText("盘中",icon:"arrow.clockwise") }
                        }.frame(width:HeatmapToolbarLayout.segmentWidth(geo.size.width,index:2),height:41)
                            .contentShape(Rectangle())
                    }.disabled(!supportsSmart).help("报价时段").accessibilityLabel("报价时段")
                }.frame(maxHeight:.infinity)
              }.frame(maxWidth:.infinity).frame(height:41)
                .background(Ink.pill,in:RoundedRectangle(cornerRadius:15))
              if scope != "持仓" {
              Button { periodMenu=false; panel = .settings } label:{
                  AndroidControlIcon(symbol:.settings,size:LiteContentLayout.androidPoints(22)).frame(width:39,height:41)
                      .contentShape(Rectangle())
              }.help("显示设置").accessibilityLabel("显示设置")
              }
              Button { periodMenu=false; full.toggle() } label:{
                  AndroidControlIcon(symbol:.expand,size:22).frame(width:39,height:41)
                      .contentShape(Rectangle())
              }
              .help("全屏热力图 · ⌘⇧F").accessibilityLabel("全屏显示热力图")
                  .keyboardShortcut("f",modifiers:[.command,.shift])
            }.buttonStyle(.plain).foregroundStyle(Ink.text)
            if !route.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:7) {
                        Button("全部") { route=[] }
                        ForEach(Array(route.enumerated()),id:\.offset) { i,name in
                            Text("›").foregroundStyle(Ink.muted)
                            Button(title(name)) {
                                if i == route.count-1 { panel = .industry(name) }
                                else { route=Array(route.prefix(i+1)) }
                            }
                        }
                    }.font(.caption.bold()).buttonStyle(.plain)
                }
            }
        }
    }
    private func filterText(_ title:String,icon:String,badge:SessionBadgeKind?=nil) -> some View {
        HStack(spacing:0) {
            Text(title).font(.system(size:12,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth:.infinity)
            Group {
                if let badge { SessionBadge(kind:badge,bare:true,tinted:true,iconSize:12) }
                else if icon=="arrow.clockwise" { AndroidControlIcon(symbol:.reload,size:LiteContentLayout.androidPoints(12),color:Ink.muted) }
                else { AndroidControlIcon(symbol:.down,size:LiteContentLayout.androidPoints(12),color:Ink.muted) }
            }.frame(width:20)
        }.padding(.trailing,4).frame(maxHeight:.infinity).contentShape(Rectangle())
    }
    var mapFooter:some View {
        let statusText=footerStatus
        return HStack(spacing:0) {
                if zoom>1 { Button { resetZoom() } label:{ footerIcon("arrow.counterclockwise") }.help("复位").accessibilityLabel("复位") }
                Button {
                    if store.data.watchlist.isEmpty { panel = .stars }
                    else { highlight.toggle() }
                } label:{ footerIcon(highlight ? "star.fill" : "star") }.help("高亮自选，长按管理自选").accessibilityLabel("个人收藏")
                    .onLongPressGesture { panel = .stars }
                    .contextMenu { Button("管理自选") { panel = .stars } }
                Button { panel = .list } label:{ footerIcon("list.bullet") }.help("搜索成分股").accessibilityLabel("列表")
                Button { Task { await reload(force:true) } } label:{ footerIcon("arrow.clockwise") }.help("刷新行情").accessibilityLabel("刷新")
                Button {
                    if quotes.isEmpty { shareNotice="暂无可分享的热力图数据" }
                    else {
                        let generatedAt=Date()
                        let artwork=HeatmapShareCanvasArtwork(rows:weighted.map {
                            HeatmapShareItem(stock:$0.0,change:change($0.0.id),weight:$0.1,
                                             group:section($0.0),valueWeight:book.area(for:$0.0.id))
                        },title:shareScopeTitle+"  ·  "+period,
                          groupTitles:Dictionary(uniqueKeysWithValues:Set(weighted.compactMap {section($0.0)}).map {($0,title($0))}),
                          precise:precise,dark:scheme == .dark,sample:store.preview,
                          sessionLabel:shareSessionLabel(now:generatedAt),routeLabel:route.last.map {title($0)},
                          generatedAt:generatedAt)
                        shareNotice=copyArtwork(artwork) ? "已复制 · ⌘V" : "复制失败"
                    }
                    shareReset?.cancel()
                    shareReset=Task { try? await Task.sleep(for:.seconds(2)); if !Task.isCancelled { shareNotice=nil } }
                } label:{ footerIcon("square.and.arrow.up") }.help("分享热力图").accessibilityLabel("分享热力图")
                HStack(spacing:0) {
                    if !HeatmapFooterLayout.isSmall(availableWidth) {
                        Text("−3%").font(.system(size:9,weight:.semibold)).foregroundStyle(Ink.muted).fixedSize()
                            .padding(.trailing,LiteContentLayout.androidPoints(5))
                    }
                    ForEach(-4...4,id:\.self) { band in
                        HeatmapPalette.displayColor(band==0 ? 0 : Double(abs(band)-1)*Double(band<0 ? -1 : 1)+Double(band<0 ? -0.5 : 0.5),dark:scheme == .dark)
                            .frame(maxWidth:.infinity).frame(height:10).clipShape(RoundedRectangle(cornerRadius:2))
                            .padding(.leading,band == -4 ? 0 : LiteContentLayout.androidPoints(1))
                    }
                    if !HeatmapFooterLayout.isSmall(availableWidth) {
                        Text("+3%").font(.system(size:9,weight:.semibold)).foregroundStyle(Ink.muted).fixedSize()
                            .padding(.leading,LiteContentLayout.androidPoints(5))
                    }
                }.frame(maxWidth:.infinity).padding(.horizontal,HeatmapFooterLayout.smallPadding(availableWidth))
                    .padding(.vertical,LiteContentLayout.androidPoints(5)).background(Ink.pill,in:RoundedRectangle(cornerRadius:9))
                    .padding(.leading,LiteContentLayout.androidPoints(4)).padding(.trailing,LiteContentLayout.androidPoints(6))
                Text(statusText)
                    .font(.system(size:9)).foregroundStyle(Ink.muted).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width:HeatmapFooterLayout.statusWidth(availableWidth),alignment:.trailing)
                    .accessibilityLabel("行情状态 · "+statusText)
            }.buttonStyle(.plain).foregroundStyle(Ink.text).help(status)
                .overlay(alignment:.top) {
                    if let shareNotice {
                        Text(shareNotice).font(.caption.weight(.medium)).padding(8)
                            .background(.regularMaterial,in:Capsule()).offset(y:-32).allowsHitTesting(false)
                    }
                }
    }
    private var footerStatus:String {
        if store.preview { return "示例预览" }
        let stats=renderSnapshot.footer
        if loading || smartTask != nil || historyTask != nil {
            return stats.count==0 ? "同步中" : "\(stats.colored)/\(stats.count)"
        }
        if !store.autoRefresh { return "刷新已暂停" }
        if failedBatches>0 { return quotes.isEmpty ? "行情不可用" : "更新失败 · 缓存" }
        if stats.count==0 { return scope=="持仓" ? "暂无持仓" : "暂无成分股" }
        if stats.priced==0 { return "暂无行情" }
        if stats.priced<stats.count { return "\(stats.priced)/\(stats.count)" }
        if stats.colored<stats.count {
            return historyTask != nil ? "补充区间" : "部分缺区间"
        }
        guard let date=stats.latest else { return "暂无行情" }
        return FinancialDateLabels.shared.string(date,zone:.current,
            pattern:HeatmapFooterLayout.isSmall(availableWidth) ? "HH:mm" : "MM-dd HH:mm")
    }
    private func footerIcon(_ name:String) -> some View {
        Group {
            if name=="square.and.arrow.up" {
                ShareGlyph(size:LiteContentLayout.androidPoints(21),strokeWidth:LiteContentLayout.androidPoints(1.6))
            }
            else {
                let symbol:AndroidControlSymbol = name.hasPrefix("star") ? .star : name=="list.bullet" ? .list : name=="arrow.clockwise" ? .reload : .collapse
                AndroidControlIcon(symbol:symbol,size:LiteContentLayout.androidPoints(22),filled:name=="star.fill")
            }
        }.frame(width:HeatmapFooterLayout.buttonWidth(availableWidth),height:LiteContentLayout.androidPoints(44))
            .contentShape(Rectangle())
    }
    private var renderRows:[HeatmapRenderRow] {
        let favorites=Set(store.data.watchlist)
        let modeReady=book.matchesDisplayMode(displayModeKey)
        return visible.compactMap { stock in
            let weight=book.weights[stock.id] ?? 0
            if scope=="持仓" && (!weight.isFinite || weight<=0) { return nil }
            let group=section(stock)
            let groupTitle:String
            switch group?.count {
            case 2: groupTitle=stock.parent
            case 4: groupTitle=stock.group
            default: groupTitle=stock.leaf
            }
            let value=modeReady ? change(stock.id).flatMap {$0.isFinite ? $0 : nil} : nil
            let layout=HeatmapLayoutRow(stock:stock,weight:weight,section:group,sectionTitle:groupTitle)
            return HeatmapRenderRow(layout:layout,value:value,capitalization:(quotes[stock.id] ?? book.regularQuotes[stock.id])?.capitalization,
                                    favorite:favorites.contains(stock.id))
        }
    }
    private func mapClick(_ tile:HeatmapRenderTile) {
        switch tile.kind {
        case .stock: showStock(tile.stock)
        case .group,.header: if !tile.id.isEmpty { navigate(tile.id) }
        }
    }
    private func mapMenu(_ tile:HeatmapRenderTile) -> NSMenu {
        let menu=NSMenu()
        switch tile.kind {
        case .stock:
            menu.addItem(HeatmapMenuAction.item("查看详情") { showStock(tile.stock) })
            let favorite=store.data.watchlist.contains(tile.id)
            menu.addItem(HeatmapMenuAction.item(favorite ? "移除自选" : "加入自选") { store.toggleWatch(tile.id) })
        case .group,.header:
            menu.addItem(HeatmapMenuAction.item("查看行业成分") { panel = .industry(tile.id) })
        }
        return menu
    }
    private var renderSnapshot:HeatmapPageRenderSnapshot {
        let snapshotKey=HeatmapRenderSnapshotKey(scope:scope,period:period,grouping:grouping,
            area:area,precise:precise,route:route,favorites:store.data.watchlist,
            holdings:scope=="持仓" ? holdingsCatalog.map(HeatmapCatalogIdentity.init) : [],displayMode:displayModeKey)
        return renderCache.value(for:snapshotKey) {
            let rows=renderRows
            let ready=book.matchesDisplayMode(displayModeKey)
            let footer=HeatmapFooterStatistics(symbols:visible.map(\.id),quotes:ready ? quotes : [:],
                change:{ ready ? change($0) : nil })
            return HeatmapPageRenderSnapshot(layoutRows:rows.map(\.layout),values:HeatmapRenderValues(rows),footer:footer)
        }
    }

    var mapStage:some View {
        let snapshot=renderSnapshot
        let layoutRows=snapshot.layoutRows
        let values=snapshot.values
        return GeometryReader { geo in
            // Keep the last layout while the window is dragged. Scale its
            // projection until AppKit reports the final size, then reflow once.
            let layoutSize=gestureLayout.frozen?.key.size ??
                (liveResizing ? renderLayout?.key.size ?? geo.size : geo.size)
            let scale=ResizeProjection.scale(from:layoutSize,to:geo.size)
            let layoutPan=ResizeProjection.logicalPan(pan,scale:scale)
            let key=HeatmapLayoutKey(rows:layoutRows,size:layoutSize,precise:precise)
            let layout=gestureLayout.resolve(renderLayout?.key == key ? renderLayout! : HeatmapRenderLayout(key:key))
            let hit:(CGPoint)->HeatmapRenderTile? = { p in
                if full && HeatmapToolsLayout.hitRect(in:geo.size,expanded:fullscreenToolsExpanded,zoomed:zoom>1).contains(p) { return nil }
                return layout.hit(ResizeProjection.logicalPoint(p,scale:scale),zoom:zoom,pan:layoutPan)
            }
            ZStack(alignment:.topLeading) {
                // Keep the treemap visible while a mode is waiting for its
                // first quote. Missing values are drawn in the neutral color.
                if layoutRows.isEmpty {
                    Button { Task { await reload(force:true) } } label: {
                        if loading { ProgressView() }
                        else { Text(scope=="持仓" && catalog.isEmpty ? "暂无持仓" : "行情暂不可用，点按重试").foregroundStyle(Ink.muted) }
                    }.buttonStyle(.plain).disabled(loading).position(x:geo.size.width/2,y:geo.size.height/2)
                } else {
                    HeatmapCanvasView(layout:layout,values:values,zoom:zoom,pan:layoutPan,
                                      dark:scheme == .dark,highlight:highlight)
                        .equatable()
                        .frame(width:layoutSize.width,height:layoutSize.height)
                        .scaleEffect(x:scale.width,y:scale.height,anchor:.topLeading)
                        .frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading)
                        .accessibilityAction { panel = .list }
                        .accessibilityAction(named:Text("查看成分列表")) { panel = .list }
                        .background {
                            HeatmapPointerEvents(enabled:panel==nil && !explainSmart && !periodMenu && !interactionsBlocked,tracking:{ active in
                                if active { gestureLayout.begin(layout) }
                                else { gestureLayout.end() }
                            },click:{ p in
                                if let tile=hit(p) { mapClick(tile) }
                            },preview:{ p in
                                guard let p, let tile=hit(p) else { hoverState.clear(); return }
                                if tile.kind == .stock {
                                    hoverState.show(tile.stock)
                                } else { panel = .industry(tile.id) }
                            },menu:{ p in hit(p).map {mapMenu($0)} })
                        }
                }
            }
                .onChange(of:layout.key,initial:true) { _,value in
                    if renderLayout?.key != value { renderLayout=layout }
                }
                .frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading).clipped()
                .background {
                    LiveResizeObserver { liveResizing=$0 }
                        .allowsHitTesting(false)
                }
                .simultaneousGesture(DragGesture(minimumDistance:8).onChanged { value in
                    guard zoom>1, !magnifying, panel==nil, !explainSmart, !periodMenu, !interactionsBlocked else { return }
                    pan=bounded(CGSize(width:panStart.width+value.translation.width,height:panStart.height+value.translation.height),
                                size:geo.size,scale:zoom)
                }.onEnded { _ in
                    if !magnifying { panStart=pan; zoomPanStart=pan }
                })
                .background {
                    HeatmapScrollEvents(handle:{ delta,point,command in
                        let size=geo.size
                        // Leave wheel and trackpad events to the active panel.
                        guard panel==nil, !explainSmart, !periodMenu, !interactionsBlocked,
                              size.width>0, size.height>0 else { return false }
                        if command {
                            let next=min(10,max(1,zoom*exp(delta.height*0.012)))
                            pan=HeatmapPageViewport.zoomPan(pan,from:zoom,to:next,at:point,size:size)
                            zoom=next; zoomStart=next; panStart=pan; zoomPanStart=pan
                        } else if zoom>1 {
                            pan=bounded(CGSize(width:pan.width+delta.width,height:pan.height+delta.height),size:size,scale:zoom)
                            panStart=pan; zoomPanStart=pan
                        } else { return false }
                        return true
                    },key:{ code,flags in
                        guard panel==nil, !explainSmart, !interactionsBlocked else { return false }
                        if code==53 && periodMenu { periodMenu=false; return true }
                        guard !periodMenu else { return false }
                        if code==3 && flags.contains([.command,.shift]) && full { full=false; return true }
                        guard code==53 else { return false }
                        if full { full=false; return true }
                        if zoom>1 { resetZoom(); return true }
                        if !route.isEmpty { route.removeLast(); return true }
                        return false
                    },magnify:{ delta,point,phase in
                        guard panel==nil, !explainSmart, !periodMenu, !interactionsBlocked else {
                            magnifying=false; return false
                        }
                        if phase.contains(.ended) || phase.contains(.cancelled) {
                            magnifying=false; zoomStart=zoom; zoomPanStart=pan; panStart=pan
                            return true
                        }
                        magnifying=true
                        let next=HeatmapPageViewport.pinchZoom(zoom,delta:delta)
                        pan=HeatmapPageViewport.zoomPan(pan,from:zoom,to:next,at:point,size:geo.size)
                        zoom=next; zoomStart=next; zoomPanStart=pan; panStart=pan
                        if phase.isEmpty { magnifying=false }
                        return true
                    })
                }
                .onChange(of:geo.size) { old,size in
                    let resized=HeatmapPageViewport.resized(pan,from:old,to:size,scale:zoom)
                    if pan != resized { pan=resized }
                    if magnifying {
                        zoomPanStart=HeatmapPageViewport.resized(zoomPanStart,from:old,to:size,scale:zoomStart)
                    } else {
                        if panStart != resized { panStart=resized }
                        if zoomPanStart != resized { zoomPanStart=resized }
                        if zoomStart != zoom { zoomStart=zoom }
                    }
                }
                .overlay(alignment:.topTrailing) {
                    if full {
                        HeatmapCollapsibleTools(zoom:zoom,
                            shrink:{ stepZoom(-1,size:geo.size) },
                            grow:{ stepZoom(1,size:geo.size) },
                            reset:{ resetZoom() },
                            close:{ full=false },
                            expandedChanged:{ fullscreenToolsExpanded=$0 })
                        .padding(HeatmapToolsLayout.margin)
                    }
                }
                .overlay(alignment:.bottom) {
                    HeatmapHoverOverlay(preview:hoverState,book:book)
                }
            }.frame(height:stageHeight)
    }
    private func showStock(_ stock:CatalogStock) {
        if let openStock {
            syncBook()
            openStock(stock,book)
        } else { panel = .stock(stock) }
    }
    func bounded(_ p:CGSize,size:CGSize,scale:CGFloat) -> CGSize {
        HeatmapPageViewport.bounded(p,size:size,scale:scale)
    }
    func resetZoom() { zoom=1; zoomStart=1; pan = .zero; panStart = .zero; zoomPanStart = .zero; magnifying=false }
    private func stepZoom(_ direction:Int,size:CGSize) {
        let next=HeatmapPageViewport.steppedZoom(zoom,direction:direction)
        pan=HeatmapPageViewport.zoomPan(pan,from:zoom,to:next,at:CGPoint(x:size.width/2,y:size.height/2),size:size)
        zoom=next; zoomStart=next; panStart=pan; zoomPanStart=pan
    }
    func reload(force:Bool=false) async {
        prepareDisplayMode()
        book.prepareRegularCache(scope:scope,preview:store.preview)
        // Recheck session expiry immediately when returning to the tab.
        book.refresh()
        let run=UUID(), key=requestKey
        generation=run
        if smartKey != key {
            smartTask?.cancel(); smartTask=nil; smartGeneration=UUID(); smartKey=key; smartAt=nil
            smartBatchTask?.cancel(); smartBatchTask=nil; smartBatchAt=nil
            historyTask?.cancel(); historyTask=nil; historyGeneration=UUID(); historyAt=nil; returns=[:]
            if !(supportsSmart && smart) { book.smartQuotes=[:] }
        }
        if lastRequest.isEmpty && regularScope == scope {
            lastRequest=scope
        }
        if lastRequest != scope {
            book.smartQuotes=[:]; returns=[:]
            lastRequest=scope; failedBatches=0
        }
        syncBook()
        loading=true
        defer { if generation==run { loading=false } }
        let list=catalog, selectedPeriod=period
        func active() -> Bool { !Task.isCancelled && generation==run && requestKey==key }
        if store.preview {
            var demo:[String:Quote]=[:]
            for (i,s) in list.enumerated() {
                let n=Double((i*17)%61-30)/10
                demo[s.id]=Quote(symbol:s.id,name:s.name,price:100,previousClose:Decimal(100/(1+n/100)),
                    sourceTime:Date(),fetchedAt:Date(),capitalization:1e12*exp(-Double(i)/55),fiveDay:n*1.4,tenDay:n*1.8,year:n*3,turnover:1e8*exp(-Double(i)/55),fiveMinute:n/4)
            }
            book.applyRegular(demo); syncBook(); status="示例预览"; return
        }
        // Cached regular fundamentals supply baselines immediately. Smart
        // quotes can stream while the regular universe is being refreshed.
        let smartStarted=startSmartIfNeeded(regularQuotes,key:key,force:force)
        if !force, regularScope==scope, let at=regularAt, Date().timeIntervalSince(at)<3.5 {
            book.refresh()
        } else {
            if regularScope != scope { regularQuotes=[:]; regularScope=scope }
            // Focused members arrive first, while regular quotes for the rest remain cached.
            let focused=visible.map(\.id)
            let focusedSet=Set(focused)
            let symbols=focused+list.map(\.id).filter {!focusedSet.contains($0)}
            status="同步中 · 0/\(symbols.count)"
            let report=await HeatmapProgressLoader.fetch(symbols) { batch in
                guard active() else { return }
                self.book.applyRegular(batch)
                self.syncBook()
                self.status="同步中 · \(self.coloredCount(symbols))/\(symbols.count)"
            }
            guard active() else { return }
            failedBatches=report.failedBatches
            store.report("map",count:report.received,expected:symbols.count,
                         failed:report.failedBatches>0 && report.received==0)
            regularAt=report.received>0 ? Date() : nil
            if report.failedBatches>0 || report.received==0 {
                status=book.quotes.isEmpty ? "行情暂不可用" : "部分行情未返回 · \(coloredCount(symbols))/\(symbols.count)"
            } else if supportsSmart && smart {
                status="智能 · \(coloredCount(symbols))/\(symbols.count)"
            } else { status="\(coloredCount(symbols))/\(symbols.count) · 腾讯" }
        }
        guard active() else { return }
        syncBook()
        let result=regularQuotes
        if !smartStarted { startSmartIfNeeded(result,key:key,force:force) }
            if ["5D","10D","5分钟","本周","本月","年初至今"].contains(selectedPeriod),
               historyTask==nil, historyAt.map({ Date().timeIntervalSince($0)>=(selectedPeriod=="5分钟" ? 10 : 4) }) ?? true {
                let token=UUID(), selectedScope=scope
                let selectedIDs=Set(visible.map(\.id))
                let historyQuotes=HeatmapHistoryPlan.selected(result,symbols:selectedIDs)
                historyGeneration=token; historyAt=Date()
                historyTask=Task { @MainActor in
                    @MainActor func current() -> Bool {
                        guard !Task.isCancelled, historyGeneration==token else { return false }
                        return requestKey==key
                    }
                    var available:[String:Double]=[:]
                    if selectedPeriod=="5分钟" && selectedScope != "沪深" {
                        available=await HeatmapBatchQuotes.fiveMinute(historyQuotes)
                    }
                    guard current() else { return }
                    let needed=historyQuotes.filter { entry in
                        if selectedPeriod=="5分钟" { return entry.value.fiveMinute==nil && available[entry.key]==nil }
                        if selectedPeriod=="5D" { return entry.value.fiveDay==nil }
                        if selectedPeriod=="10D" { return entry.value.tenDay==nil }
                        if selectedPeriod=="年初至今" { return entry.value.year==nil }
                        return true
                    }
                    let history=await HeatmapHistory.fetch(needed,period:selectedPeriod) { partial in
                        if current() {
                            returns=available.merging(partial) { _,new in new }
                            let ids=visible.map(\.id)
                            status="周期 · \(coloredCount(ids))/\(ids.count)"
                        }
                    }
                    if current() {
                        returns=available.merging(history) { _,new in new }
                        store.report(selectedPeriod=="5分钟" ? "mapMinutes" : "mapDaily",
                                     count:HeatmapHistoryPlan.resolvedCount(total:historyQuotes.count,
                                         requested:needed.count,returned:history.count),expected:historyQuotes.count)
                        let ids=visible.map(\.id)
                        status="周期 · \(coloredCount(ids))/\(ids.count)"
                        historyTask=nil
                    }
                }
            }
    }
    @discardableResult
    private func startSmartIfNeeded(_ result:[String:Quote],key:String,force:Bool) -> Bool {
        guard supportsSmart && smart && !result.isEmpty else { return false }
        let now=Date()
        let heavy=ExchangeCalendar.weekendWindow(now) != nil || ExchangeCalendar.phase(now) == .night
        if smartTask==nil && (force || smartAt.map { now.timeIntervalSince($0)>=10 } ?? true) {
            let token=UUID()
            smartGeneration=token; smartAt=now; smartBatchAt=now
            smartBatchTask?.cancel(); smartBatchTask=nil
            smartTask=Task { @MainActor in
                await loadSmart(result,run:token,key:key)
                if smartGeneration==token { smartTask=nil }
            }
            return true
        } else if !heavy, smartBatchTask==nil,
                  smartBatchAt.map({now.timeIntervalSince($0)>=4}) ?? true {
            let token=smartGeneration
            smartBatchAt=now
            smartBatchTask=Task { @MainActor in
                await refreshSmartBatch(result,run:token,key:key)
                if smartGeneration==token { smartBatchTask=nil }
            }
            return true
        }
        return false
    }
    func refreshSmartBatch(_ regular:[String:Quote],run:UUID,key:String) async {
        let now=Date(), phase=ExchangeCalendar.phase(now), ids=Set(visible.map(\.id))
        let usd=regular.filter {currencyForSymbol($0.key) == .usd && ids.contains($0.key)}
        guard [.pre,.post,.night].contains(phase) else { return }
        let marks=phase == .night ? await HeatmapBatchQuotes.overnight(usd,now:now) :
            await HeatmapBatchQuotes.session(usd,phase:phase,now:now)
        guard !Task.isCancelled, smartGeneration==run, requestKey==key else { return }
        store.report("mapExtended",count:marks.count,expected:usd.count)
        var updates:[String:Quote]=[:]
        for (symbol,mark) in marks {
            if var q=usd[symbol] {
                q.price=mark.quote.price; q.previousClose=mark.quote.previousClose
                q.sourceTime=mark.quote.sourceTime; q.fetchedAt=mark.quote.fetchedAt; q.vendor=mark.source
                updates[symbol]=q
            }
        }
        publishSmart(updates); syncBook()
    }
    func loadSmart(_ regular:[String:Quote],run:UUID,key:String) async {
        let now=Date(), phase=ExchangeCalendar.phase(now)
        let visibleIDs=Set(visible.map(\.id))
        let usd=regular.filter {currencyForSymbol($0.key) == .usd && visibleIDs.contains($0.key)}
        func active() -> Bool { !Task.isCancelled && smartGeneration==run && requestKey==key }
        func merge(_ marks:[String:ExtendedMark]) {
            guard active() else { return }
            var updates:[String:Quote]=[:]
            for (s,mark) in marks {
                if var q=regular[s] {
                    q.price=mark.quote.price; q.previousClose=mark.quote.previousClose
                    q.sourceTime=mark.quote.sourceTime; q.fetchedAt=mark.quote.fetchedAt; q.vendor=mark.source
                    updates[s]=q
                }
            }
            publishSmart(updates); syncBook()
        }
        if ExchangeCalendar.weekendWindow(now) != nil {
            let closes=usd.mapValues(\.price)
            async let perps=WeekendMarket.fetch(closes,now:now)
            async let spots=HeatmapBatchQuotes.weekendPost(usd,now:now)
            let (p,s)=await (perps,spots)
            guard active() else { return }
            let embeddedSpots=p.compactMapValues { mark -> WeekendQuote? in
                guard let price=mark.spotPrice, let time=mark.spotTime, let source=mark.spotSource else { return nil }
                return WeekendQuote(price:price,time:time,source:source)
            }
            let retainedSpots=s.merging(embeddedSpots) { old,new in new.time>old.time ? new : old }
            book.rememberWeekendSpots(retainedSpots,regular:usd,now:Date())
            let marks=s.merging(p) { _,preferred in preferred }
            var updates:[String:Quote]=[:]
            for (symbol,mark) in marks {
                if var q=usd[symbol] {
                    q.price=mark.price; q.previousClose=usd[symbol]?.price; q.sourceTime=mark.time
                    q.fetchedAt=now; q.vendor=mark.source; updates[symbol]=q
                }
            }
            publishSmart(updates); syncBook()
            status="智能 · \(coloredCount(Array(visibleIDs)))/\(visibleIDs.count)"
            return
        }
        guard [.pre,.post,.night].contains(phase) else { return }
        let batch=phase == .night ? await HeatmapBatchQuotes.overnight(usd,now:now) :
            await HeatmapBatchQuotes.session(usd,phase:phase,now:now)
        guard active() else { return }
        store.report("mapExtended",count:batch.count,expected:usd.count)
        merge(batch)
        let favorites=Set(store.data.watchlist).union(holdingsIndex.keys)
        let ordered=usd.keys.sorted {
            let a=favorites.contains($0), b=favorites.contains($1)
            if a != b { return a }
            let x=usd[$0]?.capitalization ?? 0, y=usd[$1]?.capitalization ?? 0
            return x==y ? $0<$1 : x>y
        }
        var priority=Set<String>()
        if route.isEmpty && scope != "持仓" {
            priority.formUnion(ordered.filter {favorites.contains($0)})
            var groups:[String:Int]=[:]
            let byID=Dictionary(uniqueKeysWithValues:catalog.map {($0.id,$0)})
            for symbol in ordered {
                guard let group=byID[symbol]?.groupCode, (groups[group] ?? 0)<2 else { continue }
                priority.insert(symbol); groups[group,default:0]+=1
            }
            priority.formUnion(ordered.prefix(60))
        } else { priority.formUnion(ordered) }
        let first=ordered.filter {priority.contains($0)}
        let queue=first+ordered.filter {!priority.contains($0) && batch[$0]==nil}
        await withTaskGroup(of:(String,ExtendedMark?).self) { group in
            var next=0, pending:[String:ExtendedMark]=[:]
            func start(_ i:Int) {
                let s=queue[i], q=usd[s]!
                group.addTask { (s,await MarketService.extended(s,regular:q,now:now)) }
            }
            while next<min(8,queue.count) { start(next); next+=1 }
            for await (s,mark) in group {
                if !active() { group.cancelAll(); break }
                if let mark { pending[s]=mark }
                if pending.count>=15 {
                    merge(pending); pending=[:]
                    status="智能 · \(coloredCount(Array(visibleIDs)))/\(visibleIDs.count)"
                }
                if next<queue.count { start(next); next+=1 }
            }
            if active() {
                merge(pending)
                status="智能 · \(coloredCount(Array(visibleIDs)))/\(visibleIDs.count)"
            }
        }
    }
}

struct HeatmapHeaderLabel:View {
    let title:String
    let width:CGFloat
    let height:CGFloat
    private let dp=HeatmapTileStack.pointsPerDP
    var size:CGFloat { min(12,max(8,height/dp*0.65))*dp }
    func measure(_ text:String) -> CGFloat {
        CGFloat(HeatmapTileTextMetrics().measure(text,size:Float(size/dp)))*dp
    }
    var fitted:String {
        guard width>=16*dp && height>=10*dp else { return "" }
        return HeatmapTileTextMetrics().fit(title,size:Float(size/dp),maxWidth:Float(width/dp-9))
    }
    var showArrow:Bool { !fitted.isEmpty && width>measure(fitted)+22*dp }
    var body:some View {
        HStack(spacing:0) {
            Text(fitted).font(.system(size:size,weight:.bold)).lineLimit(1)
                .padding(.leading,4*dp)
            Spacer(minLength:0)
            if showArrow {
                Image(systemName:"chevron.right").font(.system(size:8*dp,weight:.bold))
                    .padding(.trailing,2*dp)
            }
        }.foregroundStyle(.white).frame(width:max(0,width),height:max(0,height),alignment:.leading).clipped()
    }
}
struct HeatmapTileLabel:View {
    let stock:CatalogStock
    let value:Double?
    let width:CGFloat
    let height:CGFloat
    let group:Bool
    var cachedPercent:String?=nil
    static func formatPercent(_ value:Double?) -> String {
        value.flatMap { $0.isFinite ? (abs($0)<0.005 ? "0.00%" : String(format:"%+.2f%%",$0)) : nil } ?? "—"
    }
    var percent:String { cachedPercent ?? Self.formatPercent(value) }
    func resolve(hasLogo:Bool) -> HeatmapTileLabelSpec {
        let k=HeatmapTileStack.pointsPerDP
        return HeatmapTileTextMetrics().resolve(width:Float(width/k),height:Float(height/k),
            tileTitle:stock.name,symbol:group ? nil : stock.id,percentText:percent,hasLogo:!group && hasLogo)
    }
    private var spec:HeatmapTileLabelSpec { resolve(hasLogo:BadgeCache.shared.image(stock.id,heatmap:true) != nil) }
    var title:String { spec.title }
    var size:CGFloat { CGFloat(spec.titleSize)*HeatmapTileStack.pointsPerDP }
    var percentSize:CGFloat { CGFloat(spec.pctSize)*HeatmapTileStack.pointsPerDP }
    var showPercent:Bool { spec.showPct }
    var logoSize:CGFloat { CGFloat(spec.logoSide)*HeatmapTileStack.pointsPerDP }
    var body:some View {
        let s=spec
        Canvas { context,canvasSize in
            let bounds=CGRect(origin:.zero,size:canvasSize)
            let stack=HeatmapTileStack(spec:s,bounds:bounds)
            var drawing=context
            drawing.clip(to:Path(bounds))
            if let rect=stack.logoRect, let image=BadgeCache.shared.image(stock.id,heatmap:true) {
                var logo=drawing
                logo.clip(to:Path(ellipseIn:rect))
                logo.draw(Image(nsImage:image),in:rect)
            }
            HeatmapCanvasTypography.drawText(s,percent:percent,stack:stack,in:&drawing)
        }.frame(width:max(0,width),height:max(0,height))
    }
}

/// Pending selections for the display sheet. Flat mode always displays stocks.
struct HeatmapSettingsDraft:Equatable {
    static let areas=["总市值","成交额"]
    static let groups=["一级行业","二级行业","不分行业"]
    private(set) var grouping:String
    private(set) var area:String
    private(set) var precise:Bool
    private var preferred:Bool
    var canEditPrecision:Bool { grouping != "不分行业" }

    init(grouping:String,area:String,precise:Bool) {
        self.grouping=Self.groups.contains(grouping) ? grouping : "二级行业"
        self.area=Self.areas.contains(area) ? area : "总市值"
        self.preferred=precise
        self.precise=grouping == "不分行业" ? true : precise
    }
    mutating func selectGrouping(_ value:String) {
        guard Self.groups.contains(value), value != grouping else { return }
        let wasFlat = !canEditPrecision
        if !wasFlat { preferred=precise }
        grouping=value
        precise=canEditPrecision ? preferred : true
    }
    mutating func selectArea(_ value:String) {
        if Self.areas.contains(value) { area=value }
    }
    mutating func setPrecise(_ value:Bool) {
        guard canEditPrecision else { return }
        precise=value
        preferred=value
    }
}

struct HeatmapSettings:View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowDismiss) private var windowDismiss
    @Binding var grouping:String
    @Binding var area:String
    @Binding var precise:Bool
    @State private var draft:HeatmapSettingsDraft

    init(grouping:Binding<String>,area:Binding<String>,precise:Binding<Bool>) {
        _grouping=grouping; _area=area; _precise=precise
        _draft=State(initialValue:HeatmapSettingsDraft(grouping:grouping.wrappedValue,
            area:area.wrappedValue,precise:precise.wrappedValue))
    }
    private func closePanel() {
        if windowDismiss.isPresented { windowDismiss() } else { dismiss() }
    }
    private func apply() {
        grouping=draft.grouping
        area=draft.area
        precise=draft.precise
        closePanel()
    }
    private let dp:CGFloat=0.9375
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.55)).frame(width:38*dp,height:4*dp)
                .frame(maxWidth:.infinity).padding(.bottom,16*dp)
                .accessibilityHidden(true)
            Text("显示设置").font(.system(size:20*dp,weight:.bold))
                .foregroundStyle(Ink.text).padding(.bottom,12*dp)
            sectionLabel("方块面积")
            AndroidSegmentControl(options:HeatmapSettingsDraft.areas,
                selection:Binding(get:{draft.area},set:{draft.selectArea($0)}),title:{$0})
                .padding(.top,7*dp)
            sectionLabel("行业分组").padding(.top,16*dp)
            AndroidSegmentControl(options:HeatmapSettingsDraft.groups,
                selection:Binding(get:{draft.grouping},set:{draft.selectGrouping($0)}),title:{$0})
                .padding(.top,7*dp)
            Toggle("精确到个股",isOn:Binding(get:{draft.precise},set:{draft.setPrecise($0)}))
                .toggleStyle(AndroidLabeledToggleStyle())
                .font(.system(size:15*dp))
                .padding(.horizontal,9*dp)
                .frame(minHeight:54*dp)
                .disabled(!draft.canEditPrecision)
                .opacity(draft.canEditPrecision ? 1 : 0.5)
                .accessibilityHint(draft.canEditPrecision ? "" : "不分行业时始终显示个股")
            Spacer(minLength:12*dp)
            HStack(spacing:10*dp) {
                AndroidActionButton(title:"取消",style:.secondary) { closePanel() }
                AndroidActionButton(title:"确定",style:.primary) { apply() }
            }
        }
        .padding(.horizontal,20*dp).padding(.top,12*dp).padding(.bottom,18*dp)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .onExitCommand { closePanel() }
    }
    private func sectionLabel(_ title:String) -> some View {
        Text(title).font(.system(size:13*dp)).foregroundStyle(Ink.muted)
    }
}
struct HeatmapList:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowDismiss) private var windowDismiss
    private func closePanel() { if windowDismiss.isPresented { windowDismiss() } else { dismiss() } }
    let stocks:[CatalogStock]
    let manage:Bool
    var title:String="成分股"
    var focus:(()->Void)? = nil
    @ObservedObject var book:HeatmapQuoteBook
    private var quotes:[String:Quote] { book.quotes }
    private var changes:[String:Double] {
        Dictionary(stocks.compactMap { stock in book.change(for:stock.id).map {(stock.id,$0)} },
                   uniquingKeysWith:{first,_ in first})
    }
    private var period:String { book.period }
    var openStock:((CatalogStock)->Void)?=nil
    @State private var query=""
    @State private var onlyStar=false
    @State private var selected:CatalogStock?
    var filtered:[CatalogStock] {
        stocks.filter { stock in
            (!onlyStar || store.data.watchlist.contains(stock.id)) &&
            (query.isEmpty || (stock.name+" "+stock.id+" "+stock.group).localizedCaseInsensitiveContains(query))
        }.sorted { a,b in
            let x=quotes[a.id]?.capitalization ?? 0, y=quotes[b.id]?.capitalization ?? 0
            return x==y ? a.id<b.id : x>y
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(manage ? "管理自选" : title).font(.title2.bold())
                Spacer()
                if let focus { Button("查看行业") { focus(); closePanel() } }
                AndroidCloseButton { closePanel() }
            }
            HStack {
                let samples=filtered.compactMap { stock -> (Double,Double)? in
                    guard let value=changes[stock.id], let cap=quotes[stock.id]?.capitalization, cap>0 else { return nil }
                    return (value,cap)
                }
                let total=samples.reduce(0) {$0+$1.1}
                let average=total>0 ? samples.reduce(0) {$0+$1.0*$1.1}/total : nil
                Text(filtered.isEmpty ? "没有匹配的股票" : "\(filtered.count) 只 · \(period)  "+(average.map {String(format:"%+.2f%%",$0)} ?? "—"))
                    .font(.caption).foregroundStyle(Ink.muted)
                Spacer()
            }
            HStack {
                TextField("代码或名称",text:$query).textFieldStyle(.roundedBorder)
                Button { onlyStar.toggle() } label: {
                    HStack(spacing:4) {
                        Image(systemName:onlyStar ? "star.fill" : "star")
                        Text("自选").font(.system(size:13,weight:.semibold))
                    }.foregroundStyle(Ink.text).padding(8)
                        .background(onlyStar ? Ink.primaryTile : Ink.pill,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(AndroidPressStyle()).accessibilityAddTraits(onlyStar ? .isSelected : [])
            }
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(filtered) { stock in
                        HStack(spacing:10) {
                            Button {
                                if let openStock { closePanel(); openStock(stock) }
                                else { selected=stock }
                            } label: {
                                HStack {
                                    StockBadge(symbol:stock.id,size:34)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(stock.name).font(.system(size:14,weight:.semibold))
                                        Text(stock.id+" · "+stock.group).font(.caption).foregroundStyle(Ink.muted)
                                    }
                                    Spacer()
                                    VStack(alignment:.trailing,spacing:3) {
                                        Text(changes[stock.id].map {String(format:"%+.2f%%",$0)} ?? "—")
                                            .foregroundStyle((changes[stock.id] ?? 0)>=0 ? Ink.up : Ink.down)
                                        Text(quotes[stock.id].map { money($0.price,currencyForSymbol(stock.id)) } ?? "—")
                                            .font(.caption).foregroundStyle(Ink.muted)
                                    }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button { store.toggleWatch(stock.id) } label: {
                                Image(systemName:store.data.watchlist.contains(stock.id) ? "star.fill" : "star")
                            }.buttonStyle(.plain).help("切换自选")
                        }.padding(.vertical,8)
                        Divider()
                    }
                    if filtered.isEmpty { Text("暂无匹配标的").foregroundStyle(Ink.muted).padding(12) }
                }
            }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .windowSheet(item:$selected) { stock in
            GeometryReader { geo in
                HeatmapStockDetail(stock:stock,book:book,panelHeight:max(0,geo.size.height-120)).environmentObject(store)
            }
        }
        .onAppear { onlyStar=false }
    }
}

struct HeatmapShareItem:Identifiable {
    let stock:CatalogStock
    let change:Double?
    let weight:Double
    let group:String?
    var valueWeight:Double?=nil
    var id:String { stock.id }
}
