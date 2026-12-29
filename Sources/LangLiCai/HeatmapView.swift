import AppKit
import UniformTypeIdentifiers
import LedgerCore
import SwiftUI

private struct HeatmapStock: Identifiable {
    let id: String
    let name: String
    let group: String
    let sectorName: String
    let groupName: String
    let subGroup: String
    let subGroupName: String

    var sector: String { String(group.prefix(2)) }

    private static let usCache: [HeatmapStock] = loadFromBundle("heatmap_stocks")
    private static let chinaCache: [HeatmapStock] = loadFromBundle("heatmap_csi300")

    static func load(_ resource: String = "heatmap_stocks") -> [HeatmapStock] {
        if resource == "heatmap_stocks" { return usCache }
        if resource == "heatmap_csi300" { return chinaCache }
        return loadFromBundle(resource)
    }

    private static func loadFromBundle(_ resource: String) -> [HeatmapStock] {
        guard let url = Bundle.module.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([[String]].self, from: data) else { return [] }
        var seen: Set<String> = []
        return rows.compactMap { row in
            guard row.count >= 7, seen.insert(row[0]).inserted else { return nil }
            return HeatmapStock(id: row[0], name: row[1], group: row[2], sectorName: row[3],
                                groupName: row[4], subGroup: row[5], subGroupName: row[6])
        }
    }
}

struct HeatmapView: View {
    let picks: Set<String>
    var holdings: [String: Decimal] = [:]
    let showHistory: (String, MarketQuote?) -> Void
    @Environment(\.colorScheme) private var scheme
    private enum Scope: String, CaseIterable {
        case us = "美股"
        case china = "沪深"
        case holdings = "持仓"
    }

    private enum Period: String, CaseIterable {
        case day = "当天"
        case minutes = "5分钟"
        case fiveDays = "5日"
        case tenDays = "10日"
        case year = "年初至今"
    }

    static let liveRefreshDelay: TimeInterval = 4.0

    @State private var scope = Scope.us
    @State private var period = Period.day
    @State private var requestID = UUID()
    @State private var holdingsCurrency = Currency.USD
    @State private var catalog: [HeatmapStock] = []
    @AppStorage("heatmap.weekendReference") private var showsWeekendReference = false
    @State private var weekendReference: WeekendReferenceQuotes.Snapshot?
    @State private var quotes: [String: MarketQuote] = [:]
    @State private var route: [Route] = []
    @State private var status: String?
    @State private var loading = false
    @State private var share: ShareImage?
    @State private var shareError: String?

    private struct ShareImage: Identifiable {
        let id = UUID()
        let image: NSImage
        let png: Data
    }
    @State private var highlight = false
    @State private var turnover = false
    @State private var showsIndividuals = true
    @State private var grouping = Grouping.secondary
    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat?
    @State private var pan: CGSize = .zero
    @State private var dragOrigin: CGSize?

    private enum Grouping: String, CaseIterable {
        case primary = "一级行业"
        case secondary = "二级行业"
        case flat = "不分行业"
    }

    private struct Route: Equatable {
        let id: String
        let title: String
        let depth: Int
    }

    private struct Tile {
        let id: String
        let title: String
        let stock: HeatmapStock?
        let weight: Double
        let change: Double?
        let highlighted: Bool
        var children: [Tile] = []
        var depth: Int = 0
    }

    private struct Placement {
        let tile: Tile
        let rect: CGRect
        var header = false
    }

    var body: some View {
        let tiles = currentTiles()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(scope.rawValue, systemImage: "arrow.triangle.2.circlepath") {
                    let scopes = Scope.allCases
                    scope = scopes[((scopes.firstIndex(of: scope) ?? 0) + 1) % scopes.count]
                    route.removeAll()
                    resetZoom()
                }.help("切换美股、沪深和持仓")
                Text("热力图").liteHeading()
                Spacer()
                if route.isEmpty && scope != .holdings {
                    Picker("行业", selection: $grouping) {
                        ForEach(Grouping.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.fixedSize()
                }
                Picker("周期", selection: $period) {
                    ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.fixedSize()
                Toggle("高亮自选", isOn: $highlight)
                if scope == .holdings {
                    Picker("币种", selection: $holdingsCurrency) {
                        ForEach(Currency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.fixedSize()
                } else {
                    Toggle("成交额", isOn: $turnover)
                }
                Toggle("个股", isOn: $showsIndividuals)
                if scope == .us {
                    Toggle("休市参考", isOn: $showsWeekendReference)
                }
                Button("分享热力图", systemImage: "square.and.arrow.up") { prepareShare(tiles) }
                    .labelStyle(.iconOnly).disabled(tiles.isEmpty)
                Button("刷新", systemImage: "arrow.clockwise") { Task { await refresh() } }.disabled(loading)
            }
            HStack {
                if !route.isEmpty {
                    Button("返回", systemImage: "chevron.left") { route.removeLast(); resetZoom() }
                    Text(route.map(\.title).joined(separator: " / "))
                } else {
                    Text(scope.rawValue + " · 行业")
                }
                Spacer()
                if let reference = weekendReference, showsWeekendReference {
                    Text("\(reference.sources) 永续参考 · \(reference.marks.count) 只 · 非现货")
                } else {
                    Text(status ?? "腾讯盘中 · 灰色代表缺少行情")
                }
            }.font(.caption).foregroundStyle(.secondary)
            if catalog.isEmpty {
                ContentUnavailableView("无法加载证券目录", systemImage: "square.grid.3x3")
            } else {
                GeometryReader { proxy in
                    let rect = CGRect(origin: .zero, size: proxy.size)
                    let placements = Self.layout(tiles[...], in: rect).flatMap { Self.visiblePlacements($0, individuals: showsIndividuals) }
                    let offset = clamped(pan, scale: zoom, size: proxy.size)
                    Canvas { context, _ in
                        for item in placements {
                            let frame = CGRect(x: item.rect.minX * zoom + offset.width,
                                               y: item.rect.minY * zoom + offset.height,
                                               width: item.rect.width * zoom, height: item.rect.height * zoom)
                            guard frame.intersects(rect) else { continue }
                            let visible = Placement(tile: item.tile, rect: frame, header: item.header)
                            if visible.header {
                                Self.drawHeader(visible, context: context, scheme: scheme)
                            } else {
                                Self.drawCell(visible, context: context, scheme: scheme, highlight: highlight)
                            }
                        }
                    }
                    .background(LitePalette(scheme).window, in: RoundedRectangle(cornerRadius: 8))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let point = CGPoint(x: (location.x - offset.width) / zoom,
                                            y: (location.y - offset.height) / zoom)
                        if let tile = placements.first(where: { $0.rect.contains(point) })?.tile {
                            open(tile)
                            resetZoom()
                        }
                    }
                    .simultaneousGesture(MagnificationGesture().onChanged { magnification in
                        if zoomBase == nil { zoomBase = zoom }
                        setZoom((zoomBase ?? 1) * magnification, size: proxy.size)
                    }.onEnded { _ in zoomBase = nil })
                    .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { event in
                        guard zoom > 1 else { return }
                        if dragOrigin == nil { dragOrigin = offset }
                        let origin = dragOrigin ?? .zero
                        pan = clamped(CGSize(width: origin.width + event.translation.width,
                                             height: origin.height + event.translation.height),
                                      scale: zoom, size: proxy.size)
                    }.onEnded { _ in dragOrigin = nil })
                    .accessibilityHidden(true)
                }
                HStack {
                    Menu("选择行业或证券", systemImage: "list.bullet") {
                        ForEach(tiles, id: \.id) { tile in Button(tile.title) { open(tile); resetZoom() } }
                    }
                    Spacer()
                    if zoom > 1 { Button("重置缩放", systemImage: "arrow.uturn.backward") { resetZoom() } }
                }
            }
        }
        .padding(24)
        .sheet(item: $share) { value in
            VStack(spacing: 12) {
                Image(nsImage: value.image).resizable().scaledToFit()
                    .frame(width: 286, height: 508)
                    .accessibilityLabel("市场热力图分享预览")
                HStack {
                    Button("关闭") { share = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("导出 PNG", systemImage: "square.and.arrow.up") { saveShare(value.png) }
                        .keyboardShortcut(.defaultAction)
                }.frame(width: 286)
                if let shareError { Text(shareError).font(.caption).foregroundStyle(.red) }
            }.padding(18)
        }
        .alert("无法生成热力图分享", isPresented: Binding(
            get: { shareError != nil && share == nil },
            set: { if !$0 { shareError = nil } }
        )) {
            Button("好", role: .cancel) { }
        } message: { Text(shareError ?? "") }
        .task(id: "\(scope.rawValue)-\(period.rawValue)") {
            status = nil
            weekendReference = nil
            quotes = [:]
            switch scope {
            case .us: catalog = HeatmapStock.load()
            case .china: catalog = HeatmapStock.load("heatmap_csi300")
            case .holdings:
                let available = HeatmapStock.load() + HeatmapStock.load("heatmap_csi300")
                let known = available.filter { holdings[$0.id] != nil }
                let unknown = Set(holdings.keys).subtracting(known.map(\.id))
                catalog = known + unknown.sorted().map {
                    HeatmapStock(id: $0, name: $0, group: "0000", sectorName: "其他",
                                 groupName: "其他", subGroup: "", subGroupName: "")
                }
            }
            await refresh(isBackground: false)
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(Self.liveRefreshDelay))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await refresh(isBackground: true)
            }
        }
        .onChange(of: showsWeekendReference) { _, enabled in
            weekendReference = nil
            if enabled && scope == .us {
                Task { await refresh() }
            }
        }
        .task(id: weekendReference?.receivedAt) {
            while let reference = weekendReference {
                do { try await Task.sleep(for: .seconds(max(0, reference.nextExpiry.timeIntervalSinceNow))) }
                catch { return }
                guard weekendReference?.receivedAt == reference.receivedAt else { return }
                weekendReference = reference.retainingFresh(at: .now)
            }
        }
    }

    @MainActor
    private func prepareShare(_ tiles: [Tile]) {
        shareError = nil
        let active = scope == .us && showsWeekendReference
            ? weekendReference?.retainingFresh(at: .now) : nil
        let source = active.map { "\($0.sources) 永续参考 / 腾讯现货" } ?? "腾讯盘中"
        let market = scope == .holdings ? "持仓 · " + holdingsCurrency.rawValue : scope.rawValue
        let filter = scope == .holdings ? "持仓市值" : turnover ? "成交额" : "总市值"
        let location = route.isEmpty ? grouping.rawValue : route.map(\.title).joined(separator: " / ")
        let periodText = period == .day ? "" : period.rawValue
        let subtitle = [market, filter, location, periodText, source].filter { !$0.isEmpty }.joined(separator: " · ")
        share = Self.renderShare(tiles: tiles, subtitle: subtitle, scheme: scheme,
                                 individuals: showsIndividuals, highlight: highlight)
        if share == nil { shareError = "请刷新行情后再试。" }
    }

    @MainActor
    private func saveShare(_ png: Data) {
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.png]
        dialog.nameFieldStringValue = "LangLiCai-Heatmap.png"
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            shareError = nil
        } catch { shareError = error.localizedDescription }
    }

    @MainActor
    private static func renderShare(tiles: [Tile], subtitle: String, scheme: ColorScheme,
                                    individuals: Bool, highlight: Bool) -> ShareImage? {
        let renderer = ImageRenderer(content: ShareCard(tiles: tiles, subtitle: subtitle, scheme: scheme,
                                                        individuals: individuals, highlight: highlight))
        renderer.scale = 2
        guard let image = renderer.cgImage, image.width == 1080, image.height == 1920,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
        return ShareImage(image: NSImage(cgImage: image, size: NSSize(width: 540, height: 960)), png: png)
    }

    private struct ShareCard: View {
        let tiles: [Tile]
        let subtitle: String
        let scheme: ColorScheme
        let individuals: Bool
        let highlight: Bool
        private let createdAt = Date.now

        var body: some View {
            let palette = LitePalette(scheme)
            let stocks = tiles.flatMap { $0.children.isEmpty ? [$0] : $0.children }
            let changes = stocks.compactMap(\.change)
            let up = changes.filter { $0 > 0 }.count
            let flat = changes.filter { $0 == 0 }.count
            let down = changes.filter { $0 < 0 }.count
            return VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    LiteMark(size: 31)
                    Text("市场热力图").font(.system(size: 19, weight: .semibold))
                    Spacer()
                    Text(createdAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.caption.monospacedDigit()).foregroundStyle(palette.muted)
                }
                Text(subtitle + " · 共 \(stocks.count) 只")
                    .font(.caption).foregroundStyle(palette.muted)
                    .lineLimit(2)
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        let count = max(1, changes.count)
                        ForEach(0..<3, id: \.self) { index in
                            let part = [up, flat, down][index]
                            if part > 0 {
                                Rectangle().fill([palette.up, palette.muted, palette.down][index])
                                    .frame(width: proxy.size.width * CGFloat(part) / CGFloat(count))
                            }
                        }
                    }
                }.frame(height: 5).background(palette.stroke).clipShape(Capsule())
                Text("上涨 \(up)   ·   持平 \(flat)   ·   下跌 \(down)")
                    .font(.caption.monospacedDigit()).foregroundStyle(palette.muted)
                Canvas { context, size in
                    let scale = size.width / 360
                    guard scale > 0 else { return }
                    let rect = CGRect(x: 0, y: 0, width: 360, height: size.height / scale)
                    var scaled = context
                    scaled.scaleBy(x: scale, y: scale)
                    for item in HeatmapView.layout(tiles[...], in: rect)
                        .flatMap({ HeatmapView.visiblePlacements($0, individuals: individuals) }) {
                        if item.header {
                            HeatmapView.drawHeader(item, context: scaled, scheme: scheme)
                        } else {
                            HeatmapView.drawCell(item, context: scaled, scheme: scheme, highlight: highlight)
                        }
                    }
                }
                .padding(5)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                HStack {
                    Text("浪理财 Lite")
                    Spacer()
                    Text("行情数据仅供参考")
                }.font(.caption).foregroundStyle(palette.muted)
            }
            .padding(20)
            .frame(width: 540, height: 960)
            .foregroundStyle(palette.ink)
            .background(palette.window)
        }
    }

    private static func visiblePlacements(_ item: Placement, individuals: Bool) -> [Placement] {
        guard individuals, !item.tile.children.isEmpty, item.rect.width > 0, item.rect.height > 0 else {
            return [item]
        }
        let (header, body) = item.rect.divided(atDistance: min(19, item.rect.height * 0.27), from: .minYEdge)
        return [Placement(tile: item.tile, rect: header, header: true)] + layout(item.tile.children[...], in: body)
    }

    private static func drawHeader(_ item: Placement, context: GraphicsContext, scheme: ColorScheme) {
        let cell = item.rect.insetBy(dx: 0.7, dy: 0.7)
        guard cell.width > 0, cell.height > 0 else { return }
        context.fill(Path(cell), with: .color(tileColor(item.tile.change, scheme: scheme)))
        context.fill(Path(cell), with: .color(.black.opacity(0.21)))
        var header = context
        header.clip(to: Path(cell))
        if cell.width >= 24, cell.height >= 9 {
            header.draw(Text(item.tile.title).font(.system(size: 10, weight: .semibold)).foregroundColor(.white),
                        at: CGPoint(x: cell.minX + 4, y: cell.midY), anchor: .leading)
        }
    }

    private static func tileColor(_ change: Double?, scheme: ColorScheme) -> Color {
        let dark = scheme == .dark
        let value: UInt32
        if let change, change.isFinite {
            let magnitude = abs(change)
            let band = magnitude == 0 ? 0 : magnitude <= 0.01 ? 1 : magnitude <= 0.02 ? 2 : magnitude <= 0.03 ? 3 : 4
            let index = 4 + (change >= 0 ? band : -band)
            value = (dark ? Self.darkTiles : Self.lightTiles)[index]
        } else {
            value = dark ? 0x33363b : 0x8f96a2
        }
        return Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
                     blue: Double(value & 255) / 255)
    }

    private static let darkTiles: [UInt32] = [
        0xc73d3a, 0xa83e3b, 0x863e3c, 0x5f3b3c, 0x44484e, 0x2f5b47, 0x257350, 0x1d8a59, 0x159f62
    ]
    private static let lightTiles: [UInt32] = [
        0xc93b35, 0xb54742, 0x9b5652, 0x816260, 0x7a828e, 0x4d7e67, 0x2e8a61, 0x1e9962, 0x14a867
    ]

    private func resetZoom() {
        zoom = 1
        pan = .zero
    }

    private func setZoom(_ requested: CGFloat, size: CGSize) {
        let next = min(10, max(1, requested))
        let factor = next / zoom
        let center = CGSize(width: size.width / 2, height: size.height / 2)
        pan = clamped(CGSize(width: center.width - (center.width - pan.width) * factor,
                             height: center.height - (center.height - pan.height) * factor), scale: next, size: size)
        zoom = next
    }

    private func clamped(_ offset: CGSize, scale: CGFloat, size: CGSize) -> CGSize {
        CGSize(width: min(0, max(size.width * (1 - scale), offset.width)),
               height: min(0, max(size.height * (1 - scale), offset.height)))
    }

    private static func drawCell(_ item: Placement, context: GraphicsContext, scheme: ColorScheme, highlight: Bool) {
        let tile = item.tile
        let cell = item.rect.insetBy(dx: 0.7, dy: 0.7)
        guard cell.width > 0, cell.height > 0 else { return }
        context.fill(Path(cell), with: .color(tileColor(tile.change, scheme: scheme)))

        let symbol = tile.stock?.id
        let percentText = formatPercent(tile.change)
        let hasLogo = symbol != nil && cell.width >= 13 && cell.height >= 11 && HeatmapArtwork.hasIcon(for: symbol!)

        let spec = HeatmapTileLayout.resolve(
            w: cell.width,
            h: cell.height,
            tileTitle: tile.title,
            symbol: symbol,
            percentText: percentText,
            hasLogo: hasLogo
        )

        if !spec.showLogo && spec.title.isEmpty && !spec.showPct {
            if highlight && !tile.highlighted {
                let dim = scheme == .dark ? Color(white: 0.04).opacity(0.60) : Color(white: 0.96).opacity(0.53)
                context.fill(Path(cell), with: .color(dim))
            }
            return
        }

        var content = context
        content.clip(to: Path(cell))

        let icon = spec.showLogo ? symbol.flatMap { HeatmapArtwork.icon(for: $0) } : nil
        let logoH = (icon != nil && spec.showLogo) ? (spec.logoSide + spec.logoGap) : 0
        let textH = (spec.title.isEmpty ? 0 : spec.titleSize + 2) + (spec.showPct ? spec.pctSize + 2 : 0)
        var top = cell.midY - (textH + logoH) / 2

        if let icon, spec.showLogo {
            let logoRect = CGRect(x: cell.midX - spec.logoSide / 2, y: top, width: spec.logoSide, height: spec.logoSide)
            HeatmapArtwork.draw(icon, in: logoRect, context: content)
            top += logoH
        }

        if !spec.title.isEmpty {
            content.draw(
                Text(spec.title)
                    .font(.system(size: spec.titleSize, weight: .semibold))
                    .foregroundColor(.white),
                at: CGPoint(x: cell.midX, y: top + spec.titleSize * 0.86)
            )
            top += spec.titleSize + 2
        }

        if spec.showPct {
            content.draw(
                Text(percentText)
                    .font(.system(size: spec.pctSize, weight: .bold).monospacedDigit())
                    .foregroundColor(.white),
                at: CGPoint(x: cell.midX, y: top + spec.pctSize * 0.88)
            )
        }

        if highlight && !tile.highlighted {
            let dim = scheme == .dark ? Color(white: 0.04).opacity(0.60) : Color(white: 0.96).opacity(0.53)
            content.fill(Path(cell), with: .color(dim))
        }

        if highlight && tile.highlighted {
            context.stroke(Path(cell.insetBy(dx: 1, dy: 1)), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
        }
    }

    private static func formatPercent(_ change: Double?) -> String {
        guard let change, change.isFinite else { return "—" }
        let value = change * 100.0
        if abs(value) < 0.005 { return "0.00%" }
        return String(format: "%+.2f%%", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private func refresh(isBackground: Bool = false) async {
        let id = UUID()
        requestID = id
        guard !catalog.isEmpty else {
            if !isBackground { loading = false }
            return
        }
        if !isBackground { loading = true }
        defer {
            if !isBackground && requestID == id { loading = false }
        }
        do {
            let received = try await TencentQuotes.fetch(catalog.map(\.id))
            try Task.checkCancellation()
            guard requestID == id else { return }
            quotes.merge(received, uniquingKeysWith: { old, new in
                if let oldSource = old.source, let newSource = new.source {
                    return ExtendedQuotePriority.shouldReplace(
                        existingSource: oldSource,
                        existingTime: old.timestamp,
                        incomingSource: newSource,
                        incomingTime: new.timestamp
                    ) ? new : old
                }
                return new.timestamp >= old.timestamp ? new : old
            })
            LiteLog.heatmap.debug("Heatmap refreshed: \(received.count)/\(self.catalog.count) quotes received (scope: \(self.scope.rawValue), period: \(self.period.rawValue))")
            status = "腾讯盘中 · 本次 \(received.count)/\(catalog.count) · " + Date.now.formatted(.dateTime.hour().minute().second())
            if scope == .us && showsWeekendReference {
                let reference = try? await WeekendReferenceQuotes.fetch(spot: quotes)
                guard !Task.isCancelled, requestID == id, scope == .us, showsWeekendReference else { return }
                weekendReference = reference
            }
        } catch {
            if !Task.isCancelled && requestID == id && !isBackground {
                LiteLog.heatmap.error("Heatmap refresh failed: \(error.localizedDescription, privacy: .public)")
                status = "刷新失败 · 保留已有报价"
            }
        }
    }

    private func currentTiles() -> [Tile] {
        let level = route.last?.depth ?? (grouping == .secondary ? 1 : 0)
        let selected = catalog.filter { stock in
            if scope == .holdings { return Currency.securityCurrency(stock.id) == holdingsCurrency }
            guard let current = route.last else { return true }
            switch level {
            case 1: return stock.sector == current.id
            case 2: return stock.group == current.id
            default: return leaf(stock) == current.id
            }
        }
        let known = selected.compactMap(weight)
        let unknown = known.min().map { $0 / 4 } ?? 1
        if level >= 3 || scope == .holdings || (route.isEmpty && grouping == .flat) {
            return stockTiles(selected, unknown: unknown)
        }
        let grouped = Dictionary(grouping: selected) { stock in
            switch level {
            case 0: return stock.sector
            case 1: return stock.group
            default: return leaf(stock)
            }
        }
        return grouped.compactMap { id, stocks in
            guard let first = stocks.first else { return nil }
            let title = level == 0 ? first.sectorName : level == 1 ? first.groupName
                : first.subGroupName.isEmpty ? first.groupName : first.subGroupName
            var total = 0.0
            var changeSum = 0.0
            var measured = 0.0
            for stock in stocks {
                let allocation = weight(stock) ?? unknown
                total += allocation
                if let change = displayChange(stock.id), let known = weight(stock) {
                    changeSum += NSDecimalNumber(decimal: change).doubleValue * known
                    measured += known
                }
            }
            return Tile(id: id, title: title, stock: nil, weight: total,
                        change: measured > 0 ? changeSum / measured : nil,
                        highlighted: stocks.contains { picks.contains($0.id) },
                        children: stockTiles(stocks, unknown: unknown), depth: level + 1)
        }.sorted(by: larger)
    }

    private func displayChange(_ symbol: String) -> Decimal? {
        if period == .day, scope == .us, showsWeekendReference, let change = weekendReference?.change(for: symbol, at: .now) {
            return change
        }
        guard let quote = quotes[symbol] else { return nil }
        switch period {
        case .day:
            return quote.change
        case .minutes:
            return quote.periods?.fiveMinPercent.map { $0 / 100 }
        case .fiveDays:
            return quote.periods?.fiveDayPercent.map { $0 / 100 }
        case .tenDays:
            return quote.periods?.tenDayPercent.map { $0 / 100 }
        case .year:
            return quote.periods?.annualPercent.map { $0 / 100 }
        }
    }

    private func stockTiles(_ stocks: [HeatmapStock], unknown: Double) -> [Tile] {
        stocks.map { stock in
            Tile(id: stock.id, title: stock.id.allSatisfy(\.isNumber) ? stock.name : stock.id, stock: stock, weight: weight(stock) ?? unknown,
                 change: displayChange(stock.id).map { NSDecimalNumber(decimal: $0).doubleValue },
                 highlighted: picks.contains(stock.id))
        }.sorted(by: larger)
    }

    private func leaf(_ stock: HeatmapStock) -> String {
        stock.subGroup.isEmpty ? stock.group : stock.subGroup
    }

    private func weight(_ stock: HeatmapStock) -> Double? {
        if scope == .holdings {
            guard let shares = holdings[stock.id], let price = quotes[stock.id]?.price else { return nil }
            return NSDecimalNumber(decimal: price * shares).doubleValue
        }
        let amount = turnover ? quotes[stock.id]?.turnover : quotes[stock.id]?.capitalization
        return amount.map { NSDecimalNumber(decimal: $0).doubleValue }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private func larger(_ lhs: Tile, _ rhs: Tile) -> Bool {
        lhs.weight == rhs.weight ? lhs.id < rhs.id : lhs.weight > rhs.weight
    }

    private func open(_ tile: Tile) {
        if let stock = tile.stock { showHistory(stock.id, quotes[stock.id]) }
        else { route.append(Route(id: tile.id, title: tile.title, depth: tile.depth)) }
    }

    private static func layout(_ tiles: ArraySlice<Tile>, in rect: CGRect) -> [Placement] {
        zip(tiles, Treemap.layout(tiles.map(\.weight), in: rect)).map {
            Placement(tile: $0.0, rect: $0.1)
        }
    }
}

#if DEBUG
extension HeatmapView {
    @MainActor
    static func reviewSharePNG() -> Data? {
        let view = reviewFixture()
        return renderShare(tiles: view.currentTiles(), subtitle: "美股 · 设计预览 · 合成行情",
                           scheme: .dark, individuals: true, highlight: false)?.png
    }

    static func reviewFixture() -> HeatmapView {
        var view = HeatmapView(picks: ["MSFT", "NVDA", "GOOG"], showHistory: { _, _ in })
        let catalog = HeatmapStock.load()
        let timestamp = Date(timeIntervalSince1970: 1_798_516_800)
        let simulated = Dictionary(uniqueKeysWithValues: catalog.enumerated().map { index, stock in
            let multiple = Decimal(index % 13 - 6)
            let capitalization = Decimal(480_000_000_000) / Decimal(index + 1)
            return (stock.id, MarketQuote(price: 100 + multiple / 2, previousClose: 100, timestamp: timestamp,
                                          capitalization: capitalization, turnover: capitalization / 20,
                                          name: stock.name))
        })
        view._catalog = State(initialValue: catalog)
        view._quotes = State(initialValue: simulated)
        view._status = State(initialValue: "设计预览 · 合成行情")
        return view
    }
}
#endif
