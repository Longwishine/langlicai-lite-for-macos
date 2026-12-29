import Foundation
import LedgerCore

/// Trade.xyz equity perpetual indications for heatmap display. Spot prices remain separate.
enum WeekendReferenceQuotes {
    struct Snapshot: Sendable {
        let receivedAt: Date
        let window: MarketCalendar.USMarketClosure
        let prices: [String: Decimal]
        let spotCloses: [String: Decimal]

        func change(for symbol: String, at now: Date) -> Decimal? {
            guard window.contains(now), now >= receivedAt, now.timeIntervalSince(receivedAt) < 60,
                  let price = prices[symbol], let close = spotCloses[symbol], close > 0 else { return nil }
            return (price - close) / close
        }
    }

    static func fetch(spot: [String: MarketQuote], now: Date = .now) async throws -> Snapshot? {
        let exchange = MarketCalendar(currency: .USD)
        guard let window = exchange.usMarketClosure(at: now) else { return nil }
        let eligible = spot.filter { symbol, quote in
            Currency.securityCurrency(symbol) == .USD && quote.session == nil
                && quote.timestamp >= window.spotClose && quote.timestamp <= window.start
                && quote.price > 0 && !quote.price.isNaN
        }
        guard !eligible.isEmpty, let url = URL(string: "https://api.hyperliquid.xyz/info") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"type":"metaAndAssetCtxs","dex":"xyz"}"#.utf8)
        let (stream, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            guard data.count < 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        let receivedAt = Date.now
        guard window.contains(receivedAt) else { return nil }
        let prices = try parse(data, eligible: eligible.mapValues(\.price))
        guard !prices.isEmpty else { return nil }
        return Snapshot(receivedAt: receivedAt, window: window, prices: prices,
                        spotCloses: eligible.mapValues(\.price))
    }

    private struct Instrument: Decodable {
        let name: String
        let isDelisted: Bool?
    }
    private struct Metadata: Decodable { let universe: [Instrument] }
    private struct Context: Decodable { let midPx: String?; let markPx: String? }
    private struct Payload: Decodable {
        let metadata: Metadata
        let contexts: [Context]
        init(from decoder: Decoder) throws {
            var container = try decoder.unkeyedContainer()
            metadata = try container.decode(Metadata.self)
            contexts = try container.decode([Context].self)
        }
    }

    private static func parse(_ data: Data, eligible: [String: Decimal]) throws -> [String: Decimal] {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        var result: [String: Decimal] = [:]
        for (instrument, context) in zip(payload.metadata.universe, payload.contexts) {
            guard instrument.isDelisted != true, instrument.name.hasPrefix("xyz:") else { continue }
            let ticker = String(instrument.name.dropFirst(4)).uppercased()
            guard !nonEquity.contains(ticker) else { continue }
            let symbol = aliases[ticker] ?? ticker
            guard let close = eligible[symbol], result[symbol] == nil, positive(context.midPx) != nil,
                  let mark = positive(context.markPx), mark >= close * 0.65, mark <= close * 1.45 else { continue }
            result[symbol] = mark
        }
        return result
    }

    private static func positive(_ text: String?) -> Decimal? {
        guard let text, let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              !value.isNaN, value > 0 else { return nil }
        return value
    }

    private static let aliases = ["BRKB": "BRK.B", "BRK-B": "BRK.B", "BFB": "BF.B", "BF-B": "BF.B"]
    private static let nonEquity: Set<String> = [
        "CL", "GOLD", "SILVER", "COPPER", "PLATINUM", "PALLADIUM",
        "NATGAS", "URANIUM", "BRENTOIL", "WTI", "HO", "RB", "OIL", "GAS",
        "JPY", "EUR", "GBP", "AUD", "CAD", "CHF", "CNH", "DXY", "KRW", "USD",
        "XYZ100", "SP500", "US500", "USTECH", "JP225", "KR200", "NIFTY", "US2000", "VIX", "10Y", "US10Y", "US30Y",
        "BTC", "ETH", "SOL", "XRP", "HYPE", "QNT", "BOT", "CAR"
    ]
}
