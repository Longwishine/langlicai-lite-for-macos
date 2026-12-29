import LedgerCore
import Foundation

struct TencentExchangeRates: Codable {
    static let cacheKey = "realizedExchangeRates"

    static func cached(_ data: Data) -> Self? {
        guard let value = try? JSONDecoder().decode(Self.self, from: data),
              value.usdCny > 0, value.usdHkd > 0, value.sourceTime.timeIntervalSince1970 > 0 else { return nil }
        return value
    }

    @MainActor
    static func refresh() async {
        guard let updated = try? await fetch(), !Task.isCancelled else { return }
        let defaults = UserDefaults.standard
        let previous = defaults.data(forKey: cacheKey).flatMap { cached($0) }
        guard previous.map({ $0.sourceTime <= updated.sourceTime }) ?? true,
              let data = try? JSONEncoder().encode(updated) else { return }
        defaults.set(data, forKey: cacheKey)
    }

    let usdCny: Decimal
    let usdHkd: Decimal
    let sourceTime: Date

    func convert(_ amount: Decimal, from: Currency, to: Currency) -> Decimal {
        guard from != to else { return amount }
        return amount / unitsPerDollar(from) * unitsPerDollar(to)
    }

    private func unitsPerDollar(_ currency: Currency) -> Decimal {
        switch currency {
        case .USD: return 1
        case .HKD: return usdHkd
        case .CNY: return usdCny
        }
    }

    static func fetch() async throws -> Self {
        let url = URL(string: "https://qt.gtimg.cn/q=whUSDCNY,whUSDHKD")!
        let text = try await TencentQuotes.payload(at: url, maximumBytes: 256 * 1024)
        let now = Date()
        let timestamp = DateFormatter()
        timestamp.locale = Locale(identifier: "en_US_POSIX")
        timestamp.timeZone = TimeZone(identifier: "Asia/Shanghai")
        timestamp.dateFormat = "yyyyMMddHHmmss"
        var rates: [String: (Decimal, Date)] = [:]
        for line in text.split(separator: ";") {
            let fields = line.split(separator: "\"").dropFirst().first?.split(separator: "~", omittingEmptySubsequences: false) ?? []
            guard fields.count > 5, let rate = Decimal(string: String(fields[3]), locale: Locale(identifier: "en_US_POSIX")),
                  !rate.isNaN, rate > 0, let date = timestamp.date(from: String(fields[5])),
                  date.timeIntervalSince1970 > 0, date <= now.addingTimeInterval(120) else { continue }
            rates[String(fields[2])] = (rate, date)
        }
        guard let cny = rates["USDCNY"], let hkd = rates["USDHKD"] else { throw URLError(.cannotParseResponse) }
        return Self(usdCny: cny.0, usdHkd: hkd.0, sourceTime: min(cny.1, hkd.1))
    }
}
