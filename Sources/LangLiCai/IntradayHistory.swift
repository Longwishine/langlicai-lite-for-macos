import Foundation
import LedgerCore

struct IntradayPoint: Identifiable, Sendable {
    let date: Date
    let day: Date
    let price: Double
    var id: Date { date }
}

enum IntradayHistory {
    static func fetch(symbol: String, days: Int) async throws -> [IntradayPoint] {
        let symbol = Currency.normalize(symbol)
        guard let code = TencentQuotes.vendorCode(symbol) else { throw URLError(.unsupportedURL) }
        let currency = Currency.securityCurrency(symbol)
        let route = currency == .USD ? "dayus" : "day"
        var components = URLComponents()
        components.scheme = "https"
        components.host = "proxy.finance.qq.com"
        components.path = "/ifzqgtimg/appstock/app/\(route)/query"
        components.queryItems = [URLQueryItem(name: "code", value: code)]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_097_152,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["code"] as? Int == 0,
              let markets = root["data"] as? [String: Any],
              let payload = markets[code] as? [String: Any],
              let rows = payload["data"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        let marketCalendar = MarketCalendar(currency: currency)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: MarketCalendar.zone(for: currency)) ?? .gmt
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyyMMddHHmm"
        let now = Date()
        let oldest = now.addingTimeInterval(days == 1 ? -604_800 : -1_814_400)
        var points: [Date: IntradayPoint] = [:]
        for row in rows {
            guard let date = row["date"] as? String, date.utf8.count == 8,
                  let ticks = row["data"] as? [String] else { continue }
            for tick in ticks {
                let fields = tick.split(whereSeparator: \.isWhitespace)
                guard fields.count >= 2, fields[0].utf8.count == 4,
                      let price = Double(fields[1]), price.isFinite, price > 0 else { continue }
                let stamp = date + fields[0]
                guard let time = formatter.date(from: stamp), formatter.string(from: time) == stamp,
                      time >= oldest, time <= now else { continue }
                let minute = calendar.component(.hour, from: time) * 60 + calendar.component(.minute, from: time)
                let session = marketCalendar.session(at: time)
                let lunchBoundary = (currency == .CNY && minute == 690) || (currency == .HKD && minute == 720)
                guard session == .regular || (lunchBoundary && session == .lunch)
                        || marketCalendar.latestRegularClose(asOf: time) == time else { continue }
                points[time] = IntradayPoint(date: time, day: calendar.startOfDay(for: time), price: price)
            }
        }
        let sorted = points.values.sorted { $0.date < $1.date }
        let dates = Set(Set(sorted.map(\.day)).sorted().suffix(days))
        let result = sorted.filter { dates.contains($0.day) }
        guard !result.isEmpty else { throw URLError(.resourceUnavailable) }
        return result
    }
}
