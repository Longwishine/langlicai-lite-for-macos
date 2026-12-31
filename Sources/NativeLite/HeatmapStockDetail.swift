import SwiftUI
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

struct HeatmapStockDetail:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.dismiss) private var dismiss
    let stock:CatalogStock
    let period:String
    let quote:Quote?
    let change:Double?
    let area:Double
    @State private var fundamentals:HeatmapFundamentals?
    @State private var interval="分时"
    @State private var bars:[TrendBar]=[]
    @State private var chartLoading=false
    @State private var depth=5
    @State private var movement:HeatmapMovement.Reading?
    @State private var translated:[String]=[]
    @State private var movementStatus="正在查询 Finviz…"
    @State private var report=false
    @State private var refreshID=0
    private let intervals=["分时","五日","日K","周K","月K","5分钟","1小时"]
    private var current:Quote? {
        guard let live=fundamentals?.quote else { return quote }
        if let quote, quote.sourceTime>live.sourceTime { return quote }
        return live
    }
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
        n.map { NSDecimalNumber(decimal:$0).stringValue } ?? "—"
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
    private var stampText:String? {
        guard let q=current else { return nil }
        let sources=Set(["TradingView","BOATS","百度股市通","腾讯自选股","东方财富快照","Trade.xyz 标记价","Binance TradFi 标记价","Polymarket 标记价"])
        let source=q.vendor.flatMap { sources.contains($0) ? $0 : nil } ?? "腾讯行情"
        guard q.sourceTime > .distantPast.addingTimeInterval(86400) else { return source }
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="MM-dd HH:mm"
        let labels:[ExchangeCalendar.Phase:String]=[.regular:"盘中",.pre:"盘前",.post:"盘后",.night:"夜盘",.closed:"休市"]
        let label=currency == .usd ? labels[ExchangeCalendar.phase(q.sourceTime)] ?? "" : ""
        return [label,source,f.string(from:q.sourceTime)].filter {!$0.isEmpty}.joined(separator:" · ")
    }
    @ViewBuilder private var quoteStamp:some View {
        if let stampText { Text(stampText).font(.system(size:11)).foregroundStyle(Ink.muted) }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Text(stock.name+" · "+stock.id).font(.system(size:22,weight:.bold))
                    HStack(spacing:10) {
                        StockBadge(symbol:stock.id,size:42)
                        Text(price(current?.price)).font(.system(size:26,weight:.bold)).foregroundStyle(Ink.text)
                        Spacer()
                        Button { store.toggleWatch(stock.id) } label: {
                            Label(store.data.watchlist.contains(stock.id) ? "已自选" : "加自选",
                                  systemImage:store.data.watchlist.contains(stock.id) ? "star.fill" : "star")
                                .font(.system(size:13,weight:.semibold)).padding(10)
                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
                        }.buttonStyle(.plain)
                    }
                    quoteStamp
                    HStack {
                        metric(period=="1D" ? "今日涨跌" : period,shownChange.map {String(format:"%+.2f%%",$0)} ?? "—",color:shownChange.map {$0>=0 ? Ink.up : Ink.down} ?? Ink.muted)
                        metric(period=="1D" ? "涨跌额" : "今日涨跌额",price(priceChange),color:tint)
                        metric(position == nil ? "市值" : "持仓市值",amount(area))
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
                    ScrollView(.horizontal,showsIndicators:false) {
                        SegmentBar(options:intervals,selection:$interval,label:{$0})
                    }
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
                    if let position {
                        HStack {
                            metric("持仓数量",decimalText(position.shares))
                            metric("平均成本",money(position.average,position.currency))
                        }
                    }
                    if let url=URL(string:"https://gu.qq.com/"+(MarketService.code(stock.id) ?? stock.id)) {
                        Link("腾讯行情 ↗",destination:url).font(.caption)
                    }
                }.padding(20)
            }
            Divider()
            Button("关闭") { dismiss() }.frame(maxWidth:.infinity).padding(12)
        }.frame(width:500,height:620)
            .foregroundStyle(Ink.text)
            .sheet(isPresented:$report) { movementSheet }
            .task(id:stock.id+"|\(refreshID)") {
                guard !store.preview else { movementStatus="示例预览"; return }
                while !Task.isCancelled {
                    let fresh=await HeatmapFundamentals.fetch(stock.id)
                    if !Task.isCancelled, let fresh { fundamentals=fresh }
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
    private var chart:some View {
        VStack(alignment:.leading,spacing:6) {
            if let last=bars.last {
                Text(last.date.formatted(date:.abbreviated,time:.shortened)+"  "+String(format:"%.2f",last.close))
                    .font(.caption).foregroundStyle(Ink.muted)
                Chart(bars) { b in
                    if ["日K","周K","月K"].contains(interval) {
                        RuleMark(x:.value("时间",b.date),yStart:.value("低",b.low),yEnd:.value("高",b.high))
                            .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                        BarMark(x:.value("时间",b.date),yStart:.value("开",min(b.open,b.close)),yEnd:.value("收",max(b.open,b.close)))
                            .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                    } else {
                        LineMark(x:.value("时间",b.date),y:.value("价格",b.close)).foregroundStyle(tint)
                    }
                }.chartYScale(domain:.automatic(includesZero:false)).frame(height:180)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius:12).fill(Ink.pill)
                    if chartLoading { ProgressView() } else { Text("暂无走势").font(.caption).foregroundStyle(Ink.muted) }
                }.frame(height:150)
            }
        }.task(id:interval) {
            guard !store.preview else { return }
            chartLoading=true; bars=[]
            let periods=["日K":"day","周K":"week","月K":"month"]
            var result:[TrendBar]
            if let p=periods[interval] { result=await PortfolioHistory.candles(stock.id,period:p) }
            else {
                result=await PortfolioHistory.minutes(stock.id,five:interval=="五日")
                if let last=result.last {
                    if interval=="5分钟" { result=result.filter {$0.date>=last.date.addingTimeInterval(-300)} }
                    if interval=="1小时" { result=result.filter {$0.date>=last.date.addingTimeInterval(-3600)} }
                }
            }
            if !Task.isCancelled { bars=result; chartLoading=false }
        }
    }
    private var movementSheet:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text("异动解读 · "+stock.id).font(.title2.bold()); Spacer(); Button("关闭") { report=false } }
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
        }.padding(20).frame(width:420,height:300)
    }
}
