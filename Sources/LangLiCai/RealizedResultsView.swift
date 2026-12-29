import LedgerCore
import SwiftUI

struct RealizedResultsView: View {
    let sales: [Sale]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage("realizedBySymbol") private var grouped = true
    @AppStorage("realizedExchangeRates") private var cachedRates = Data()
    @State private var selectedCurrency: Currency?
    @State private var isLoadingRates = false
    @State private var share: RealizedShare?
    @State private var settlement: SettlementShare?

    private struct SymbolKey: Hashable {
        let symbol: String
        let currency: Currency
    }

    private struct ResultRow: Identifiable {
        let id: String
        let symbol: String
        let currency: Currency
        let shares: Decimal
        let proceeds: Decimal
        let cost: Decimal
        let date: Date?
        var sale: Sale? = nil
        var profit: Decimal { proceeds - cost }
    }

    private var rates: TencentExchangeRates? {
        try? JSONDecoder().decode(TencentExchangeRates.self, from: cachedRates)
    }

    private func rows(grouped: Bool) -> [ResultRow] {
        if !grouped {
            return sales.reversed().map {
                ResultRow(id: $0.id.uuidString, symbol: $0.entry.symbol, currency: $0.entry.currency, shares: $0.entry.shares,
                          proceeds: $0.entry.amount, cost: $0.releasedCost, date: $0.entry.date, sale: $0)
            }
        }
        return Dictionary(grouping: sales, by: { SymbolKey(symbol: $0.entry.symbol, currency: $0.entry.currency) })
            .map { key, entries in
                ResultRow(id: key.currency.rawValue + ":" + key.symbol, symbol: key.symbol, currency: key.currency,
                          shares: entries.reduce(0) { $0 + $1.entry.shares }, proceeds: entries.reduce(0) { $0 + $1.entry.amount },
                          cost: entries.reduce(0) { $0 + $1.releasedCost }, date: nil)
            }
    }

    private func refreshRates() async {
        isLoadingRates = true
        defer { isLoadingRates = false }
        guard let updated = try? await TencentExchangeRates.fetch(), !Task.isCancelled,
              rates.map({ $0.sourceTime <= updated.sourceTime }) ?? true,
              let encoded = try? JSONEncoder().encode(updated) else { return }
        cachedRates = encoded
    }

    var body: some View {
        let currency = selectedCurrency ?? Currency.allCases.first { code in sales.contains { $0.entry.currency == code } } ?? .CNY
        let rates = self.rates
        let needsRates = sales.contains { $0.entry.currency != currency }
        let canSummarize = !needsRates || rates != nil
        let converted: (ResultRow) -> Decimal = { row in
            rates?.convert(row.profit, from: row.currency, to: currency) ?? row.profit
        }
        let ordered: ([ResultRow]) -> [ResultRow] = { entries in
            entries.sorted {
                let left = canSummarize ? converted($0) : 0
                let right = canSummarize ? converted($1) : 0
                return left == right ? $0.id < $1.id : left > right
            }
        }
        let rows = self.rows(grouped: grouped)
        let entries = grouped ? ordered(rows) : rows
        let amounts = canSummarize ? entries.map(converted) : []
        let gain = amounts.filter { $0 > 0 }.reduce(Decimal.zero, +)
        let loss = amounts.filter { $0 < 0 }.reduce(Decimal.zero, +)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("已实现收益").liteHeading()
                Spacer()
                if !sales.isEmpty, canSummarize {
                    Button("分享", systemImage: "square.and.arrow.up") {
                        let symbols = ordered(self.rows(grouped: true)).prefix(4).map {
                            RealizedShare.SymbolResult(symbol: $0.symbol, profit: $0.profit, currency: $0.currency)
                        }
                        share = RealizedShare(currency: currency, grouped: grouped, results: amounts,
                                              symbols: symbols, capturedAt: .now, fxSourceTime: needsRates ? rates?.sourceTime : nil)
                    }
                }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if !sales.isEmpty {
                HStack {
                    Picker("明细", selection: $grouped) {
                        Text("按标的").tag(true)
                        Text("逐笔").tag(false)
                    }.pickerStyle(.segmented).fixedSize()
                    Spacer()
                    Picker("汇总币种", selection: Binding(get: { currency }, set: { selectedCurrency = $0 })) {
                        ForEach(Currency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.fixedSize()
                }
                HStack {
                    metric("累计净盈亏 · " + currency.rawValue, canSummarize ? gain + loss : nil)
                    metric("盈利", canSummarize ? gain : nil)
                    metric("亏损", canSummarize ? loss : nil)
                }
                if needsRates {
                    if let rates {
                        Text("腾讯汇率 · " + StockShareArtwork.beijingTime(rates.sourceTime) + " 北京时间")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        HStack {
                            Text(isLoadingRates ? "正在获取腾讯汇率…" : "暂无法获取汇率，明细仍按原币种显示。")
                                .font(.caption).foregroundStyle(.secondary)
                            if !isLoadingRates { Button("重试") { Task { await refreshRates() } } }
                        }
                    }
                }
                Table(entries) {
                    TableColumn("证券", value: \.symbol)
                    TableColumn("原币") { Text($0.currency.rawValue) }.width(52)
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
        .task(id: needsRates) { if needsRates { await refreshRates() } }
        .sheet(item: $share) { RealizedShareView(share: $0) }
        .sheet(item: $settlement) { StockShareView(settlement: $0) }
    }

    private func metric(_ title: String, _ value: Decimal?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value?.formatted() ?? "—").font(.title2.monospacedDigit())
                .foregroundStyle(LitePalette(scheme).movement(value))
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).litePanel(12)
    }
}
