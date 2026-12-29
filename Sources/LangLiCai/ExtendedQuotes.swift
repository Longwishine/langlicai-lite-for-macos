import Foundation
import LedgerCore

enum ExtendedQuotes {
    static func fetch(_ regular: [String: MarketQuote], now: Date = .now) async -> [String: MarketQuote] {
        let exchange = MarketCalendar(currency: .USD)
        let phase = exchange.session(at: now)
        guard [.premarket, .postmarket, .overnight].contains(phase),
              let close = exchange.latestRegularClose(asOf: now) else { return [:] }
        let candidates = regular.keys.filter { Currency.securityCurrency($0) == .USD }.sorted()
        var result: [String: MarketQuote] = [:]
        for start in stride(from: 0, to: candidates.count, by: 4) {
            if Task.isCancelled { break }
            let batch = candidates[start..<min(start + 4, candidates.count)]
            await withTaskGroup(of: (String, MarketQuote?).self) { group in
                for symbol in batch {
                    guard let regular = regular[symbol] else { continue }
                    group.addTask {
                        (symbol, await quote(symbol, regular: regular, phase: phase, close: close, now: now))
                    }
                }
                for await (symbol, quote) in group {
                    guard let quote else { continue }
                    if let existing = result[symbol] {
                        if ExtendedQuotePriority.shouldReplace(
                            existingSource: existing.source ?? "",
                            existingTime: existing.timestamp,
                            incomingSource: quote.source ?? "",
                            incomingTime: quote.timestamp
                        ) {
                            result[symbol] = quote
                        }
                    } else {
                        result[symbol] = quote
                    }
                }
            }
        }
        LiteLog.extended.debug("ExtendedQuotes resolved \(result.count) quotes for \(candidates.count) USD candidates")
        return result
    }

    private static func quote(_ symbol: String, regular: MarketQuote, phase: MarketCalendar.Session,
                              close: Date, now: Date) async -> MarketQuote? {
        guard let vendor = TencentQuotes.vendorCode(symbol) else { return nil }
        var candidates = [vendor]
        if let suffix = regular.vendor, suffix != symbol { candidates.append("us" + suffix) }
        for code in candidates {
            if Task.isCancelled { break }
            if let value = try? await query(code, symbol: symbol, regular: regular, phase: phase, close: close, now: now) {
                return value
            }
        }
        return nil
    }

    private static func query(_ code: String, symbol: String, regular: MarketQuote,
                              phase: MarketCalendar.Session, close: Date, now: Date) async throws -> MarketQuote? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "web.ifzq.gtimg.cn"
        components.path = "/appstock/app/usfqkline/get"
        components.queryItems = [URLQueryItem(name: "param", value: "\(code),day,,,1,qfq")]
        guard let url = components.url else { return nil }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5))
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 262_144,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["code"] as? Int == 0,
              let markets = root["data"] as? [String: Any],
              let market = markets[code] as? [String: Any],
              let qt = market["qt"] as? [String: Any],
              let fields = qt[code] as? [String], fields.count > 35, fields[35] == "USD",
              fields[2].replacingOccurrences(of: #"\.(OQ|N|AM)$"#, with: "", options: .regularExpression) == symbol,
              let baseline = positive(fields[3]),
              let pan = market["pandata"] as? [String: Any],
              let tag = pan["tag"] as? String,
              let price = positive(pan["last"]), positive(pan["volume"]) != nil,
              let rawDate = pan["time"] as? String else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        formatter.timeZone = calendar.timeZone
        guard let regularTime = formatter.date(from: fields[30]), regularTime >= close, regularTime <= now,
              calendar.isDate(regularTime, inSameDayAs: close),
              let time = formatter.date(from: rawDate), formatter.string(from: time) == rawDate,
              time > close, time <= now else { return nil }

        let exchange = MarketCalendar(currency: .USD)
        let sourcePhase = exchange.session(at: time)
        let agrees = (phase == .premarket && tag == "before" && calendar.isDate(time, inSameDayAs: now))
            || (phase == .postmarket && tag == "after" && calendar.isDate(time, inSameDayAs: close))
            || (phase == .overnight && ["night", "overnight"].contains(tag) && now.timeIntervalSince(time) <= 8 * 3600)
        guard agrees, sourcePhase == phase else { return nil }
        let sourceName = phase == .premarket ? "腾讯盘前" : phase == .postmarket ? "腾讯盘后" : "腾讯夜盘"
        return MarketQuote(price: price, previousClose: baseline, timestamp: time,
                           capitalization: regular.capitalization, turnover: regular.turnover,
                           name: regular.name, vendor: regular.vendor, session: phase,
                           source: sourceName)
    }

    private static func positive(_ field: Any?) -> Decimal? {
        let text = field as? String ?? (field as? NSNumber)?.stringValue
        return text.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
            .flatMap { !$0.isNaN && $0 > 0 ? $0 : nil }
    }
}
