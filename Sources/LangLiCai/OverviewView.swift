import LedgerCore
import SwiftUI

struct OverviewView: View {
    let ledger: Ledger
    let quotes: [String: MarketQuote]
    let trend: PortfolioTrend
    @AppStorage("overview.hideAmounts") private var hidesAmounts = true

    private struct Summary {
        let cash: Decimal
        let realized: Decimal
        let value: Decimal?
        let missing: Int
        let positionCount: Int

        init(currency: Currency, ledger: Ledger, quotes: [String: MarketQuote]) {
            cash = ledger.cash[currency] ?? 0
            realized = ledger.realized[currency] ?? 0
            let positions = ledger.positions.values.filter { $0.currency == currency }
            let priced = positions.compactMap { position in quotes[position.symbol].map { $0.price * position.shares } }
            positionCount = positions.count
            missing = positions.count - priced.count
            value = missing == 0 ? priced.reduce(0, +) : nil
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("资产总览").font(.largeTitle.bold())
                    Spacer()
                    Button {
                        hidesAmounts.toggle()
                    } label: {
                        Label(hidesAmounts ? "显示金额" : "隐藏金额", systemImage: hidesAmounts ? "eye.slash" : "eye")
                    }
                }
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    HStack(spacing: 12) {
                        ForEach(Currency.allCases, id: \.self) { currency in
                            let session = MarketCalendar(currency: currency).session(at: context.date)
                            HStack {
                                Text(currency.rawValue).font(.caption.monospaced())
                                Spacer()
                                Text(session.rawValue).font(.caption.weight(.medium))
                            }
                            .padding(10)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                ForEach(Currency.allCases, id: \.self) { currency in
                    let summary = Summary(currency: currency, ledger: ledger, quotes: quotes)
                    if ledger.cash[currency] != nil || summary.positionCount != 0 {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(currency.rawValue).font(.headline)
                            HStack(spacing: 12) {
                                metric("现金", summary.cash)
                                metric("持仓市值", summary.value)
                                metric("账户资产", summary.value.map { $0 + summary.cash })
                                metric("已实现收益", summary.realized)
                            }
                            if summary.missing > 0 {
                                Label("\(summary.missing) 只证券缺少有效报价", systemImage: "clock")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(18)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                PortfolioTrendView(trend: trend, hidden: hidesAmounts)
                if ledger.cash.isEmpty && ledger.positions.isEmpty {
                    ContentUnavailableView("暂无账户数据", systemImage: "wallet.pass",
                                           description: Text("录入或导入流水后，按币种显示账户资产。"))
                }
            }.padding(24)
        }
    }

    private func metric(_ title: String, _ amount: Decimal?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(amount.map { hidesAmounts ? "••••" : $0.formatted(.number.precision(.fractionLength(2))) } ?? "—")
                .font(.title3.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
