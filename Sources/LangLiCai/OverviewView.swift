import LedgerCore
import SwiftUI

struct OverviewView: View {
    let ledger: Ledger
    let quotes: [String: MarketQuote]
    let trend: PortfolioTrend
    var originalTrend = PortfolioTrend()
    var previewsTokens = false
    var openToken: ((String) async -> Void)? = nil
    @AppStorage("overview.hideAmounts") private var hidesAmounts = true
    @Environment(\.colorScheme) private var scheme
    @AppStorage("overview.displayCurrency") private var selected: Currency?
    @AppStorage(TencentExchangeRates.cacheKey) private var cachedRates = Data()

    private var inputCurrencies: Set<Currency> {
        Set(ledger.cash.filter { $0.value != 0 }.keys).union(ledger.positions.values.map(\.currency))
    }

    private var displayCurrency: Currency {
        selected ?? Currency.allCases.first { inputCurrencies.contains($0) } ?? .CNY
    }

    private var needsRates: Bool { inputCurrencies.contains { $0 != displayCurrency } }

    private var palette: LitePalette { LitePalette(scheme) }

    var body: some View {
        if previewsTokens { overviewContent }
        else {
            ScrollView { overviewContent }
                .task(id: needsRates) { if needsRates { await TencentExchangeRates.refresh() } }
        }
    }

    private var overviewContent: some View {
        return VStack(alignment: .leading, spacing: 18) {
            header
            if previewsTokens { OverviewTokenPool(preview: true, open: { _ in }) }
            else if let openToken { OverviewTokenPool(open: openToken) }
            tradingClock
            if !ledger.cash.isEmpty || !ledger.positions.isEmpty {
                let currency = displayCurrency
                let rates = TencentExchangeRates.cached(cachedRates)
                let summary = AccountValuation(ledger: ledger, quotes: quotes, currency: currency, rates: rates)
                valuation(summary, currency: currency, rates: rates)
                PortfolioTrendView(trend: trend, originalTrend: originalTrend, displayCurrency: currency, hidden: hidesAmounts)
            } else {
                ContentUnavailableView("暂无账户数据", systemImage: "wallet.pass",
                                       description: Text("录入或导入流水后，即可查看账户资产。"))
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

    private func valuation(_ summary: AccountValuation, currency: Currency, rates: TencentExchangeRates?) -> some View {
        let positions = ledger.positions.values.sorted {
            let left = comparableValue($0, currency: currency, rates: rates)
            let right = comparableValue($1, currency: currency, rates: rates)
            return left == right ? $0.symbol < $1.symbol : (left ?? -1) > (right ?? -1)
        }
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("股市账户总资产").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.muted)
                Spacer()
                Picker("资产币种", selection: Binding(get: { currency }, set: { selected = $0 })) {
                    ForEach([Currency.USD, .CNY, .HKD], id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).fixedSize()
            }
            HStack(alignment: .center, spacing: 12) {
                Text(amount(summary.total))
                    .font(.system(size: 52, weight: .semibold)).tracking(-2.5).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                HStack(spacing: -7) {
                    ForEach(Array(positions.prefix(5)), id: \.symbol) { position in
                        Circle().fill(.white)
                            .overlay { Circle().strokeBorder(palette.stroke) }
                            .overlay { LiteMark(symbol: position.symbol, size: 24, medallion: true).foregroundStyle(.black) }
                            .frame(width: 36, height: 36)
                    }
                }.accessibilityHidden(true)
            }
            if summary.missingQuotes > 0 {
                Label("\(summary.missingQuotes) 只证券缺少报价", systemImage: "clock")
                    .font(.caption).foregroundStyle(palette.muted)
            }
            if summary.missingRates {
                HStack(spacing: 8) {
                    Label("缺少腾讯汇率", systemImage: "arrow.left.arrow.right")
                        .font(.caption).foregroundStyle(palette.muted)
                    Button("刷新汇率") { Task { await TencentExchangeRates.refresh() } }
                        .buttonStyle(.link)
                }
            }
            if let ratesAt = summary.ratesAt {
                Text("腾讯汇率 · " + StockShareArtwork.beijingTime(ratesAt) + " 北京时间")
                    .font(.caption).foregroundStyle(palette.muted)
            }
            Divider()
            HStack(spacing: 10) {
                metric("现金", summary.cash)
                metric("持仓市值", summary.market)
                metric("浮动盈亏", summary.profit, color: hidesAmounts ? palette.ink : palette.movement(summary.profit))
            }
        }
        .padding(20)
        .litePanel(20)
    }

    private func comparableValue(_ position: Position, currency: Currency, rates: TencentExchangeRates?) -> Decimal? {
        let value = quotes[position.symbol].map { $0.price * position.shares } ?? position.cost
        if position.currency == currency { return value }
        return rates?.convert(value, from: position.currency, to: currency)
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
