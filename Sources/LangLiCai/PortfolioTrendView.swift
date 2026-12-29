import Charts
import LedgerCore
import SwiftUI

struct PortfolioTrendView: View {
    private enum Range: CaseIterable {
        case day, week, month, year
        var title: String {
            switch self {
            case .day: return "当天"
            case .week: return "7 日"
            case .month: return "30 日"
            case .year: return "一年"
            }
        }
        var days: Int {
            switch self {
            case .day: return 1
            case .week: return 7
            case .month: return 30
            case .year: return 366
            }
        }
    }

    let trend: PortfolioTrend
    let hidden: Bool
    @State private var currency = Currency.CNY
    @State private var range = Range.month

    var body: some View {
        let available = Currency.allCases.filter { !(trend.readings[$0] ?? []).isEmpty }
        let active = available.contains(currency) ? currency : available.first ?? currency
        let cutoff = Date.now.addingTimeInterval(-Double(range.days) * 86_400)
        let readings = (trend.readings[active] ?? []).filter { $0.date >= cutoff }
        let base = readings.first?.amount
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("资产走势").font(.headline)
                Spacer()
                Picker("币种", selection: Binding(get: { active }, set: { currency = $0 })) {
                    ForEach(available.isEmpty ? [active] : available, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 180)
                Picker("范围", selection: $range) {
                    ForEach(Range.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 260)
            }
            if readings.count < 2 || (hidden && (base ?? 0) <= 0) {
                ContentUnavailableView("暂无足够的估值记录", systemImage: "chart.line.uptrend.xyaxis")
                    .frame(height: 160)
            } else {
                Chart(readings) { reading in
                    let amount = hidden ? (base.map { (reading.amount - $0) / $0 } ?? 0) : reading.amount
                    LineMark(x: .value("时间", reading.date),
                             y: .value(hidden ? "相对变化" : active.rawValue, NSDecimalNumber(decimal: amount).doubleValue))
                        .foregroundStyle(.primary)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks { axisValue in
                        AxisGridLine()
                        AxisValueLabel {
                            if let value = axisValue.as(Double.self) {
                                Text(hidden ? value.formatted(.percent.precision(.fractionLength(1)))
                                     : value.formatted(.number.precision(.fractionLength(0))))
                            }
                        }
                    }
                }
                .frame(height: 205)
            }
        }
        .padding(18)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}
