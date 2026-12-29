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

    static func load() -> [HeatmapStock] {
        guard let url = Bundle.module.url(forResource: "heatmap_stocks", withExtension: "json"),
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
    let showHistory: (String) -> Void
    @State private var catalog: [HeatmapStock] = []
    @State private var quotes: [String: MarketQuote] = [:]
    @State private var route: [Route] = []
    @State private var status: String?
    @State private var loading = false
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
                Text("美股热力图").liteHeading()
                Spacer()
                if route.isEmpty {
                    Picker("行业", selection: $grouping) {
                        ForEach(Grouping.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.fixedSize()
                }
                Toggle("高亮自选", isOn: $highlight)
                Toggle("成交额", isOn: $turnover)
                Toggle("个股", isOn: $showsIndividuals)
                Button("刷新", systemImage: "arrow.clockwise") { Task { await refresh() } }.disabled(loading)
            }
            HStack {
                if !route.isEmpty {
                    Button("返回", systemImage: "chevron.left") { route.removeLast(); resetZoom() }
                    Text(route.map(\.title).joined(separator: " / "))
                } else {
                    Text("美国市场 · 行业")
                }
                Spacer()
                Text(status ?? "腾讯盘中 · 灰色代表缺少行情")
            }.font(.caption).foregroundStyle(.secondary)
            if catalog.isEmpty {
                ContentUnavailableView("无法加载证券目录", systemImage: "square.grid.3x3")
            } else {
                GeometryReader { proxy in
                    let rect = CGRect(origin: .zero, size: proxy.size)
                    let placements = layout(tiles[...], in: rect).flatMap(visiblePlacements)
                    let offset = clamped(pan, scale: zoom, size: proxy.size)
                    Canvas { context, _ in
                        for item in placements {
                            let frame = CGRect(x: item.rect.minX * zoom + offset.width,
                                               y: item.rect.minY * zoom + offset.height,
                                               width: item.rect.width * zoom, height: item.rect.height * zoom)
                            guard frame.intersects(rect) else { continue }
                            let visible = Placement(tile: item.tile, rect: frame, header: item.header)
                            if visible.header {
                                drawHeader(visible, context: context)
                            } else {
                                drawCell(visible, context: context)
                            }
                        }
                    }
                    .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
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
        .task {
            if catalog.isEmpty { catalog = HeatmapStock.load() }
            if quotes.isEmpty { await refresh() }
        }
    }

    private func visiblePlacements(_ item: Placement) -> [Placement] {
        guard showsIndividuals, !item.tile.children.isEmpty, item.rect.width > 0, item.rect.height > 0 else {
            return [item]
        }
        let (header, body) = item.rect.divided(atDistance: min(19, item.rect.height * 0.27), from: .minYEdge)
        return [Placement(tile: item.tile, rect: header, header: true)] + layout(item.tile.children[...], in: body)
    }

    private func drawHeader(_ item: Placement, context: GraphicsContext) {
        let cell = item.rect.insetBy(dx: 0.7, dy: 0.7)
        guard cell.width > 0, cell.height > 0 else { return }
        context.fill(Path(cell), with: .color(.white.opacity(0.075)))
        var header = context
        header.clip(to: Path(cell))
        if cell.width >= 24, cell.height >= 9 {
            header.draw(Text(item.tile.title).font(.system(size: 10, weight: .semibold)).foregroundColor(.white),
                        at: CGPoint(x: cell.minX + 4, y: cell.midY), anchor: .leading)
        }
    }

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

    private func drawCell(_ item: Placement, context: GraphicsContext) {
        let tile = item.tile
        let cell = item.rect.insetBy(dx: 0.7, dy: 0.7)
        guard cell.width > 0, cell.height > 0 else { return }
        let color = tile.change.map { value in
            (value >= 0 ? Color.green : Color.red).opacity(0.26 + min(abs(value) * 14, 0.65))
        } ?? .gray.opacity(0.36)
        context.fill(Path(cell), with: .color(color))
        if highlight && tile.highlighted {
            context.stroke(Path(cell.insetBy(dx: 1, dy: 1)), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
        }
        let iconSize = min(27, min(cell.width * 0.46, cell.height * 0.42))
        let icon = iconSize >= 12 ? tile.stock.flatMap { HeatmapArtwork.icon(for: $0.id) } : nil
        let hasTitle = cell.width > 36 && cell.height > 22 && (icon == nil || cell.height > 39)
        let hasChange = cell.width > 53 && cell.height > (icon == nil ? 42 : 60)
        var content = context
        content.clip(to: Path(cell))
        if let icon {
            let lift: CGFloat = hasChange ? 14 : hasTitle ? 7 : 0
            let logo = CGRect(x: cell.midX - iconSize / 2, y: cell.midY - iconSize / 2 - lift,
                              width: iconSize, height: iconSize)
            HeatmapArtwork.draw(icon, in: logo, context: content)
        }
        if hasTitle {
            let offset: CGFloat = icon == nil ? (hasChange ? -7 : 0) : (hasChange ? 7 : 11)
            content.draw(Text(tile.title).font(.system(size: min(16, cell.width / 7), weight: .semibold))
                .foregroundColor(.white), at: CGPoint(x: cell.midX, y: cell.midY + offset))
        }
        if hasChange {
            let change = tile.change?.formatted(.percent.precision(.fractionLength(2))) ?? "—"
            content.draw(Text(change).font(.caption.monospacedDigit()).foregroundColor(.white),
                         at: CGPoint(x: cell.midX, y: cell.midY + (icon == nil ? 10 : 22)))
        }
        if highlight && !tile.highlighted {
            content.fill(Path(cell), with: .color(.black.opacity(0.40)))
        }
    }

    private func refresh() async {
        guard !catalog.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let received = try await TencentQuotes.fetch(catalog.map(\.id))
            try Task.checkCancellation()
            quotes.merge(received, uniquingKeysWith: { old, new in new.timestamp >= old.timestamp ? new : old })
            status = "腾讯盘中 · 本次 \(received.count)/\(catalog.count) · " + Date.now.formatted(.dateTime.hour().minute())
        } catch {
            if !Task.isCancelled { status = "刷新失败 · 保留已有报价" }
        }
    }

    private func currentTiles() -> [Tile] {
        let level = route.last?.depth ?? (grouping == .secondary ? 1 : 0)
        let selected = catalog.filter { stock in
            guard let current = route.last else { return true }
            switch level {
            case 1: return stock.sector == current.id
            case 2: return stock.group == current.id
            default: return leaf(stock) == current.id
            }
        }
        let known = selected.compactMap(weight)
        let unknown = known.min().map { $0 / 4 } ?? 1
        if level >= 3 || (route.isEmpty && grouping == .flat) {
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
                if let change = quotes[stock.id]?.change, let known = weight(stock) {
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

    private func stockTiles(_ stocks: [HeatmapStock], unknown: Double) -> [Tile] {
        stocks.map { stock in
            Tile(id: stock.id, title: stock.id, stock: stock, weight: weight(stock) ?? unknown,
                 change: quotes[stock.id]?.change.map { NSDecimalNumber(decimal: $0).doubleValue },
                 highlighted: picks.contains(stock.id))
        }.sorted(by: larger)
    }

    private func leaf(_ stock: HeatmapStock) -> String {
        stock.subGroup.isEmpty ? stock.group : stock.subGroup
    }

    private func weight(_ stock: HeatmapStock) -> Double? {
        let amount = turnover ? quotes[stock.id]?.turnover : quotes[stock.id]?.capitalization
        return amount.map { NSDecimalNumber(decimal: $0).doubleValue }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private func larger(_ lhs: Tile, _ rhs: Tile) -> Bool {
        lhs.weight == rhs.weight ? lhs.id < rhs.id : lhs.weight > rhs.weight
    }

    private func open(_ tile: Tile) {
        if let stock = tile.stock { showHistory(stock.id) }
        else { route.append(Route(id: tile.id, title: tile.title, depth: tile.depth)) }
    }

    private func layout(_ tiles: ArraySlice<Tile>, in rect: CGRect) -> [Placement] {
        zip(tiles, Treemap.layout(tiles.map(\.weight), in: rect)).map {
            Placement(tile: $0.0, rect: $0.1)
        }
    }
}
