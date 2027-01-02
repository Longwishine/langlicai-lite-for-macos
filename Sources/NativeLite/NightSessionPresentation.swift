import Foundation

extension NightEvidenceStatus {
    var rowLabel:String? {
        switch self {
        case .noTrade: return "夜盘暂未成交"
        case .unavailable: return "夜盘暂未获取报价"
        case .trading, .snapshot: return nil
        }
    }
}

extension PortfolioStore {
    func nightRowLabel(_ symbol:String, regularOnly:Bool, now:Date=Date()) -> String? {
        guard advanced, !preview, !regularOnly, currencyForSymbol(symbol) == .usd,
              ExchangeCalendar.phase(now) == .night,
              let report=nightReports[symbol], report.isCurrent(at:now) else { return nil }
        // An adopted live quote takes precedence over an older provider report.
        if let mark=valuationMark(symbol,now:now), mark.phase == .night,
           !mark.source.contains("继承估值") { return nil }
        return report.status.rowLabel
    }
}
