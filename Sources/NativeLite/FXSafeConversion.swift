import Foundation

extension FX {
    /// Converts using only the rates needed by the requested currency pair.
    func safeConvert(_ value:Decimal,from:Currency,to:Currency) -> Decimal? {
        guard !value.isNaN else { return nil }
        if value == 0 || from == to { return value }
        func rate(_ currency:Currency) -> Decimal? {
            let value:Decimal
            switch currency {
            case .usd: value=1
            case .cny: value=cny
            case .hkd: value=hkd
            }
            return !value.isNaN && value > 0 ? value : nil
        }
        guard let source=rate(from), let target=rate(to) else { return nil }
        let result=value/source*target
        return result.isNaN ? nil : result
    }
}
