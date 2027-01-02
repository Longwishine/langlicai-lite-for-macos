import SwiftUI
import Charts

/// A constituent observation used to value a portfolio point. The timestamp is
/// the provider's observation time, never a synthetic trade timestamp.
struct TrendValuationInput: Equatable, Sendable {
    let positionIndex:Int
    let currency:Currency
    let observedAt:Date
    let source:String?
    let carried:Bool
    var backfilled:Bool=false
}
struct TrendBar: Identifiable, Equatable, Sendable {
    var date: Date
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var source:String? = nil
    var valuationInputs:[TrendValuationInput]? = nil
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
/// Shares short-lived history requests between the portfolio and symbol panels.
/// Failed requests are cached briefly to avoid repeated retries while navigating.
actor PortfolioHistoryCache {
    static let shared=PortfolioHistoryCache()
    private struct Key:Hashable { let symbol:String; let period:String }
    private struct Item { let bars:[TrendBar]; let expires:Date }
    private var cached:[Key:Item]=[:]
    private var running:[Key:Task<[TrendBar],Never>]=[:]

    func load(symbol:String,period:String,operation:@escaping @Sendable () async -> [TrendBar]) async -> [TrendBar] {
        let key=Key(symbol:symbol,period:period)
        if let item=cached[key], item.expires>Date() { return item.bars }
        if let task=running[key] { return await task.value }
        let task=Task { await operation() }
        running[key]=task
        let bars=await task.value
        running[key]=nil
        let ttl:TimeInterval=bars.isEmpty ? 5 : 45
        if cached.count>=256, let oldest=cached.min(by:{$0.value.expires<$1.value.expires})?.key {
            cached[oldest]=nil
        }
        cached[key]=Item(bars:bars,expires:Date().addingTimeInterval(ttl))
        return bars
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
        let period=FinancialRange(range), cal=ExchangeCalendar.calendar(.usd)
        if period.candle {
            let component:Calendar.Component = period == .daily ? .day : period == .weekly ? .weekOfYear : .month
            let count=60
            let delta=totalUSD*(period == .daily ? 0.12 : period == .weekly ? 0.24 : 0.38)
            var result:[TrendBar]=[], previous=totalUSD-delta
            var dates:[Date]=[]
            if let minuteKey=period.minuteKey, let minutes=Int(minuteKey.dropFirst()) {
                dates=(0..<count).map { now.addingTimeInterval(Double($0-(count-1))*Double(minutes)*60) }
            } else if period == .quarterly || period == .yearly {
                let first=cal.date(from:cal.dateComponents([.year,.month],from:now)) ?? now
                let months=period == .quarterly ? 3 : 12
                dates=(0..<count).map { cal.date(byAdding:.month,value:($0-(count-1))*months,to:first) ?? first }
                dates[count-1]=now
            } else if period == .daily {
                var day=now
                if !ExchangeCalendar.tradingDay(day,.usd) { day=ExchangeCalendar.previous(day,.usd) ?? day }
                for _ in 0..<count {
                    dates.append(day)
                    day=ExchangeCalendar.previous(day,.usd) ?? day
                }
                dates.reverse()
            } else if period == .monthly {
                let first=cal.date(from:cal.dateComponents([.year,.month],from:now)) ?? now
                dates=(0..<count).map { cal.date(byAdding:.month,value:$0-(count-1),to:first) ?? first }
                dates[count-1]=now
            } else {
                dates=(0..<count).map { cal.date(byAdding:component,value:$0-(count-1),to:now) ?? now }
            }
            for i in 0..<count {
                let t=Double(i+1)/Double(count)
                let wave=(sin(t*15)*0.18+sin(t*39)*0.09+sin(t*83)*0.045)*(1-t)
                let close=totalUSD-delta+delta*t+delta*wave
                let gap=totalUSD*0.0014*sin(Double(i)*2.71)
                let open=i==0 ? previous : previous+gap
                let wick=totalUSD*(0.0009+0.0018*abs(sin(Double(i)*1.73)))
                result.append(TrendBar(date:dates[i],open:open,high:max(open,close)+wick,
                                       low:max(0.000001,min(open,close)-wick*0.8),close:close))
                previous=close
            }
            return result
        }
        let count:Int, interval:TimeInterval
        switch period {
        case .minutes5: count=61; interval=5
        case .hour: count=61; interval=60
        case .fiveDays: count=5*391; interval=60
        default: count=391; interval=60
        }
        let delta=(period == .day ? change : nil) ?? totalUSD*(period == .minutes5 ? 0.001 : period == .hour ? 0.004 : period == .fiveDays ? 0.04 : 0.015)
        let start=totalUSD-delta
        guard start>0 else { return [] }
        var dates=(0..<count).map { now.addingTimeInterval(-Double(count-1-$0)*interval) }
        if period == .fiveDays || period == .day {
            var end=now
            if !ExchangeCalendar.tradingDay(end,.usd) || end<ExchangeCalendar.at(end,minute:570,currency:.usd) {
                if let prior=ExchangeCalendar.previous(end,.usd) { end=ExchangeCalendar.close(prior,.usd) }
            }
            end=min(end,ExchangeCalendar.close(end,.usd))
            var day=end, sessions:[Date]=[]
            for i in 0..<(period == .fiveDays ? 5 : 1) {
                sessions.append(i==0 ? end : ExchangeCalendar.close(day,.usd))
                day=ExchangeCalendar.previous(day,.usd) ?? day
            }
            dates=sessions.reversed().flatMap { d -> [Date] in
                let open=ExchangeCalendar.at(d,minute:570,currency:.usd)
                let close=min(d,ExchangeCalendar.close(d,.usd))
                let minutes=max(1,Int(close.timeIntervalSince(open)/60)+1)
                return (0..<minutes).map { open.addingTimeInterval(Double($0)*60) }
            }
            if dates.count<2 { dates=[end] }
        }
        return dates.enumerated().map { i,date in
            let t=Double(i)/Double(max(1,dates.count-1))
            let wave=(sin(t*19)*0.002+sin(t*71)*0.0008+sin(t*173)*0.0004)*(1-t)
            let close=start+delta*t+totalUSD*wave
            return TrendBar(date:date,open:close,high:close,low:close,close:close)
        }
    }
    static func minutes(_ symbol:String,five:Bool) async -> [TrendBar] {
        await PortfolioHistoryCache.shared.load(symbol:symbol,period:five ? "minutes5d" : "minutes1d") {
            await loadMinutes(symbol,five:five)
        }
    }
    private static func loadMinutes(_ symbol:String,five:Bool) async -> [TrendBar] {
        let now=Date()
        let points=await tencentMinutes(symbol,five:five)
        guard currencyForSymbol(symbol) == .usd else { return points }
        return await BaiduIntradayHistory.fetch(symbol:symbol,now:now,fiveDays:five,tencent:points)
    }
    private static func tencentMinutes(_ symbol: String, five: Bool) async -> [TrendBar] {
        guard let code=MarketService.code(symbol) else { return [] }
        let path=currencyForSymbol(symbol) == .usd ? "dayus" : "day"
        guard let data=try? await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/\(path)/query?code=\(code)"),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
              let days=stock["data"] as? [[String:Any]] else { return [] }
        return parseTencentDays(days,currency:currencyForSymbol(symbol),now:Date(),five:five)
    }
    static func parseTencentDays(_ days:[[String:Any]],currency:Currency,now:Date,five:Bool) -> [TrendBar] {
        let c=currency, cal=ExchangeCalendar.calendar(c)
        var byTime:[Date:TrendBar]=[:]
        var validDays=Set<Date>()
        for day in days {
            guard let date=day["date"] as? String, let rows=day["data"] as? [String],
                  let parser=ExchangeMinuteParser(date:date,calendar:cal), let anchor=parser.time("1200"),
                  let session=LiveTrendSampling.session(anchor,c) else { continue }
            let closeMinute=cal.component(.hour,from:session.close)*60+cal.component(.minute,from:session.close)
            let dayStart=cal.startOfDay(for:anchor)
            var hasPoints=false
            for row in rows {
                let f=row.split(whereSeparator:{$0.isWhitespace})
                guard f.count>=2, let stamp=parser.time(f[0]), stamp<=now, let hhmm=Int(f[0]),
                      let price=Double(f[1]), price>0, price.isFinite else { continue }
                let m=(hhmm/100)*60+hhmm%100
                let boundary=m==closeMinute || (c == .cny && m==690) || (c == .hkd && m==720)
                if session.contains(stamp) || boundary {
                    byTime[stamp]=TrendBar(date:stamp,open:price,high:price,low:price,close:price,source:"腾讯")
                    hasPoints=true
                }
            }
            if hasPoints { validDays.insert(dayStart) }
        }
        let sorted=byTime.values.sorted {$0.date<$1.date}
        guard let cutoff=validDays.sorted().suffix(five ? 5 : 1).first else { return [] }
        // Day membership is known during parsing. Avoid Calendar work per bar.
        return Array(sorted.drop(while:{$0.date<cutoff}))
    }
    /// Parses chart-only prices. Invalid or future observations never enter the chart.
    static func parseCandles(data:Data,code:String,period:String,currency:Currency,now:Date) -> [TrendBar] {
        let supported=["day","week","month","season","year","m1","m5","m15","m30","m60","m120"]
        guard supported.contains(period),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              (root["code"] as? NSNumber)?.intValue ?? 0 == 0,
              let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
              let rows=(stock["qfq"+period] as? [[Any]]) ?? (stock[period] as? [[Any]]) else { return [] }
        let source=stock["qfq"+period] is [[Any]] ? "前复权" : "腾讯行情"
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"en_US_POSIX")
        fmt.calendar=Calendar(identifier:.gregorian)
        fmt.timeZone=ExchangeCalendar.calendar(currency).timeZone
        fmt.dateFormat=(period.hasPrefix("m") && period != "month") ? "yyyyMMddHHmm" : "yyyy-MM-dd"
        fmt.isLenient=false
        func string(_ value:Any) -> String { (value as? String) ?? (value as? NSNumber)?.stringValue ?? "" }
        var result:[Date:TrendBar]=[:]
        for row in rows where row.count>=5 {
            let stamp=string(row[0])
            guard let date=fmt.date(from:stamp), fmt.string(from:date)==stamp, date<=now,
                  let o=Double(string(row[1])), let c=Double(string(row[2])),
                  let h=Double(string(row[3])), let l=Double(string(row[4])),
                  [o,c,h,l].allSatisfy({$0.isFinite && $0>0}),
                  h>=max(o,c), l<=min(o,c) else { continue }
            result[date]=TrendBar(date:date,open:o,high:h,low:l,close:c,source:source)
        }
        return Array(result.values.sorted {$0.date<$1.date}.suffix(120))
    }
    static func candles(_ symbol:String, period:String, quoteHint:Quote?=nil) async -> [TrendBar] {
        let yahoo=UserDefaults.standard.bool(forKey:"yahooEquityHistoryFallback")
        return await PortfolioHistoryCache.shared.load(symbol:symbol,period:"candle:"+period+(yahoo ? ":yahoo" : "")) {
            await loadCandles(symbol,period:period,quoteHint:quoteHint,allowYahoo:yahoo)
        }
    }
    static func yahooFallbackPeriod(symbol:String,period:String,enabled:Bool) -> YahooEquityDailyHistory.Period? {
        guard enabled, currencyForSymbol(symbol) == .usd,
              YahooEquityDailyHistory.yahooSymbol(symbol) != nil else { return nil }
        return YahooEquityDailyHistory.Period(rawValue:period)
    }
    private static func loadCandles(_ symbol:String, period:String, quoteHint:Quote?,allowYahoo:Bool) async -> [TrendBar] {
        let supported=["day","week","month","season","year","m1","m5","m15","m30","m60","m120"]
        guard supported.contains(period) else { return [] }
        let currency=currencyForSymbol(symbol)
        func fallback() async -> [TrendBar] {
            guard let yahooPeriod=yahooFallbackPeriod(symbol:symbol,period:period,enabled:allowYahoo),
                  !Task.isCancelled else { return [] }
            return await YahooEquityDailyHistory.fetch(symbol:symbol,period:yahooPeriod)
        }
        guard let code=await MarketService.historyCode(symbol,quoteHint:quoteHint) else { return await fallback() }
        let url:String
        if period.hasPrefix("m") && period != "month" {
            guard currency == .cny else { return [] }
            url="https://ifzq.gtimg.cn/appstock/app/kline/mkline?param=\(code),\(period),,120"
        } else {
            let path=currency == .usd ? "usfqkline" : "fqkline"
            url="https://web.ifzq.gtimg.cn/appstock/app/\(path)/get?param=\(code),\(period),,,120,qfq"
        }
        if let data=try? await MarketService.request(url) {
            let bars=parseCandles(data:data,code:code,period:period,currency:currency,now:Date())
            if !bars.isEmpty { return bars }
        }
        return await fallback()
    }
    static func portfolio(_ positions: [Position], cash: [Currency:Decimal], fx: FX?, period: String, quoteHints:[String:Quote]=[:], unwindowedShort:Bool=false) async -> [TrendBar] {
        guard !positions.isEmpty else { return [] }
        func usd(_ value:Decimal,_ currency:Currency) -> Decimal? {
            if value==0 || currency == .usd { return value }
            return fx?.safeConvert(value,from:currency,to:.usd)
        }
        var cashUSD=0.0
        for (c,v) in cash {
            guard let amount=usd(v,c) else { return [] }
            cashUSD += NSDecimalNumber(decimal:amount).doubleValue
        }
        let factors: [Double] = positions.compactMap { p in
            guard let rate=usd(1,p.currency) else { return nil }
            return NSDecimalNumber(decimal:p.shares*rate).doubleValue
        }
        guard factors.count==positions.count else { return [] }
        let mixed=Set(positions.map(\.currency)).count>1
        let series=await withTaskGroup(of:(Int,[TrendBar]).self,returning:[[TrendBar]].self) { group in
            var next=0, results=Array(repeating:[TrendBar](),count:positions.count)
            func start(_ i: Int) {
                let s=positions[i].symbol, hint=quoteHints[s]
                group.addTask {
                    let bars: [TrendBar]
                    if ["day","week","month"].contains(period) { bars=await candles(s,period:period,quoteHint:hint) }
                    else { bars=await minutes(s,five:period=="5d" || mixed) }
                    return (i,bars)
                }
            }
            while next<min(4,positions.count) { start(next); next += 1 }
            for await (i,bars) in group {
                guard !Task.isCancelled else { group.cancelAll(); break }
                results[i]=bars
                if next<positions.count { start(next); next += 1 }
            }
            return results
        }
        guard !Task.isCancelled, series.contains(where:{ !$0.isEmpty }) else { return [] }
        if ["day","week","month"].contains(period) {
            let range:FinancialRange = period=="day" ? .daily : period=="week" ? .weekly : .monthly
            return FinancialPlot.weightedCandles(series:series,factors:factors,cash:cashUSD,
                range:range,markets:Set(positions.map(\.currency)),currencies:positions.map(\.currency),
                allowPartial:true,backfillLeading:true)
        }
        let currencies=positions.map(\.currency)
        let out=FinancialPlot.weightedMinutes(series:series,factors:factors,cash:cashUSD,
            currencies:currencies,activeMarkets:mixed,allowPartial:true,backfillLeading:true)
        if unwindowedShort && (period=="5m" || period=="1h") { return out }
        if mixed { return PortfolioMinuteWindows.window(out,period:period,currencies:currencies) }
        if period=="5m" { return out.filter {$0.date >= (out.last?.date ?? .distantPast).addingTimeInterval(-300)} }
        if period=="1h" { return out.filter {$0.date >= (out.last?.date ?? .distantPast).addingTimeInterval(-3600)} }
        return out
    }
}
private struct TrendRangePicker:View {
    let ranges:[String]
    @Binding var selection:String
    var body:some View {
        AndroidSegmentControl(options:ranges,selection:$selection,distribution:.trend,title:{$0})
    }
}

/// Shared by the inline chart and its window-content presentation.
@MainActor final class PortfolioTrendPresentation:ObservableObject {
    @Published var isExpanded=false
    @Published var range="全天"
    @Published var bars:[TrendBar]=[]
    @Published var loading=false
    @Published var retry=0
    @Published var refreshFailed=false
    @Published var lastRefresh:Date?
    @Published var barsIdentity=""
}

/// Place this overlay on the root content, above the navigation and scroll view.
struct PortfolioTrendFullscreen:View {
    static func chartHeight(availableHeight:CGFloat) -> CGFloat {
        max(80,availableHeight-226)
    }
    @EnvironmentObject private var presentation:PortfolioTrendPresentation
    @FocusState private var focused:Bool
    var body:some View {
        if presentation.isExpanded {
            GeometryReader { geo in
                PortfolioTrend(wide:true,expanded:true,fullscreen:true,
                               availableChartHeight:Self.chartHeight(availableHeight:geo.size.height),
                               compactHeader:geo.size.width<500)
                    .padding(14)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            }
            .background(Ink.background)
            .focusable().focused($focused)
            .onAppear { focused=true }
            .onExitCommand { presentation.isExpanded=false }
        }
    }
}

struct PortfolioTrend: View {
    var wide=false
    var expanded=false
    var fullscreen=false
    var availableChartHeight:CGFloat?=nil
    var compactHeader:Bool?=nil
    var fillHeight=false
    private var compactTitle:Bool { compactHeader ?? !wide }
    @EnvironmentObject private var presentation:PortfolioTrendPresentation
    private var chartHeight:CGFloat {
        if let availableChartHeight, fullscreen { return max(80,availableChartHeight) }
        if expanded { return FinancialRange(range).candle ? 240 : 270 }
        return wide ? 200.6 : 159.4
    }
    @EnvironmentObject var store: PortfolioStore
    private var range:String { presentation.range }
    private var bars:[TrendBar] {
        get { presentation.bars }
        nonmutating set { presentation.bars=newValue }
    }
    private var loading:Bool {
        get { presentation.loading }
        nonmutating set { presentation.loading=newValue }
    }
    @AppStorage("shareAmounts") private var shareAmounts=false
    @AppStorage("yahooEquityHistoryFallback") private var yahooHistoryFallback=false
    @Environment(\.colorScheme) private var scheme
    private let ranges=["5分钟","1小时","全天","5日","日K","周K","月K"]
    private var retry:Int {
        get { presentation.retry }
        nonmutating set { presentation.retry=newValue }
    }
    private var refreshFailed:Bool {
        get { presentation.refreshFailed }
        nonmutating set { presentation.refreshFailed=newValue }
    }
    private var lastRefresh:Date? {
        get { presentation.lastRefresh }
        nonmutating set { presentation.lastRefresh=newValue }
    }
    private var barsIdentity:String {
        get { presentation.barsIdentity }
        nonmutating set { presentation.barsIdentity=newValue }
    }
    @State private var showingCoverage=false
    private var orderedPositions:[Position] { store.state.holdings.sorted {$0.id<$1.id} }
    var key: String {
        PortfolioTrendSignature.make(positions:store.state.holdings,cash:store.state.cash,fx:store.data.fx,
                                     currency:store.currency,range:range,preview:store.preview)+";\(retry);\(yahooHistoryFallback)"
    }
    private var plotBars:[TrendBar] {
        guard !store.preview else { return bars }
        if bars.isEmpty && !FinancialRange(range).candle {
            let currencies=store.state.holdings.map(\.currency)
            let period=["5分钟":"5m","1小时":"1h","全天":"1d","5日":"5d"][range] ?? "1d"
            let lookback:TimeInterval=period=="5m" ? 300 : period=="1h" ? 3600 : 21*86400
            let bucket:TimeInterval=period=="5m" ? 5 : 60
            let samples=LiveTrendSampling.visibleSamples(store.liveTrendSamples,since:Date().addingTimeInterval(-lookback),bucket:bucket)
            let local=samples.filter { sample in currencies.contains { LiveTrendSampling.regular(sample.date,$0) } }
                .map { sample -> TrendBar in
                    let value=NSDecimalNumber(decimal:sample.usd).doubleValue
                    return TrendBar(date:sample.date,open:value,high:value,low:value,close:value,source:"本地采样")
                }
            return PortfolioMinuteWindows.merge(history:[],local:local,period:period,currencies:currencies)
        }
        if range=="5分钟" || range=="1小时" {
            return PortfolioMinuteWindows.window(bars,period:range=="5分钟" ? "5m" : "1h",
                currencies:store.state.holdings.map(\.currency))
        }
        guard range=="全天", regularSpotFullDay else { return bars }
        guard let sample=LiveTrendSampling.sample(state:store.state,quotes:store.data.quotes,fx:store.data.fx,now:Date())
        else { return bars }
        return PortfolioMinuteWindows.appendingLive(bars,sample:sample,positions:store.state.holdings.count)
    }
    private var conversionRate:Double {
        store.currency == .usd ? 1 : NSDecimalNumber(decimal:store.currency == .cny ? store.data.fx?.cny ?? 0 : store.data.fx?.hkd ?? 0).doubleValue
    }
    private func partialCoverage(_ bars:[TrendBar],expected:Int) -> Int? {
        guard expected>0 else { return nil }
        return bars.compactMap { $0.valuationInputs?.count }.filter {$0<expected}.min()
    }
    private var regularSpotFullDay:Bool {
        guard range=="全天" else { return false }
        let now=Date()
        if store.advanced && !store.preview {
            if WeekendMarket.windowStart(entries:store.data.entries,now:now) != nil { return false }
            if store.state.holdings.contains(where: { p in
                p.currency == .usd && store.valuationMark(p.symbol,now:now) != nil
            }) { return false }
        }
        return true
    }
    private func change(_ visible:[TrendBar],segment:ArraySlice<TrendBar>) -> (amount:Decimal,base:Decimal)? {
        guard let first=segment.first, let last=segment.last, conversionRate>0, segment.count>1 else { return nil }
        if range == "全天" && partialCoverage(visible,expected:store.state.holdings.count)==nil {
            // Session valuation accounts for buys, sells and cash flows.
            if let change=PortfolioTrendDayChange.resolve(live:regularSpotFullDay ? store.valuation : nil,
                previousClose:previousClose,last:last.close*conversionRate) { return change }
        }
        let base=Decimal(first.close*conversionRate)
        guard base>0 else { return nil }
        return (Decimal(last.close*conversionRate)-base,base)
    }
    private var chartCost:Double? {
        guard !store.state.holdings.isEmpty, conversionRate>0 else { return nil }
        var total=0.0
        func add(_ value:Decimal,_ currency:Currency) -> Bool {
            if value==0 { return true }
            let usd:Decimal
            if currency == .usd { usd=value }
            else if let amount=store.data.fx?.safeConvert(value,from:currency,to:.usd) { usd=amount }
            else { return false }
            total+=NSDecimalNumber(decimal:usd).doubleValue
            return true
        }
        for (currency,value) in store.state.cash { if !add(value,currency) { return nil } }
        for p in store.state.holdings { if !add(p.cost,p.currency) { return nil } }
        return total.isFinite && total>0 ? total*conversionRate : nil
    }
    private var previousClose:Double? {
        guard range=="全天", conversionRate>0, !store.state.holdings.isEmpty else { return nil }
        var total=0.0
        func add(_ value:Decimal,_ currency:Currency) -> Bool {
            if value==0 { return true }
            let usd:Decimal
            if currency == .usd { usd=value }
            else if let amount=store.data.fx?.safeConvert(value,from:currency,to:.usd) { usd=amount }
            else { return false }
            total+=NSDecimalNumber(decimal:usd).doubleValue
            return true
        }
        for (currency,value) in store.state.cash { if !add(value,currency) { return nil } }
        for p in store.state.holdings {
            guard let q=store.data.quotes[p.symbol], let close=q.previousClose, close>0,
                  add(close*p.shares,p.currency) else { return nil }
        }
        return total.isFinite && total>0 ? total*conversionRate : nil
    }
    private var chartBaseline:Double? {
        PortfolioTrendDayChange.baseline(live:regularSpotFullDay ? store.valuation : nil,previousClose:previousClose)
    }
    private func chartValue(_ visible:[TrendBar]) -> String {
        guard let last=visible.last, conversionRate>0 else { return "—" }
        if let total=PortfolioTrendDayChange.displayTotal(regularSpot:regularSpotFullDay,valuation:store.valuation) {
            return money(total,store.currency)
        }
        let count=PortfolioCoverage.indices(last,expected:store.state.holdings.count).count
        let prefix=count<store.state.holdings.count ? "部分估值 " : ""
        return prefix+money(Decimal(last.close*conversionRate),store.currency)
    }
    private func chartStamp(_ visible:[TrendBar]) -> String {
        guard let date=visible.last?.date else { return "等待更多数据点" }
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="MM-dd HH:mm"
        let feed=visible.last?.source
        let candleSource=range.hasSuffix("K") ? PortfolioCoverage.candleSource(visible) : ""
        let source=store.preview ? "示例预览" : (["日K","周K","月K"].contains(range) ? candleSource :
            feed=="本地采样" ? "本地盘中采样" : feed?.contains("百度")==true ? "\(feed ?? "百度")盘中加权" : "腾讯盘中加权")
        let carried=visible.last?.valuationInputs?.contains(where:{$0.carried}) == true
        let backfilled=visible.contains { $0.valuationInputs?.contains(where:{$0.backfilled}) == true }
        let estimateNote=backfilled ? " · 含首期回填估值" : ""
        let carryNote=carried ? " · 含继承估值" : ""
        let span=FinancialRange(range).span
        let mode=span.map {
            PortfolioTrendDayChange.windowNote(first:(bars.first ?? visible.first)?.date,last:date,span:$0)
        } ?? source
        return formatter.string(from:date)+" · "+mode+estimateNote+carryNote+(store.currency == .usd ? "" : " · 当前汇率")
    }
    var body: some View {
        let visible=plotBars
        let expected=store.state.holdings.count
        let segment=PortfolioCoverage.latestSegment(visible,expected:expected)
        let consistent=segment.count==visible.count
        let delta=change(visible,segment:segment)
        let partial=partialCoverage(visible,expected:expected)
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:5.6) {
                Text("持仓组合表现").font(NativeTypography.heading(15.94)); Spacer(minLength:2)
                if !compactTitle, let partial {
                    Button { showingCoverage=true } label: {
                        Text("覆盖最低 \(partial)/\(expected)")
                            .font(.system(size:9.4)).foregroundStyle(Ink.muted)
                            .padding(.horizontal,7.5).padding(.vertical,2.8)
                            .background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain).help("查看历史行情覆盖")
                } else if !compactTitle {
                    Text("仅盘中 · 分钟回填")
                        .font(.system(size:9.4)).foregroundStyle(Ink.muted)
                        .padding(.horizontal,7.5).padding(.vertical,2.8).background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                }
                if !visible.isEmpty && conversionRate>0 && partial==nil {
                    CopyImageButton(plain:true) {
                        TrendArtwork(bars:visible,range:range,rate:conversionRate,currency:store.currency,
                                     showAmounts:shareAmounts,dark:scheme == .dark,sample:store.preview,
                                     markets:Set(store.state.holdings.map(\.currency)),baseline:chartBaseline,cost:chartCost)
                    }
                }
                Button {
                    presentation.isExpanded.toggle()
                } label: {
                    HStack(spacing:4) {
                        AndroidControlIcon(symbol:fullscreen ? .collapse : .expand,size:17)
                        if fullscreen { Text("退出").font(.system(size:12,weight:.semibold)) }
                    }
                    .frame(minWidth:32,minHeight:30)
                    .padding(.horizontal,fullscreen ? 5 : 0)
                    .background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
                }.buttonStyle(AndroidPressStyle())
                    .help(fullscreen ? "退出全屏 · Esc" : "展开持仓组合表现")
                    .accessibilityLabel(fullscreen ? "退出全屏" : "展开持仓组合表现")
            }.frame(height:39.4)
            HStack(alignment:.center) {
                Text(chartValue(visible)).font(.custom("HelveticaNeue-Bold",size:22)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength:4)
                if compactTitle, let partial {
                    Button { showingCoverage=true } label: {
                        Text("覆盖 \(partial)/\(expected)").font(.system(size:10,weight:.medium))
                            .foregroundStyle(Ink.muted).padding(5)
                            .background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(AndroidPressStyle()).help("查看历史行情覆盖")
                }
                Text(store.currency.rawValue).font(.system(size:11.25,weight:.bold)).foregroundStyle(Ink.muted)
            }.frame(height:31.9)
            if let change=delta {
                HStack(spacing:8) {
                    Text(!consistent ? "同范围变化" : partial == nil ? "区间变化" : "部分区间变化").font(NativeTypography.heading(12.2))
                    Text(money(change.amount,store.currency,signed:true)).font(.custom("HelveticaNeue-Bold",size:12.5))
                    Text((change.amount>0 ? "+" : "")+percent(change.amount,change.base)).font(.custom("HelveticaNeue-Bold",size:12.2))
                }.foregroundStyle(Ink.movement(change.amount)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(height:21.6)
            } else {
                Text(partial != nil && !consistent ? "等待同范围数据" : "等待更多数据点").font(.system(size:12)).foregroundStyle(Ink.muted).frame(height:21.6)
            }
            let rate=conversionRate
            if !visible.isEmpty && rate>0 {
                PortfolioFinancialChart(bars:visible,range:FinancialRange(range),
                    markets:Set(store.state.holdings.map(\.currency)),rate:rate,currency:store.currency,
                    cost:PortfolioCoverage.chartCost(chartCost,candle:FinancialRange(range).candle,partial:partial != nil),
                    baseline:partial == nil ? chartBaseline : nil)
                    .id(range)
                    .frame(minHeight:chartHeight,maxHeight:fillHeight ? .infinity : chartHeight).padding(.top,6.6)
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
                }.frame(minHeight:chartHeight,maxHeight:fillHeight ? .infinity : chartHeight).padding(.top,6.6)
            }
            TrendRangePicker(ranges:ranges,selection:$presentation.range).padding(.top,8.4)
            if refreshFailed && !visible.isEmpty, let lastRefresh {
                Text("更新失败 · 保留上次曲线 · "+lastRefresh.formatted(date:.omitted,time:.shortened))
                    .font(.system(size:10.3)).foregroundStyle(Ink.muted).lineLimit(1)
                    .frame(height:23.4,alignment:.leading).padding(.top,3.75)
            } else {
                Text((partial.map {"部分持仓估值 · 至少 \($0)/\(expected) · "} ?? "")+chartStamp(visible)).font(.system(size:10.3)).foregroundStyle(Ink.muted).lineLimit(1)
                    .frame(height:23.4,alignment:.leading).padding(.top,3.75)
                    .help(chartStamp(visible))
            }
        }.foregroundStyle(Ink.text).padding(.horizontal,14.1).padding(.top,8.5).padding(.bottom,11.25)
            .frame(maxWidth:.infinity,maxHeight:fillHeight ? .infinity : nil,alignment:.leading).surface()
        .windowSheet(isPresented:$showingCoverage,width:480,height:520) {
            PortfolioCoveragePanel(bars:visible,positions:orderedPositions,quotes:store.data.quotes,
                                   close:{ showingCoverage=false })
        }
        .task(id:key+";"+String(presentation.isExpanded)+";"+String(fullscreen)) {
            // Only the visible presentation owns the refresh task.
            guard presentation.isExpanded == fullscreen else { return }
            if store.preview {
                let total=store.valuation.total.map {NSDecimalNumber(decimal:$0).doubleValue} ?? 0
                let day=store.valuation.dayComplete && conversionRate>0
                    ? NSDecimalNumber(decimal:store.valuation.day).doubleValue/conversionRate : nil
                bars=PortfolioHistory.preview(totalUSD:conversionRate>0 ? total/conversionRate : 0,range:range,change:day)
                loading=false; return
            }
            let positions=orderedPositions, cash=store.state.cash, fx=store.data.fx, quotes=store.data.quotes
            let period=["5分钟":"5m","1小时":"1h","全天":"1d","5日":"5d","日K":"day","周K":"week","月K":"month"][range] ?? "1d"
            let identity=PortfolioTrendSignature.make(positions:positions,cash:cash,fx:nil,currency:.usd,range:range,preview:false)
            if barsIdentity != identity {
                bars=[]; lastRefresh=nil; barsIdentity=identity
            }
            loading=true; refreshFailed=false
            guard !positions.isEmpty else { loading=false; return }
            while !Task.isCancelled {
                let result=await PortfolioHistory.portfolio(positions,cash:cash,fx:fx,period:period,quoteHints:quotes,unwindowedShort:true)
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
