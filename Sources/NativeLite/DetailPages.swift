import SwiftUI
import Charts
import Security

struct PriceBar: Identifiable {
    var date: Date
    var close: Double
    var id: Date { date }
}
extension MarketService {
    static func history(_ symbol: String, interval: String) async throws -> [PriceBar] {
        await PortfolioHistory.candles(symbol,period:interval).map { PriceBar(date:$0.date,close:$0.close) }
    }
}
struct SymbolDetail: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage("shareAmounts") private var shareAmounts=false
    @Environment(\.dismiss) var dismiss
    let symbol:String
    var openHeatmap:(()->Void)?=nil
    @State private var interval="分时"
    @State private var bars:[TrendBar]=[]
    @State private var selected:TrendBar?
    @State private var loading=false
    @State private var quoteLoading=false
    @State private var fundamentals:HeatmapFundamentals?
    @State private var fetched:Quote?
    @State private var extended:ExtendedMark?
    @State private var weekend:WeekendQuote?
    @State private var trade=false
    @State private var news=false
    @State private var depth=5
    private let intervals=["分时","五日","日K","周K","月K","5分钟","1小时"]
    private var currency:Currency { currencyForSymbol(symbol) }
    private var regular:Quote? {
        [fetched,fundamentals?.quote,store.data.quotes[symbol]].compactMap {$0}
            .max {$0.sourceTime<$1.sourceTime}
    }
    private var activeWeekend:WeekendQuote? { weekend ?? store.weekendQuotes[symbol] }
    private var activeMark:ExtendedMark? { extended ?? store.valuationMarks[symbol] }
    private var quote:Quote? {
        if store.advanced, let weekend=activeWeekend, ExchangeCalendar.weekendWindow(Date()) != nil, var q=regular {
            q.previousClose=q.price; q.price=weekend.price; q.sourceTime=weekend.time; q.vendor=weekend.source
            return q
        }
        if store.advanced, let mark=activeMark, mark.phase==ExchangeCalendar.phase(Date()) { return mark.quote }
        return regular
    }
    private var position:Position? { store.state.holdings.first {$0.symbol==symbol} }
    private var name:String { quote?.name ?? position?.name ?? SecuritySearch.aliases[symbol]?.first ?? symbol }
    private var delta:Decimal? {
        guard let q=quote, let previous=q.previousClose, previous>0 else { return nil }
        return q.price-previous
    }
    private var session:String {
        if !store.advanced || currency != .usd { return "盘中" }
        switch ExchangeCalendar.phase(Date()) {
        case .pre: return "盘前"
        case .post: return "盘后"
        case .night: return "夜盘"
        case .regular: return "盘中"
        case .closed: return ExchangeCalendar.weekendWindow(Date()) == nil ? "休市" : "周末"
        }
    }
    private var source:String {
        if let weekend=activeWeekend, store.advanced, ExchangeCalendar.weekendWindow(Date()) != nil {
            return weekend.source+" · "+weekend.time.formatted(date:.abbreviated,time:.shortened)
        }
        if let extended=activeMark, store.advanced, extended.phase==ExchangeCalendar.phase(Date()) {
            return extended.source+(extended.snapshot ? " · 快照" : " · "+extended.quote.sourceTime.formatted(date:.abbreviated,time:.shortened))
        }
        guard let q=quote else { return quoteLoading ? "正在查询" : "暂无报价" }
        return q.displaySource+" · "+shortStamp(q.sourceTime)
    }
    private func shortStamp(_ date:Date) -> String {
        let f=DateFormatter(); f.locale=Locale(identifier:"zh_CN"); f.dateFormat="MM-dd HH:mm"
        return f.string(from:date)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text("标的速览").font(.title2.bold())
                Spacer()
                Button("关闭") { dismiss() }
            }.padding(16)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    HStack(spacing:12) {
                        StockBadge(symbol:symbol,size:52)
                        VStack(alignment:.leading,spacing:3) {
                            Text(name).font(.system(size:18,weight:.bold))
                            Text(symbol).font(.caption).foregroundStyle(Ink.muted)
                        }
                        Spacer()
                        if let p=position, let q=quote, p.cost>0 {
                            let pnl=p.shares*q.price-p.cost
                            CopyImageButton {
                                ReturnArtwork(title:name,rate:percent(pnl,p.cost),symbol:symbol,
                                    amount:shareAmounts ? money(pnl,p.currency,signed:true) : nil,
                                    cost:shareAmounts ? money(p.average,p.currency) : nil,
                                    price:shareAmounts ? money(q.price,p.currency) : nil,
                                    rateTitle:"未实现收益率",amountLabel:"未实现盈亏",dark:scheme == .dark,sample:store.preview)
                            }
                        }
                        Button { store.toggleWatch(symbol); Task { await store.refresh() } } label: {
                            Image(systemName:store.data.watchlist.contains(symbol) ? "star.fill" : "star")
                        }.buttonStyle(.plain).help("加入或移除自选")
                    }
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Text("最新价").font(.caption).foregroundStyle(Ink.muted)
                            Spacer()
                            if store.advanced && currency == .usd {
                                Text(session).font(.caption.weight(.semibold)).padding(6).background(Ink.pill,in:Capsule())
                            }
                        }
                        HStack(alignment:.firstTextBaseline) {
                            Text(quote.map {money($0.price,currency)} ?? "—").font(.system(size:29,weight:.bold))
                                .foregroundStyle(delta.map(Ink.movement) ?? Ink.text)
                            Spacer()
                            if let d=delta, let base=quote?.previousClose {
                                Text((d>0 ? "+" : "")+percent(d,base)).font(.system(size:16,weight:.bold)).foregroundStyle(Ink.movement(d))
                            }
                        }
                        Text(source).font(.caption).foregroundStyle(Ink.muted)
                    }.padding(15).surface(radius:16)
                    ScrollView(.horizontal,showsIndicators:false) {
                        SegmentBar(options:intervals,selection:$interval,label:{$0})
                    }
                    if bars.isEmpty {
                        ZStack {
                            RoundedRectangle(cornerRadius:14).fill(Ink.pill)
                            if loading { ProgressView() } else { Text("暂无走势").foregroundStyle(Ink.muted) }
                        }.frame(height:210)
                    } else {
                        StockPriceChart(bars:bars,interval:interval,cost:position.map {NSDecimalNumber(decimal:$0.average).doubleValue},
                                        baseline:regular?.previousClose.map {NSDecimalNumber(decimal:$0).doubleValue},selected:$selected)
                    }
                    if let p=position {
                        HStack {
                            Text("已持仓 "+decimalText(p.shares)+" 股").font(.system(size:13,weight:.semibold))
                            Spacer()
                            Text("均价 "+money(p.average,p.currency)).font(.caption).foregroundStyle(Ink.muted)
                        }.padding(12).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
                    }
                    if let f=fundamentals {
                        HStack {
                            quoteMetric("今开",f.open.map {money($0,currency)} ?? "—")
                            quoteMetric("最高",f.high.map {money($0,currency)} ?? "—")
                            quoteMetric("最低",f.low.map {money($0,currency)} ?? "—")
                        }
                        HStack {
                            quoteMetric("昨收",regular?.previousClose.map {money($0,currency)} ?? "—")
                            quoteMetric("成交量",f.volume.map {String(format:"%.0f",$0)} ?? "—")
                        }
                        if !f.bids.isEmpty || !f.asks.isEmpty {
                            HStack {
                                Text("买卖盘口").font(.headline)
                                Spacer()
                                SegmentBar(options:[1,3,5],selection:$depth,label:{"\($0)档"},compact:true)
                            }
                            ForEach(Array(f.asks.prefix(depth).enumerated().reversed()),id:\.offset) { i,level in book("卖",i,level) }
                            Divider()
                            ForEach(Array(f.bids.prefix(depth).enumerated()),id:\.offset) { i,level in book("买",i,level) }
                        }
                    }
                    HStack(spacing:8) {
                        action("记录交易") { trade=true }
                        action("相关资讯") { news=true }
                        if let openHeatmap { action("热力图") { dismiss(); openHeatmap() } }
                    }
                    Text("市场："+SecuritySearch.market(symbol)+" · 数据可能存在延迟").font(.caption).foregroundStyle(Ink.muted)
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.frame(width:490,height:640)
        .allowsHitTesting(!trade)
        .accessibilityHidden(trade)
        .overlay {
            if trade {
                GeometryReader { geo in
                    EntryPanel(close:{ trade=false }) {
                        EntryEditor(initialSymbol:symbol,maxBodyHeight:geo.size.height*0.50,onCancel:{ trade=false })
                            .environmentObject(store)
                    }
                }
            }
        }
        .sheet(isPresented:$news) { SymbolNewsPage(symbol:symbol).environmentObject(store) }
        .task(id:symbol) {
            guard !store.preview else { return }
            while !Task.isCancelled {
                quoteLoading=true
                let f=await HeatmapFundamentals.fetch(symbol)
                if !Task.isCancelled, let f { fundamentals=f; fetched=f.quote }
                if f==nil, let q=try? await MarketService.quotes([symbol]), !Task.isCancelled { fetched=q[symbol] }
                if let regular, store.advanced, currency == .usd {
                    let phase=ExchangeCalendar.phase(Date())
                    if phase != .regular && phase != .closed {
                        let mark=await MarketService.extended(symbol,regular:regular,now:Date())
                        if !Task.isCancelled { extended=mark }
                    } else { extended=nil }
                    if ExchangeCalendar.weekendWindow(Date()) != nil {
                        let values=await WeekendMarket.fetch([symbol:regular.price],now:Date())
                        if !Task.isCancelled { weekend=values[symbol] }
                    } else { weekend=nil }
                }
                quoteLoading=false
                if !store.autoRefresh { break }
                try? await Task.sleep(for:.seconds(30))
            }
        }
        .task(id:interval) {
            guard !store.preview else { return }
            loading=true; bars=[]; selected=nil
            let periods=["日K":"day","周K":"week","月K":"month"]
            var result:[TrendBar]
            if let period=periods[interval] { result=await PortfolioHistory.candles(symbol,period:period) }
            else {
                result=await PortfolioHistory.minutes(symbol,five:interval=="五日")
                if let last=result.last {
                    if interval=="5分钟" { result=result.filter {$0.date>=last.date.addingTimeInterval(-300)} }
                    if interval=="1小时" { result=result.filter {$0.date>=last.date.addingTimeInterval(-3600)} }
                }
            }
            if !Task.isCancelled { bars=result; loading=false }
        }
    }
    private func quoteMetric(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(title).font(.caption).foregroundStyle(Ink.muted)
            Text(value).font(.system(size:14,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func book(_ side:String,_ index:Int,_ level:HeatmapBookLevel) -> some View {
        HStack {
            Text(side+" \(index+1)").foregroundStyle(Ink.muted)
            Text(money(level.price,currency)).foregroundStyle(regular?.previousClose.map {Ink.movement(level.price-$0)} ?? Ink.text)
            Spacer()
            Text(String(format:"%.0f",level.volume)).foregroundStyle(Ink.muted)
        }.font(.caption.monospacedDigit())
    }
    private func action(_ title:String,run:@escaping ()->Void) -> some View {
        Button(action:run) { Text(title).font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity,minHeight:38)
            .background(Ink.pill,in:RoundedRectangle(cornerRadius:11)) }.buttonStyle(.plain)
    }
}

struct StockPriceChart:View {
    let bars:[TrendBar]
    let interval:String
    let cost:Double?
    var baseline:Double?=nil
    @Binding var selected:TrendBar?
    private var tint:Color { (bars.last?.close ?? 0)>=(baseline ?? bars.first?.open ?? 0) ? Ink.up : Ink.down }
    var body:some View {
        Chart {
            ForEach(bars) { b in
                if ["日K","周K","月K"].contains(interval) {
                    RuleMark(x:.value("时间",b.date),yStart:.value("低",b.low),yEnd:.value("高",b.high))
                        .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                    BarMark(x:.value("时间",b.date),yStart:.value("开",min(b.open,b.close)),yEnd:.value("收",max(b.open,b.close)),width:5)
                        .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                } else {
                    LineMark(x:.value("时间",b.date),y:.value("价格",b.close)).foregroundStyle(tint)
                }
            }
            if let cost, cost>0, let low=bars.map(\.low).min(), let high=bars.map(\.high).max(), cost>=low && cost<=high {
                RuleMark(y:.value("成本",cost)).foregroundStyle(Ink.muted).lineStyle(StrokeStyle(lineWidth:1,dash:[4,4]))
            }
            if let selected {
                RuleMark(x:.value("时间",selected.date)).foregroundStyle(Ink.muted)
                PointMark(x:.value("时间",selected.date),y:.value("价格",selected.close)).foregroundStyle(Ink.text)
            }
        }
        .chartYScale(domain:.automatic(includesZero:false))
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let anchor=proxy.plotFrame {
                    let frame=geo[anchor]
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let point): select(point,frame:frame,proxy:proxy)
                            case .ended: selected=nil
                            }
                        }
                        .gesture(DragGesture(minimumDistance:0).onChanged {select($0.location,frame:frame,proxy:proxy)}
                            .onEnded {_ in selected=nil})
                }
            }
        }
        .overlay(alignment:.topLeading) {
            if let selected {
                Text(selected.date.formatted(date:.omitted,time:.shortened)+" · "+String(format:"%.2f",selected.close))
                    .font(.caption2).padding(5).background(.regularMaterial,in:Capsule()).allowsHitTesting(false)
            }
        }.frame(height:210)
    }
    private func select(_ point:CGPoint,frame:CGRect,proxy:ChartProxy) {
        guard frame.contains(point), let date:Date=proxy.value(atX:point.x-frame.minX) else { return }
        selected=PortfolioHistory.nearest(bars,to:date)
    }
}

struct SymbolNewsPage:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.dismiss) private var dismiss
    let symbol:String
    @State private var items:[NewsItem]=[]
    @State private var loading=true
    @State private var reader:NewsItem?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(symbol+" · 相关资讯").font(.title2.bold())
                Spacer()
                Button("关闭") { dismiss() }
            }
            if loading { ProgressView().controlSize(.small) }
            else if items.isEmpty { Text("暂无相关资讯").foregroundStyle(Ink.muted) }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(items) { item in
                        Button { reader=item } label: {
                            VStack(alignment:.leading,spacing:6) {
                                Text(item.title).font(.system(size:16,weight:.semibold))
                                Text(item.source+" · "+NewsEditionClock.time(item.date)).font(.caption).foregroundStyle(Ink.muted)
                            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
            }
        }.padding(20).frame(width:480,height:500)
            .sheet(item:$reader) { NewsReader(item:$0).environmentObject(store) }
            .task {
                let fresh=(try? await MarketService.news(symbols:[symbol])) ?? []
                let matcher=NewsMatcher(words:[symbol]+(SecuritySearch.aliases[symbol] ?? []))
                items=NewsArchive.merge(fresh,store.news.filter {$0.symbol==symbol || matcher.matches($0.title)})
                loading=false
            }
    }
}

enum KeyVault {
    static let service = "com.longwishine.langlicai.lite.native.deepseek"
    static func read() -> String? {
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecReturnData as String:true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func delete() throws {
        let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service]
        let status=SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
    }
    static func save(_ key: String) throws {
        let base: [String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service]
        let data = Data(key.utf8)
        let status = SecItemUpdate(base as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status == errSecItemNotFound {
            let result = SecItemAdd(base.merging([kSecValueData as String:data]) { _,new in new } as CFDictionary,nil)
            guard result == errSecSuccess else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(result)) }
        } else if status != errSecSuccess { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
    }
}
