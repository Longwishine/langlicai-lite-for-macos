import Foundation
import SwiftUI
import LedgerCore

struct Security: Codable, Identifiable {
    let symbol: String
    let added: Date
    let quantity: Decimal
    let cost: Decimal
    var price: Decimal?
    var addedPrice: Decimal?

    var id: String { symbol }
}

@main
struct LangLiCaiApp: App {
    @StateObject private var ledgerStore = LedgerStore()
    @AppStorage("appearance.mode") private var appearance = "system"

    @MainActor
    init() {
        #if DEBUG
        if let flag = CommandLine.arguments.firstIndex(of: "--render-stock-share-review"),
           CommandLine.arguments.indices.contains(flag + 1) {
            StockShareReview.run(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1], isDirectory: true))
        }
        #endif
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
    var body: some Scene {
        WindowGroup("浪理财 Lite") {
            PortfolioView(ledgerStore: ledgerStore)
                .frame(minWidth: 720, minHeight: 420)
                .preferredColorScheme(colorScheme)
        }
        .commands {
            CommandMenu("外观") {
                Picker("颜色模式", selection: $appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
            }
        }
    }
}

struct PortfolioView: View {
    @ObservedObject var ledgerStore: LedgerStore
    @Environment(\.colorScheme) private var scheme
    @State private var section = Section.overview
    @AppStorage("portfolio.v1") private var stored = Data()
    @State private var editor = false
    @State private var editing: Security?
    @State private var selection: String?
    @State private var storageError: String?
    @AppStorage("portfolio.trend.v1") private var originalTrendData = Data()
    @AppStorage("portfolio.trend.account.v1") private var trendData = Data()
    @AppStorage(TencentExchangeRates.cacheKey) private var cachedRates = Data()
    @State private var lastRatesAttempt: Date?
    @State private var quotes: [String: MarketQuote] = [:]
    @State private var extended: [String: MarketQuote] = [:]
    @AppStorage("quote.smartSession") private var smartSession = false

    private var displayedQuotes: [String: MarketQuote] {
        guard smartSession else { return quotes }
        let now = Date.now
        let exchange = MarketCalendar(currency: .USD)
        let phase = exchange.session(at: now)
        let eligible = extended.filter {
            $0.value.session == phase && exchange.latestRegularClose(asOf: $0.value.timestamp)
                == exchange.latestRegularClose(asOf: now)
                && now.timeIntervalSince($0.value.timestamp) <= 8 * 3600
        }
        return quotes.merging(eligible) { _, extended in extended }
    }
    @State private var quoteStatus: String?
    @State private var loadingQuotes = false
    @State private var history: HistorySelection?
    @State private var showsHoldingsShare = false
    @State private var showsPicksShare = false
    @State private var stockShare: StockShare?
    @State private var showMissingShare = false

    private struct HistorySelection: Identifiable {
        let symbol: String
        var quote: MarketQuote?
        var id: String { symbol }
    }

    private enum Section: CaseIterable {
        case overview, picks, holdings, markets, heatmap, news, advisor, ledger

        var title: String {
            switch self {
            case .overview: return "总览"
            case .picks: return "自选"
            case .holdings: return "明细"
            case .markets: return "市场"
            case .heatmap: return "热力图"
            case .news: return "市场消息"
            case .advisor: return "我的理财师"
            case .ledger: return "数据"
            }
        }

        var symbol: String {
            switch self {
            case .overview: return "wallet.pass"
            case .picks: return "star"
            case .holdings: return "chart.pie"
            case .markets: return "globe.asia.australia"
            case .heatmap: return "square.grid.3x3.topleft.filled"
            case .news: return "newspaper"
            case .advisor: return "message.badge.waveform"
            case .ledger: return "slider.horizontal.3"
            }
        }
    }

    private var dockSections: [Section] { [.overview, .holdings, .markets, .heatmap, .news, .ledger] }

    private var activeDockSection: Section {
        switch section {
        case .picks: return .overview
        case .advisor: return .ledger
        default: return section
        }
    }

    private var holdingsOnly: Bool { section == .holdings }

    private var positions: [Position] {
        (ledgerStore.ledger?.positions.values.sorted { $0.symbol < $1.symbol }) ?? []
    }

    private var quoteSymbols: [String] {
        Array(Set(portfolio.map(\.symbol) + positions.map(\.symbol))).sorted()
    }

    private var trend: PortfolioTrend {
        (try? JSONDecoder().decode(PortfolioTrend.self, from: trendData)) ?? PortfolioTrend()
    }

    private var originalTrend: PortfolioTrend {
        (try? JSONDecoder().decode(PortfolioTrend.self, from: originalTrendData)) ?? PortfolioTrend()
    }

    private func recordPortfolio() async {
        guard let ledger = ledgerStore.ledger, !ledger.positions.isEmpty else { return }
        let now = Date.now
        if lastRatesAttempt.map({ now.timeIntervalSince($0) >= 900 }) ?? true {
            lastRatesAttempt = now
            await TencentExchangeRates.refresh()
        }
        guard !Task.isCancelled, let currentLedger = ledgerStore.ledger else { return }
        let rates = TencentExchangeRates.cached(cachedRates)
        let marks = displayedQuotes
        guard let sampleDate = AccountValuation.sampleDate(ledger: currentLedger, quotes: marks, now: .now) else { return }
        var updated = trend
        for currency in Currency.allCases {
            let valuation = AccountValuation(ledger: currentLedger, quotes: marks, currency: currency, rates: rates)
            if let total = valuation.total {
                updated.record(currency: currency, at: sampleDate, amount: total)
            }
        }
        if let data = try? JSONEncoder().encode(updated), data != trendData { trendData = data }
    }

    private func sharePickRows() -> [WatchlistExportRow] {
        let visible = displayedQuotes
        return portfolio.map { pick in
            let symbol = Currency.normalize(pick.symbol)
            let held = ledgerStore.ledger?.positions[symbol]
            let quote = visible[symbol]
            let basis = held.map { $0.cost / $0.shares } ?? pick.addedPrice
            let change = quote.flatMap { item in
                basis.flatMap { $0 > 0 ? (item.price - $0) / $0 : nil }
            }
            return WatchlistExportRow(id: symbol, name: quote?.name, change: change, value: quote?.price.formatted(),
                                      held: held != nil)
        }
    }

    private func shareStock(_ rawSymbol: String, from origin: StockShareOrigin) {
        let symbol = Currency.normalize(rawSymbol)
        let position = ledgerStore.ledger?.positions[symbol]
        let pick = portfolio.first { Currency.normalize($0.symbol) == symbol }
        let now = Date.now
        guard let quote = displayedQuotes[symbol],
              let metrics = StockShareMetrics(
                origin: origin, price: quote.price, sessionBasis: quote.previousClose,
                sessionLabel: quote.session?.rawValue, addedPrice: pick?.addedPrice,
                addedAt: pick?.added, position: position, now: now
              ) else {
            showMissingShare = true
            return
        }
        stockShare = StockShare(symbol: symbol, name: quote.name, currency: Currency.securityCurrency(symbol),
                                quote: quote, capturedAt: now, metrics: metrics)
    }

    private func refreshQuotes() async {
        guard !loadingQuotes, !quoteSymbols.isEmpty else { return }
        loadingQuotes = true
        defer { loadingQuotes = false }
        do {
            let symbols = Set(quoteSymbols.map(Currency.normalize))
            let fetched = try await TencentQuotes.fetch(quoteSymbols)
            quotes.merge(fetched, uniquingKeysWith: { old, new in new.timestamp >= old.timestamp ? new : old })
            extended = smartSession ? await ExtendedQuotes.fetch(fetched) : [:]
            await recordPortfolio()
            quoteStatus = fetched.isEmpty ? "暂未收到报价" : "本次收到 \(fetched.count)/\(symbols.count) 条报价"
        } catch {
            if !Task.isCancelled { quoteStatus = "刷新失败，保留已有报价" }
        }
    }

    private var portfolio: [Security] {
        guard !stored.isEmpty else { return [] }
        return (try? JSONDecoder().decode([Security].self, from: stored)) ?? []
    }

    private var dock: some View {
        HStack(spacing: 4) {
            ForEach(dockSections, id: \.self) { item in
                LiteDockButton(icon: item.symbol, title: item.title, isSelected: activeDockSection == item) {
                    section = item
                    selection = nil
                }
            }
        }
        .padding(6)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(LitePalette(scheme).stroke) }
        .shadow(color: .black.opacity(scheme == .dark ? 0.22 : 0.09), radius: 14, y: 6)
        .padding(.bottom, 14)
    }

    private var content: some View {
        Group {
            switch section {
            case .overview:
                if let ledger = ledgerStore.ledger {
                    OverviewView(ledger: ledger, quotes: displayedQuotes, trend: trend, originalTrend: originalTrend, openToken: openOverviewToken)
                } else {
                    ContentUnavailableView("无法读取账本", systemImage: "exclamationmark.circle",
                                           description: Text(ledgerStore.error ?? "请重新打开应用。"))
                }
            case .markets:
                GlobalMarketView()
            case .heatmap:
                HeatmapView(picks: Set(portfolio.map { Currency.normalize($0.symbol) }),
                            holdings: Dictionary(uniqueKeysWithValues: positions.map { ($0.symbol, $0.shares) })) { symbol, quote in
                    history = HistorySelection(symbol: symbol, quote: quote)
                }
            case .news:
                NewsView(holdingSymbols: Set(positions.map(\.symbol)))
            case .advisor:
                AdvisorView(ledger: ledgerStore.ledger, publicSymbols: quoteSymbols)
            case .ledger:
                LedgerView(store: ledgerStore)
            case .picks, .holdings:
                portfolioList
            }
        }
    }

    private var portfolioList: some View {
        let rows = holdingsOnly ? portfolio.filter { $0.quantity > 0 } : portfolio
        return VStack(alignment: .leading) {
            Text(holdingsOnly ? "我的持仓" : "我的自选")
                .liteHeading()
            Text(quoteStatus ?? "腾讯盘中快照 · 以报价时间为准")
                .foregroundStyle(.secondary)
            if holdingsOnly {
                HoldingsView(positions: positions, quotes: displayedQuotes, showHistory: {
                    history = HistorySelection(symbol: $0, quote: displayedQuotes[Currency.normalize($0)])
                }, shareHolding: {
                    shareStock($0, from: .holdings)
                })
                if !rows.isEmpty {
                    DisclosureGroup("旧版手动持仓") {
                        ForEach(rows) { row in
                            Text("\(row.symbol) · \(row.quantity.formatted()) 股")
                        }
                    }
                }
            } else if rows.isEmpty {
                ContentUnavailableView("暂无证券", systemImage: "chart.line.uptrend.xyaxis",
                                       description: Text("使用工具栏添加证券。"))
            } else {
                PicksTable(rows: rows, quotes: displayedQuotes, selection: $selection,
                           showHistory: { history = HistorySelection(symbol: $0, quote: displayedQuotes[Currency.normalize($0)]) },
                           share: { shareStock($0, from: .picks) })
            }
        }
        .padding()
        .toolbar {
            Button("刷新行情", systemImage: "arrow.clockwise") {
                Task { await refreshQuotes() }
            }.disabled(loadingQuotes || quoteSymbols.isEmpty)
            if holdingsOnly {
                Button("分享持仓", systemImage: "square.and.arrow.up") { showsHoldingsShare = true }
                    .disabled(positions.isEmpty)
            } else {
                Button("分享自选", systemImage: "square.and.arrow.up") { showsPicksShare = true }
                    .disabled(portfolio.isEmpty)
                Button("添加", systemImage: "plus") { editing = nil; editor = true }
                Button("编辑", systemImage: "pencil") {
                    editing = portfolio.first { $0.id == selection }
                    editor = editing != nil
                }
                .disabled(selection == nil)
                Button("移除", systemImage: "trash") {
                    save(portfolio.filter { $0.id != selection })
                    selection = nil
                }
                .disabled(selection == nil)
            }
        }
    }

    var body: some View {
        content
        .task(id: quoteSymbols) {
            while !Task.isCancelled && !quoteSymbols.isEmpty {
                await refreshQuotes()
                do { try await Task.sleep(for: .seconds(60)) }
                catch { break }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .safeAreaInset(edge: .bottom, spacing: 12) { dock }
        .background(LitePalette(scheme).window.ignoresSafeArea())
        .tint(LitePalette(scheme).ink)
        .toolbar {
            if activeDockSection == .overview {
                Picker("总览", selection: $section) {
                    Text("资产").tag(Section.overview)
                    Text("MyPicks").tag(Section.picks)
                }.pickerStyle(.segmented)
            }
            if activeDockSection == .ledger {
                Picker("数据", selection: $section) {
                    Text("账本").tag(Section.ledger)
                    Text("理财师").tag(Section.advisor)
                }.pickerStyle(.segmented)
            }
            if section == .overview || section == .holdings || section == .picks {
                Toggle("智能时段", isOn: $smartSession)
                    .onChange(of: smartSession) {
                        if smartSession { Task { await refreshQuotes() } }
                    }
            }
            if section == .overview {
                Button("刷新行情", systemImage: "arrow.clockwise") {
                    Task { await refreshQuotes() }
                }.disabled(loadingQuotes || quoteSymbols.isEmpty)
            }
        }
        .sheet(item: $stockShare) { StockShareView(share: $0) }
        .alert("暂无可分享的行情", isPresented: $showMissingShare) {
            Button("好", role: .cancel) {}
        } message: {
            Text("刷新行情后再试。")
        }
        .sheet(isPresented: $showsPicksShare) {
            WatchlistExportView(origin: .picks, rows: sharePickRows(), subtitle: "加入或开仓至今")
        }
        .sheet(isPresented: $showsHoldingsShare) {
            HoldingsShare(positions: positions, quotes: quotes)
        }
        .sheet(item: $history) { item in
            SecurityHistoryView(symbol: item.symbol, quote: item.quote, isPicked: Binding(
                get: { portfolio.contains { Currency.normalize($0.symbol) == Currency.normalize(item.symbol) } },
                set: { setPicked($0, symbol: item.symbol, quote: item.quote) }
            ))
        }
        .sheet(isPresented: $editor) {
            SecurityEditor(security: editing, symbols: Set(portfolio.map(\.symbol))) { draft in
                var security = draft
                if editing == nil {
                    security.addedPrice = displayedQuotes[Currency.normalize(security.symbol)]?.price
                }
                var updated = portfolio
                if let index = updated.firstIndex(where: { $0.id == security.id }) {
                    updated[index] = security
                } else {
                    updated.append(security)
                }
                save(updated)
                selection = security.id
            }
        }
        .alert("无法保存组合", isPresented: Binding(
            get: { storageError != nil },
            set: { if !$0 { storageError = nil } }
        )) {
            Button("好") { storageError = nil }
        } message: {
            Text(storageError ?? "")
        }
    }

    private func openOverviewToken(_ rawSymbol: String) async {
        let symbol = Currency.normalize(rawSymbol)
        if let current = displayedQuotes[symbol] {
            history = HistorySelection(symbol: symbol, quote: current)
            return
        }
        let regular = (try? await TencentQuotes.fetch([symbol])) ?? [:]
        guard !Task.isCancelled else { return }
        let extended = smartSession ? await ExtendedQuotes.fetch(regular) : [:]
        guard !Task.isCancelled else { return }
        history = HistorySelection(symbol: symbol, quote: extended[symbol] ?? regular[symbol])
    }

    private func setPicked(_ picked: Bool, symbol: String, quote: MarketQuote?) {
        let code = Currency.normalize(symbol)
        var rows = portfolio
        let exists = rows.contains { Currency.normalize($0.symbol) == code }
        guard picked != exists else { return }
        if picked {
            rows.append(Security(symbol: code, added: .now, quantity: 0, cost: 0,
                                 price: nil, addedPrice: quote?.price))
        } else {
            rows.removeAll { Currency.normalize($0.symbol) == code }
            if let selection, Currency.normalize(selection) == code { self.selection = nil }
        }
        save(rows)
    }

    private func save(_ rows: [Security]) {
        do {
            if !stored.isEmpty { _ = try JSONDecoder().decode([Security].self, from: stored) }
            stored = try JSONEncoder().encode(rows)
        } catch {
            storageError = error.localizedDescription
        }
    }
}

struct SecurityEditor: View {
    let security: Security?
    let symbols: Set<String>
    let onSave: (Security) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var symbol: String
    @State private var quantity: Decimal
    @State private var cost: Decimal
    @State private var price: Decimal?

    init(security: Security?, symbols: Set<String>, onSave: @escaping (Security) -> Void) {
        self.security = security
        self.symbols = symbols
        self.onSave = onSave
        _symbol = State(initialValue: security?.symbol ?? "")
        _quantity = State(initialValue: security?.quantity ?? 0)
        _cost = State(initialValue: security?.cost ?? 0)
        _price = State(initialValue: security?.price)
    }

    var body: some View {
        let code = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let duplicate = security == nil && symbols.contains(code)
        Form {
            TextField("证券代码", text: $symbol).disabled(security != nil)
            if duplicate { Text("该证券已在自选中。").foregroundStyle(.red) }
            TextField("持仓数量", value: $quantity, format: .number)
            TextField("每股成本", value: $cost, format: .number)
            if price != nil {
                TextField("现价", value: Binding(
                    get: { price ?? 0 },
                    set: { price = $0 }
                ), format: .number)
                Button("清除现价") { price = nil }
            } else {
                Button("录入现价") { price = 0 }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    onSave(Security(symbol: code, added: security?.added ?? .now,
                                    quantity: quantity, cost: cost, price: price, addedPrice: security?.addedPrice))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(code.isEmpty || duplicate || quantity < 0 || cost < 0 || (price ?? 0) < 0)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}
