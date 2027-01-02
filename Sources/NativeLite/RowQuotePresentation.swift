import Foundation

/// Row cards may show a fresh perpetual mark during the weekend. Portfolio
/// valuation continues to use its independent spot-only quote selection.
enum RowQuotePresentation {
    static func select(regular:Quote?,standard:Quote?,activeExtended:Bool,regularOnly:Bool,
                       live:WeekendQuote?,context:WeekendMarket.ValuationContext?,now:Date) -> Quote? {
        guard let regular else { return standard }
        if regularOnly { return regular }
        guard !activeExtended, let context,
              let mark=WeekendMarket.liveMark(live,now:now,context:context) else { return standard ?? regular }
        var quote=regular
        quote.price=mark.price; quote.previousClose=regular.price
        quote.sourceTime=mark.time; quote.fetchedAt=mark.time; quote.vendor=mark.source
        return quote
    }
}

extension PortfolioStore {
    func rowDisplayQuote(_ symbol:String,regularOnly:Bool=false,now:Date=Date()) -> Quote? {
        let standard=displayQuote(symbol,regularOnly:regularOnly,now:now)
        guard advanced, !preview, !regularOnly, currencyForSymbol(symbol) == .usd else { return standard }
        let extended=valuationMark(symbol,now:now)
        if let extended, extended.snapshot {
            var quote=extended.quote
            quote.vendor=extended.source.hasSuffix("快照") ? extended.source : extended.source+"快照"
            return quote
        }
        return RowQuotePresentation.select(regular:data.quotes[symbol],standard:standard,
            activeExtended:extended != nil,regularOnly:false,
            live:weekendQuotes[symbol],context:WeekendMarket.context(now:now),now:now)
    }
}
