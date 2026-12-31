import SwiftUI

/// Determines whether a smart mark belongs to the session currently being shown.
/// An inherited mark keeps its original timestamp and is explicitly identified.
enum HeatmapQuoteValidity {
    enum Disposition:Equatable {
        case live
        case inherited(String)
    }
    static func disposition(_ quote:Quote,now:Date) -> Disposition? {
        guard quote.price>0, quote.sourceTime<=now,
              quote.sourceTime > .distantPast.addingTimeInterval(86400) else { return nil }
        let stamp=quote.sourceTime, age=now.timeIntervalSince(stamp)
        let phase=ExchangeCalendar.phase(now), sourcePhase=ExchangeCalendar.phase(stamp)
        if let (start,end)=ExchangeCalendar.weekendWindow(now) {
            if stamp>=start && stamp<end && age<=60 { return .live }
            if let last=ExchangeCalendar.latestClosed(now,.usd) {
                let close=ExchangeCalendar.close(last,.usd)
                if stamp>=close && stamp<=start.addingTimeInterval(1200) &&
                    (sourcePhase == .post || stamp==close) &&
                    ExchangeCalendar.calendar(.usd).isDate(stamp,inSameDayAs:last) {
                    return .inherited("盘后收盘")
                }
            }
            return nil
        }
        if [.pre,.post,.night].contains(phase), sourcePhase==phase, age<=900 { return .live }
        if phase == .pre && sourcePhase == .night {
            let cal=ExchangeCalendar.calendar(.usd), day=cal.startOfDay(for:now)
            guard let previous=cal.date(byAdding:.day,value:-1,to:day) else { return nil }
            let start=ExchangeCalendar.at(previous,minute:1200,currency:.usd)
            let end=ExchangeCalendar.at(day,minute:240,currency:.usd)
            if stamp>=start && stamp<end { return .inherited("夜盘收盘") }
        }
        return nil
    }
    static func validRegular(_ quote:Quote,now:Date) -> Bool {
        !isSmartSource(quote) && quote.price>0 && quote.sourceTime<=now &&
            quote.sourceTime > .distantPast.addingTimeInterval(86400)
    }
    static func isSmartSource(_ quote:Quote) -> Bool {
        guard let vendor=quote.vendor else { return false }
        return ["TradingView","BOATS","百度股市通","腾讯自选股","东方财富快照",
                "Trade.xyz 标记价","Binance TradFi 标记价","Polymarket 标记价"].contains(vendor)
    }
}

@MainActor final class HeatmapQuoteBook:ObservableObject {
    @Published var regularQuotes:[String:Quote]=[:]
    @Published var smartQuotes:[String:Quote]=[:]
    @Published var quotes:[String:Quote]=[:]
    @Published var returns:[String:Double]=[:]
    @Published var status=""
    @Published var scope="美股"
    @Published var period="1D"
    @Published var smart=false
    @Published var weights:[String:Double]=[:]
    @Published var positions:[String:Position]=[:]
    @Published var fx:FX?

    func smartDisposition(for symbol:String,now:Date=Date()) -> HeatmapQuoteValidity.Disposition? {
        guard smart, currencyForSymbol(symbol) == .usd, let mark=smartQuotes[symbol],
              mark.symbol==symbol else { return nil }
        return HeatmapQuoteValidity.disposition(mark,now:now)
    }
    func quote(for symbol:String,now:Date=Date()) -> Quote? {
        if smartDisposition(for:symbol,now:now) != nil { return smartQuotes[symbol] }
        guard let quote=regularQuotes[symbol], quote.symbol==symbol,
              HeatmapQuoteValidity.validRegular(quote,now:now) else { return nil }
        return quote
    }
    /// Refresh the display snapshot after a batch or a session boundary.
    func refresh(now:Date=Date()) {
        var selected:[String:Quote]=[:]
        for symbol in Set(regularQuotes.keys).union(smartQuotes.keys) {
            if let quote=quote(for:symbol,now:now) { selected[symbol]=quote }
        }
        quotes=selected
    }
    /// Accept only the regular feed here. Smart marks remain in their own
    /// session-scoped collection and can never become the regular fallback.
    func mergeRegular(_ quote:Quote,now:Date=Date()) {
        guard HeatmapQuoteValidity.validRegular(quote,now:now),
              quote.sourceTime >= (regularQuotes[quote.symbol]?.sourceTime ?? .distantPast) else { return }
        regularQuotes[quote.symbol]=quote
        refresh(now:now)
    }
    func change(for symbol:String,now:Date=Date()) -> Double? {
        if period=="开仓至今" {
            guard let position=positions[symbol], position.cost>0, let quote=quote(for:symbol,now:now) else { return nil }
            return NSDecimalNumber(decimal:(quote.price*position.shares-position.cost)/position.cost*100).doubleValue
        }
        if period=="1D" {
            guard let quote=quote(for:symbol,now:now), let base=quote.previousClose, base>0 else { return nil }
            return NSDecimalNumber(decimal:(quote.price-base)/base*100).doubleValue
        }
        let quote=quote(for:symbol,now:now)
        let embedded:Double?
        switch period {
        case "5D": embedded=quote?.fiveDay
        case "10D": embedded=quote?.tenDay
        case "年初至今": embedded=quote?.year
        case "5分钟": embedded=quote?.fiveMinute
        default: embedded=nil
        }
        return [embedded,returns[symbol]].compactMap {$0}.first {$0.isFinite}
    }
    func area(for symbol:String,now:Date=Date()) -> Double? {
        let value:Double?
        if scope=="持仓", let position=positions[symbol], let quote=quote(for:symbol,now:now) {
            let amount=position.shares*quote.price
            let usd:Decimal?
            if position.currency == .usd { usd=amount }
            else if let fx, fx.cny>0, fx.hkd>0 { usd=fx.convert(amount,from:position.currency,to:.usd) }
            else { usd=nil }
            value=usd.map {NSDecimalNumber(decimal:$0).doubleValue}
        } else if scope=="持仓" { value=nil }
        else { value=quote(for:symbol,now:now)?.capitalization }
        return value.flatMap {$0.isFinite && $0>0 ? $0 : nil}
    }
}
