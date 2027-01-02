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
enum StockPriceFormat {
    static func number(_ value:Double) -> String {
        guard value.isFinite else { return "—" }
        let text=String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),value)
        return text.hasSuffix("0") ? String(text.dropLast()) : text
    }
}

struct StockRangePicker:View {
    @Binding var selection:String
    let currency:Currency
    @State private var showingMore=false
    private var options:[FinancialRange] { FinancialRange.stockOptions(currency) }
    private func title(_ range:FinancialRange) -> String {
        range == .day ? "分时" : range == .fiveDays ? "五日" : range.rawValue
    }
    var body:some View {
      VStack(alignment:.trailing,spacing:4) {
        GeometryReader { geo in
            let more=Array(options.dropFirst(5))
            let unit=max(1,(geo.size.width-6)/(more.isEmpty ? 5 : 6.24))
            HStack(spacing:0) {
                ForEach(Array(options.prefix(5)),id:\.self) { range in
                    let name=title(range)
                    Button { selection=name } label: {
                        Text(name).font(.system(size:12.2,weight:.semibold))
                            .foregroundStyle(selection==name ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
                            .frame(width:unit,height:36)
                            .background(selection==name ? Ink.adaptive(0xe8ecf2,0x1a1e24) : .clear,in:RoundedRectangle(cornerRadius:11))
                    }.buttonStyle(.plain)
                }
                if !more.isEmpty {
                    let active=more.contains { title($0)==selection }
                    Button { showingMore.toggle() } label: {
                        HStack(spacing:2) {
                            Text(active ? selection : "更多").font(.system(size:12,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            Image(systemName:"chevron.down").font(.system(size:8,weight:.semibold))
                        }.foregroundStyle(active ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
                            .frame(width:unit*1.24,height:36)
                            .background(active ? Ink.adaptive(0xe8ecf2,0x1a1e24) : .clear,in:RoundedRectangle(cornerRadius:11))
                    }.buttonStyle(.plain)
                }
            }.padding(3).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
        }.frame(height:42)
        if showingMore {
            ScrollView {
                AndroidChoiceList(options:Array(options.dropFirst(5)).map { title($0) },
                                  selection:selection,title:{$0}) { name in
                    selection=name; showingMore=false
                }
            }.frame(maxWidth:200)
                .frame(height:min(210,CGFloat(max(1,options.count-5))*48))
                .padding(6).background(Ink.card,in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.stroke,lineWidth:1))
        }
      }
    }
}
struct SymbolDetail: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage("shareAmounts") private var shareAmounts=false
    @Environment(\.windowDismiss) var dismiss
    let symbol:String
    var openHeatmap:(()->Void)?=nil
    var onClose:(()->Void)?=nil
    var panelHeight:CGFloat?=nil
    @State private var interval="分时"
    @State private var bars:[TrendBar]=[]
    @State private var loading=false
    @State private var chartRetry=0
    @State private var chartRefreshFailed=false
    @State private var quoteLoading=false
    @State private var fundamentals:HeatmapFundamentals?
    @State private var fetched:Quote?
    @State private var extended:ExtendedMark?
    @State private var weekend:WeekendQuote?
    @State private var trade=false
    @State private var news=false
    @State private var depth=5
    private var currency:Currency { currencyForSymbol(symbol) }
    private var regular:Quote? {
        [fetched,fundamentals?.quote,store.data.quotes[symbol]].compactMap {$0}
            .max {$0.sourceTime<$1.sourceTime}
    }
    private var extendedEnabled:Bool { store.advanced && !store.isRowRegular(symbol) && currency == .usd }
    private var activeMark:ExtendedMark? {
        guard extendedEnabled else { return nil }
        let now=Date()
        if let mark=store.valuationMark(symbol,now:now) { return mark }
        guard let mark=extended, mark.phase==ExchangeCalendar.phase(now) else { return nil }
        let observed=mark.snapshot ? mark.quote.fetchedAt : mark.quote.sourceTime
        guard (0...900).contains(now.timeIntervalSince(observed)) else { return nil }
        return mark
    }
    private var activeWeekendQuote:Quote? {
        guard extendedEnabled, activeMark == nil, let regular else { return nil }
        let now=Date()
        guard let context=WeekendMarket.context(now:now) else { return nil }
        let standard=store.weekendValuationQuote(symbol,now:now) ?? WeekendMarket.valuationQuote(
            regular:regular,live:weekend,archive:store.data.extendedArchive?[symbol] ?? [:],now:now)
        let live=WeekendMarket.liveMark(store.weekendQuotes[symbol],now:now,context:context) ??
            WeekendMarket.liveMark(weekend,now:now,context:context)
        guard standard != nil || live != nil else { return nil }
        return RowQuotePresentation.select(regular:regular,standard:standard,activeExtended:false,
            regularOnly:false,live:live,context:context,now:now)
    }
    private var quote:Quote? {
        DetailQuotePresentation.select(regular:[regular],selected:activeWeekendQuote ?? activeMark?.quote)
    }
    private var position:Position? { store.state.holdings.first {$0.symbol==symbol} }
    private var name:String { SecuritySearch.resolvedName(symbol,position:position?.name ?? "",quote:quote?.name) }
    private var delta:Decimal? {
        guard let q=quote, let previous=q.previousClose, previous>0 else { return nil }
        return q.price-previous
    }
    private var session:String {
        if let quote=activeWeekendQuote { return SessionBadgeKind.weekendQuote(quote,now:Date()).rawValue }
        guard let mark=activeMark else { return "盘中" }
        return mark.source.contains("继承估值") ? mark.source :
            ([.pre:"盘前",.post:"盘后",.night:"夜盘",.regular:"盘中",.closed:"休市"][mark.phase] ?? "盘中")
    }
    private var source:String {
        guard let q=quote else { return quoteLoading ? "正在查询" : "暂无报价" }
        return DetailQuotePresentation.stamp(quote:q,mark:activeMark,weekend:activeWeekendQuote != nil)
    }
    private func shortStamp(_ date:Date) -> String {
        let f=DateFormatter(); f.locale=Locale(identifier:"zh_CN"); f.dateFormat="MM-dd HH:mm"
        return f.string(from:date)
    }
    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            if panelHeight != nil {
                Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                    .frame(maxWidth:.infinity).padding(.top,12).padding(.bottom,2)
            }
            HStack {
                Text("标的速览").font(.system(size:20,weight:.bold))
                Spacer()
                if panelHeight == nil { AndroidCloseButton(action:close) }
            }.padding(16)
            if panelHeight == nil { Divider() }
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
                                ReturnArtwork(title:name,rate:(pnl>0 ? "+" : "")+percent(pnl,p.cost),symbol:symbol,
                                    amount:shareAmounts ? money(pnl,p.currency,signed:true) : nil,
                                    cost:shareAmounts ? money(p.average,p.currency) : nil,
                                    price:shareAmounts ? quoteMoney(q.price,p.currency) : nil,
                                    rateTitle:store.state.heldDays(p).map {"已持仓 \($0) 天"} ?? "",
                                    amountLabel:"未实现盈亏",dark:scheme == .dark,sample:store.preview,
                                    footerLabel:"MyHoldings Watchlist",sessionLabel:store.compactSession(symbol,regularOnly:store.isRowRegular(symbol))?.rawValue)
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
                            if extendedEnabled {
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
                    StockRangePicker(selection:$interval,currency:currency)
                    if bars.isEmpty {
                        ZStack {
                            RoundedRectangle(cornerRadius:14).fill(Ink.pill)
                            if loading { ProgressView() } else {
                                Button("暂无走势 · 点击重试") { chartRetry += 1 }
                                    .buttonStyle(.plain).foregroundStyle(Ink.muted)
                            }
                        }.frame(height:135)
                    } else {
                        StockPriceChart(bars:bars,interval:interval,cost:position.map {NSDecimalNumber(decimal:$0.average).doubleValue},
                                        baseline:chartBaseline,currency:currency)
                            .id(interval)
                        if chartRefreshFailed {
                            Text("更新失败 · 保留上次走势").font(.caption).foregroundStyle(Ink.muted)
                        }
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
                        if let openHeatmap { action("热力图") { close(); openHeatmap() } }
                    }
                    Text("市场："+SecuritySearch.market(symbol)+" · 数据可能存在延迟").font(.caption).foregroundStyle(Ink.muted)
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:panelHeight)
            if panelHeight != nil {
                AndroidCloseButton(action:close)
                    .buttonStyle(.plain).font(.system(size:14.1,weight:.bold))
                    .frame(maxWidth:.infinity,minHeight:47)
                    .controlSurface(radius:15,pill:true)
                    .padding(.horizontal,19).padding(.top,10).padding(.bottom,17)
            }
        }.frame(width:panelHeight == nil ? 490 : nil,height:panelHeight == nil ? 640 : nil)
        .allowsHitTesting(!trade)
        .accessibilityHidden(trade)
        .overlay {
            if trade {
                GeometryReader { geo in
                    EntryPanel(close:{ trade=false }) {
                        EntryEditor(initialSymbol:symbol,maxBodyHeight:geo.size.height*0.56,onCancel:{ trade=false })
                            .environmentObject(store)
                    }
                }
            }
        }
        .windowSheet(isPresented:$news,width:500,height:560) { SymbolNewsPage(symbol:symbol).environmentObject(store) }
        .task(id:"\(symbol)|\(extendedEnabled)|\(store.autoRefresh)") {
            guard !store.preview else { return }
            while !Task.isCancelled {
                quoteLoading=true
                let f=await HeatmapFundamentals.fetch(symbol)
                if !Task.isCancelled, let f { fundamentals=f; fetched=f.quote }
                if f==nil, let q=try? await MarketService.quotes([symbol]), !Task.isCancelled { fetched=q[symbol] }
                if let regular, extendedEnabled {
                    let phase=ExchangeCalendar.phase(Date())
                    if phase != .regular && phase != .closed {
                        let mark=await MarketService.extended(symbol,regular:regular,now:Date())
                        if !Task.isCancelled { extended=mark }
                    } else { extended=nil }
                    if ExchangeCalendar.weekendWindow(Date()) != nil {
                        let values=await WeekendMarket.fetch([symbol:regular.price],now:Date())
                        if !Task.isCancelled { weekend=values[symbol] }
                    } else { weekend=nil }
                } else { extended=nil; weekend=nil }
                quoteLoading=false
                if !store.autoRefresh { break }
                try? await Task.sleep(for:.seconds(30))
            }
        }
        .task(id:"\(interval)|\(chartRetry)|\(store.autoRefresh)") {
            if store.preview {
                if let q=quote {
                    let price=NSDecimalNumber(decimal:q.price).doubleValue
                    let change=q.previousClose.map {price-NSDecimalNumber(decimal:$0).doubleValue}
                    let range=interval=="分时" ? "全天" : interval=="五日" ? "5日" : interval
                    bars=PortfolioHistory.preview(totalUSD:price,range:range,change:change)
                }
                loading=false
                return
            }
            loading=true; bars=[]; chartRefreshFailed=false
            while !Task.isCancelled {
                var result:[TrendBar]
                if let period=FinancialRange(interval).historyKey { result=await PortfolioHistory.candles(symbol,period:period) }
                else {
                    result=await PortfolioHistory.minutes(symbol,five:interval=="五日")
                    if let last=result.last {
                        if interval=="5分钟" { result=result.filter {$0.date>=last.date.addingTimeInterval(-300)} }
                        if interval=="1小时" { result=result.filter {$0.date>=last.date.addingTimeInterval(-3600)} }
                    }
                }
                guard !Task.isCancelled else { return }
                let usable=FinancialRange(interval).candle ? !result.isEmpty : result.count>=2
                chartRefreshFailed = !usable
                if usable { bars=result }
                loading=false
                if !store.autoRefresh { break }
                do { try await Task.sleep(for:.seconds(46)) } catch { return }
            }
        }
    }
    private var chartBaseline:Double? {
        guard interval=="分时", let quote=regular, let last=bars.last,
              ExchangeCalendar.calendar(currency).isDate(quote.sourceTime,inSameDayAs:last.date),
              let previous=quote.previousClose else { return nil }
        let value=NSDecimalNumber(decimal:previous).doubleValue
        return value.isFinite && value>0 ? value : nil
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
    var currency:Currency = .usd
    @State private var selected:TrendBar?
    private func caption(_ bar:TrendBar,range:FinancialRange) -> String {
        let pattern=range.candle && range.minuteKey==nil ? "yyyy-MM-dd" : "MM-dd HH:mm"
        let date=FinancialDateLabels.shared.string(bar.date,
            zone:ExchangeCalendar.calendar(currency).timeZone,pattern:pattern)
        if selected != nil && range.candle {
            let o=StockPriceFormat.number(bar.open), h=StockPriceFormat.number(bar.high)
            let l=StockPriceFormat.number(bar.low), c=StockPriceFormat.number(bar.close)
            return "\(date)  开\(o)  高\(h)  低\(l)  收\(c)"
        }
        let price=StockPriceFormat.number(bar.close)
        if selected != nil { return "\(date)    \(price)" }
        if range.candle { return "\(bar.source ?? "腾讯行情")    \(date)    收 \(price)" }
        let market=currency == .usd ? "美东" : currency == .hkd ? "香港" : "上海"
        return "\(market)  \(date)    \(price)"
    }
    var body:some View {
        let range=FinancialRange(interval)
        let bar=selected ?? bars.last
        VStack(alignment:.leading,spacing:0) {
            if let bar {
                Text(caption(bar,range:range)).font(.system(size:10.5)).foregroundStyle(Ink.muted)
                    .lineLimit(1).minimumScaleFactor(0.75).frame(height:25,alignment:.leading)
            }
            FinancialChart(bars:bars,range:range,markets:[currency],
                           cost:cost,baseline:baseline,stock:true,selected:$selected)
                .frame(height:135)
        }
    }
}

struct SymbolNewsPage:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.windowDismiss) private var dismiss
    let symbol:String
    @State private var items:[NewsItem]=[]
    @State private var loading=true
    @State private var reader:NewsItem?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(symbol+" · 相关资讯").font(.title2.bold())
                Spacer()
                AndroidCloseButton { dismiss() }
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
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
            .windowSheet(item:$reader,width:700,height:760) { NewsReader(item:$0).environmentObject(store) }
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
