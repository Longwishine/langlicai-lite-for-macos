import Foundation

/// Reuse formatters for axis and cursor labels. DateFormatter construction is
/// expensive during pointer movement; the lock also protects shared instances.
final class FinancialDateLabels: @unchecked Sendable {
    static let shared=FinancialDateLabels()
    private struct Key:Hashable { let zone:String; let pattern:String }
    private let lock=NSLock()
    private var formatters:[Key:DateFormatter]=[:]

    func string(_ date:Date,zone:TimeZone,pattern:String) -> String {
        let key=Key(zone:zone.identifier,pattern:pattern)
        lock.lock()
        defer { lock.unlock() }
        let formatter:DateFormatter
        if let existing=formatters[key] { formatter=existing }
        else {
            let created=DateFormatter()
            created.locale=Locale(identifier:"en_US_POSIX")
            created.timeZone=zone
            created.dateFormat=pattern
            if formatters.count>=64 { formatters.removeAll(keepingCapacity:true) }
            formatters[key]=created
            formatter=created
        }
        return formatter.string(from:date)
    }
}

enum FinancialRange: String, CaseIterable {
    case minutes5="5分钟", hour="1小时", day="全天", fiveDays="5日"
    case daily="日K", weekly="周K", monthly="月K", quarterly="季K", yearly="年K"
    case minute1="1分", minute5="5分", minute15="15分", minute30="30分", minute60="60分", minute120="120分"

    var minuteKey:String? {
        switch self {
        case .minute1: return "m1"
        case .minute5: return "m5"
        case .minute15: return "m15"
        case .minute30: return "m30"
        case .minute60: return "m60"
        case .minute120: return "m120"
        default: return nil
        }
    }
    var historyKey:String? {
        if let minuteKey { return minuteKey }
        switch self {
        case .daily: return "day"
        case .weekly: return "week"
        case .monthly: return "month"
        case .quarterly: return "season"
        case .yearly: return "year"
        default: return nil
        }
    }
    static func stockOptions(_ currency:Currency) -> [FinancialRange] {
        [.day,.fiveDays,.daily,.weekly,.monthly] +
            (currency == .usd ? [.quarterly,.yearly] : currency == .cny ? [.minute1,.minute5,.minute15,.minute30,.minute60,.minute120] : [])
    }

    init(_ title:String) {
        self = FinancialRange(rawValue:title) ?? (title=="分时" ? .day : title=="五日" ? .fiveDays : .day)
    }
    var candle:Bool { historyKey != nil }
    var span:TimeInterval? {
        switch self {
        case .minutes5: return 300
        case .hour: return 3600
        default: return nil
        }
    }
    var bucket:TimeInterval {
        switch self {
        case .minutes5: return 5
        case .hour, .day: return 60
        case .fiveDays: return 1800
        default: return 0
        }
    }
}

/// Shared time and price projection for the screen and exported charts.
struct FinancialPlot {
    // Android shows up to 120 downloaded stock bars and 60 portfolio periods.
    static let stockCandleLimit=120
    static let portfolioCandleLimit=60
    static func candleLimit(stock:Bool) -> Int {
        stock ? stockCandleLimit : portfolioCandleLimit
    }
    func candleBodyWidth(plotWidth:CGFloat) -> CGFloat {
        let step=plotWidth/CGFloat(max(1,slots.count))
        return stock ? min(12,max(1,step*0.70)) : min(12,max(1,step*0.64))
    }
    let range:FinancialRange
    let markets:Set<Currency>
    let bars:[TrendBar]
    let slots:[Date]
    let start:Date
    let end:Date
    let lower:Double
    let upper:Double
    let priceLow:Double
    let priceHigh:Double
    let axisLabelCharacterCount:Int
    let stock:Bool
    private let fractions:[Double]
    private let segmentStarts:[Bool]

    private static func coverage(_ bar:TrendBar) -> Set<Int>? {
        bar.valuationInputs.map {Set($0.map(\.positionIndex))}
    }
    private static func coverageChanged(_ a:TrendBar,_ b:TrendBar) -> Bool {
        let left=coverage(a), right=coverage(b)
        if let left, let right { return left != right }
        // Local samples may lack constituent metadata. A marked partial
        // observation cannot be joined to an unqualified complete sample.
        return (left == nil) != (right == nil) &&
            (a.source?.contains("部分估值")==true || b.source?.contains("部分估值")==true)
    }

    static func number(_ value:Double) -> String {
        guard value.isFinite else { return "—" }
        return value.formatted(.number.locale(Locale(identifier:"en_US")).precision(.fractionLength(2)).grouping(.automatic))
    }

    static func groupingMarket(_ markets:Set<Currency>) -> Currency {
        markets.contains(.cny) ? .cny : markets.contains(.hkd) ? .hkd : .usd
    }
    static func primaryMarket(_ markets:Set<Currency>) -> Currency {
        markets.contains(.usd) ? .usd : markets.contains(.hkd) ? .hkd : .cny
    }
    static func key(_ date:Date, range:FinancialRange, markets:Set<Currency>) -> Date {
        let c=ExchangeCalendar.calendar(groupingMarket(markets))
        var grouped=date
        if markets == Set([Currency.usd]), ExchangeCalendar.phase(date) == .night {
            let us=ExchangeCalendar.calendar(.usd)
            let minute=us.component(.hour,from:date)*60+us.component(.minute,from:date)
            let day=us.startOfDay(for:date)
            let target=minute>=1200 ? us.date(byAdding:.day,value:1,to:day) ?? day : day
            grouped=us.date(bySettingHour:4,minute:0,second:0,of:target) ?? target
        }
        let day=c.startOfDay(for:grouped)
        switch range {
        case .weekly:
            let offset=(c.component(.weekday,from:day)+5)%7
            return c.date(byAdding:.day,value:-offset,to:day)!
        case .monthly:
            return c.date(from:c.dateComponents([.year,.month],from:day))!
        case .quarterly:
            let year=c.component(.year,from:day), month=c.component(.month,from:day)
            return c.date(from:DateComponents(year:year,month:((month-1)/3)*3+1,day:1))!
        case .yearly:
            return c.date(from:DateComponents(year:c.component(.year,from:day),month:1,day:1))!
        default: return range.minuteKey != nil ? date : day
        }
    }
    static func slots(observed:[Date], range:FinancialRange, markets:Set<Currency>) -> [Date] {
        guard let first=observed.first, let last=observed.last else { return [] }
        if range.minuteKey != nil { return Array(observed.suffix(portfolioCandleLimit)) }
        let c=ExchangeCalendar.calendar(groupingMarket(markets))
        let scope=markets.isEmpty ? Set([Currency.usd]) : markets
        let present=Set(observed)
        var result:[Date]=[], day=first
        while day<=last && result.count<100_000 {
            // Compare the same civil date in each exchange's own time zone.
            let components=c.dateComponents([.year,.month,.day],from:day)
            let include=range != .daily || present.contains(day) || scope.contains { market in
                guard let local=ExchangeCalendar.calendar(market).date(from:components) else { return false }
                return ExchangeCalendar.tradingDay(local,market)
            }
            if include { result.append(day) }
            let component:Calendar.Component=[.monthly,.quarterly,.yearly].contains(range) ? .month : .day
            let step=range == .weekly ? 7 : range == .quarterly ? 3 : range == .yearly ? 12 : 1
            guard let next=c.date(byAdding:component,value:step,to:day), next>day else { break }
            day=next
        }
        return Array(result.suffix(portfolioCandleLimit))
    }

    init(bars input:[TrendBar], range:FinancialRange, markets:Set<Currency>, rate:Double=1, stock:Bool=false, fillCalendarGaps:Bool=false, indexZone:TimeZone?=nil) {
        self.range=range; self.markets=markets; self.stock=stock
        let valid=input.filter {
            $0.date.timeIntervalSince1970.isFinite && [$0.open,$0.high,$0.low,$0.close].allSatisfy { $0.isFinite && $0>0 } &&
            $0.high>=max($0.open,$0.close) && $0.low<=min($0.open,$0.close)
        }.sorted {$0.date<$1.date}
        let scaled=valid.map { TrendBar(date:$0.date,open:$0.open*rate,high:$0.high*rate,low:$0.low*rate,close:$0.close*rate,source:$0.source,valuationInputs:$0.valuationInputs) }
            .filter { $0.open.isFinite && $0.high.isFinite && $0.low.isFinite && $0.close.isFinite && $0.low>0 }
        var values:[TrendBar]=[], keys:[Date]=[]
        if range.candle && stock {
            // Stock history already contains bars for the requested period.
            // Keep each provider bar intact, as the Android stock plot does.
            // The last valid row at an identical timestamp wins.
            var byTime:[Date:TrendBar]=[:]
            for bar in scaled { byTime[bar.date]=bar }
            values=Array(byTime.values.sorted {$0.date<$1.date}.suffix(Self.stockCandleLimit))
            keys=values.map(\.date)
        } else if range.candle {
            var grouped:[Date:TrendBar]=[:]
            for bar in scaled {
                let k=Self.key(bar.date,range:range,markets:markets)
                if var old=grouped[k] {
                    if Self.coverageChanged(old,bar) {
                        // An OHLC range across different portfolios has no
                        // consistent basis. Keep the latest coverage segment.
                        grouped[k]=bar
                        continue
                    }
                    old.high=max(old.high,bar.high); old.low=min(old.low,bar.low)
                    old.close=bar.close; old.date=bar.date; old.source=bar.source
                    old.valuationInputs=bar.valuationInputs; grouped[k]=old
                } else { grouped[k]=bar }
            }
            let observed=grouped.keys.sorted()
            // Android's precomputed portfolio candles use the observed keys directly.
            // Gap-filled slots are used only for the raw sample fallback.
            keys=fillCalendarGaps && !stock
                ? Self.slots(observed:observed,range:range,markets:markets)
                : Array(observed.suffix(Self.candleLimit(stock:stock)))
            values=keys.compactMap { grouped[$0] }
        } else {
            // The last observation at an identical timestamp wins.
            var byTime:[Date:TrendBar]=[:]
            for bar in scaled { byTime[bar.date]=bar }
            values=byTime.values.sorted {$0.date<$1.date}
            if let span=range.span, let last=values.last, let first=values.first, last.date.timeIntervalSince(first.date)>=span {
                values=values.filter {$0.date>=last.date.addingTimeInterval(-span)}
            }
        }
        bars=values; slots=keys
        let first=values.first?.date ?? Date(timeIntervalSince1970:0)
        let last=values.last?.date ?? first
        var left=first, right=last
        if let span=range.span {
            if last.timeIntervalSince(first)<span { right=first.addingTimeInterval(span) }
            else { left=last.addingTimeInterval(-span) }
        } else if range == .day, !values.isEmpty, !stock {
            let market=Self.primaryMarket(markets)
            let open=ExchangeCalendar.at(last,minute:570,currency:market)
            if ExchangeCalendar.tradingDay(last,market) {
                if open<=last { left=open }
                right=max(last,ExchangeCalendar.close(last,market))
            }
        }
        start=left; end=right
        var compressed:[Date:Double]=[:]
        if (range == .fiveDays || (stock && range == .day)), values.count>1 {
            var c=ExchangeCalendar.calendar(Self.primaryMarket(markets))
            if let indexZone { c.timeZone=indexZone }
            var positions=[Double](repeating:0,count:values.count)
            if stock {
                let market=Self.primaryMarket(markets)
                // Global index sessions use the observed local-minute span.
                // Exchange stocks use their regular session length.
                let stride:Double
                if let indexZone {
                    if indexZone.identifier.contains("/") {
                        let minutes=values.map {
                            c.component(.hour,from:$0.date)*60+c.component(.minute,from:$0.date)
                        }
                        stride=Double((minutes.max() ?? 0)-(minutes.min() ?? 0))
                    } else { stride=540 }
                } else { stride=market == .usd ? 390 : market == .hkd ? 330 : 240 }
                var offset=0.0
                for i in values.indices {
                    if i>0 && !c.isDate(values[i-1].date,inSameDayAs:values[i].date) { offset+=stride+12 }
                    let minute=c.component(.hour,from:values[i].date)*60+c.component(.minute,from:values[i].date)
                    let lunch=indexZone != nil ? 1440 : market == .cny ? 690 : market == .hkd ? 720 : 1440
                    let pause=indexZone != nil ? 0 : market == .cny ? 90 : market == .hkd ? 60 : 0
                    positions[i]=offset+Double(minute-min(pause,max(0,minute-lunch)))
                }
                let first=positions.first ?? 0, span=max(1,(positions.last ?? 0)-first)
                for i in values.indices { compressed[values[i].date]=(positions[i]-first)/span }
            } else {
                for i in 1..<values.count {
                    positions[i]=positions[i-1]+(c.isDate(values[i-1].date,inSameDayAs:values[i].date) ? 1 : 6)
                }
                let total=max(1,positions.last ?? 1)
                for i in values.indices { compressed[values[i].date]=positions[i]/total }
            }
        }
        if range.candle {
            let indices=Dictionary(uniqueKeysWithValues:keys.enumerated().map {($0.element,$0.offset)})
            self.fractions=values.map {
                let k=stock ? $0.date : Self.key($0.date,range:range,markets:markets)
                return (Double(indices[k] ?? 0)+0.5)/Double(max(1,keys.count))
            }
        } else {
            let span=right.timeIntervalSince(left)
            self.fractions=values.map {
                compressed[$0.date] ?? (span>0 ? min(1,max(0,$0.date.timeIntervalSince(left)/span)) : 0.5)
            }
        }
        let market=Self.primaryMarket(markets)
        var calendar=ExchangeCalendar.calendar(market)
        if let indexZone { calendar.timeZone=indexZone }
        func tradingMinute(_ date:Date) -> Int {
            let minute=calendar.component(.hour,from:date)*60+calendar.component(.minute,from:date)
            let lunch=indexZone != nil ? 1440 : market == .cny ? 690 : market == .hkd ? 720 : 1440
            let pause=indexZone != nil ? 0 : market == .cny ? 90 : market == .hkd ? 60 : 0
            return minute-min(pause,max(0,minute-lunch))
        }
        var breaks=[Bool](repeating:false,count:values.count)
        if !values.isEmpty { breaks[0]=true }
        if values.count>1 {
            for i in 1..<values.count {
                let a=values[i-1].date, b=values[i].date
                breaks[i] = (!stock && !range.candle && Self.coverageChanged(values[i-1],values[i])) ||
                    !calendar.isDate(a,inSameDayAs:b) ||
                    (stock ? tradingMinute(b)-tradingMinute(a)>5 : b.timeIntervalSince(a)>(range == .minutes5 ? 180 : 600))
            }
        }
        self.segmentStarts=breaks
        // Portfolio intraday lines plot each observed valuation. Their scale
        // must follow those points even if a provider also supplies OHLC.
        let lineValues = !stock && !range.candle
        let lo=(lineValues ? values.map(\.close) : values.map(\.low)).min() ?? 0
        let hi=(lineValues ? values.map(\.close) : values.map(\.high)).max() ?? 0
        priceLow=lo; priceHigh=hi
        let mid=lo+(hi-lo)/2, half=max((hi-lo)*0.59,abs(mid)*0.000001,0.02)
        lower=mid-half; upper=mid+half
        axisLabelCharacterCount=(0...2).map { Self.number(mid+half-2*half*Double($0)/2).count }.max() ?? 8
    }
    func fraction(_ index:Int) -> Double {
        fractions.indices.contains(index) ? fractions[index] : 0.5
    }
    func startsSegment(_ index:Int) -> Bool {
        guard segmentStarts.indices.contains(index) else { return true }
        return segmentStarts[index]
    }
    func nearest(_ fraction:Double) -> Int? {
        guard !fractions.isEmpty, fraction.isFinite else { return nil }
        var lo=0, hi=fractions.count
        while lo<hi {
            let mid=(lo+hi)/2
            if fractions[mid]<fraction { lo=mid+1 } else { hi=mid }
        }
        if lo==0 { return 0 }
        if lo==fractions.count { return lo-1 }
        return fraction-fractions[lo-1] <= fractions[lo]-fraction ? lo-1 : lo
    }
    func nearest(to date:Date) -> Int? {
        guard !bars.isEmpty, date.timeIntervalSince1970.isFinite else { return nil }
        var lo=0, hi=bars.count
        while lo<hi {
            let mid=(lo+hi)/2
            if bars[mid].date<date { lo=mid+1 } else { hi=mid }
        }
        if lo==0 { return 0 }
        if lo==bars.count { return lo-1 }
        return date.timeIntervalSince(bars[lo-1].date)<=bars[lo].date.timeIntervalSince(date) ? lo-1 : lo
    }
    /// Intraday points require an exact timestamp. A candle may acquire a
    /// newer timestamp while remaining in the same trading period.
    func observation(matching date:Date) -> TrendBar? {
        guard date.timeIntervalSince1970.isFinite else { return nil }
        if let index=nearest(to:date), bars[index].date==date { return bars[index] }
        guard range.candle else { return nil }
        let period=Self.key(date,range:range,markets:markets)
        return bars.last { Self.key($0.date,range:range,markets:markets)==period }
    }
    func label(_ date:Date, pattern:String) -> String {
        let zone=range.candle ? ExchangeCalendar.calendar(Self.groupingMarket(markets)).timeZone :
            stock ? ExchangeCalendar.calendar(Self.primaryMarket(markets)).timeZone : .current
        let value=range.candle && !stock ? Self.key(date,range:range,markets:markets) : date
        return FinancialDateLabels.shared.string(value,zone:zone,pattern:pattern)
    }

    /// Align observations to exchange minutes. Optional leading backfill is an
    /// estimate with the original observation time retained in the inputs.
    static func weightedMinutes(series:[[TrendBar]],factors:[Double],cash:Double,
                                currencies:[Currency],activeMarkets:Bool=false,
                                allowPartial:Bool=false,backfillLeading:Bool=false) -> [TrendBar] {
        guard !series.isEmpty, series.count==factors.count, series.count==currencies.count,
              cash.isFinite, factors.allSatisfy({$0.isFinite && $0>0}) else { return [] }
        let calendars=Dictionary(uniqueKeysWithValues:Set(currencies).map {($0,ExchangeCalendar.calendar($0))})
        var sessions:[Currency:[Date:LiveTrendSampling.RegularSession]]=[:]
        var closedDays:[Currency:Set<Date>]=[:]
        func regular(_ date:Date,_ currency:Currency) -> Bool {
            guard let calendar=calendars[currency] else { return false }
            let day=calendar.startOfDay(for:date)
            if let session=sessions[currency]?[day] { return session.contains(date) }
            if closedDays[currency]?.contains(day)==true { return false }
            guard let session=LiveTrendSampling.session(date,currency) else {
                closedDays[currency,default:[]].insert(day); return false
            }
            sessions[currency,default:[:]][day]=session
            return session.contains(date)
        }
        let maps:[[Date:TrendBar]]=series.indices.map { i in
            var map:[Date:TrendBar]=[:]
            for bar in series[i].sorted(by:{$0.date<$1.date}) {
                guard bar.date.timeIntervalSince1970.isFinite, bar.close.isFinite, bar.close>0 else { continue }
                let t=Date(timeIntervalSince1970:floor(bar.date.timeIntervalSince1970/60)*60)
                let currency=currencies[i]
                if regular(t,currency) { map[t]=bar }
                else if activeMarkets, let session=sessions[currency]?[calendars[currency]!.startOfDay(for:t)],
                        t==session.close { map[t]=bar }
            }
            return map
        }
        guard maps.contains(where:{ !$0.isEmpty }),
              allowPartial || maps.allSatisfy({ !$0.isEmpty }) else { return [] }
        let markets=Set(currencies), primary=primaryMarket(markets)
        let times=Set(maps.flatMap { $0.keys }).sorted()
        let first=maps.map {$0.min(by:{$0.key<$1.key})?.value}
        var last=[TrendBar?](repeating:nil,count:maps.count), result:[TrendBar]=[]
        for t in times {
            var total=cash, covered=0
            for i in maps.indices {
                if let bar=maps[i][t] { last[i]=bar }
                if let bar=last[i] ?? (backfillLeading ? first[i] : nil) {
                    total+=bar.close*factors[i]; covered+=1
                }
            }
            let complete=covered==maps.count
            // Android's portfolio history uses the primary exchange's regular
            // session as its time axis for mixed markets. Still update carried
            // prices above outside that session so they are available when it opens.
            if covered>0 && (complete || allowPartial) && total.isFinite && total>0 &&
                (markets.count==1 || regular(t,primary)) {
                // A minute bucket may contain observations with seconds. Publish
                // no earlier than the latest constituent observation in it.
                let observedTime=last.compactMap {$0?.date}.max() ?? t
                let chosen=last.indices.map {last[$0] ?? (backfillLeading ? first[$0] : nil)}
                let sources=Set(chosen.compactMap {$0?.source}).sorted()
                let inputs:[TrendValuationInput]=last.enumerated().compactMap { index,bar in
                    guard let selected=bar ?? (backfillLeading ? first[index] : nil) else { return nil }
                    return TrendValuationInput(positionIndex:index,currency:currencies[index],observedAt:selected.date,
                        source:selected.source,carried:maps[index][t]==nil,backfilled:bar==nil)
                }
                let source:String?
                if !complete { source="部分估值 \(covered)/\(maps.count)" }
                else if inputs.contains(where:{$0.backfilled}) { source="含首期回填估值" }
                else { source=sources.isEmpty ? nil : sources.joined(separator:"/") }
                result.append(TrendBar(date:observedTime,open:total,high:total,low:total,close:total,
                                       source:source,
                                       valuationInputs:inputs))
            }
        }
        return result
    }

    /// Aggregate calendar bars. Missing periods carry the last complete OHLC,
    /// matching Android's floor-entry selection for each constituent.
    /// When explicitly enabled, backfillLeading estimates periods before a
    /// holding's first observation and preserves its original observation time.
    static func weightedCandles(series:[[TrendBar]], factors:[Double], cash:Double,
                                range:FinancialRange, markets:Set<Currency>,
                                currencies:[Currency]?=nil, allowPartial:Bool=false,
                                backfillLeading:Bool=false) -> [TrendBar] {
        guard range.candle, !series.isEmpty, series.count==factors.count,
              currencies == nil || currencies?.count==series.count,
              !allowPartial || currencies?.count==series.count,
              cash.isFinite, factors.allSatisfy({$0.isFinite && $0>0}) else { return [] }
        let maps:[[Date:TrendBar]]=series.map { rows in
            var map:[Date:TrendBar]=[:]
            // Resolve duplicate timestamps before reducing daily inputs into a
            // wider period. The last valid observation at a timestamp wins.
            var unique:[Date:TrendBar]=[:]
            for bar in rows {
                guard bar.date.timeIntervalSince1970.isFinite,
                      [bar.open,bar.high,bar.low,bar.close].allSatisfy({$0.isFinite && $0>0}),
                      bar.high>=max(bar.open,bar.close),bar.low<=min(bar.open,bar.close) else { continue }
                unique[bar.date]=bar
            }
            for bar in unique.values.sorted(by:{$0.date<$1.date}) {
                let periodKey=key(bar.date,range:range,markets:markets)
                if var old=map[periodKey] {
                    if coverageChanged(old,bar) {
                        map[periodKey]=bar
                        continue
                    }
                    old.high=max(old.high,bar.high); old.low=min(old.low,bar.low)
                    old.close=bar.close; old.date=bar.date; old.source=bar.source
                    old.valuationInputs=bar.valuationInputs
                    map[periodKey]=old
                } else { map[periodKey]=bar }
            }
            return map
        }
        guard maps.contains(where:{ !$0.isEmpty }),
              allowPartial || maps.allSatisfy({ !$0.isEmpty }) else { return [] }
        let sorted=maps.map {$0.keys.sorted()}
        let allKeys=Array(Set(maps.flatMap {$0.keys})).sorted().suffix(portfolioCandleLimit)
        var cursors=Array(repeating:0,count:maps.count), result:[TrendBar]=[]
        for key in allKeys {
            var o=cash,h=cash,l=cash,c=cash,covered=0,barTime=Date.distantPast, usedBackfill=false
            var inputs:[TrendValuationInput]=[]
            for i in maps.indices {
                guard !sorted[i].isEmpty else { continue }
                while cursors[i]+1<sorted[i].count && sorted[i][cursors[i]+1]<=key { cursors[i]+=1 }
                let k=sorted[i][cursors[i]]
                let leading=k>key
                guard (!leading || backfillLeading), let bar=maps[i][k] else { continue }
                if leading { usedBackfill=true }
                covered+=1
                if let currencies {
                    inputs.append(TrendValuationInput(positionIndex:i,currency:currencies[i],
                        observedAt:bar.date,source:bar.source,carried:k != key,backfilled:leading))
                }
                if !leading { barTime=max(barTime,bar.date) }
                let factor=factors[i]
                // Android selects the entire floor candle, or the first candle
                // for leading backfill. Preserve its observation metadata.
                o+=bar.open*factor; h+=bar.high*factor; l+=bar.low*factor; c+=bar.close*factor
            }
            let complete=covered==maps.count
            if covered>0 && (complete || allowPartial) && l>0 && [o,h,l,c].allSatisfy(\.isFinite) {
                let source=complete ? (usedBackfill ? "含首期回填估值" : nil)
                    : "部分估值 \(covered)/\(maps.count)"
                result.append(TrendBar(date:barTime,open:o,high:max(h,o,c),low:min(l,o,c),close:c,
                    source:source,valuationInputs:currencies == nil ? nil : inputs))
            }
        }
        return result
    }
}
