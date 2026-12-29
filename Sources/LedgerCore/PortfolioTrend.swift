import Foundation

public struct PortfolioTrend: Codable, Sendable {
    public struct Sample: Codable, Identifiable, Equatable, Sendable {
        public let date: Date
        public let amount: Decimal
        public var id: Date { date }
    }

    public private(set) var readings: [Currency: [Sample]] = [:]
    public init() {}

    public mutating func record(currency: Currency, at date: Date, amount: Decimal) {
        guard !amount.isNaN else { return }
        let readings = readings[currency, default: []]
        if let latest = readings.last {
            guard date > latest.date else { return }
        }
        let floor = date.addingTimeInterval(-366 * 24 * 60 * 60)
        self.readings[currency] = Array(readings.drop(while: { $0.date < floor }).suffix(11999))
        self.readings[currency, default: []].append(Sample(date: date, amount: amount))
    }
}
