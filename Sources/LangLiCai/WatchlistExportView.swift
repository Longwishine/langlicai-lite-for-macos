import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct WatchlistExportRow: Identifiable {
    let id: String
    let name: String?
    let change: Decimal?
    let value: String?
    let held: Bool
}

struct WatchlistExportView: View {
    let origin: StockShareOrigin
    let rows: [WatchlistExportRow]
    let subtitle: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var error: String?

    private var artwork: WatchlistArtwork {
        WatchlistArtwork(origin: origin, rows: rows, subtitle: subtitle, scheme: scheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(origin == .market ? "环球市场预览" : "自选清单预览").font(.headline)
            ScrollView { artwork }.frame(maxHeight: 520)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("导出 PNG", systemImage: "square.and.arrow.up") { export() }
            }
        }
        .padding(20)
        .frame(width: 610)
    }

    @MainActor
    private func export() {
        let approximateHeight = Double(rows.count) * 46 + 430
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = min(2, 15_500 / approximateHeight, sqrt(15_000_000 / (550 * approximateHeight)))
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            error = "无法生成分享图片。"
            return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.png]
        save.nameFieldStringValue = origin == .market ? "LangLiCai-MarketIndex.png" : "LangLiCai-MyPicks.png"
        guard save.runModal() == .OK, let url = save.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

private struct WatchlistArtwork: View {
    let origin: StockShareOrigin
    let rows: [WatchlistExportRow]
    let subtitle: String?
    let scheme: ColorScheme

    private var palette: LitePalette { LitePalette(scheme) }

    var body: some View {
        let available = rows.compactMap(\.change)
        let gain = available.filter { $0 > 0 }.count
        let loss = available.filter { $0 < 0 }.count
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                LiteMark(size: 30)
                WatchlistMasthead(origin: origin, palette: palette)
                Text(origin == .market ? "环球市场" : "自选清单").font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
            }
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(palette.muted) }
            Divider().overlay(palette.stroke)
            if origin == .picks {
                let ordered = rows.filter { $0.change != nil }.sorted {
                    let first = $0.change ?? 0
                    let second = $1.change ?? 0
                    return first == second ? $0.held && !$1.held : first > second
                }
                let rate = available.isEmpty ? nil : available.reduce(0, +) / Decimal(available.count)
                VStack(alignment: .leading, spacing: 8) {
                    Text("等权平均涨跌幅").font(.caption.weight(.semibold)).foregroundStyle(palette.muted)
                    HStack(alignment: .firstTextBaseline) {
                        Text(format(rate)).font(.system(size: 52, weight: .heavy)).tracking(-3).monospacedDigit()
                        Spacer()
                        Text("涨 \(gain) / 跌 \(loss)").font(.caption).foregroundStyle(palette.muted)
                    }
                }
                if !ordered.isEmpty {
                    HStack(alignment: .center, spacing: 12) {
                        ForEach(Array(ordered.prefix(5))) { row in
                            VStack(spacing: 8) {
                                Circle().fill(.white)
                                    .overlay { Circle().strokeBorder(.brown.opacity(0.55), lineWidth: 2) }
                                    .overlay { LiteMark(symbol: row.id, size: 39, medallion: true) }
                                    .frame(width: 60, height: 60)
                                percentPill(row.change)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }.padding(.vertical, 6)
                }
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: 9) {
                        if origin == .picks { LiteMark(symbol: row.id, size: 25) }
                        Text(origin == .market ? row.name ?? row.id : row.id).font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                        if row.held {
                            Image(systemName: "briefcase").font(.system(size: 9)).foregroundStyle(palette.muted)
                        }
                        if origin == .picks, let name = row.name, name != row.id {
                            Text(name).font(.system(size: 11)).foregroundStyle(palette.muted).lineLimit(1)
                        }
                        Spacer()
                        if let value = row.value { Text(value).font(.system(size: 12)).monospacedDigit() }
                        percentPill(row.change).frame(width: 76, alignment: .trailing)
                    }.padding(.horizontal, 11).frame(height: 41)
                    if row.id != rows.last?.id { Divider().padding(.horizontal, 11) }
                }
            }
            .litePanel()
            HStack {
                WatchlistMasthead(origin: origin, palette: palette)
                Spacer()
                Text("行情数据仅供参考").font(.system(size: 11)).foregroundStyle(palette.muted)
            }
        }
        .padding(23)
        .frame(width: 550)
        .background(palette.raised)
        .foregroundStyle(palette.ink)
        .environment(\.colorScheme, scheme)
    }

    private func format(_ change: Decimal?) -> String {
        guard let change else { return "—" }
        return (change > 0 ? "+" : "") + change.formatted(.percent.precision(.fractionLength(2)))
    }

    private func percentPill(_ change: Decimal?) -> some View {
        let color = palette.movement(change)
        return Text(format(change)).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundStyle(color).padding(.horizontal, 7).padding(.vertical, 4)
            .background(color.opacity(0.13), in: Capsule())
    }
}
