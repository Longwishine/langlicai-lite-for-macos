import SwiftUI
import AppKit

enum HeatmapRegularLoader {
    struct Report {
        var received=0
        var failedBatches=0
    }
    @MainActor static func fetch(_ symbols:[String],
        request:@escaping ([String]) async throws -> [String:Quote] = { try await MarketService.quotes($0) },
        progress:@escaping @MainActor ([String:Quote])->Void) async -> Report {
        let batches=stride(from:0,to:symbols.count,by:60).map { Array(symbols[$0..<min($0+60,symbols.count)]) }
        var report=Report()
        await withTaskGroup(of:([String:Quote]?,Int).self) { group in
            var next=0
            func start(_ index:Int) {
                let batch=batches[index]
                group.addTask {
                    guard !Task.isCancelled else { return (nil,index) }
                    return (try? await request(batch),index)
                }
            }
            while next<min(10,batches.count) && !Task.isCancelled { start(next); next+=1 }
            for await (result,_) in group {
                guard !Task.isCancelled else { group.cancelAll(); break }
                if let result {
                    report.received+=result.count
                    progress(result)
                } else { report.failedBatches+=1 }
                if next<batches.count { start(next); next+=1 }
            }
        }
        return report
    }
}

enum HeatmapHistoryPlan {
    static func selected(_ quotes:[String:Quote],symbols:Set<String>) -> [String:Quote] {
        quotes.filter { symbols.contains($0.key) }
    }
}

private struct HeatmapCorners:Shape {
    func path(in rect:CGRect) -> Path {
        let x=rect.width, y=rect.height, arm=min(x,y)*0.34
        var p=Path()
        p.move(to:CGPoint(x:0,y:arm)); p.addLine(to:.zero); p.addLine(to:CGPoint(x:arm,y:0))
        p.move(to:CGPoint(x:x-arm,y:0)); p.addLine(to:CGPoint(x:x,y:0)); p.addLine(to:CGPoint(x:x,y:arm))
        p.move(to:CGPoint(x:0,y:y-arm)); p.addLine(to:CGPoint(x:0,y:y)); p.addLine(to:CGPoint(x:arm,y:y))
        p.move(to:CGPoint(x:x-arm,y:y)); p.addLine(to:CGPoint(x:x,y:y)); p.addLine(to:CGPoint(x:x,y:y-arm))
        return p
    }
}

/// Viewport transforms use screen points. Tile layout is recomputed for the
/// current size before this transform is applied.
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
    // Screen rendering differs slightly from the Android canvas in dark mode.
    // Keep the original palette for exported artwork.
    static func displayColor(_ n:Double?,dark:Bool) -> Color {
        guard dark else { return color(n,dark:false) }
        let hex:UInt32 = n == nil ? 0x33363b : self.dark[4+band(n)]
        return Color(red:Double(min(255,((hex>>16)&255)+8))/255,
                     green:Double(min(255,((hex>>8)&255)+8))/255,
                     blue:Double(min(255,(hex&255)+6))/255)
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
    @StateObject private var book=HeatmapQuoteBook()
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
    @State private var regularScope=""
    @State private var regularAt:Date?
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
    @State private var hovered:CatalogStock?
    @State private var zoom:CGFloat=1
    @State private var zoomStart:CGFloat=1
    @State private var pan:CGSize = .zero
    @State private var panStart:CGSize = .zero
    @State private var zoomPanStart:CGSize = .zero
    @State private var magnifying=false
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
        book.scope=scope
        book.period=period
        book.smart=supportsSmart && smart
        let holdings=scope=="持仓" ? store.state.holdings : []
        book.positions=Dictionary(holdings.map {($0.symbol,$0)},uniquingKeysWith:{first,_ in first})
        book.fx=store.data.fx
        book.refresh()
        book.weights=Dictionary(catalog.map {($0.id,weight($0))},uniquingKeysWith:{first,_ in first})
    }
    private func publishSmart(_ quote:Quote) {
        if let old=book.smartQuotes[quote.symbol], old.sourceTime>quote.sourceTime { return }
        book.smartQuotes[quote.symbol]=quote
    }
    var supportsSmart:Bool {
        scope != "沪深" && (period=="1D" || (scope=="持仓" && period=="开仓至今")) &&
            (scope=="持仓" || precise || grouping=="不分行业" || (route.last?.count ?? 0)>=6)
    }
    var catalog:[CatalogStock] {
        if scope=="持仓" { return store.state.holdings.map {CatalogStock(id:$0.symbol,name:$0.name,group:"持仓")} }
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
        hovered=nil
    }
    func change(_ s:String) -> Double? {
        book.change(for:s)
    }
    func weight(_ s:CatalogStock) -> Double {
        if scope=="持仓", let p=store.state.holdings.first(where:{$0.symbol==s.id}), let q=quotes[s.id] {
            let value=p.shares*q.price
            let usd=p.currency == .usd ? value : store.data.fx?.convert(value,from:p.currency,to:.usd)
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
        VStack(alignment:.leading,spacing:2) {
            Text("涨跌幅周期").font(.caption.weight(.bold)).foregroundStyle(Ink.muted).padding(8)
            ForEach(periods,id:\.self) { p in
                Button { period=p; periodMenu=false } label:{
                    HStack {
                        Text(p)
                        Spacer()
                        if p==period { Image(systemName:"checkmark") }
                    }.font(.system(size:13,weight:p==period ? .bold : .regular))
                        .frame(width:130,height:28).padding(.horizontal,8)
                        .background(p==period ? Ink.pill : .clear,in:RoundedRectangle(cornerRadius:7))
                }.buttonStyle(.plain)
            }
        }.padding(8).controlSurface(radius:14).shadow(color:.black.opacity(0.3),radius:8,y:4)
    }
    var requestKey:String {
        let held=scope=="持仓" ? catalog.map(\.id).sorted().joined(separator:",") : ""
        return [scope,period,supportsSmart && smart ? "smart" : "regular",route.joined(separator:","),held,
                store.preview ? "preview" : "live"].joined(separator:"|")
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
    var body:some View {
        mapContent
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
            .onChange(of:grouping) { _,_ in route=[]; resetZoom() }
            .onChange(of:precise) { _,value in
                if !value && grouping != "不分行业" && scope != "持仓" { smart=false }
            }
            .onChange(of:scope) { _,value in
                if value != "持仓" && period=="开仓至今" { period="1D" }
                resetZoom()
            }
            .onChange(of:store.data.entries) { _,_ in syncBook() }
            .onDisappear {
                smartTask?.cancel(); smartTask=nil; smartGeneration=UUID(); smartKey=""; smartAt=nil
                smartBatchTask?.cancel(); smartBatchTask=nil; smartBatchAt=nil
                historyTask?.cancel(); historyTask=nil; historyGeneration=UUID(); historyAt=nil
            }
            .onAppear {
                let codes=savedRoute.split(separator:"|").map(String.init)
                if codes == HeatmapHierarchy.path(to:codes.last ?? ""),
                   let last=codes.last, catalog.contains(where:{$0.leafCode.hasPrefix(last)}) { route=codes }
            }
            .onChange(of:route) { _,value in hovered=nil; savedRoute=value.joined(separator:"|"); resetZoom() }
            .onChange(of:full) { _,_ in hovered=nil }
            .onChange(of:panel?.id) { _,_ in hovered=nil }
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
                let width=max(0,geo.size.width-1)
                HStack(spacing:0) {
                    Button {
                        periodMenu=false
                        let next=((scopes.firstIndex(of:scope) ?? 0)+1)%scopes.count
                        scope=scopes[next]; route=[]
                    } label:{
                        filterText(scope,icon:"arrow.clockwise").frame(width:width*1.25/3.4)
                    }.help("显示范围，点击轮换").accessibilityLabel("显示范围 · " + scope)
                    Rectangle().fill(Ink.stroke).frame(width:0.5,height:18)
                    Button { periodMenu.toggle() } label:{
                        filterText(period=="年初至今" ? "今年" : period,icon:"chevron.down").frame(width:width*0.95/3.4)
                    }.help("涨跌幅周期").accessibilityLabel("涨跌幅周期 · " + period)
                    Rectangle().fill(Ink.stroke).frame(width:0.5,height:18)
                    Button {
                        if supportsSmart {
                            smart.toggle()
                            if smart && !smartExplained { smartExplained=true; explainSmart=true }
                        }
                    } label:{
                        filterText(supportsSmart && smart ? "智能" : "盘中",icon:"arrow.clockwise")
                            .frame(width:width*1.2/3.4)
                    }.disabled(!supportsSmart).help("报价时段").accessibilityLabel("报价时段")
                }.frame(maxHeight:.infinity)
              }.frame(width:min(370,max(0,availableWidth-22-(scope=="持仓" ? 44 : 88))),height:41)
                .background(Ink.pill,in:RoundedRectangle(cornerRadius:15))
              if availableWidth-22-(scope=="持仓" ? 44 : 88)>370 { Spacer(minLength:0) }
              if scope != "持仓" {
              Button { periodMenu=false; panel = .settings } label:{
                  Image(systemName:"slider.horizontal.3").font(.system(size:20)).frame(width:39,height:41)
              }.help("显示设置").accessibilityLabel("显示设置")
              }
              Button { periodMenu=false; full.toggle() } label:{
                  HeatmapCorners().stroke(style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
                      .frame(width:19,height:19).frame(width:39,height:41)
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
    private func filterText(_ title:String,icon:String) -> some View {
        HStack(spacing:0) {
            Text(title).font(.system(size:12,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth:.infinity)
            Image(systemName:icon).font(.system(size:10,weight:.medium)).foregroundStyle(Ink.muted).frame(width:20)
        }.padding(.trailing,4).frame(maxHeight:.infinity).contentShape(Rectangle())
    }
    var mapFooter:some View {
        HStack(spacing:0) {
                if zoom>1 { Button { resetZoom() } label:{ footerIcon("arrow.counterclockwise") }.help("复位") }
                Button {
                    if store.data.watchlist.isEmpty { panel = .stars }
                    else { highlight.toggle() }
                } label:{ footerIcon(highlight ? "star.fill" : "star") }.help("高亮自选，长按管理自选")
                    .onLongPressGesture { panel = .stars }
                    .contextMenu { Button("管理自选") { panel = .stars } }
                Button { panel = .list } label:{ footerIcon("list.bullet") }.help("搜索成分股")
                Button { Task { await reload(force:true) } } label:{ footerIcon("arrow.clockwise") }.help("刷新行情")
                Button {
                    if quotes.isEmpty { shareNotice="暂无可分享的热力图数据" }
                    else {
                        let artwork=HeatmapArtwork(rows:weighted.map {
                        HeatmapShareItem(stock:$0.0,change:change($0.0.id),weight:$0.1,group:section($0.0))
                        },title:scope+" · "+period,groupTitles:Dictionary(uniqueKeysWithValues:Set(weighted.compactMap {section($0.0)}).map {($0,title($0))}),
                           precise:precise,dark:scheme == .dark,sample:store.preview)
                        shareNotice=copyArtwork(artwork) ? "已复制 · ⌘V" : "复制失败"
                    }
                    shareReset?.cancel()
                    shareReset=Task { try? await Task.sleep(for:.seconds(2)); if !Task.isCancelled { shareNotice=nil } }
                } label:{ footerIcon("square.and.arrow.up") }.help("分享热力图").accessibilityLabel("分享热力图")
                Spacer(minLength:0)
                HStack(spacing:2) {
                    if availableWidth>=370 {
                        Text("−3%").font(.system(size:9,weight:.semibold)).foregroundStyle(Ink.muted).fixedSize()
                    }
                    ForEach(-4...4,id:\.self) { band in
                        HeatmapPalette.displayColor(band==0 ? 0 : Double(abs(band)-1)*Double(band<0 ? -1 : 1)+Double(band<0 ? -0.5 : 0.5),dark:scheme == .dark)
                            .frame(maxWidth:.infinity).frame(height:10).clipShape(RoundedRectangle(cornerRadius:2))
                    }
                    if availableWidth>=370 {
                        Text("+3%").font(.system(size:9,weight:.semibold)).foregroundStyle(Ink.muted).fixedSize()
                    }
                }.frame(maxWidth:180).padding(.horizontal,5).padding(.vertical,4).background(Ink.pill,in:RoundedRectangle(cornerRadius:9))
                    .padding(.leading,4)
                Text(footerStatus)
                    .font(.system(size:9)).foregroundStyle(Ink.muted).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width:availableWidth<370 ? 52 : 74).padding(.leading,3)
                    .accessibilityLabel("行情状态 · "+footerStatus)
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
        if loading { return "同步中" }
        if !store.autoRefresh { return "刷新已暂停" }
        if failedBatches>0 { return quotes.isEmpty ? "行情不可用" : "更新失败 · 缓存" }
        let members=visible
        if members.isEmpty { return scope=="持仓" ? "暂无持仓" : "暂无成分股" }
        let priced=members.filter {quotes[$0.id] != nil}.count
        if priced==0 { return "暂无行情" }
        if priced<members.count { return "部分缺价" }
        if members.contains(where:{change($0.id)==nil}) {
            return historyTask != nil ? "补充区间" : "部分缺区间"
        }
        guard let date=members.compactMap({quotes[$0.id]?.sourceTime}).max() else { return "暂无行情" }
        return date.formatted(availableWidth<370
            ? .dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits)
            : .dateTime.month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM:.omitted)).minute(.twoDigits))
    }
    private func footerIcon(_ name:String) -> some View {
        Group {
            if name=="square.and.arrow.up" { ShareGlyph(size:17.5) }
            else { Image(systemName:name).font(.system(size:17.5)) }
        }.frame(width:32,height:28).contentShape(Rectangle())
    }
    var mapStage:some View {
        GeometryReader { geo in
                let rows=weighted
                let groups=Dictionary(grouping:rows,by:{section($0.0) ?? ""})
                let bounds=CGRect(origin:.zero,size:geo.size)
                ZStack(alignment:.topLeading) {
                    if quotes.isEmpty && !store.preview {
                        Button { Task { await reload(force:true) } } label: {
                            if loading { ProgressView() }
                            else { Text(scope=="持仓" && catalog.isEmpty ? "暂无持仓" : "行情暂不可用，点按重试").foregroundStyle(Ink.muted) }
                        }.buttonStyle(.plain).disabled(loading).position(x:geo.size.width/2,y:geo.size.height/2)
                    } else if groups.count==1, groups[""] != nil {
                        tiles(tileLayout(rows,in:bounds),aggregates:[:],viewport:bounds)
                    } else {
                        let names=rows.compactMap {section($0.0)}.reduce(into:[String]()) { if !$0.contains($1) { $0.append($1) } }
                        let sections=names.map { name in
                            (CatalogStock(id:name,name:title(name),group:name),(groups[name] ?? []).reduce(0){$0+$1.1})
                        }
                        let boxes=tileLayout(sections,in:bounds)
                        if !precise {
                            let changes=Dictionary(uniqueKeysWithValues:groups.map {($0.key,average($0.value))})
                            tiles(boxes,aggregates:changes,groupMode:true,viewport:bounds)
                        } else {
                            ForEach(boxes,id:\.stock.id) { box in
                                let name=box.stock.id, h=min(22,box.rect.height*0.27)
                                let header=HeatmapViewport.inset(HeatmapViewport.screenRect(
                                    CGRect(x:box.rect.minX,y:box.rect.minY,width:box.rect.width,height:h),zoom:zoom,pan:pan))
                                let inner=CGRect(x:box.rect.minX,y:box.rect.minY+h,width:box.rect.width,height:max(0,box.rect.height-h))
                                if header.intersects(bounds) {
                                  Button { if !name.isEmpty { navigate(name) } } label: {
                                    HeatmapHeaderLabel(title:name.isEmpty ? scope : title(name),
                                                       width:header.width,height:header.height)
                                        .background {
                                            HeatmapPalette.displayColor(average(groups[name] ?? []),dark:scheme == .dark)
                                                .overlay(Color.black.opacity(0.2))
                                        }
                                }.buttonStyle(.plain)
                                    .onLongPressGesture(minimumDuration:0.55) { panel = .industry(name) }
                                    .contextMenu { Button("查看行业成分") { panel = .industry(name) } }
                                    .position(x:header.midX,y:header.midY)
                                }
                                tiles(tileLayout((groups[name] ?? []).map {($0.0,$0.1)},in:inner),aggregates:[:],viewport:bounds)
                            }
                        }
                    }
                }
                .frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading).clipped()
                .simultaneousGesture(MagnifyGesture().onChanged { value in
                    if !magnifying {
                        magnifying=true; zoomStart=zoom; zoomPanStart=pan
                    }
                    let next=min(10,max(1,zoomStart*value.magnification))
                    let anchor=value.startAnchor
                    pan=HeatmapPageViewport.zoomPan(zoomPanStart,from:zoomStart,to:next,
                        at:CGPoint(x:geo.size.width*anchor.x,y:geo.size.height*anchor.y),size:geo.size)
                    zoom=next
                }.onEnded { _ in
                    magnifying=false; zoomStart=zoom; zoomPanStart=pan; panStart=pan
                })
                .simultaneousGesture(DragGesture(minimumDistance:8).onChanged { value in
                    guard zoom>1, !magnifying else { return }
                    pan=bounded(CGSize(width:panStart.width+value.translation.width,height:panStart.height+value.translation.height),
                                size:geo.size,scale:zoom)
                }.onEnded { _ in
                    if !magnifying { panStart=pan; zoomPanStart=pan }
                })
                .background {
                    HeatmapScrollEvents(handle:{ delta,point,command in
                        let size=geo.size
                        // Leave wheel and trackpad events to the active panel.
                        guard panel==nil, !interactionsBlocked, size.width>0, size.height>0 else { return false }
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
                        guard panel==nil, !interactionsBlocked else { return false }
                        if code==53 && periodMenu { periodMenu=false; return true }
                        if code==3 && flags.contains([.command,.shift]) && full { full=false; return true }
                        guard code==53 else { return false }
                        if full { full=false; return true }
                        if zoom>1 { resetZoom(); return true }
                        if !route.isEmpty { route.removeLast(); return true }
                        return false
                    })
                }
                .onChange(of:geo.size) { old,size in
                    pan=HeatmapPageViewport.resized(pan,from:old,to:size,scale:zoom)
                    panStart=pan; zoomPanStart=pan; zoomStart=zoom
                }
                .overlay(alignment:.topTrailing) {
                    if full {
                        HStack(spacing:4) {
                            Button { stepZoom(-1,size:geo.size) } label: {
                                Image(systemName:"minus").frame(width:32,height:32)
                            }.disabled(zoom<=1).help("缩小热力图").accessibilityLabel("缩小热力图")
                            Button { stepZoom(1,size:geo.size) } label: {
                                Image(systemName:"plus").frame(width:32,height:32)
                            }.disabled(zoom>=10).help("放大热力图").accessibilityLabel("放大热力图")
                            if zoom>1 {
                                Button { resetZoom() } label: {
                                    Image(systemName:"arrow.counterclockwise").frame(width:32,height:32)
                                }.help("复位热力图缩放").accessibilityLabel("复位缩放")
                            }
                            Button { full=false } label: {
                                Image(systemName:"arrow.down.right.and.arrow.up.left").frame(width:32,height:32)
                            }.help("退出全屏 · Esc 或 ⌘⇧F").accessibilityLabel("退出热力图全屏")
                                .keyboardShortcut("f",modifiers:[.command,.shift])
                        }
                        .buttonStyle(.plain).font(.system(size:14,weight:.semibold))
                        .foregroundStyle(Ink.text)
                        .padding(4).background(.regularMaterial,in:RoundedRectangle(cornerRadius:11))
                        .padding(8)
                    }
                }
                .overlay(alignment:.bottom) {
                    if let stock=hovered, let q=quotes[stock.id] {
                        HStack(spacing:10) {
                            StockBadge(symbol:stock.id,size:30)
                            VStack(alignment:.leading,spacing:2) {
                                Text(stock.name+" · "+stock.id).font(.system(size:13,weight:.bold))
                                Text(stock.group).font(.caption2).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            Text(money(q.price,currencyForSymbol(stock.id))).font(.system(size:13,weight:.bold))
                            if let n=change(stock.id) { Text(String(format:"%+.2f%%",n)).foregroundStyle(n>=0 ? Ink.up : Ink.down).font(.caption.bold()) }
                        }.padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
                            .padding(8).allowsHitTesting(false)
                    }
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
    @ViewBuilder func tiles(_ tiles:[MapTile],aggregates:[String:Double?],groupMode:Bool=false,viewport:CGRect) -> some View {
        ForEach(tiles,id:\.stock.id) { tile in
          let rect=HeatmapViewport.inset(HeatmapViewport.screenRect(tile.rect,zoom:zoom,pan:pan))
          if rect.intersects(viewport) {
            let value=groupMode ? aggregates[tile.stock.id] ?? nil : change(tile.stock.id)
            Button {
                if groupMode { navigate(tile.stock.id) } else { showStock(tile.stock) }
            } label: {
                HeatmapTileLabel(stock:tile.stock,value:value,width:rect.width,height:rect.height,group:groupMode)
                    .foregroundStyle(.white).frame(width:max(0,rect.width),height:max(0,rect.height))
                        .background(HeatmapPalette.displayColor(value,dark:scheme == .dark))
                    .overlay { if highlight && !store.data.watchlist.contains(tile.stock.id) { Color.black.opacity(0.48) } }
                    .overlay(alignment:.topTrailing) {
                        if highlight && store.data.watchlist.contains(tile.stock.id) {
                            ZStack(alignment:.topTrailing) {
                                Rectangle().strokeBorder(.white,lineWidth:1.5)
                                if rect.width>=35 && rect.height>=30 {
                                    Image(systemName:"star.fill").font(.system(size:10)).foregroundStyle(.white).padding(3)
                                }
                            }.allowsHitTesting(false)
                        }
                    }
            }.buttonStyle(.plain)
                .contextMenu {
                    if !groupMode {
                        Button("查看详情") { showStock(tile.stock) }
                        Button(store.data.watchlist.contains(tile.stock.id) ? "移除自选" : "加入自选") { store.toggleWatch(tile.stock.id) }
                    } else { Button("查看行业成分") { panel = .industry(tile.stock.id) } }
                }
                .onLongPressGesture(minimumDuration:0.55,pressing:{ pressing in
                    if !pressing { hovered=nil }
                },perform:{
                    if groupMode { panel = .industry(tile.stock.id) }
                    else { hovered=tile.stock }
                })
                .position(x:rect.midX,y:rect.midY)
          }
        }
    }
    func reload(force:Bool=false) async {
        let run=UUID(), key=requestKey
        generation=run
        if smartKey != key {
            smartTask?.cancel(); smartTask=nil; smartGeneration=UUID(); smartKey=key; smartAt=nil
            smartBatchTask?.cancel(); smartBatchTask=nil; smartBatchAt=nil
            historyTask?.cancel(); historyTask=nil; historyGeneration=UUID(); historyAt=nil; returns=[:]
            if !(supportsSmart && smart) { book.smartQuotes=[:] }
        }
        if lastRequest != scope {
            regularQuotes=[:]; book.smartQuotes=[:]; returns=[:]
            regularAt=nil; regularScope=""; lastRequest=scope; failedBatches=0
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
            regularQuotes=demo; book.smartQuotes=[:]; syncBook(); status="示例预览"; return
        }
        if !force, regularScope==scope, let at=regularAt, Date().timeIntervalSince(at)<3.5 {
            book.refresh()
        } else {
            if regularScope != scope { regularQuotes=[:]; regularScope=scope }
            // Focused members arrive first, while regular quotes for the rest remain cached.
            let focused=visible.map(\.id)
            let focusedSet=Set(focused)
            let symbols=focused+list.map(\.id).filter {!focusedSet.contains($0)}
            status="同步中 · 0/\(symbols.count)"
            let report=await HeatmapRegularLoader.fetch(symbols) { batch in
                guard active() else { return }
                self.regularQuotes=HeatmapQuoteMerge.regular(batch,into:self.regularQuotes,smart:false)
                self.syncBook()
                self.status="同步中 · \(self.regularQuotes.count)/\(symbols.count)"
            }
            guard active() else { return }
            failedBatches=report.failedBatches
            regularAt=Date()
            if report.failedBatches>0 || report.received==0 {
                status=regularQuotes.isEmpty ? "行情暂不可用" : "更新失败 · 保留缓存"
            } else { status="\(report.received)/\(list.count) · 腾讯" }
        }
        guard active() else { return }
        syncBook()
        let result=regularQuotes
            if supportsSmart && smart {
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
                } else if !heavy, smartBatchTask==nil,
                          smartBatchAt.map({now.timeIntervalSince($0)>=4}) ?? true {
                    let token=smartGeneration
                    smartBatchAt=now
                    smartBatchTask=Task { @MainActor in
                        await refreshSmartBatch(result,run:token,key:key)
                        if smartGeneration==token { smartBatchTask=nil }
                    }
                }
            }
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
                        if current() { returns=available.merging(partial) { _,new in new } }
                    }
                    if current() {
                        returns=available.merging(history) { _,new in new }; historyTask=nil
                    }
                }
            }
    }
    func refreshSmartBatch(_ regular:[String:Quote],run:UUID,key:String) async {
        let now=Date(), phase=ExchangeCalendar.phase(now), ids=Set(visible.map(\.id))
        let usd=regular.filter {currencyForSymbol($0.key) == .usd && ids.contains($0.key)}
        guard [.pre,.post,.night].contains(phase) else { return }
        let marks=phase == .night ? await HeatmapBatchQuotes.overnight(usd,now:now) :
            await HeatmapBatchQuotes.session(usd,phase:phase,now:now)
        guard !Task.isCancelled, smartGeneration==run, requestKey==key else { return }
        for (symbol,mark) in marks {
            if var q=usd[symbol] {
                q.price=mark.quote.price; q.previousClose=mark.quote.previousClose
                q.sourceTime=mark.quote.sourceTime; q.fetchedAt=mark.quote.fetchedAt; q.vendor=mark.source
                publishSmart(q)
            }
        }
        syncBook()
    }
    func loadSmart(_ regular:[String:Quote],run:UUID,key:String) async {
        let now=Date(), phase=ExchangeCalendar.phase(now)
        let visibleIDs=Set(visible.map(\.id))
        let usd=regular.filter {currencyForSymbol($0.key) == .usd && visibleIDs.contains($0.key)}
        func active() -> Bool { !Task.isCancelled && smartGeneration==run && requestKey==key }
        func merge(_ marks:[String:ExtendedMark]) {
            guard active() else { return }
            for (s,mark) in marks {
                if var q=regular[s] {
                    q.price=mark.quote.price; q.previousClose=mark.quote.previousClose
                    q.sourceTime=mark.quote.sourceTime; q.fetchedAt=mark.quote.fetchedAt; q.vendor=mark.source
                    publishSmart(q)
                }
            }
            syncBook()
        }
        if ExchangeCalendar.weekendWindow(now) != nil {
            let closes=usd.mapValues(\.price)
            async let perps=WeekendMarket.fetch(closes,now:now)
            async let spots=HeatmapBatchQuotes.weekendPost(usd,now:now)
            let (p,s)=await (perps,spots)
            guard active() else { return }
            let marks=s.merging(p) { _,preferred in preferred }
            for (symbol,mark) in marks {
                if var q=usd[symbol] {
                    q.price=mark.price; q.previousClose=usd[symbol]?.price; q.sourceTime=mark.time
                    q.fetchedAt=now; q.vendor=mark.source; publishSmart(q)
                }
            }
            syncBook()
            status="智能 · \(marks.count)/\(usd.count)"
            return
        }
        guard [.pre,.post,.night].contains(phase) else { return }
        let batch=phase == .night ? await HeatmapBatchQuotes.overnight(usd,now:now) :
            await HeatmapBatchQuotes.session(usd,phase:phase,now:now)
        guard active() else { return }
        merge(batch)
        let favorites=Set(store.data.watchlist+store.state.holdings.map(\.symbol))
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
            var next=0, pending:[String:ExtendedMark]=[:], count=batch.count
            func start(_ i:Int) {
                let s=queue[i], q=usd[s]!
                group.addTask { (s,await MarketService.extended(s,regular:q,now:now)) }
            }
            while next<min(8,queue.count) { start(next); next+=1 }
            for await (s,mark) in group {
                if !active() { group.cancelAll(); break }
                if let mark { pending[s]=mark }
                if pending.count>=15 {
                    merge(pending); count+=pending.keys.filter {batch[$0]==nil}.count; pending=[:]
                    status="智能 · \(count)/\(usd.count)"
                }
                if next<queue.count { start(next); next+=1 }
            }
            if active() {
                merge(pending); count+=pending.keys.filter {batch[$0]==nil}.count
                status="智能 · \(count)/\(usd.count)"
            }
        }
    }
}

struct HeatmapHeaderLabel:View {
    let title:String
    let width:CGFloat
    let height:CGFloat
    private let dp:CGFloat=0.89
    var size:CGFloat { min(12,max(8,height/dp*0.65))*dp }
    func measure(_ text:String) -> CGFloat {
        (text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:.bold)]).width
    }
    var fitted:String {
        guard width>=16*dp && height>=10*dp else { return "" }
        let available=width-9*dp
        if measure(title)<=available { return title }
        var text=title
        while !text.isEmpty && measure(text+"…")>available { text.removeLast() }
        return text.isEmpty ? "" : text+"…"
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
    private static let widths:NSCache<NSString,NSNumber> = {
        let cache=NSCache<NSString,NSNumber>(); cache.countLimit=8000; return cache
    }()
    let stock:CatalogStock
    let value:Double?
    let width:CGFloat
    let height:CGFloat
    let group:Bool
    // The comparison window renders one Android dp at about 0.89 native points.
    private let dp:CGFloat=0.89
    var size:CGFloat { min(15,max(8,min(width/dp/5,height/dp/3.6)))*dp }
    func measured(_ text:String,_ size:CGFloat) -> CGFloat {
        let rounded=(size*2).rounded()/2
        let key="\(rounded)|\(text)" as NSString
        if let cached=Self.widths.object(forKey:key) { return CGFloat(cached.doubleValue) }
        let width=(text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:rounded,weight:.bold)]).width
        Self.widths.setObject(NSNumber(value:Double(width)),forKey:key)
        return width
    }
    var title:String {
        guard width>=16 && height>=10 else { return "" }
        let aShare=stock.id.count==6 && stock.id.allSatisfy(\.isNumber)
        let name = !group && !aShare && measured(stock.name,size)>width-5*dp ? stock.id : stock.name
        if measured(name,size)<=width-3*dp { return name }
        if !group { return "" }
        var text=name
        while !text.isEmpty && measured(text+"…",size)>width-3 { text.removeLast() }
        return text.isEmpty ? "" : text+"…"
    }
    var percent:String { value.flatMap { $0.isFinite ? (abs($0)<0.005 ? "0.00%" : String(format:"%+.2f%%",$0)) : nil } ?? "—" }
    var percentSize:CGFloat { min(size+dp,(width-3*dp)*size/max(1,measured(percent,size))) }
    var showPercent:Bool { !percent.isEmpty && percentSize>=7.5*dp && (title.isEmpty || height>=size+percentSize+6*dp) }
    var logoSize:CGFloat {
        let textHeight=(title.isEmpty ? 0 : size+2*dp)+(showPercent ? percentSize+2*dp : 0)
        return min(width*0.67,height-textHeight-6*dp,42*dp)
    }
    var body:some View {
        VStack(spacing:0) {
            if !group && logoSize >= (title.isEmpty && !showPercent ? 10 : 15)*dp,
               BadgeCache.shared.image(stock.id) != nil {
                StockBadge(symbol:stock.id,size:logoSize)
                    .padding(.bottom,title.isEmpty && !showPercent ? 0 : 4)
            }
            if !title.isEmpty {
                Text(title).font(.system(size:size,weight:.bold)).lineLimit(1).minimumScaleFactor(0.85)
                    .frame(maxWidth:max(0,width-3)).padding(.bottom,2)
            }
            if showPercent {
                Text(percent).font(.system(size:percentSize,weight:.bold)).lineLimit(1).minimumScaleFactor(0.85)
                    .frame(maxWidth:max(0,width-3))
            }
        }.clipped()
    }
}

struct HeatmapSettings:View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowDismiss) private var windowDismiss
    private func closePanel() { if windowDismiss.isPresented { windowDismiss() } else { dismiss() } }
    @Binding var grouping:String
    @Binding var area:String
    @Binding var precise:Bool
    @State private var draftGrouping:String
    @State private var draftArea:String
    @State private var draftPrecise:Bool
    @State private var preferred:Bool
    init(grouping:Binding<String>,area:Binding<String>,precise:Binding<Bool>) {
        _grouping=grouping; _area=area; _precise=precise
        _draftGrouping=State(initialValue:grouping.wrappedValue)
        _draftArea=State(initialValue:area.wrappedValue)
        _draftPrecise=State(initialValue:precise.wrappedValue)
        _preferred=State(initialValue:precise.wrappedValue)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("显示设置").font(.system(size:22,weight:.bold))
            Text("方块面积").font(.system(size:13)).foregroundStyle(Ink.muted)
            choices(["总市值","成交额"],selection:$draftArea)
            Text("行业分组").font(.system(size:13)).foregroundStyle(Ink.muted)
            choices(["一级行业","二级行业","不分行业"],selection:$draftGrouping)
            Toggle("精确到个股",isOn:$draftPrecise)
                .toggleStyle(.switch).disabled(draftGrouping=="不分行业")
                .padding(.horizontal,8)
            HStack(spacing:10) {
                Button("取消") { closePanel() }.buttonStyle(.plain)
                    .frame(maxWidth:.infinity,minHeight:38).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
                Button {
                    grouping=draftGrouping; area=draftArea; precise=draftPrecise; closePanel()
                } label: {
                    Text("确定").fontWeight(.semibold).frame(maxWidth:.infinity,minHeight:38)
                        .foregroundStyle(Ink.background).background(Ink.text,in:RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain)
            }.padding(.top,6)
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .onChange(of:draftGrouping) { old,new in
                if new=="不分行业" { preferred=draftPrecise; draftPrecise=true }
                else if old=="不分行业" { draftPrecise=preferred }
            }
            .onExitCommand { closePanel() }
    }
    private func choices(_ values:[String],selection:Binding<String>) -> some View {
        HStack(spacing:3) {
            ForEach(values,id:\.self) { value in
                Button { selection.wrappedValue=value } label: {
                    Text(value).font(.system(size:13,weight:.semibold))
                        .foregroundStyle(selection.wrappedValue==value ? Ink.background : Ink.muted)
                        .frame(maxWidth:.infinity,minHeight:35)
                        .background(selection.wrappedValue==value ? Ink.text : .clear,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain)
            }
        }.padding(3).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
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
                Button("关闭") { closePanel() }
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
                Toggle(isOn:$onlyStar) { Label("自选",systemImage:onlyStar ? "star.fill" : "star") }
                    .toggleStyle(.button)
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
    var id:String { stock.id }
}
struct HeatmapArtwork:View {
    let rows:[HeatmapShareItem]
    let title:String
    let groupTitles:[String:String]
    let precise:Bool
    let dark:Bool
    var sample=false
    private var fg:Color { dark ? Color(white:0.96) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.57) }
    private var paper:Color { dark ? Color(white:0.055) : Color(red:0.96,green:0.97,blue:0.99) }
    private var up:Int { rows.filter {($0.change ?? 0)>0}.count }
    private var flat:Int { rows.filter {$0.change == 0}.count }
    private var down:Int { rows.filter {($0.change ?? 0)<0}.count }
    private var total:Int { max(1,up+flat+down) }
    private func average(_ group:[HeatmapShareItem]) -> Double? {
        let valid=group.filter {$0.change?.isFinite == true && $0.weight>0}
        let weight=valid.reduce(0.0) {$0+$1.weight}
        return weight>0 ? valid.reduce(0.0) {$0+($1.change ?? 0)*$1.weight}/weight : nil
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Image(systemName:"square.grid.2x2").font(.system(size:22,weight:.bold))
                Text("市场热力图").font(.system(size:19,weight:.bold))
                Spacer()
                Text(sample ? "示例预览" : stamp).font(.system(size:12)).foregroundStyle(muted)
            }
            Text(title+" · 共 \(rows.count) 只").font(.system(size:13)).foregroundStyle(muted).padding(.top,9)
            GeometryReader { geo in
                HStack(spacing:2) {
                    if up>0 { Ink.up.frame(width:max(0,(geo.size.width-4)*CGFloat(up)/CGFloat(total))) }
                    if flat>0 { Color.gray.frame(width:max(0,(geo.size.width-4)*CGFloat(flat)/CGFloat(total))) }
                    if down>0 { Ink.down }
                }.clipShape(Capsule())
            }.frame(height:5).padding(.top,13)
            Text("上涨 \(up)   ·   持平 \(flat)   ·   下跌 \(down)")
                .font(.system(size:11)).foregroundStyle(muted).padding(.top,6)
            map.padding(.top,14)
            HStack {
                Text("−3%").foregroundStyle(muted)
                ForEach(-4...4,id:\.self) { band in
                    HeatmapPalette.color(Double(band)*0.75,dark:dark).frame(width:13,height:8)
                        .clipShape(RoundedRectangle(cornerRadius:2))
                }
                Text("+3%").foregroundStyle(muted)
                Spacer()
                Text("浪理财Lite").foregroundStyle(muted)
            }.font(.system(size:11)).padding(.top,12)
        }.padding(20).frame(width:540,height:960,alignment:.topLeading)
            .foregroundStyle(fg).background(paper)
    }
    private var map:some View {
        GeometryReader { geo in
            let bounds=CGRect(origin:.zero,size:geo.size)
            let groups=Dictionary(grouping:rows,by:{$0.group ?? ""})
            ZStack(alignment:.topLeading) {
                if groups.count==1, groups[""] != nil {
                    stockTiles(rows,in:bounds)
                } else {
                    let sections=groups.map { code,values in
                        (CatalogStock(id:code,name:groupTitles[code] ?? code,group:code),values.reduce(0.0) {$0+$1.weight})
                    }
                    ForEach(tileLayout(sections,in:bounds),id:\.stock.id) { box in
                        let members=groups[box.stock.id] ?? []
                        if precise {
                            let h=min(29,box.rect.height*0.27)
                            Text(box.stock.name).font(.system(size:11,weight:.bold)).lineLimit(1)
                                .frame(width:max(0,box.rect.width-1),height:max(0,h-1),alignment:.leading)
                                .padding(.leading,3)
                                .background(HeatmapPalette.color(average(members),dark:dark))
                                .position(x:box.rect.midX,y:box.rect.minY+h/2)
                            stockTiles(members,in:CGRect(x:box.rect.minX,y:box.rect.minY+h,width:box.rect.width,height:max(0,box.rect.height-h)))
                        } else {
                            Text(box.stock.name).font(.system(size:13,weight:.bold)).lineLimit(2)
                                .frame(width:max(0,box.rect.width-1),height:max(0,box.rect.height-1))
                                .background(HeatmapPalette.color(average(members),dark:dark))
                                .position(x:box.rect.midX,y:box.rect.midY)
                        }
                    }
                }
            }.foregroundStyle(.white).clipped()
        }.frame(height:770)
    }
    private func stockTiles(_ items:[HeatmapShareItem],in bounds:CGRect) -> some View {
        let lookup=Dictionary(uniqueKeysWithValues:items.map {($0.id,$0)})
        return ZStack(alignment:.topLeading) {
            ForEach(tileLayout(items.map {($0.stock,$0.weight)},in:bounds),id:\.stock.id) { tile in
                if let item=lookup[tile.stock.id] {
                    HeatmapTileLabel(stock:item.stock,value:item.change,width:tile.rect.width,height:tile.rect.height,group:false)
                        .frame(width:max(0,tile.rect.width-1),height:max(0,tile.rect.height-1))
                        .background(HeatmapPalette.color(item.change,dark:dark))
                        .position(x:tile.rect.midX,y:tile.rect.midY)
                }
            }
        }
    }
    private var stamp:String {
        let f=DateFormatter(); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}
