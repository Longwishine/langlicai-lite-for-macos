import LedgerCore
import SwiftUI

struct RealizedResultsView: View {
    let sales: [Sale]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage("realizedBySymbol") private var grouped = true
    @State private var selectedCurrency: Currency?
    @State private var share: RealizedShare?
    @State private var settlement: SettlementShare?

    private struct ResultRow: Identifiable {
        let id: String
        let symbol: String
        let shares: Decimal
        let proceeds: Decimal
        let cost: Decimal
        let date: Date?
        var sale: Sale? = nil
        var profit: Decimal { proceeds - cost }
    }

    private var currencies: [Currency] {
        Currency.allCases.filter { currency in sales.contains { $0.entry.currency == currency } }
    }

    private func rows(for currency: Currency?, grouped: Bool) -> [ResultRow] {
        let filtered = sales.filter { $0.entry.currency == currency }
        if !grouped {
            return filtered.reversed().map {
                ResultRow(id: $0.id.uuidString, symbol: $0.entry.symbol, shares: $0.entry.shares,
                          proceeds: $0.entry.amount, cost: $0.releasedCost, date: $0.entry.date, sale: $0)
            }
        }
        return Dictionary(grouping: filtered, by: { $0.entry.symbol }).map { symbol, entries in
            ResultRow(id: symbol, symbol: symbol, shares: entries.reduce(0) { $0 + $1.entry.shares },
                      proceeds: entries.reduce(0) { $0 + $1.entry.amount },
                      cost: entries.reduce(0) { $0 + $1.releasedCost }, date: nil)
        }.sorted { $0.profit == $1.profit ? $0.symbol < $1.symbol : $0.profit > $1.profit }
    }

    var body: some View {
        let currency = selectedCurrency ?? currencies.first
        let entries = rows(for: currency, grouped: grouped)
        let gain = entries.filter { $0.profit > 0 }.reduce(Decimal.zero) { $0 + $1.profit }
        let loss = entries.filter { $0.profit < 0 }.reduce(Decimal.zero) { $0 + $1.profit }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("已实现收益").liteHeading()
                Spacer()
                if let currency {
                    Button("分享", systemImage: "square.and.arrow.up") {
                        let symbols = rows(for: currency, grouped: true).prefix(4).map {
                            RealizedShare.SymbolResult(symbol: $0.symbol, profit: $0.profit)
                        }
                        share = RealizedShare(currency: currency, grouped: grouped, results: entries.map(\.profit),
                                              symbols: symbols, capturedAt: .now)
                    }
                }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let currency {
                HStack {
                    Picker("明细", selection: $grouped) {
                        Text("按标的").tag(true)
                        Text("逐笔").tag(false)
                    }.pickerStyle(.segmented).fixedSize()
                    Spacer()
                    Picker("币种", selection: Binding(get: { currency }, set: { selectedCurrency = $0 })) {
                        ForEach(currencies, id: \.self) { Text($0.rawValue).tag($0) }
                    }.fixedSize()
                }
                HStack {
                    metric("累计净盈亏 · " + currency.rawValue, gain + loss)
                    metric("盈利", gain)
                    metric("亏损", loss)
                }
                Table(entries) {
                    TableColumn("证券", value: \.symbol)
                    TableColumn(grouped ? "卖出日期（按标的汇总）" : "卖出日期") { row in
                        if let date = row.date { Text(date, style: .date) }
                        else { Text("—") }
                    }
                    TableColumn("卖出数量") { Text($0.shares.formatted()) }
                    TableColumn("卖出金额") { Text($0.proceeds.formatted()) }
                    TableColumn("已结转成本") { Text($0.cost.formatted()) }
                    TableColumn("已实现盈亏") { row in
                        Text(row.profit.formatted()).foregroundStyle(LitePalette(scheme).movement(row.profit))
                    }
                    TableColumn("交割单") { row in
                        if let sale = row.sale, let card = SettlementShare(sale: sale) {
                            Button("分享交割单", systemImage: "square.and.arrow.up") {
                                settlement = card
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("分享交割单")
                        }
                    }.width(58)
                }.monospacedDigit()
            } else {
                ContentUnavailableView("暂无卖出", systemImage: "chart.bar")
            }
        }
        .padding(24)
        .frame(minWidth: 680, minHeight: 410)
        .sheet(item: $share) { RealizedShareView(share: $0) }
        .sheet(item: $settlement) { StockShareView(settlement: $0) }
    }

    private func metric(_ title: String, _ value: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.formatted()).font(.title2.monospacedDigit())
                .foregroundStyle(LitePalette(scheme).movement(value))
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).litePanel(12)
    }
}
