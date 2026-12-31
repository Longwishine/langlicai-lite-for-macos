import Foundation

/// The Android PortfolioAssetSnapshot v1 format published to OneDrive.
enum AndroidPortfolioAsset {
    static func encode(state:LedgerState, quotes:[String:Quote], fx:FX?, advanced:Bool, now:Date=Date()) throws -> Data {
        func instant(_ date:Date) -> String {
            let formatter=ISO8601DateFormatter()
            formatter.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
            return formatter.string(from:date)
        }
        let positions:[[String:Any]]=state.holdings.sorted {$0.symbol<$1.symbol}.map { position in
            let market=position.currency == .cny ? "CN" : position.currency == .hkd ? "HK" : "US"
            return ["market":market,"symbol":position.symbol,"quoteCurrency":position.currency.rawValue,
                    "quantity":decimalText(position.shares),
                    "tencentQuoteCode":MarketService.code(position.symbol) as Any? ?? NSNull()]
        }
        let cash:[[String:String]]=state.cash.filter {$0.value != 0}.sorted {$0.key.rawValue<$1.key.rawValue}
            .map {["currency":$0.key.rawValue,"amount":decimalText($0.value)]}
        let valuation=Valuation.calculate(state,quotes:quotes,fx:fx,currency:.cny)
        var reference:Any=NSNull()
        if let total=valuation.total {
            var scaled=total*100, rounded=Decimal()
            NSDecimalRound(&rounded,&scaled,0,.plain)
            let oldest=state.holdings.compactMap {quotes[$0.symbol]?.sourceTime}.min()
            let usedFX=state.holdings.contains {$0.currency != .cny} ||
                state.cash.contains {$0.key != .cny && $0.value != 0}
            reference=["currency":"CNY","amountMinor":decimalText(rounded),
                       "oldestQuoteAt":oldest.map(instant) as Any? ?? NSNull(),
                       "fxAt":(usedFX ? fx?.sourceTime : nil).map(instant) as Any? ?? NSNull()] as [String:Any]
        }
        let root:[String:Any]=["schemaVersion":1,"kind":"stockAccountHoldings","capturedAt":instant(now),
                               "quoteMode":advanced ? "extended" : "regular","positions":positions,
                               "cash":cash,"referenceValuation":reference]
        return try JSONSerialization.data(withJSONObject:root,options:[.sortedKeys])
    }
}
