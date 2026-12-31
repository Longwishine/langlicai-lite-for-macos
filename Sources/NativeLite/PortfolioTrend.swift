import SwiftUI
import Charts

struct TrendBar: Identifiable {
    var date: Date
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var id: Date { date }
}
enum PortfolioTrendSignature {
    static func make(positions:[Position],cash:[Currency:Decimal],fx:FX?,currency:Currency,range:String,preview:Bool) -> String {
        func number(_ value:Decimal) -> String { NSDecimalNumber(decimal:value).stringValue }
        let holdings=positions.sorted {$0.id<$1.id}.map {"\($0.id):\(number($0.shares))"}.joined(separator:"|")
        let balances=Currency.allCases.map {"\($0.rawValue):\(number(cash[$0] ?? 0))"}.joined(separator:"|")
        let rates=fx.map {"\(number($0.cny))|\(number($0.hkd))"} ?? "missing"
        return [range,currency.rawValue,preview ? "preview" : "live",holdings,balances,rates].joined(separator:";")
    }
}
enum PortfolioHistory {
    static func nearest(_ bars:[TrendBar],to date:Date) -> TrendBar? {
        guard !bars.isEmpty else { return nil }
        var low=0, high=bars.count
        while low<high {
            let mid=(low+high)/2
            if bars[mid].date<date { low=mid+1 } else { high=mid }
        }
        if low==0 { return bars[0] }
        if low==bars.count { return bars[bars.count-1] }
        return date.timeIntervalSince(bars[low-1].date)<=bars[low].date.timeIntervalSince(date) ? bars[low-1] : bars[low]
    }
    static func preview(totalUSD:Double,range:String,now:Date=Date(),change:Double?=nil) -> [TrendBar] {
        guard totalUSD.isFinite, totalUSD>0 else { return [] }
        let interval:TimeInterval
        let count:Int
        switch range {
        case "5分钟": interval=5; count=61
        case "1小时": interval=60; count=61
        case "全天": interval=300; count=79
        case "5日": interval=900; count=130
        case "日K": interval=86400; count=60
        case "周K": interval=604800; count=60
        default: interval=2_592_000; count=60
        }
        let delta=change ?? totalUSD*0.015
        let start=totalUSD-delta
        func value(_ i:Int) -> Double {
            let t=Double(i)/Double(max(1,count-1))
            let wave=0.002*sin(t*19)+0.001*(cos(t*37)-1)
            return start+delta*t+totalUSD*wave*(1-t)
        }
        return (0..<count).map { i in
            let open=value(max(0,i-1)), close=value(i)
            return TrendBar(date:now.addingTimeInterval(-Double(count-1-i)*interval),
                open:open,high:max(open,close)*1.0003,low:min(open,close)*0.9997,close:close)
        }
    }
    static func minutes(_ symbol: String, five: Bool) async -> [TrendBar] {
        guard let code=MarketService.code(symbol) else { return [] }
        let path=currencyForSymbol(symbol) == .usd ? "dayus" : "day"
        guard let data=try? await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/\(path)/query?code=\(code)"),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
              let days=stock["data"] as? [[String:Any]] else { return [] }
        let c=currencyForSymbol(symbol), cal=ExchangeCalendar.calendar(c)
        let fmt=DateFormatter(); fmt.locale=Locale(identifier:"en_US_POSIX"); fmt.timeZone=cal.timeZone; fmt.dateFormat="yyyyMMdd HHmm"
        var points: [TrendBar]=[]
        for day in days {
            guard let date=day["date"] as? String, let rows=day["data"] as? [String] else { continue }
            for row in rows {
                let f=row.split(whereSeparator:{$0.isWhitespace})
                guard f.count>=2, let stamp=fmt.date(from:date+" "+f[0]), stamp<=Date(),
                      let price=Double(f[1]), price>0, price.isFinite else { continue }
                let m=cal.component(.hour,from:stamp)*60+cal.component(.minute,from:stamp)
                let regular=c == .usd ? (570...960).contains(m) : c == .hkd ? ((570...720).contains(m) || (780...960).contains(m)) : ((570...690).contains(m) || (780...900).contains(m))
                if regular { points.append(TrendBar(date:stamp,open:price,high:price,low:price,close:price)) }
            }
        }
        let sorted=points.sorted {$0.date<$1.date}
        guard let last=sorted.last else { return [] }
        let start=cal.date(byAdding:.day,value:five ? -7 : -1,to:cal.startOfDay(for:last.date))!
        return sorted.filter {$0.date>=start && (five || cal.isDate($0.date,inSameDayAs:last.date))}
    }
    static func candles(_ symbol: String, period: String) async -> [TrendBar] {
        guard let code=await MarketService.historyCode(symbol) else { return [] }
        let path=currencyForSymbol(symbol) == .usd ? "usfqkline" : "fqkline"
        guard let data=try? await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/\(path)/get?param=\(code),\(period),,,60,qfq"),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
              let rows=(stock["qfq"+period] ?? stock[period]) as? [[Any]] else { return [] }
        let fmt=DateFormatter(); fmt.locale=Locale(identifier:"en_US_POSIX")
        fmt.timeZone=ExchangeCalendar.calendar(currencyForSymbol(symbol)).timeZone; fmt.dateFormat="yyyy-MM-dd"
        return rows.compactMap { row in
            guard row.count>=5, let date=fmt.date(from:String(describing:row[0])),
                  let o=Double(String(describing:row[1])), let cl=Double(String(describing:row[2])),
                  let h=Double(String(describing:row[3])), let l=Double(String(describing:row[4])), min(o,cl,h,l)>0 else { return nil }
            return TrendBar(date:date,open:o,high:max(h,o,cl),low:min(l,o,cl),close:cl)
        }.sorted {$0.date<$1.date}
    }
    static func portfolio(_ positions: [Position], cash: [Currency:Decimal], fx: FX?, period: String) async -> [TrendBar] {
        guard !positions.isEmpty else { return [] }
        if let fx, (fx.cny <= 0 || fx.hkd <= 0) {
            guard positions.allSatisfy({$0.currency == .usd}),
                  cash.allSatisfy({$0.key == .usd || $0.value == 0}) else { return [] }
        }
        var cashUSD=0.0
        for (c,v) in cash {
            if c == .usd { cashUSD += NSDecimalNumber(decimal:v).doubleValue }
            else if let fx { cashUSD += NSDecimalNumber(decimal:fx.convert(v,from:c,to:.usd)).doubleValue }
            else if v != 0 { return [] }
        }
        let factors: [Double] = positions.compactMap { p in
            let rate: Decimal
            if p.currency == .usd { rate=1 }
            else if let fx { rate=fx.convert(1,from:p.currency,to:.usd) }
            else { return nil }
            return NSDecimalNumber(decimal:p.shares*rate).doubleValue
        }
        guard factors.count==positions.count else { return [] }
        let series=await withTaskGroup(of:(Int,[TrendBar]).self,returning:[[TrendBar]].self) { group in
            var next=0, results=Array(repeating:[TrendBar](),count:positions.count)
            func start(_ i: Int) {
                let s=positions[i].symbol
                group.addTask {
                    let bars: [TrendBar]
                    if ["day","week","month"].contains(period) { bars=await candles(s,period:period) }
                    else { bars=await minutes(s,five:period=="5d") }
                    return (i,bars)
                }
            }
            while next<min(4,positions.count) { start(next); next += 1 }
            for await (i,bars) in group {
                results[i]=bars
                if next<positions.count { start(next); next += 1 }
            }
            return results
        }
        guard !Task.isCancelled, series.allSatisfy({ !$0.isEmpty }) else { return [] }
        let times=Set(series.flatMap {$0.map(\.date)}).sorted()
        var cursors=Array(repeating:0,count:series.count), out: [TrendBar]=[]
        for time in times {
            var o=cashUSD,h=cashUSD,l=cashUSD,c=cashUSD,valid=true
            for i in series.indices {
                while cursors[i]+1<series[i].count && series[i][cursors[i]+1].date<=time { cursors[i] += 1 }
                let bar=series[i][cursors[i]]
                if bar.date>time { valid=false; break }
                o += bar.open*factors[i]; h += bar.high*factors[i]
                l += bar.low*factors[i]; c += bar.close*factors[i]
            }
            if valid { out.append(TrendBar(date:time,open:o,high:max(h,o,c),low:min(l,o,c),close:c)) }
        }
        if period=="5m" { return out.filter {$0.date >= (out.last?.date ?? .distantPast).addingTimeInterval(-300)} }
        if period=="1h" { return out.filter {$0.date >= (out.last?.date ?? .distantPast).addingTimeInterval(-3600)} }
        if period=="day" || period=="week" || period=="month" { return Array(out.suffix(60)) }
        return out
    }
}
struct PortfolioTrend: View {
    @EnvironmentObject var store: PortfolioStore
    @State private var range="全天"
    @State private var bars: [TrendBar]=[]
    @State private var loading=false
    @State private var selected:TrendBar?
    @AppStorage("shareAmounts") private var shareAmounts=false
    @Environment(\.colorScheme) private var scheme
    private let ranges=["5分钟","1小时","全天","5日","日K","周K","月K"]
    @State private var retry=0
    @State private var refreshFailed=false
    @State private var lastRefresh:Date?
    var key: String {
        PortfolioTrendSignature.make(positions:store.state.holdings,cash:store.state.cash,fx:store.data.fx,
                                     currency:store.currency,range:range,preview:store.preview)+";\(retry)"
    }
    private var plotBars:[TrendBar] {
        guard !store.preview, !["日K","周K","月K"].contains(range) else { return bars }
        guard let latest=store.liveTrendSamples.last(where:{$0.origin=="regularLive"}) else { return bars }
        let end=max(latest.date,bars.last?.date ?? latest.date)
        let start:Date
        switch range {
        case "5分钟": start=end.addingTimeInterval(-300)
        case "1小时": start=end.addingTimeInterval(-3600)
        case "5日": start=end.addingTimeInterval(-7*86400)
        default:
            let currency:Currency=store.state.holdings.contains(where:{$0.currency == .usd}) ? .usd :
                store.state.holdings.contains(where:{$0.currency == .hkd}) ? .hkd : .cny
            start=ExchangeCalendar.calendar(currency).startOfDay(for:end)
        }
        let bucket:TimeInterval=range=="5分钟" ? 5 : range=="5日" ? 1800 : 60
        let samples=LiveTrendSampling.visibleSamples(store.liveTrendSamples,since:start,bucket:bucket)
        guard let first=samples.first else { return bars.filter {$0.date>=start} }
        let prefix=bars.filter {$0.date>=start && $0.date<first.date}
        let points=samples.map { sample -> TrendBar in
            let value=NSDecimalNumber(decimal:sample.usd).doubleValue
            return TrendBar(date:sample.date,open:value,high:value,low:value,close:value)
        }
        // A historical feed can be newer than the last local sample.
        if let last=bars.last, last.date>latest.date {
            return bars.filter {$0.date>=start}
        }
        return prefix+points
    }
    private var conversionRate:Double {
        store.currency == .usd ? 1 : NSDecimalNumber(decimal:store.currency == .cny ? store.data.fx?.cny ?? 0 : store.data.fx?.hkd ?? 0).doubleValue
    }
    private var change: (amount:Decimal,base:Decimal)? {
        guard let first=plotBars.first, let last=plotBars.last, conversionRate>0, plotBars.count>1 else { return nil }
        if range == "全天" {
            let v=Valuation.calculate(store.state,quotes:store.data.quotes,fx:store.data.fx,currency:store.currency)
            if v.dayComplete && v.opening>0 { return (v.day,v.opening) }
        }
        let base=Decimal(first.open*conversionRate)
        guard base>0 else { return nil }
        return (Decimal(last.close*conversionRate)-base,base)
    }
    private var chartValue:String {
        guard let last=plotBars.last, conversionRate>0 else { return "—" }
        return money(Decimal(last.close*conversionRate),store.currency)
    }
    private var chartStamp:String {
        guard let date=plotBars.last?.date else { return "等待更多数据点" }
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="MM-dd HH:mm"
        let source=store.preview ? "示例预览" : (["日K","周K","月K"].contains(range) ? "腾讯 K 线加权" : "腾讯盘中加权")
        return formatter.string(from:date)+" · "+source+" · 当前汇率"
    }
    private func select(at point:CGPoint,frame:CGRect,proxy:ChartProxy) {
        guard frame.contains(point), let date:Date=proxy.value(atX:point.x-frame.minX), !plotBars.isEmpty else { return }
        selected=PortfolioHistory.nearest(plotBars,to:date)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("持仓组合表现").font(.system(size:17,weight:.bold)); Spacer()
                Text(["日K","周K","月K"].contains(range) ? "当前持仓 · K 线" : "仅盘中 · 分钟回填")
                    .font(.system(size:10,weight:.medium)).foregroundStyle(Ink.muted)
                    .padding(.horizontal,8).padding(.vertical,4).background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                if !plotBars.isEmpty && conversionRate>0 {
                    CopyImageButton {
                        TrendArtwork(bars:plotBars,range:range,rate:conversionRate,currency:store.currency,
                                     showAmounts:shareAmounts,dark:scheme == .dark,sample:store.preview)
                    }
                }
            }
            HStack(alignment:.firstTextBaseline) {
                Text(chartValue).font(.system(size:24,weight:.bold)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength:4)
                Text(store.currency.rawValue).font(.system(size:12,weight:.bold)).foregroundStyle(Ink.muted)
            }
            if let change {
                HStack(spacing:9) {
                    Text("区间变化").font(.system(size:13,weight:.semibold))
                    Text(money(change.amount,store.currency,signed:true)).font(.system(size:14,weight:.bold))
                    Text((change.amount>0 ? "+" : "")+percent(change.amount,change.base)).font(.system(size:13,weight:.bold))
                }.foregroundStyle(Ink.movement(change.amount))
            } else {
                Text("等待更多数据点").font(.system(size:12)).foregroundStyle(Ink.muted)
            }
            let rate=conversionRate
            if !plotBars.isEmpty && rate>0 {
                let positive=(plotBars.last?.close ?? 0)>=(plotBars.first?.open ?? 0)
                let trendColor=positive ? Ink.up : Ink.down
                Chart {
                    ForEach(plotBars) { b in
                        if ["日K","周K","月K"].contains(range) {
                            RuleMark(x:.value("日期",b.date),yStart:.value("低",b.low*rate),yEnd:.value("高",b.high*rate))
                                .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                            BarMark(x:.value("日期",b.date),yStart:.value("开",b.open*rate),yEnd:.value("收",b.close*rate),width:5)
                                .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                        } else {
                            AreaMark(x:.value("时间",b.date),yStart:.value("基线",(plotBars.first?.open ?? b.close)*rate),yEnd:.value("资产",b.close*rate))
                                .foregroundStyle(LinearGradient(colors:[trendColor.opacity(0.20),trendColor.opacity(0.01)],startPoint:.top,endPoint:.bottom))
                            LineMark(x:.value("时间",b.date),y:.value("资产",b.close*rate)).foregroundStyle(trendColor)
                        }
                    }
                    if let selected {
                        RuleMark(x:.value("时间",selected.date)).foregroundStyle(Ink.muted.opacity(0.65))
                        PointMark(x:.value("时间",selected.date),y:.value("资产",selected.close*rate))
                            .foregroundStyle(Ink.text).symbolSize(38)
                    }
                }
                .chartYScale(domain:.automatic(includesZero:false))
                .chartYAxis {
                    AxisMarks(position:.trailing,values:.automatic(desiredCount:3)) { value in
                        AxisGridLine().foregroundStyle(Ink.stroke)
                        AxisValueLabel {
                            if let number=value.as(Double.self) {
                                Text(number.formatted(.number.precision(.fractionLength(2))))
                                    .font(.system(size:9)).foregroundStyle(Ink.muted)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values:.automatic(desiredCount:3)) { value in
                        AxisValueLabel {
                            if let date=value.as(Date.self) {
                                Text(date,format: ["日K","周K","月K","5日"].contains(range) ? .dateTime.month().day() : .dateTime.hour().minute())
                                    .font(.system(size:9)).foregroundStyle(Ink.muted)
                            }
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        if let anchor=proxy.plotFrame {
                            let frame=geo[anchor]
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let p): select(at:p,frame:frame,proxy:proxy)
                                    case .ended: selected=nil
                                    }
                                }
                                .gesture(DragGesture(minimumDistance:0).onChanged { select(at:$0.location,frame:frame,proxy:proxy) }
                                    .onEnded { _ in selected=nil })
                        }
                    }
                }
                .overlay(alignment:.topLeading) {
                    if let selected {
                        Text(selected.date.formatted(date:.omitted,time:.shortened)+" · "+money(Decimal(selected.close*rate),store.currency))
                            .font(.caption2.weight(.semibold)).padding(5).background(.regularMaterial,in:Capsule())
                            .allowsHitTesting(false)
                    }
                }.frame(height:160)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius:12).fill(Ink.pill.opacity(0.4))
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        if store.state.holdings.isEmpty && !store.preview {
                            Text("暂无持仓").font(.system(size:13)).foregroundStyle(Ink.muted)
                        } else {
                            Button("暂无该周期数据 · 重试") { retry += 1 }
                                .buttonStyle(.plain).font(.system(size:13)).foregroundStyle(Ink.muted)
                        }
                    }
                }.frame(height:160)
            }
            ScrollView(.horizontal,showsIndicators:false) {
                SegmentBar(options:ranges,selection:$range,label:{$0})
            }
            if refreshFailed && !plotBars.isEmpty, let lastRefresh {
                Text("更新失败 · 保留上次曲线 · "+lastRefresh.formatted(date:.omitted,time:.shortened))
                    .font(.caption2).foregroundStyle(Ink.muted)
            } else {
                Text(chartStamp).font(.caption2).foregroundStyle(Ink.muted)
            }
        }.foregroundStyle(Ink.text).padding(16).surface()
        .task(id:key) {
            if store.preview {
                let total=store.valuation.total.map {NSDecimalNumber(decimal:$0).doubleValue} ?? 0
                let day=store.valuation.dayComplete && conversionRate>0
                    ? NSDecimalNumber(decimal:store.valuation.day).doubleValue/conversionRate : nil
                bars=PortfolioHistory.preview(totalUSD:conversionRate>0 ? total/conversionRate : 0,range:range,change:day)
                loading=false; selected=nil; return
            }
            let positions=store.state.holdings, cash=store.state.cash, fx=store.data.fx
            let period=["5分钟":"5m","1小时":"1h","全天":"1d","5日":"5d","日K":"day","周K":"week","月K":"month"][range] ?? "1d"
            loading=true; bars=[]; selected=nil; refreshFailed=false; lastRefresh=nil
            guard !positions.isEmpty else { loading=false; return }
            while !Task.isCancelled {
                let result=await PortfolioHistory.portfolio(positions,cash:cash,fx:fx,period:period)
                guard !Task.isCancelled else { return }
                refreshFailed=result.isEmpty
                if !result.isEmpty {
                    bars=result
                    lastRefresh=Date()
                }
                loading=false
                do { try await Task.sleep(nanoseconds:(["day","week","month"].contains(period) ? 300 : 45)*1_000_000_000) }
                catch { return }
            }
        }
    }
}
