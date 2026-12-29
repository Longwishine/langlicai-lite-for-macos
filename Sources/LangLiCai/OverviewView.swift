import LedgerCore
import SwiftUI

struct OverviewView: View {
    let ledger: Ledger
    let quotes: [String: MarketQuote]
    let trend: PortfolioTrend
    var previewsTokens = false
    var openToken: ((String) async -> Void)? = nil
    @AppStorage("overview.hideAmounts") private var hidesAmounts = true
    @Environment(\.colorScheme) private var scheme
    @State private var selected: Currency?

    private struct Summary {
        let cash: Decimal
        let realized: Decimal
        let value: Decimal?
        let missing: Int
        let positions: [Position]

        init(currency: Currency, ledger: Ledger, quotes: [String: MarketQuote]) {
            cash = ledger.cash[currency] ?? 0
            realized = ledger.realized[currency] ?? 0
            let holdings = ledger.positions.values.filter { $0.currency == currency }
            positions = holdings.sorted {
                let first = $0
                let second = $1
                let lhs = quotes[first.symbol].map { $0.price * first.shares } ?? first.cost
                let rhs = quotes[second.symbol].map { $0.price * second.shares } ?? second.cost
                return lhs == rhs ? first.symbol < second.symbol : lhs > rhs
            }
            let priced = holdings.compactMap { position in quotes[position.symbol].map { $0.price * position.shares } }
            missing = holdings.count - priced.count
            value = missing == 0 ? priced.reduce(0, +) : nil
        }
    }

    private var palette: LitePalette { LitePalette(scheme) }

    var body: some View {
        if previewsTokens { overviewContent }
        else { ScrollView { overviewContent } }
    }

    private var overviewContent: some View {
        let currencies = Currency.allCases.filter { currency in
            ledger.cash[currency] != nil || ledger.positions.values.contains { $0.currency == currency }
        }
        let active = selected.flatMap { currencies.contains($0) ? $0 : nil } ?? currencies.first
        return VStack(alignment: .leading, spacing: 18) {
            header
            if previewsTokens { OverviewTokenPool(preview: true, open: { _ in }) }
            else if let openToken { OverviewTokenPool(open: openToken) }
            tradingClock
            if let active {
                let summary = Summary(currency: active, ledger: ledger, quotes: quotes)
                valuation(summary, currency: active, choices: currencies)
                PortfolioTrendView(trend: trend, hidden: hidesAmounts)
            } else {
                ContentUnavailableView("暂无账户数据", systemImage: "wallet.pass",
                                       description: Text("录入或导入流水后，按币种显示账户资产。"))
                    .frame(maxWidth: .infinity, minHeight: 270)
                    .litePanel(20)
            }
        }
        .frame(maxWidth: 1020)
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        HStack(spacing: 10) {
            LiteMark(size: 35)
            Text("资产总览").liteHeading()
            Spacer()
            Button {
                hidesAmounts.toggle()
            } label: {
                Image(systemName: hidesAmounts ? "eye.slash" : "eye").frame(width: 28, height: 25)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(hidesAmounts ? "显示金额" : "隐藏金额")
            .help(hidesAmounts ? "显示金额" : "隐藏金额")
        }
    }

    private var tradingClock: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            HStack(spacing: 10) {
                ForEach(Currency.allCases, id: \.self) { currency in
                    clock(currency, at: context.date)
                }
            }
        }
    }

    private func clock(_ currency: Currency, at date: Date) -> some View {
        let session = MarketCalendar(currency: currency).session(at: date)
        let name = currency == .USD ? "美股" : currency == .HKD ? "港股" : "A 股"
        return HStack(spacing: 7) {
            Circle().fill(session == .regular ? palette.up : palette.muted.opacity(0.48)).frame(width: 5, height: 5)
            Text(name).font(.caption.weight(.semibold))
            Spacer(minLength: 1)
            Text(session.rawValue).font(.caption).foregroundStyle(palette.muted)
        }.padding(.horizontal, 12).padding(.vertical, 9).litePanel(10)
    }

    private func valuation(_ summary: Summary, currency: Currency, choices: [Currency]) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("账户资产").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.muted)
                Spacer()
                if choices.count > 1 {
                    Picker("资产币种", selection: Binding(get: { currency }, set: { selected = $0 })) {
                        ForEach(choices, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).fixedSize()
                } else {
                    Text(currency.rawValue).font(.caption.monospaced()).foregroundStyle(palette.muted)
                }
            }
            HStack(alignment: .center, spacing: 12) {
                Text(amount(summary.value.map { $0 + summary.cash }))
                    .font(.system(size: 52, weight: .semibold)).tracking(-2.5).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                HStack(spacing: -7) {
                    ForEach(Array(summary.positions.prefix(5)), id: \.symbol) { position in
                        Circle().fill(.white)
                            .overlay { Circle().strokeBorder(palette.stroke) }
                            .overlay { LiteMark(symbol: position.symbol, size: 24, medallion: true).foregroundStyle(.black) }
                            .frame(width: 36, height: 36)
                    }
                }.accessibilityHidden(true)
            }
            if summary.missing > 0 {
                Label("\(summary.missing) 只证券缺少报价", systemImage: "clock")
                    .font(.caption).foregroundStyle(palette.muted)
            }
            Divider()
            HStack(spacing: 10) {
                metric("现金", summary.cash)
                metric("持仓市值", summary.value)
                metric("已实现收益", summary.realized, color: hidesAmounts ? palette.ink : palette.movement(summary.realized))
            }
        }
        .padding(20)
        .litePanel(20)
    }

    private func amount(_ value: Decimal?) -> String {
        guard let value else { return "—" }
        return hidesAmounts ? "••••" : value.formatted(.number.precision(.fractionLength(2)))
    }

    private func metric(_ title: String, _ value: Decimal?, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(palette.muted)
            Text(amount(value)).font(.title3.monospacedDigit())
                .foregroundStyle(color ?? palette.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
