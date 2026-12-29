import Foundation

public struct TencentPeriodMetrics: Equatable, Sendable {
    public let annualPercent: Decimal?
    public let fiveDayPercent: Decimal?
    public let tenDayPercent: Decimal?
    public let fiveMinPercent: Decimal?

    public init(
        annualPercent: Decimal? = nil,
        fiveDayPercent: Decimal? = nil,
        tenDayPercent: Decimal? = nil,
        fiveMinPercent: Decimal? = nil
    ) {
        self.annualPercent = annualPercent
        self.fiveDayPercent = fiveDayPercent
        self.tenDayPercent = tenDayPercent
        self.fiveMinPercent = fiveMinPercent
    }

    public static func parse(currency: Currency, fields: [String]) -> TencentPeriodMetrics {
        func parseDecimal(_ index: Int) -> Decimal? {
            guard fields.indices.contains(index) else { return nil }
            let text = fields[index].trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty,
                  let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
                  !value.isNaN else { return nil }
            return value
        }

        switch currency {
        case .CNY:
            return TencentPeriodMetrics(
                annualPercent: parseDecimal(62),
                fiveDayPercent: parseDecimal(63),
                tenDayPercent: parseDecimal(69),
                fiveMinPercent: parseDecimal(80)
            )
        case .USD:
            return TencentPeriodMetrics(
                annualPercent: parseDecimal(54),
                fiveDayPercent: parseDecimal(55),
                tenDayPercent: parseDecimal(59),
                fiveMinPercent: nil
            )
        case .HKD:
            return TencentPeriodMetrics()
        }
    }
}
