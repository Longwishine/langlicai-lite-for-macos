import CoreFoundation
import Foundation
import LedgerCore

struct QuoteDetails: Sendable {
    struct Level: Identifiable, Sendable {
        let id: Int
        let price: Decimal
        let quantity: Decimal
    }

    let open: Decimal?
    let high: Decimal?
    let low: Decimal?
    let volume: Decimal?
    let bids: [Level]
    let asks: [Level]
}

struct MarketQuote: Sendable {
    let price: Decimal
    let previousClose: Decimal?
    let timestamp: Date
    let capitalization: Decimal?
    let turnover: Decimal?
    var name: String?
    var vendor: String?
    var session: MarketCalendar.Session?
    var details: QuoteDetails?
    var periods: TencentPeriodMetrics?
    var source: String?

    var sessionLabel: String { session?.rawValue ?? "盘中" }

    var change: Decimal? { previousClose.map { (price - $0) / $0 } }

    init(
        price: Decimal,
        previousClose: Decimal?,
        timestamp: Date,
        capitalization: Decimal? = nil,
        turnover: Decimal? = nil,
        name: String? = nil,
        vendor: String? = nil,
        session: MarketCalendar.Session? = nil,
        details: QuoteDetails? = nil,
        periods: TencentPeriodMetrics? = nil,
        source: String? = nil
    ) {
        self.price = price
        self.previousClose = previousClose
        self.timestamp = timestamp
        self.capitalization = capitalization
        self.turnover = turnover
        self.name = name
        self.vendor = vendor
        self.session = session
        self.details = details
        self.periods = periods
        self.source = source
    }
}

enum TencentQuotes {
    static func fetch(_ symbols: [String]) async throws -> [String: MarketQuote] {
        var codes: [String: String] = [:]
        for symbol in symbols {
            let code = Currency.normalize(symbol)
            if let vendor = vendorCode(code) { codes[vendor] = code }
        }
        let ordered = codes.keys.sorted()
        let now = Date()
        var result: [String: MarketQuote] = [:]
        var firstFailure: Error?
        for start in stride(from: 0, to: ordered.count, by: 60) {
            try Task.checkCancellation()
            let batch = ordered[start..<min(start + 60, ordered.count)].joined(separator: ",")
            guard let url = URL(string: "https://qt.gtimg.cn/q=" + batch) else { continue }
            do {
                let text = try await payload(at: url, maximumBytes: 1_048_576)
                result.merge(parse(text, codes: codes, now: now), uniquingKeysWith: { _, new in new })
            } catch {
                try Task.checkCancellation()
                if firstFailure == nil { firstFailure = error }
            }
        }
        if result.isEmpty, let firstFailure {
            LiteLog.quote.error("TencentQuotes fetch failed: \(firstFailure.localizedDescription, privacy: .public)")
            throw firstFailure
        }
        LiteLog.quote.debug("TencentQuotes fetched \(result.count)/\(ordered.count) quotes")
        return result
    }

    static func payload(at url: URL, maximumBytes: Int) async throws -> String {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumBytes else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        let encoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        guard let text = String(data: data, encoding: String.Encoding(rawValue: encoding)) else {
            throw URLError(.cannotDecodeContentData)
        }
        return text
    }

    static func vendorCode(_ symbol: String) -> String? {
        switch Currency.securityCurrency(symbol) {
        case .HKD:
            guard symbol.range(of: #"^HK[0-9]{5}$"#, options: .regularExpression) != nil else { return nil }
            return "hk" + symbol.dropFirst(2)
        case .CNY:
            let prefix = symbol.hasPrefix("920") ? "bj" : symbol.first.map { "569".contains($0) } == true ? "sh" : "sz"
            return prefix + symbol
        case .USD:
            guard symbol.range(of: #"^[A-Z][A-Z0-9.\-]{0,19}$"#, options: .regularExpression) != nil else { return nil }
            return "us" + symbol
        }
    }

    private static func parse(_ payload: String, codes: [String: String], now: Date) -> [String: MarketQuote] {
        let dateFormats: [Currency: String] = [
            .USD: "yyyy-MM-dd HH:mm:ss", .HKD: "yyyy/MM/dd HH:mm:ss", .CNY: "yyyyMMddHHmmss"
        ]
        let formatters = Dictionary(uniqueKeysWithValues: dateFormats.map { currency, format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: MarketCalendar.zone(for: currency))
            formatter.dateFormat = format
            return (currency, formatter)
        })
        let posix = Locale(identifier: "en_US_POSIX")
        var quotes: [String: MarketQuote] = [:]
        for line in payload.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "\"", omittingEmptySubsequences: false)
            guard pair.count >= 3, pair[0].hasPrefix("v_"), pair[0].hasSuffix("="),
                  let symbol = codes[String(pair[0].dropFirst(2).dropLast())] else { continue }
            let fields = pair[1].split(separator: "~", omittingEmptySubsequences: false)
            guard fields.count > 32 else { continue }
            let currency = Currency.securityCurrency(symbol)
            var actual = fields[2].uppercased()
            if currency == .USD {
                actual = actual.replacingOccurrences(of: #"\.(OQ|N|AM)$"#, with: "", options: .regularExpression)
            } else if currency == .HKD {
                actual = Currency.normalize(actual)
            }
            guard actual == symbol,
                  let price = Decimal(string: String(fields[3]), locale: posix), !price.isNaN, price > 0,
                  let timestamp = formatters[currency]?.date(from: String(fields[30])),
                  timestamp.timeIntervalSince1970 >= 0, timestamp.timeIntervalSince(now) <= 120
            else { continue }
            if symbol == "ANT", (Decimal(string: String(fields[6]), locale: posix) ?? 0) <= 0 { continue }
            let previous = Decimal(string: String(fields[4]), locale: posix)
                .flatMap { !$0.isNaN && $0 > 0 ? $0 : nil }
            func positiveField(_ index: Int) -> Decimal? {
                guard fields.indices.contains(index),
                      let number = Decimal(string: String(fields[index]), locale: posix),
                      !number.isNaN, number > 0 else { return nil }
                return number
            }
            let volumeScale: Decimal = currency == .CNY ? 100 : 1
            func depth(from start: Int) -> [QuoteDetails.Level] {
                (0..<5).compactMap { level in
                    let index = start + level * 2
                    guard let price = positiveField(index), let size = positiveField(index + 1) else { return nil }
                    return QuoteDetails.Level(id: level + 1, price: price, quantity: size * volumeScale)
                }
            }
            let details = QuoteDetails(open: positiveField(5), high: positiveField(33),
                                       low: positiveField(34), volume: positiveField(36).map { $0 * volumeScale },
                                       bids: depth(from: 9), asks: depth(from: 19))
            let stringFields = fields.map(String.init)
            let periodMetrics = TencentPeriodMetrics.parse(currency: currency, fields: stringFields)
            quotes[symbol] = MarketQuote(price: price, previousClose: previous, timestamp: timestamp,
                                         capitalization: positiveField(45).map { $0 * 100_000_000 },
                                         turnover: positiveField(37).map { currency == .CNY ? $0 * 10_000 : $0 },
                                         name: String(fields[1]),
                                         vendor: currency == .USD ? String(fields[2]) : nil, details: details,
                                         periods: periodMetrics, source: "腾讯自选股")
        }
        return quotes
    }
}
