import SwiftUI
import Combine

enum HeatmapHoldingReturnCaption {
    static func text(opened:Date?,quoted:Date,phase:String,timeZone:TimeZone = .current) -> String {
        func label(_ date:Date) -> String {
            FinancialDateLabels.shared.string(date,zone:timeZone,pattern:"MM-dd HH:mm")
        }
        let end=label(quoted)
        let start=opened.flatMap { $0<=quoted ? label($0) : nil }
        return ["开仓至今","相对持仓成本",phase,(start.map {$0+" 至 "} ?? "")+end]
            .filter {!$0.isEmpty}.joined(separator:" · ")
    }
}
import Charts
import AppKit

struct HeatmapBookLevel {
    let price:Decimal
    let volume:Double
}
struct HeatmapFundamentals {
    let quote:Quote
    let open:Decimal?
    let high:Decimal?
    let low:Decimal?
    let volume:Double?
    let bids:[HeatmapBookLevel]
    let asks:[HeatmapBookLevel]
    static func parse(_ text:String,symbol:String,code:String,now:Date=Date()) -> Self? {
        guard let q=MarketService.parseQuotes(text,requested:[code:symbol],now:now)[symbol] else { return nil }
        for line in text.split(separator:";") {
            let parts=line.split(separator:"\"",omittingEmptySubsequences:false)
            guard parts.count>=2 else { continue }
            let key=String(parts[0]).trimmingCharacters(in:CharacterSet(charactersIn:" =\n\r")).replacingOccurrences(of:"v_",with:"",options:.anchored)
            guard key==code else { continue }
            let f=parts[1].components(separatedBy:"~")
            func number(_ i:Int) -> Double? {
                guard f.indices.contains(i), let n=Double(f[i]), n.isFinite, n>0 else { return nil }
                return n
            }
            func decimal(_ i:Int) -> Decimal? {
                guard f.indices.contains(i), let n=Decimal(string:f[i]), n>0 else { return nil }
                return n
            }
            let currency=currencyForSymbol(symbol)
            let scale=currency == .cny && !symbol.hasPrefix("688") ? 100.0 : 1.0
            func levels(_ start:Int) -> [HeatmapBookLevel] {
                stride(from:start,to:start+10,by:2).compactMap { i in
                    guard let p=decimal(i), let v=number(i+1) else { return nil }
                    return HeatmapBookLevel(price:p,volume:v*scale)
                }
            }
            return Self(quote:q,open:decimal(5),high:decimal(33),low:decimal(34),
                        volume:number(36).map {$0*scale},bids:levels(9),asks:levels(19))
        }
        return nil
    }
    static func fetch(_ symbol:String) async -> Self? {
        guard let code=MarketService.code(symbol),
              let bytes=try? await MarketService.request("https://qt.gtimg.cn/q="+code) else { return nil }
        return parse(MarketService.gbText(bytes),symbol:symbol,code:code)
    }
}

enum HeatmapMovement {
    struct Reading {
        let lines:[String]
        let date:String?
    }
    static func fetch(_ symbol:String) async throws -> Reading? {
        let ticker=symbol.replacingOccurrences(of:".",with:"-")
        guard ticker.range(of:"^[A-Z][A-Z0-9-]{0,11}$",options:.regularExpression) != nil else { return nil }
        var request=URLRequest(url:URL(string:"https://finviz.com/api/stocks-why-moving/"+ticker)!,timeoutInterval:15)
        request.setValue("Mozilla/5.0",forHTTPHeaderField:"User-Agent")
        request.setValue("https://finviz.com/",forHTTPHeaderField:"Referer")
        let (bytes,response)=try await URLSession.shared.data(for:request)
        guard let http=response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode==204 || bytes.isEmpty && http.statusCode==200 { return nil }
        guard http.statusCode==200, bytes.count<1_048_576 else { throw URLError(.badServerResponse) }
        guard let obj=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              (obj["ticker"] as? String)?.uppercased()==ticker else { return nil }
        var lines=[obj["headline"] as? String ?? ""]
        lines += (obj["summary"] as? String ?? "").components(separatedBy:.newlines)
        for item in obj["bulletPointsList"] as? [Any] ?? [] {
            if let s=item as? String { lines.append(s) }
            else if let d=item as? [String:Any], let s=d["text"] as? String { lines.append(s) }
        }
        var seen=Set<String>()
        lines=lines.map {MarketService.cleanHTML($0).trimmingCharacters(in:.whitespacesAndNewlines)}
            .filter {!$0.isEmpty && seen.insert($0).inserted}
        guard !lines.isEmpty else { return nil }
        return Reading(lines:lines,date:obj["dateTime"] as? String)
    }
}

/// Coalesce the book's pre-change notifications, then publish only changes
/// relevant to the open symbol. Other tiles can update without rebuilding its chart.
@MainActor final class HeatmapDetailSelection:ObservableObject {
    struct Snapshot:Equatable {
        let period:String
        let personal:Bool
        let quote:Quote?
        let change:Double?
        let area:Double?
        let disposition:HeatmapQuoteValidity.Disposition?
    }
    @Published private(set) var snapshot:Snapshot
    private let book:HeatmapQuoteBook
    private let symbol:String
    private var subscription:AnyCancellable?
    private var pending=false
    init(book:HeatmapQuoteBook,symbol:String) {
        self.book=book; self.symbol=symbol
        snapshot=Self.read(book,symbol:symbol)
        subscription=book.objectWillChange.sink { [weak self] _ in
            guard let self, !self.pending else { return }
            self.pending=true
            DispatchQueue.main.async { [weak self] in self?.refresh() }
        }
    }
    private static func read(_ book:HeatmapQuoteBook,symbol:String) -> Snapshot {
        Snapshot(period:book.period,personal:book.scope=="持仓",quote:book.quote(for:symbol),
                 change:book.change(for:symbol),area:book.area(for:symbol),disposition:book.smartDisposition(for:symbol))
    }
    private func refresh() {
        pending=false
        let next=Self.read(book,symbol:symbol)
        if next != snapshot { snapshot=next }
    }
}

struct HeatmapStockDetail:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowDismiss) private var windowDismiss
    let stock:CatalogStock
    let book:HeatmapQuoteBook
    @StateObject private var selection:HeatmapDetailSelection
    var close:(()->Void)?=nil
    var panelHeight:CGFloat?=nil
    @State private var fundamentals:HeatmapFundamentals?
    @State private var interval="分时"
    @State private var bars:[TrendBar]=[]
    @State private var chartLoading=false
    @State private var chartFailed=false
    @State private var chartRetry=0
    @State private var depth=5
    @State private var movement:HeatmapMovement.Reading?
    @State private var translated:[String]=[]
    @State private var movementStatus="正在查询 Finviz…"
    @State private var report=false
    @State private var refreshID=0
    init(stock:CatalogStock,book:HeatmapQuoteBook,close:(()->Void)?=nil,panelHeight:CGFloat?=nil) {
        self.stock=stock; self.book=book; self.close=close; self.panelHeight=panelHeight
        _selection=StateObject(wrappedValue:HeatmapDetailSelection(book:book,symbol:stock.id))
    }
    private var period:String { selection.snapshot.period }
    private var personal:Bool { selection.snapshot.personal }
    private var change:Double? { selection.snapshot.change }
    private var area:Double { selection.snapshot.area ?? 0 }
    private var current:Quote? { selection.snapshot.quote }
    private var currency:Currency { currencyForSymbol(stock.id) }
    private var priceChange:Decimal? {
        guard let q=current, let base=q.previousClose else { return nil }
        return q.price-base
    }
    private var tint:Color { priceChange.map(Ink.movement) ?? Ink.muted }
    private var position:Position? { store.state.holdings.first {$0.symbol==stock.id} }
    private func amount(_ n:Double?) -> String {
        guard let n, n.isFinite else { return "—" }
        if n>=1e12 { return String(format:"%.2f万亿",n/1e12) }
        if n>=1e8 { return String(format:"%.2f亿",n/1e8) }
        if n>=1e4 { return String(format:"%.2f万",n/1e4) }
        return String(format:"%.2f",n)
    }
    private func price(_ n:Decimal?) -> String {
        n.map { StockPriceFormat.number(NSDecimalNumber(decimal:$0).doubleValue) } ?? "—"
    }
    private func metric(_ label:String,_ value:String,color:Color=Ink.text) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(label).font(.system(size:12)).foregroundStyle(Ink.muted)
            Text(value).font(.system(size:15,weight:.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var shownChange:Double? {
        guard period=="1D" else { return change }
        guard let delta=priceChange, let base=current?.previousClose, base>0 else { return nil }
        return NSDecimalNumber(decimal:delta/base*100).doubleValue
    }
    private func stampText(now:Date) -> String? {
        guard let q=current else { return nil }
        let sources=Set(["TradingView","BOATS","百度股市通","腾讯自选股","东方财富快照","Trade.xyz 标记价","Binance TradFi 标记价","Polymarket 标记价"])
        let source=q.vendor.flatMap { sources.contains($0) ? $0 : nil } ?? "腾讯行情"
        guard q.sourceTime > .distantPast.addingTimeInterval(86400) else { return source }
        let labels:[ExchangeCalendar.Phase:String]=[.regular:"盘中",.pre:"盘前",.post:"盘后",.night:"夜盘",.closed:"休市"]
        let label:String
        switch book.smartDisposition(for:stock.id,now:now) {
        case .inherited(let name): label=name
        case .live where ExchangeCalendar.weekendWindow(now) != nil: label="休市估值"
        default: label=currency == .usd ? labels[ExchangeCalendar.phase(q.sourceTime)] ?? "" : ""
        }
        let stamp=FinancialDateLabels.shared.string(q.sourceTime,zone:.current,pattern:"MM-dd HH:mm")
        return [label,source,stamp].filter {!$0.isEmpty}.joined(separator:" · ")
    }
    private func holdingReturnPhase(_ quote:Quote,now:Date) -> String {
        if case .inherited(let name)=book.smartDisposition(for:stock.id,now:now) { return name }
        guard currency == .usd else { return "当前报价" }
        let phases:[ExchangeCalendar.Phase:String]=[.regular:"盘中",.pre:"盘前",.post:"盘后",.night:"夜盘",.closed:"休市"]
        return phases[ExchangeCalendar.phase(quote.sourceTime)] ?? "当前报价"
    }
    @ViewBuilder private func holdingReturnStamp(now:Date) -> some View {
        if period=="开仓至今" {
            if let position, let quote=current, position.cost>0 {
                Text(HeatmapHoldingReturnCaption.text(opened:store.state.openedAt[position.id],
                    quoted:quote.sourceTime,phase:holdingReturnPhase(quote,now:now)))
                    .font(.system(size:11)).foregroundStyle(Ink.muted)
            } else {
                Text("暂无区间数据").font(.system(size:11)).foregroundStyle(Ink.muted)
            }
        }
    }
    var body:some View {
        detailContent
    }
    private var quoteStamps:some View {
        TimelineView(.periodic(from:.now,by:15)) { context in
            VStack(alignment:.leading,spacing:12.2) {
                if let stamp=stampText(now:context.date) {
                    Text(stamp).font(.system(size:11)).foregroundStyle(Ink.muted)
                }
                holdingReturnStamp(now:context.date)
            }
        }
    }
    private var detailContent:some View {
        VStack(alignment:.leading,spacing:0) {
            if panelHeight != nil {
                Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                    .frame(maxWidth:.infinity).padding(.top,12).padding(.bottom,2)
                Text(stock.name+" · "+stock.id).font(.system(size:18.75,weight:.bold))
                    .padding(.horizontal,18.75).padding(.top,14.1).padding(.bottom,11.25)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12.2) {
                    if panelHeight == nil { Text(stock.name+" · "+stock.id).font(.system(size:22,weight:.bold)) }
                    HStack(spacing:10) {
                        StockBadge(symbol:stock.id,size:39.4)
                        Text(price(current?.price)).font(.system(size:21.6,weight:.bold)).foregroundStyle(Ink.text)
                        Spacer()
                        Button { store.toggleWatch(stock.id) } label: {
                            Label(store.data.watchlist.contains(stock.id) ? "已自选" : "加自选",
                                  systemImage:store.data.watchlist.contains(stock.id) ? "star.fill" : "star")
                                .font(.system(size:13,weight:.semibold)).frame(width:88,height:40)
                                .foregroundStyle(store.data.watchlist.contains(stock.id) ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
                                .background(store.data.watchlist.contains(stock.id) ? Ink.adaptive(0xe8ecf2,0x1a1e24) : Ink.pill,in:RoundedRectangle(cornerRadius:13))
                        }.buttonStyle(.plain)
                    }
                    if current != nil || period=="开仓至今" { quoteStamps }
                    HStack {
                        metric(period=="1D" ? "今日涨跌" : period,shownChange.map {String(format:"%+.2f%%",$0)} ?? "—",color:shownChange.map {$0>=0 ? Ink.up : Ink.down} ?? Ink.muted)
                        metric(period=="1D" ? "涨跌额" : "今日涨跌额",priceChange.map {($0>0 ? "+" : "")+price($0)} ?? "—",color:tint)
                        metric(personal ? "持仓市值" : "市值",area>0 ? amount(area) : "—")
                    }
                    if currency == .usd {
                        Button { report=true } label: {
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text("异动解读").fontWeight(.semibold); Spacer()
                                    Text("Finviz").foregroundStyle(Ink.muted)
                                    Image(systemName:"chevron.right").font(.caption)
                                }
                                Text(translated.first ?? movement?.lines.first ?? movementStatus)
                                    .font(.system(size:13)).foregroundStyle(Ink.text).lineLimit(3)
                            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                        }.buttonStyle(.plain)
                    }
                    HStack {
                        metric("今开",price(fundamentals?.open))
                        metric("最高",price(fundamentals?.high))
                        metric("最低",price(fundamentals?.low))
                    }
                    HStack {
                        metric("昨收",price(current?.previousClose))
                        metric("成交额",amount(current?.turnover))
                        metric("成交量",amount(fundamentals?.volume))
                    }
                    StockRangePicker(selection:$interval,currency:currency)
                    chart
                    HStack {
                        Text("买卖盘口").font(.system(size:16,weight:.bold))
                        Spacer()
                        SegmentBar(options:[1,3,5],selection:$depth,label:{"\($0)档"},compact:true)
                    }
                    if let data=fundamentals, !data.bids.isEmpty || !data.asks.isEmpty {
                        ForEach(Array(data.asks.prefix(depth).enumerated().reversed()),id:\.offset) { i,l in level("卖",i,l) }
                        Divider()
                        ForEach(Array(data.bids.prefix(depth).enumerated()),id:\.offset) { i,l in level("买",i,l) }
                    } else { Text("暂无盘口数据").font(.caption).foregroundStyle(Ink.muted) }
                    if let url=URL(string:"https://gu.qq.com/"+(MarketService.code(stock.id) ?? stock.id)) {
                        Link("腾讯行情 ↗",destination:url).font(.caption)
                    }
                }.padding(.horizontal,18.75).padding(.vertical,7.5)
            }.frame(height:panelHeight)
            if panelHeight == nil { Divider() }
            Button {
                if let close { close() } else if windowDismiss.isPresented { windowDismiss() } else { dismiss() }
            } label: {
                Text("关闭").font(.system(size:15,weight:.bold)).frame(maxWidth:.infinity,minHeight:47)
                    .controlSurface(radius:15,pill:true)
            }.buttonStyle(.plain).padding(.horizontal,18.75).padding(.top,9.4).padding(.bottom,16.9)
        }.frame(width:panelHeight == nil ? 500 : nil,height:panelHeight == nil ? 620 : nil)
            .foregroundStyle(Ink.text)
            .windowSheet(isPresented:$report) { movementSheet }
            .task(id:stock.id+"|\(refreshID)") {
                guard !store.preview else { movementStatus="示例预览"; return }
                while !Task.isCancelled {
                    let fresh=await HeatmapFundamentals.fetch(stock.id)
                    if !Task.isCancelled, let fresh {
                        fundamentals=fresh
                        book.mergeRegular(fresh.quote)
                    }
                    if !store.autoRefresh { break }
                    try? await Task.sleep(for:.seconds(30))
                }
            }
            .task(id:stock.id) {
                guard !store.preview, currency == .usd else { return }
                do {
                    movement=try await HeatmapMovement.fetch(stock.id)
                    movementStatus=movement == nil ? "Finviz 暂无相关解读" : ""
                    if let movement {
                        var translatedLines:[String]=[]
                        for line in movement.lines {
                            if let value=try? await FinanceTranslation.translate(line) { translatedLines.append(value) }
                        }
                        if !Task.isCancelled { translated=translatedLines }
                    }
                } catch { if !Task.isCancelled { movementStatus="Finviz 暂时无法连接" } }
            }
    }
    private func level(_ side:String,_ i:Int,_ l:HeatmapBookLevel) -> some View {
        HStack {
            Text("\(side) \(i+1)").foregroundStyle(Ink.muted).frame(width:45,alignment:.leading)
            Text(price(l.price)).foregroundStyle(current?.previousClose.map { Ink.movement(l.price-$0) } ?? Ink.text)
            Spacer()
            Text(amount(l.volume)).foregroundStyle(Ink.muted)
        }.font(.system(size:13,weight:.medium))
    }
    private var chartBaseline:Double? {
        guard interval=="分时",let q=current,let last=bars.last,
              ExchangeCalendar.calendar(currency).isDate(q.sourceTime,inSameDayAs:last.date),
              let close=q.previousClose,close>0 else { return nil }
        return NSDecimalNumber(decimal:close).doubleValue
    }
    private var chart:some View {
        VStack(alignment:.leading,spacing:4) {
            if !bars.isEmpty {
                StockPriceChart(bars:bars,interval:interval,
                    cost:position.map {NSDecimalNumber(decimal:$0.average).doubleValue},
                    baseline:chartBaseline,currency:currency).id(interval)
                if chartFailed { Text("更新失败 · 保留上次走势").font(.caption).foregroundStyle(Ink.muted) }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius:12).fill(Ink.pill)
                    if chartLoading { ProgressView().controlSize(.small) }
                    else {
                        Button("暂无走势 · 点击重试") { chartRetry+=1 }
                            .buttonStyle(.plain).foregroundStyle(Ink.muted)
                    }
                }.frame(height:150)
            }
        }
        .task(id:"\(interval)|\(chartRetry)|\(store.autoRefresh)") {
            if store.preview {
                if let q=current {
                    let price=NSDecimalNumber(decimal:q.price).doubleValue
                    let delta=q.previousClose.map {price-NSDecimalNumber(decimal:$0).doubleValue}
                    bars=PortfolioHistory.preview(totalUSD:price,range:interval=="分时" ? "全天" : interval=="五日" ? "5日" : interval,change:delta)
                }
                return
            }
            chartLoading=true; bars=[]; chartFailed=false
            while !Task.isCancelled {
                var result:[TrendBar]
                if let period=FinancialRange(interval).historyKey {
                    result=await PortfolioHistory.candles(stock.id,period:period)
                } else {
                    result=await PortfolioHistory.minutes(stock.id,five:interval=="五日")
                }
                guard !Task.isCancelled else { return }
                let usable=FinancialRange(interval).candle ? !result.isEmpty : result.count>=2
                chartFailed = !usable
                if usable { bars=result }
                chartLoading=false
                if !store.autoRefresh { return }
                do { try await Task.sleep(for:.seconds(46)) } catch { return }
            }
        }
    }
    private var movementSheet:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text("异动解读 · "+stock.id).font(.title2.bold()); Spacer(); AndroidCloseButton { report=false } }
            if let movement {
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        ForEach(translated.isEmpty ? movement.lines : translated,id:\.self) { Text($0) }
                        if let date=movement.date { Text(date).font(.caption).foregroundStyle(Ink.muted) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            } else { Text(movementStatus).foregroundStyle(Ink.muted) }
            HStack {
                if let url=URL(string:"https://finviz.com/stock?t="+stock.id.replacingOccurrences(of:".",with:"-")) { Link("Finviz 原页",destination:url) }
                Spacer()
                Button("刷新") {
                    refreshID+=1
                    Task {
                        movementStatus="正在查询 Finviz…"
                        do { movement=try await HeatmapMovement.fetch(stock.id); movementStatus=movement == nil ? "Finviz 暂无相关解读" : "" }
                        catch { movementStatus="Finviz 暂时无法连接" }
                    }
                }
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
