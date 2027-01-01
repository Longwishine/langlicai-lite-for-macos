import Foundation

enum LiveTrendSampling {
    struct RegularSession {
        let currency:Currency
        let calendar:Calendar
        let day:Date
        let close:Date
        private let intervals:[Range<Date>]
        init(currency:Currency,calendar:Calendar,day:Date,close:Date) {
            self.currency=currency; self.calendar=calendar; self.day=day; self.close=close
            func at(_ minute:Int) -> Date? {
                calendar.date(bySettingHour:minute/60,minute:minute%60,second:0,of:day)
            }
            func range(_ start:Int,_ end:Int) -> Range<Date>? {
                guard let a=at(start), let b=at(end), a<b else { return nil }
                return a..<b
            }
            func untilClose(_ start:Int) -> Range<Date>? {
                guard let a=at(start), a<close else { return nil }
                return a..<close
            }
            switch currency {
            case .usd:
                intervals=[untilClose(570)].compactMap {$0}
            case .cny:
                intervals=[range(555,565),range(570,690),range(780,900)].compactMap {$0}
            case .hkd:
                let end=calendar.component(.hour,from:close)*60+calendar.component(.minute,from:close)
                intervals=end<780 ? [untilClose(540)].compactMap {$0} : [range(540,720),untilClose(780)].compactMap {$0}
            }
        }
        func contains(_ now:Date) -> Bool {
            intervals.contains { $0.contains(now) }
        }
    }
    static func session(_ now:Date,_ currency:Currency) -> RegularSession? {
        guard ExchangeCalendar.tradingDay(now,currency) else { return nil }
        let calendar=ExchangeCalendar.calendar(currency)
        return RegularSession(currency:currency,calendar:calendar,day:calendar.startOfDay(for:now),
                              close:ExchangeCalendar.close(now,currency))
    }
    static func regular(_ now:Date,_ currency:Currency) -> Bool {
        session(now,currency)?.contains(now) ?? false
    }
    static func quoteUsable(_ stamp:Date,now:Date,currency:Currency,multiple:Bool) -> Bool {
        guard stamp<=now else { return false }
        let c=ExchangeCalendar.calendar(currency)
        if regular(now,currency) {
            return c.isDate(stamp,inSameDayAs:now) && now.timeIntervalSince(stamp)<=900
        }
        guard multiple else { return false }
        let minute=c.component(.hour,from:now)*60+c.component(.minute,from:now)
        let open=currency == .usd ? 570 : currency == .hkd ? 540 : 555
        let expected=ExchangeCalendar.tradingDay(now,currency) && minute>=open
            ? c.startOfDay(for:now) : ExchangeCalendar.previous(now,currency)
        return expected.map { c.isDate(stamp,inSameDayAs:$0) } ?? false
    }
    static func visibleSamples(_ samples:[AssetSample],since start:Date,bucket:TimeInterval) -> [AssetSample] {
        guard bucket>0 else { return [] }
        var low=0,high=samples.count
        while low<high {
            let mid=(low+high)/2
            if samples[mid].date<start { low=mid+1 } else { high=mid }
        }
        var result:[AssetSample]=[], previous:Double?
        for sample in samples[low...] where sample.origin=="regularLive" {
            let key=floor(sample.date.timeIntervalSince1970/bucket)
            if key==previous && !result.isEmpty { result[result.count-1]=sample }
            else { result.append(sample); previous=key }
        }
        return result
    }
    static func sample(state:LedgerState,quotes:[String:Quote],fx:FX?,now:Date) -> AssetSample? {
        let positions=state.holdings
        guard !positions.isEmpty else { return nil }
        let markets=Set(positions.map(\.currency))
        if markets.count==1 {
            guard let market=markets.first, regular(now,market) else { return nil }
        } else if !markets.contains(where:{regular(now,$0)}) { return nil }
        let currencies=markets.union(state.cash.filter {$0.value != 0}.keys)
        if currencies.contains(where:{$0 != .usd}) {
            guard let fx,
                  (0...604800).contains(now.timeIntervalSince(fx.sourceTime)) else { return nil }
        }
        func usd(_ value:Decimal,_ currency:Currency) -> Decimal? {
            if value==0 || currency == .usd { return value }
            return fx?.safeConvert(value,from:currency,to:.usd)
        }
        var total:Decimal=0
        for (currency,value) in state.cash {
            guard let amount=usd(value,currency) else { return nil }
            total += amount
        }
        for position in positions {
            guard let quote=quotes[position.symbol], quote.price>0,
                  quoteUsable(quote.sourceTime,now:now,currency:position.currency,multiple:markets.count>1),
                  let amount=usd(position.shares*quote.price,position.currency) else { return nil }
            total += amount
        }
        return AssetSample(date:now,usd:total,origin:"regularLive")
    }
}
