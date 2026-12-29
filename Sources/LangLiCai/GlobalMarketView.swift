import Foundation
import LedgerCore
import SwiftUI

private enum MarketRegion: String, Codable, CaseIterable {
    case america, europe, asia, other, common
    var title: String {
        switch self {
        case .america: return "美洲"
        case .europe: return "欧洲"
        case .asia: return "亚洲"
        case .other: return "其他"
        case .common: return "常用"
        }
    }
}

private struct GlobalIndex: Codable, Identifiable {
    let id: String
    let name: String
    let region: MarketRegion
    let location: String
    let value: Decimal
    let change: Decimal?
    let sourceStatus: String
}

private struct GlobalSnapshot: Codable {
    let retrievedAt: Date
    let indices: [GlobalIndex]
}

private enum GlobalMarket {
    static func fetch() async throws -> GlobalSnapshot {
        guard let url = URL(string: "https://proxy.finance.qq.com/ifzqgtimg/appstock/app/rank/indexRankDetail2") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("https://finance.qq.com/", forHTTPHeaderField: "Referer")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2_097_152 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let regions = root["data"] as? [String: Any] else { throw URLError(.cannotParseResponse) }
        var unique: Set<String> = []
        var indices: [GlobalIndex] = []
        for region in MarketRegion.allCases {
            guard let rows = regions[region.rawValue] as? [[String: Any]] else { continue }
            for row in rows {
                guard let id = row["qtcode"] as? String, !id.isEmpty, id != "ftXIN9",
                      let name = row["name"] as? String, !name.isEmpty,
                      let value = decimal(row["zxj"]), value > 0, unique.insert(id).inserted else { continue }
                indices.append(GlobalIndex(id: id, name: name, region: region, location: row["location"] as? String ?? "",
                                           value: value, change: decimal(row["zdf"]),
                                           sourceStatus: row["state"] as? String ?? ""))
            }
        }
        guard !indices.isEmpty else { throw URLError(.resourceUnavailable) }
        return GlobalSnapshot(retrievedAt: .now, indices: indices)
    }

    private static func decimal(_ field: Any?) -> Decimal? {
        let text = field as? String ?? (field as? NSNumber)?.stringValue
        return text.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
            .flatMap { $0.isNaN ? nil : $0 }
    }
}

struct GlobalMarketView: View {
    @AppStorage("market.global.snapshot.v1") private var stored = Data()
    @AppStorage("market.global.favorites.v1") private var storedFavorites = Data()
    @State private var region: MarketRegion?
    @State private var sortChange = false
    @State private var favoritesOnly = false
    @State private var error: String?
    @State private var loading = false
    @State private var sharing = false

    private var snapshot: GlobalSnapshot? { try? JSONDecoder().decode(GlobalSnapshot.self, from: stored) }
    private var favorites: Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: storedFavorites)) ?? []
    }

    var body: some View {
        let current = snapshot
        let activeFavorites = favorites
        let filtered = (current?.indices ?? []).filter {
            (region == nil || region == $0.region) && (!favoritesOnly || activeFavorites.contains($0.id))
        }
        let rows = filtered.sorted {
            let first = activeFavorites.contains($0.id)
            let second = activeFavorites.contains($1.id)
            if first != second { return first }
            if sortChange {
                if let lhs = $0.change, let rhs = $1.change, lhs != rhs { return lhs > rhs }
                if ($0.change == nil) != ($1.change == nil) { return $0.change != nil }
            }
            return $0.id < $1.id
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("环球市场").liteHeading()
            HStack {
                Picker("地区", selection: $region) {
                    Text("全部").tag(nil as MarketRegion?)
                    ForEach(MarketRegion.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .fixedSize()
                Toggle("按涨跌排序", isOn: $sortChange)
                Toggle("仅收藏", isOn: $favoritesOnly)
                Spacer()
                Button("分享", systemImage: "square.and.arrow.up") { sharing = true }.disabled(rows.isEmpty)
                Button("刷新", systemImage: "arrow.clockwise") { Task { await refresh() } }
                    .disabled(loading)
            }
            if let current {
                Text("腾讯指数快照 · " + current.retrievedAt.formatted(.dateTime.month().day().hour().minute()))
                    .foregroundStyle(.secondary).font(.caption)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    weather(current, now: context.date)
                }
            }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.caption) }
            if loading && current == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                ContentUnavailableView("暂无指数", systemImage: "globe.asia.australia")
            } else {
                Table(rows) {
                    TableColumn("收藏") { row in
                        let isFavorite = activeFavorites.contains(row.id)
                        Button {
                            var updated = favorites
                            if isFavorite { updated.remove(row.id) } else { updated.insert(row.id) }
                            if let data = try? JSONEncoder().encode(updated) { storedFavorites = data }
                        } label: {
                            Image(systemName: isFavorite ? "star.fill" : "star")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")
                    }.width(48)
                    TableColumn("指数", value: \.name)
                    TableColumn("地区") { Text($0.location.isEmpty ? $0.region.title : $0.location) }
                    TableColumn("点位") { Text($0.value.formatted()) }
                    TableColumn("涨跌幅") { row in
                        Text(row.change.map { ($0 / 100).formatted(.percent.precision(.fractionLength(2))) } ?? "—")
                            .foregroundStyle(row.change.map { $0 >= 0 ? Color.red : Color.green } ?? .secondary)
                    }
                }
            }
        }
        .padding(24)
        .sheet(isPresented: $sharing) {
            let exported = rows.map {
                WatchlistExportRow(id: $0.id, name: $0.name, change: $0.change.map { $0 / 100 },
                                   value: $0.value.formatted(), held: false)
            }
            WatchlistExportView(origin: .market, rows: exported,
                                subtitle: (region?.title ?? "全部地区") + " · 最近行情")
        }
        .task {
            if snapshot == nil { await refresh() }
        }
    }

    private func weather(_ current: GlobalSnapshot, now: Date) -> some View {
        let age = now.timeIntervalSince(current.retrievedAt)
        let eligible = current.indices.filter {
            (region == nil || $0.region == region)
                && $0.sourceStatus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "open"
        }
        let samples = eligible.compactMap { row in
            row.change.map { MarketWeather.Sample(change: NSDecimalNumber(decimal: $0).doubleValue) }
        }
        let score = (0...120).contains(age) ? MarketWeather.score(samples) : nil
        return HStack {
            Label("市场天气", systemImage: "cloud.sun")
            Spacer()
            if let score {
                Text("\(score.temperature)° · \(score.label) · \(score.positiveCount)/\(score.count) 指数上涨")
                    .monospacedDigit()
            } else {
                Text("暂无有效交易中样本").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(12)
        .litePanel(12)
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let fetched = try await GlobalMarket.fetch()
            try Task.checkCancellation()
            stored = try JSONEncoder().encode(fetched)
            error = nil
        } catch {
            if !Task.isCancelled {
                self.error = snapshot == nil ? "暂时无法获取全球指数。" : "刷新失败，当前显示上次获取的快照。"
            }
        }
    }
}
