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

    private struct Route: Equatable {
        let id: String
        let title: String
    }

    private struct Tile {
        let id: String
        let title: String
        let stock: HeatmapStock?
        let weight: Double
        let change: Double?
        let highlighted: Bool
    }

    private struct Placement {
        let tile: Tile
        let rect: CGRect
    }

    var body: some View {
        let tiles = currentTiles()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("美股热力图").liteHeading()
                Spacer()
                Toggle("高亮自选", isOn: $highlight)
                Toggle("成交额", isOn: $turnover)
                Button("刷新", systemImage: "arrow.clockwise") { Task { await refresh() } }.disabled(loading)
            }
            HStack {
                if !route.isEmpty {
                    Button("返回", systemImage: "chevron.left") { route.removeLast() }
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
                    let placements = layout(tiles[...], in: rect)
                    Canvas { context, _ in
                        for item in placements {
                            let tile = item.tile
                            let cell = item.rect.insetBy(dx: 1, dy: 1)
                            guard cell.width > 0, cell.height > 0 else { continue }
                            let color = tile.change.map { value in
                                (value >= 0 ? Color.green : Color.red)
                                    .opacity(0.26 + min(abs(value) * 14, 0.65))
                            } ?? .gray.opacity(0.36)
                            context.fill(Path(cell), with: .color(color))
                            if highlight && tile.highlighted {
                                context.stroke(Path(cell.insetBy(dx: 1, dy: 1)),
                                               with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                            }
                            let iconSize = min(27, min(cell.width * 0.45, cell.height * 0.38))
                            let icon = iconSize >= 12 ? tile.stock.flatMap { HeatmapArtwork.icon(for: $0.id) } : nil
                            if let icon {
                                let origin = CGPoint(x: cell.midX - iconSize / 2,
                                                     y: cell.midY - iconSize / 2 - (cell.height > 44 ? 12 : 0))
                                HeatmapArtwork.draw(icon, in: CGRect(origin: origin,
                                                    size: CGSize(width: iconSize, height: iconSize)), context: context)
                            }
                            if cell.width > 42, cell.height > 22, icon == nil || cell.height > 44 {
                                let offset: CGFloat = icon == nil ? (cell.height > 44 ? -7 : 0) : 12
                                context.draw(Text(tile.title).font(.system(size: min(16, cell.width / 8), weight: .semibold))
                                    .foregroundColor(.white), at: CGPoint(x: cell.midX, y: cell.midY + offset))
                                if cell.width > 58, cell.height > (icon == nil ? 44 : 64) {
                                    let change = tile.change?.formatted(.percent.precision(.fractionLength(2))) ?? "—"
                                    context.draw(Text(change).font(.caption.monospacedDigit()).foregroundColor(.white),
                                                 at: CGPoint(x: cell.midX, y: cell.midY + (icon == nil ? 11 : 27)))
                                }
                            }
                        }
                    }
                    .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        if let tile = placements.first(where: { $0.rect.contains(location) })?.tile { open(tile) }
                    }
                    .accessibilityHidden(true)
                }
                Menu("选择行业或证券", systemImage: "list.bullet") {
                    ForEach(tiles, id: \.id) { tile in Button(tile.title) { open(tile) } }
                }
            }
        }
        .padding(24)
        .task {
            if catalog.isEmpty { catalog = HeatmapStock.load() }
            if quotes.isEmpty { await refresh() }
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
        let level = route.count
        let selected = catalog.filter { stock in
            guard let current = route.last else { return true }
            switch level {
            case 1: return stock.sector == current.id
            case 2: return stock.group == current.id
            default: return leaf(stock) == current.id
            }
        }
        let known = selected.compactMap(weight)
        let unknown = known.min().map { max(1, $0 / 5) } ?? 1
        if level >= 3 {
            return selected.map { stock in
                Tile(id: stock.id, title: stock.id, stock: stock, weight: weight(stock) ?? unknown,
                     change: quotes[stock.id]?.change.map { NSDecimalNumber(decimal: $0).doubleValue },
                     highlighted: picks.contains(stock.id))
            }.sorted(by: larger)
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
                        highlighted: stocks.contains { picks.contains($0.id) })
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
        else { route.append(Route(id: tile.id, title: tile.title)) }
    }

    private func layout(_ tiles: ArraySlice<Tile>, in rect: CGRect) -> [Placement] {
        guard let first = tiles.first else { return [] }
        guard tiles.count > 1 else { return [Placement(tile: first, rect: rect)] }
        let total = tiles.reduce(0) { $0 + $1.weight }
        var left = first.weight
        var split = tiles.index(after: tiles.startIndex)
        while split < tiles.index(before: tiles.endIndex), left + tiles[split].weight / 2 < total / 2 {
            left += tiles[split].weight
            split = tiles.index(after: split)
        }
        let fraction = left / total
        let division = rect.divided(atDistance: (rect.width >= rect.height ? rect.width : rect.height) * fraction,
                                    from: rect.width >= rect.height ? .minXEdge : .minYEdge)
        return layout(tiles[..<split], in: division.slice) + layout(tiles[split...], in: division.remainder)
    }
}
