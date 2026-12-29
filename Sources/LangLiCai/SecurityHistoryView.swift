import Charts
import Foundation
import LedgerCore
import SwiftUI

private enum HistoryPeriod: String, CaseIterable {
    case intraday, fiveDays, day, week, month, season, year
    var label: String {
        switch self {
        case .intraday: return "分时"
        case .fiveDays: return "五日"
        case .day: return "日 K"
        case .week: return "周 K"
        case .month: return "月 K"
        case .season: return "季 K"
        case .year: return "年 K"
        }
    }
}

private struct Candle: Identifiable, Sendable {
    let date: Date
    let open: Double
    let close: Double
    let high: Double
    let low: Double
    var id: Date { date }
}

private struct CandleSeries: Sendable {
    let bars: [Candle]
    let adjusted: Bool
}

private enum SecurityHistory {
    static func fetch(symbol: String, period: HistoryPeriod) async throws -> CandleSeries {
        let symbol = Currency.normalize(symbol)
        guard let code = TencentQuotes.vendorCode(symbol) else { throw URLError(.unsupportedURL) }
        let currency = Currency.securityCurrency(symbol)
        let candidates = currency == .USD ? [code, code + ".OQ", code + ".N", code + ".AM"] : [code]
        var failure: Error = URLError(.cannotParseResponse)
        for candidate in candidates {
            do {
                return try await fetch(code: candidate, currency: currency, period: period)
            } catch {
                try Task.checkCancellation()
                failure = error
            }
        }
        throw failure
    }

    private static func fetch(code: String, currency: Currency, period: HistoryPeriod) async throws -> CandleSeries {
        let path = currency == .USD ? "usfqkline" : "fqkline"
        var components = URLComponents()
        components.scheme = "https"
        components.host = "web.ifzq.gtimg.cn"
        components.path = "/appstock/app/\(path)/get"
        components.queryItems = [URLQueryItem(name: "param", value: "\(code),\(period.rawValue),,,120,qfq")]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1_048_576,
              let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              payload["code"] as? Int == 0,
              let markets = payload["data"] as? [String: Any],
              let item = markets[code] as? [String: Any] else { throw URLError(.cannotParseResponse) }
        let adjusted = item["qfq" + period.rawValue] as? [[Any]]
        guard let rows = adjusted ?? item[period.rawValue] as? [[Any]] else {
            throw URLError(.cannotParseResponse)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        switch currency {
        case .CNY: formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        case .HKD: formatter.timeZone = TimeZone(identifier: "Asia/Hong_Kong")
        case .USD: formatter.timeZone = TimeZone(identifier: "America/New_York")
        }
        let now = Date()
        var bars: [Date: Candle] = [:]
        for row in rows {
            guard row.count >= 5, let stamp = row[0] as? String,
                  let date = formatter.date(from: stamp), formatter.string(from: date) == stamp, date <= now,
                  let open = number(row[1]), let close = number(row[2]),
                  let high = number(row[3]), let low = number(row[4]),
                  low > 0, high >= low, (low...high).contains(open), (low...high).contains(close)
            else { continue }
            bars[date] = Candle(date: date, open: open, close: close, high: high, low: low)
        }
        guard !bars.isEmpty else { throw URLError(.resourceUnavailable) }
        return CandleSeries(bars: Array(bars.values.sorted { $0.date < $1.date }.suffix(120)), adjusted: adjusted != nil)
    }

    private static func number(_ field: Any) -> Double? {
        let value = (field as? String).flatMap(Double.init) ?? (field as? NSNumber)?.doubleValue
        return value.flatMap { $0.isFinite ? $0 : nil }
    }
}

struct SecurityHistoryView: View {
    private struct ChartPoint: Identifiable {
        let id: Int
        let candle: Candle
    }

    let symbol: String
    let quote: MarketQuote?
    @Binding var isPicked: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var period = HistoryPeriod.intraday
    @State private var intraday: [IntradayPoint] = []
    @State private var series: CandleSeries?
    @State private var error = false
    @State private var retry = 0
    @State private var showsQuoteDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                LiteMark(symbol: Currency.normalize(symbol), size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(quote?.name ?? symbol).font(.title2.bold())
                    if let name = quote?.name, name != symbol {
                        Text(symbol).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let quote {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(quote.price.formatted()).monospacedDigit()
                        CompactQuoteStamp(quote: quote).font(.caption)
                    }
                }
                if let quote, quote.details != nil {
                    Button("盘口", systemImage: "list.bullet") { showsQuoteDetails = true }
                        .popover(isPresented: $showsQuoteDetails, arrowEdge: .bottom) {
                            SecurityQuoteDetailsView(quote: quote, currency: Currency.securityCurrency(Currency.normalize(symbol)))
                        }
                }
                Button(isPicked ? "移除自选" : "加入自选", systemImage: isPicked ? "star.fill" : "star") {
                    isPicked.toggle()
                }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("周期", selection: $period) {
                ForEach(HistoryPeriod.allCases.filter {
                    Currency.securityCurrency(Currency.normalize(symbol)) == .USD || ($0 != .season && $0 != .year)
                }, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented)
            if !intraday.isEmpty {
                Chart(intraday) { point in
                    LineMark(x: .value("时间", point.date), y: .value("价格", point.price),
                             series: .value("交易日", point.day))
                        .foregroundStyle(.primary)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                Text("腾讯分时行情 · 仅常规交易时段").font(.caption).foregroundStyle(.secondary)
            } else if let series {
                Chart(series.bars.enumerated().map { ChartPoint(id: $0.offset, candle: $0.element) }) { point in
                    let bar = point.candle
                    let color: Color = bar.close >= bar.open ? .red : .green
                    RuleMark(x: .value("序号", point.id), yStart: .value("最低", bar.low),
                             yEnd: .value("最高", bar.high)).foregroundStyle(color)
                    BarMark(x: .value("序号", point.id), yStart: .value("开盘", bar.open),
                            yEnd: .value("收盘", bar.close), width: .fixed(4)).foregroundStyle(color)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks { value in
                        if let index = value.as(Int.self), series.bars.indices.contains(index) {
                            AxisValueLabel {
                                Text(series.bars[index].date, format: .dateTime.month().day())
                            }
                        }
                    }
                }
                Text(series.adjusted ? "腾讯历史行情 · 前复权" : "腾讯历史行情 · 未复权")
                    .font(.caption).foregroundStyle(.secondary)
            } else if error {
                ContentUnavailableView {
                    Label("暂无历史行情", systemImage: "chart.xyaxis.line")
                } actions: {
                    Button("重试") { retry += 1 }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(24)
        .frame(width: 680, height: 380)
        .task(id: "\(period.rawValue)-\(retry)") {
            error = false
            series = nil
            intraday = []
            do {
                if period == .intraday || period == .fiveDays {
                    let next = try await IntradayHistory.fetch(symbol: symbol, days: period == .intraday ? 1 : 5)
                    try Task.checkCancellation()
                    intraday = next
                } else {
                    let next = try await SecurityHistory.fetch(symbol: symbol, period: period)
                    try Task.checkCancellation()
                    series = next
                }
            } catch {
                if !Task.isCancelled { self.error = true }
            }
        }
    }
}
