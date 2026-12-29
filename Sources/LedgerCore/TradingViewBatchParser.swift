import Foundation

public struct TradingViewFiveMinuteResult: Equatable, Sendable {
    public let percent: Double
    public let time: Date
    public let anchorTime: Date

    public init(percent: Double, time: Date, anchorTime: Date) {
        self.percent = percent
        self.time = time
        self.anchorTime = anchorTime
    }
}

public enum TradingViewBatchParser: Sendable {
    public static let allowedExchanges: Set<String> = ["NASDAQ", "NYSE", "AMEX", "CBOE"]

    public static func parseFiveMinutePayload(
        _ raw: String,
        requested: Set<String>,
        quoteTimes: [String: Date] = [:]
    ) -> [String: TradingViewFiveMinuteResult] {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else { return [:] }

        var out: [String: TradingViewFiveMinuteResult] = [:]
        for row in rows {
            guard let d = row["d"] as? [Any], d.count >= 3 else { continue }
            guard let sym = (d[0] as? String)?.trimmingCharacters(in: .whitespaces),
                  requested.contains(sym), out[sym] == nil else { continue }
            guard let exch = (d[1] as? String)?.trimmingCharacters(in: .whitespaces).uppercased(),
                  allowedExchanges.contains(exch) else { continue }
            let pctValue: Double?
            if let num = d[2] as? NSNumber {
                pctValue = num.doubleValue
            } else if let str = d[2] as? String, let parsed = Double(str) {
                pctValue = parsed
            } else {
                pctValue = nil
            }
            guard let pct = pctValue, pct.isFinite else { continue }
            let time = quoteTimes[sym] ?? Date()
            let anchorTime = Date(timeIntervalSince1970: max(0, time.timeIntervalSince1970 - 300))
            out[sym] = TradingViewFiveMinuteResult(percent: pct, time: time, anchorTime: anchorTime)
        }
        return out
    }
}
