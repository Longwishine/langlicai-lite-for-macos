import Foundation
import LedgerCore

/// Equity perpetual indications for heatmap display. Spot prices remain separate.
enum WeekendReferenceQuotes {
    struct Mark: Sendable {
        let price: Decimal
        let time: Date
        let source: String
    }

    struct Snapshot: Sendable {
        let receivedAt: Date
        let window: MarketCalendar.USMarketClosure
        let marks: [String: Mark]
        let spotCloses: [String: Decimal]

        var sources: String { Set(marks.values.map(\.source)).sorted().joined(separator: " / ") }

        var nextExpiry: Date {
            min(window.end, marks.values.map { $0.time.addingTimeInterval(60) }.min() ?? window.end)
        }

        func retainingFresh(at now: Date) -> Snapshot? {
            let active = marks.filter { fresh($0.value, at: now) }
            guard !active.isEmpty else { return nil }
            return Snapshot(receivedAt: receivedAt, window: window, marks: active, spotCloses: spotCloses)
        }

        func change(for symbol: String, at now: Date) -> Decimal? {
            guard let mark = marks[symbol], fresh(mark, at: now),
                  let close = spotCloses[symbol], close > 0 else { return nil }
            return (mark.price - close) / close
        }

        private func fresh(_ mark: Mark, at now: Date) -> Bool {
            let age = now.timeIntervalSince(mark.time)
            return window.contains(now) && window.contains(mark.time) && age >= -5 && age < 60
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
        let closes = eligible.mapValues(\.price)
        guard !closes.isEmpty else { return nil }
        let primary = (try? await tradeXYZ()) ?? [:]
        try Task.checkCancellation()
        var marks = filtered(primary, closes: closes, excluding: [:], window: window, now: .now)
        if marks.count < closes.count {
            let binance = (try? await binance()) ?? [:]
            try Task.checkCancellation()
            marks.merge(filtered(binance, closes: closes, excluding: marks, window: window, now: .now)) { old, _ in old }
        }
        if marks.count < closes.count {
            let polymarket = (try? await polymarket()) ?? [:]
            try Task.checkCancellation()
            marks.merge(filtered(polymarket, closes: closes, excluding: marks, window: window, now: .now)) { old, _ in old }
        }
        let receivedAt = Date.now
        return Snapshot(receivedAt: receivedAt, window: window, marks: marks,
                        spotCloses: closes).retainingFresh(at: receivedAt)
    }

    private static func filtered(_ marks: [String: Mark], closes: [String: Decimal],
                                 excluding existing: [String: Mark], window: MarketCalendar.USMarketClosure,
                                 now: Date) -> [String: Mark] {
        marks.filter { symbol, mark in
            guard existing[symbol] == nil, let close = closes[symbol], window.contains(mark.time),
                  (-5..<60).contains(now.timeIntervalSince(mark.time)) else { return false }
            return mark.price >= close * 0.65 && mark.price <= close * 1.45
        }
    }

    private static func tradeXYZ() async throws -> [String: Mark] {
        guard let url = URL(string: "https://api.hyperliquid.xyz/info") else { return [:] }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"type":"metaAndAssetCtxs","dex":"xyz"}"#.utf8)
        let response = try await download(request, limit: 2_000_000)
        let receivedAt = Date.now
        return try parse(response).mapValues { Mark(price: $0, time: receivedAt, source: "Trade.xyz") }
    }

    private static func download(_ request: URLRequest, limit: Int) async throws -> Data {
        let (stream, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }

    private static func download(_ address: String, limit: Int = 2_000_000) async throws -> Data {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        return try await download(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                             timeoutInterval: 5), limit: limit)
    }

    private struct BinanceInstrument: Decodable {
        let symbol: String
        let baseAsset: String
        let quoteAsset: String
        let status: String
        let underlyingType: String?
        let contractType: String
    }
    private struct BinanceCatalog: Decodable { let symbols: [BinanceInstrument] }
    private struct BinanceTicker: Decodable { let symbol: String; let time: Int64; let markPrice: String? }

    private static func binance() async throws -> [String: Mark] {
        let json = try await download("https://fapi.binance.com/fapi/v1/exchangeInfo", limit: 5_000_000)
        let instruments = try JSONDecoder().decode(BinanceCatalog.self, from: json).symbols
        let catalog = instruments.reduce(into: [String: String]()) { result, entry in
            guard entry.status == "TRADING", entry.quoteAsset == "USDT", entry.underlyingType == "EQUITY",
                  ["TRADIFI_PERPETUAL", "PERPETUAL"].contains(entry.contractType) else { return }
            result[entry.symbol] = aliases[entry.baseAsset] ?? entry.baseAsset
        }
        guard !catalog.isEmpty else { return [:] }
        let data = try await download("https://fapi.binance.com/fapi/v1/premiumIndex")
        return try JSONDecoder().decode([BinanceTicker].self, from: data).reduce(into: [:]) { result, tick in
            guard let symbol = catalog[tick.symbol], let price = positive(tick.markPrice) else { return }
            add(Mark(price: price, time: Date(timeIntervalSince1970: Double(tick.time) / 1000),
                     source: "Binance TradFi"), symbol: symbol, to: &result)
        }
    }

    private struct PolyInstrument: Decodable {
        let instrumentId: Int
        let category: String
        let instrumentType: String
        let closeOnly: Bool?
        let uiLiveTime: Int64?
        let symbol: String
        let displaySymbol: String?
    }
    private struct PolyTicker: Decodable {
        let instrumentId: Int
        let symbol: String
        let timestamp: Int64
        let markPrice: String?
    }

    private static func polymarket() async throws -> [String: Mark] {
        let data = try await download("https://api.perpetuals.polymarket.com/v1/info/instruments?category=equity")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let now = Date.now.timeIntervalSince1970 * 1000
        let catalog = try decoder.decode([PolyInstrument].self, from: data)
            .reduce(into: [Int: (vendor: String, equity: String)]()) { result, entry in
                let display = entry.displaySymbol.flatMap { $0.isEmpty ? nil : $0 } ?? entry.symbol
                guard entry.instrumentId >= 0, entry.category == "equity", entry.instrumentType == "perpetual",
                      entry.closeOnly != true, Double(entry.uiLiveTime ?? 0) <= now,
                      display.hasSuffix("-USD") else { return }
                let code = String(display.dropLast(4)).uppercased()
                result[entry.instrumentId] = (entry.symbol, aliases[code] ?? code)
            }
        guard !catalog.isEmpty else { return [:] }
        let ticks = try await download("https://api.perpetuals.polymarket.com/v1/info/tickers")
        return try decoder.decode([PolyTicker].self, from: ticks).reduce(into: [:]) { result, tick in
            guard let entry = catalog[tick.instrumentId], entry.vendor == tick.symbol,
                  let price = positive(tick.markPrice) else { return }
            add(Mark(price: price, time: Date(timeIntervalSince1970: Double(tick.timestamp) / 1000),
                     source: "Polymarket"), symbol: entry.equity, to: &result)
        }
    }

    private static func add(_ mark: Mark, symbol: String, to marks: inout [String: Mark]) {
        guard marks[symbol].map({ $0.time < mark.time }) ?? true else { return }
        marks[symbol] = mark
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

    private static func parse(_ data: Data) throws -> [String: Decimal] {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        var result: [String: Decimal] = [:]
        for (instrument, context) in zip(payload.metadata.universe, payload.contexts) {
            guard instrument.isDelisted != true, instrument.name.hasPrefix("xyz:") else { continue }
            let ticker = String(instrument.name.dropFirst(4)).uppercased()
            guard !nonEquity.contains(ticker) else { continue }
            let symbol = aliases[ticker] ?? ticker
            guard result[symbol] == nil, positive(context.midPx) != nil,
                  let mark = positive(context.markPx) else { continue }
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
