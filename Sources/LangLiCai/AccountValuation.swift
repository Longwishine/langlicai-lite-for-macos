import Foundation
import LedgerCore

struct AccountValuation {
    let cash: Decimal?
    let market: Decimal?
    let profit: Decimal?
    let missingQuotes: Int
    let missingRates: Bool
    let oldestQuoteAt: Date?
    let ratesAt: Date?

    var total: Decimal? {
        guard let cash, let market else { return nil }
        return cash + market
    }

    init(ledger: Ledger, quotes: [String: MarketQuote], currency: Currency, rates: TencentExchangeRates?) {
        var cash: Decimal = 0
        var market: Decimal = 0
        var profit: Decimal = 0
        var missingCashRates = false
        var missingMarketRates = false
        var missingQuotes = 0
        var oldestQuote: Date?
        var usedRates = false

        func convert(_ value: Decimal, from source: Currency) -> Decimal? {
            guard source != currency, value != 0 else { return value }
            guard let rates else { return nil }
            usedRates = true
            return rates.convert(value, from: source, to: currency)
        }

        for (source, balance) in ledger.cash {
            if let amount = convert(balance, from: source) { cash += amount }
            else { missingCashRates = true }
        }
        for position in ledger.positions.values where position.shares > 0 {
            guard let quote = quotes[position.symbol], !quote.price.isNaN, quote.price > 0 else {
                missingQuotes += 1
                continue
            }
            oldestQuote = min(oldestQuote ?? quote.timestamp, quote.timestamp)
            let value = quote.price * position.shares
            guard let convertedValue = convert(value, from: position.currency),
                  let convertedProfit = convert(value - position.cost, from: position.currency) else {
                missingMarketRates = true
                continue
            }
            market += convertedValue
            profit += convertedProfit
        }

        self.cash = missingCashRates ? nil : cash
        self.market = missingQuotes == 0 && !missingMarketRates ? market : nil
        self.profit = missingQuotes == 0 && !missingMarketRates ? profit : nil
        self.missingQuotes = missingQuotes
        missingRates = missingCashRates || missingMarketRates
        oldestQuoteAt = oldestQuote
        ratesAt = usedRates ? rates?.sourceTime : nil
    }
}
