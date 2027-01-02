import Foundation

/// Pure BOATS selection rules corresponding to Android NightQuotePolicy.
enum NightQuotePolicy {
    struct Tick:Equatable {
        let ticker:String
        let price:Decimal
        let time:Date
        var volume:Decimal?=nil
    }
    struct Regular:Equatable {
        let ticker:String?
        let price:Decimal
        let time:Date
    }
    struct Window:Equatable {
        let start:Date
        let end:Date
        let close:Date
    }
    struct Selection:Equatable {
        let price:Decimal
        let baseline:Decimal?
        let time:Date
        let start:Date
        let phase:ExchangeCalendar.Phase
        let frozen:Bool
        let cached:Bool
        let source:String
    }
    private static func positive(_ value:Decimal?) -> Bool {
        guard let value, !value.isNaN, value>0 else { return false }
        // Decimal preserves numeric value, but may discard input trailing zeroes.
        let text=NSDecimalNumber(decimal:value).stringValue.lowercased()
        let mantissa=text.split(separator:"e",maxSplits:1).first.map(String.init) ?? text
        let digits=mantissa.filter {$0.isNumber}.drop(while:{$0=="0"})
        return !digits.isEmpty && digits.count<=24
    }
    static func window(at now:Date) -> Window? {
        let phase=ExchangeCalendar.phase(now)
        guard phase == .night || phase == .pre,
              let last=ExchangeCalendar.latestClosed(now,.usd) else { return nil }
        let cal=ExchangeCalendar.calendar(.usd), today=cal.startOfDay(for:now)
        if phase == .pre {
            let early=ExchangeCalendar.at(today,minute:239,currency:.usd)
            guard ExchangeCalendar.phase(early) == .night else { return nil }
        }
        let tradeDay:Date
        if phase == .night && cal.component(.hour,from:now)>=20 {
            guard let next=cal.date(byAdding:.day,value:1,to:today) else { return nil }
            tradeDay=next
        } else { tradeDay=today }
        guard let prior=cal.date(byAdding:.day,value:-1,to:tradeDay) else { return nil }
        return Window(start:ExchangeCalendar.at(prior,minute:1200,currency:.usd),
                      end:ExchangeCalendar.at(tradeDay,minute:240,currency:.usd),
                      close:ExchangeCalendar.close(last,.usd))
    }
    private static func validRegular(_ value:Regular?,now:Date,close:Date) -> Bool {
        guard let value, positive(value.price), value.time.timeIntervalSince1970>0,
              value.time<=now, value.time<=close else { return false }
        let cal=ExchangeCalendar.calendar(.usd)
        return cal.isDate(value.time,inSameDayAs:close) &&
            value.time>=ExchangeCalendar.at(close,minute:570,currency:.usd)
    }
    static func select(symbol:String,boat:Tick?,primary:[Tick],scanner:Regular?,now:Date) -> Selection? {
        guard let window=window(at:now), let boat, boat.ticker=="BOATS:"+symbol,
              positive(boat.price), boat.time>=window.start, boat.time<window.end,
              boat.time<=now.addingTimeInterval(5),
              symbol != "ANT" || positive(boat.volume) else { return nil }
        let trusted=validRegular(scanner,now:now,close:window.close) ? scanner : nil
        let candidates=primary.filter { tick in
            guard ["NASDAQ:","NYSE:","AMEX:"].contains(where:{tick.ticker==$0+symbol}),
                  trusted?.ticker==nil || trusted?.ticker==tick.ticker,
                  symbol != "ANT" || positive(tick.volume) else { return false }
            return validRegular(Regular(ticker:tick.ticker,price:tick.price,time:tick.time),now:now,close:window.close)
        }
        let baseline=candidates.count==1 ? candidates[0].price : trusted?.price
        let frozen=ExchangeCalendar.phase(now) == .pre
        let reference=frozen ? window.end : now
        return Selection(price:boat.price,baseline:baseline,time:boat.time,start:window.close,
                         phase:frozen ? .pre : .night,frozen:frozen,
                         cached:reference.timeIntervalSince(boat.time)>900,source:"TradingView BOATS")
    }
}
