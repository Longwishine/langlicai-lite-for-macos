import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct HoldingsShare: View {
    let positions: [Position]
    let quotes: [String: MarketQuote]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @State private var currency: Currency?
    @State private var dark: Bool?
    @State private var hidesAmounts = true
    @State private var exportError: String?

    private var currencies: [Currency] {
        Currency.allCases.filter { currency in positions.contains { $0.currency == currency } }
    }
    private var activeCurrency: Currency { currency ?? currencies.first ?? .CNY }
    private var scheme: ColorScheme { (dark ?? (systemScheme == .dark)) ? .dark : .light }
    private var canvas: HoldingsShareArtwork {
        HoldingsShareArtwork(positions: positions.filter { $0.currency == activeCurrency }, quotes: quotes,
                             currency: activeCurrency, hidesAmounts: hidesAmounts, scheme: scheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("持仓组合分享卡").font(.headline)
                Spacer()
                Toggle("隐藏金额", isOn: $hidesAmounts)
            }
            HStack {
                if currencies.count > 1 {
                    Picker("币种", selection: Binding(get: { activeCurrency }, set: { currency = $0 })) {
                        ForEach(currencies, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                }
                Spacer()
                Picker("外观", selection: Binding(get: { scheme == .dark }, set: { dark = $0 })) {
                    Text("浅色").tag(false)
                    Text("深色").tag(true)
                }.pickerStyle(.segmented).frame(width: 145)
            }
            ScrollView { canvas }.frame(maxHeight: 510)
            if let exportError { Text(exportError).foregroundStyle(.red).font(.caption) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("导出 PNG", systemImage: "square.and.arrow.up") { export() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600)
    }

    @MainActor
    private func export() {
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            exportError = "无法生成分享图片。"
            return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.png]
        save.nameFieldStringValue = "LangLiCai-MyHoldings-\(activeCurrency.rawValue).png"
        guard save.runModal() == .OK, let url = save.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct HoldingsShareArtwork: View {
    let positions: [Position]
    let quotes: [String: MarketQuote]
    let currency: Currency
    let hidesAmounts: Bool
    let scheme: ColorScheme

    private struct Holding: Identifiable {
        let position: Position
        let quote: MarketQuote?
        var id: String { position.symbol }
        var value: Decimal? { quote.map { $0.price * position.shares } }
        var change: Decimal? { value.flatMap { position.cost > 0 ? ($0 - position.cost) / position.cost : nil } }
    }

    private var palette: LitePalette { LitePalette(scheme) }
    private var gold: Color { palette.dark ? Color(red: 0.83, green: 0.72, blue: 0.51) : Color(red: 0.52, green: 0.39, blue: 0.22) }

    var body: some View {
        let rows = positions.map { Holding(position: $0, quote: quotes[$0.symbol]) }.sorted {
            if $0.value != $1.value { return ($0.value ?? -1) > ($1.value ?? -1) }
            return $0.id < $1.id
        }
        let priced = rows.compactMap(\.value)
        let total = priced.reduce(0, +)
        let cost = rows.reduce(0) { $0 + $1.position.cost }
        let complete = priced.count == rows.count && !rows.isEmpty
        let returnRate = complete && cost > 0 ? (total - cost) / cost : nil
        let winners = rows.filter { ($0.change ?? 0) > 0 }.count
        let losers = rows.filter { ($0.change ?? 0) < 0 }.count

        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 9) {
                LiteMark(size: 31)
                Text("浪理财 Lite").font(.system(size: 15, weight: .bold))
                Spacer()
                if let time = rows.compactMap({ $0.quote?.timestamp }).max() {
                    Text(time, format: .dateTime.month().day().hour().minute()).monospacedDigit()
                }
            }.foregroundStyle(palette.ink)
            Divider().overlay(palette.stroke)
            Text("持仓组合未实现收益率 · " + currency.rawValue)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(gold)
            HStack(alignment: .firstTextBaseline) {
                Text(percent(returnRate, signed: true))
                    .font(.system(size: 60, weight: .heavy)).tracking(-4).monospacedDigit()
                Spacer()
                Text("\(winners) 盈  \(losers) 亏  \(rows.count) 只")
                    .font(.caption.weight(.semibold)).padding(.vertical, 6).padding(.horizontal, 10)
                    .background(palette.stroke.opacity(0.5), in: Capsule())
            }
            stage(Array(rows.prefix(5)), total: total)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("仓位分布").fontWeight(.semibold)
                    Spacer()
                    Text(complete ? "按持仓市值" : "报价未齐")
                }.font(.caption).foregroundStyle(palette.muted)
                if total > 0 && complete {
                    GeometryReader { geometry in
                        HStack(spacing: 2) {
                            ForEach(rows) { row in
                                Capsule().fill(palette.movement(row.change).opacity(0.82))
                                    .frame(width: max(0, (geometry.size.width - CGFloat(rows.count - 1) * 2)
                                                      * ratio(row.value, total: total)))
                            }
                        }
                    }.frame(height: 5)
                }
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        token(row.id, size: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.id).font(.system(size: 14, weight: .bold))
                            if !hidesAmounts {
                                Text("成本 " + (row.position.cost / row.position.shares).formatted()
                                     + " · 现价 " + (row.quote?.price.formatted() ?? "—"))
                                    .font(.caption).foregroundStyle(palette.muted)
                            }
                        }
                        Spacer()
                        if complete, total > 0 {
                            Text(percent(row.value.map { $0 / total }))
                                .font(.caption.weight(.semibold)).monospacedDigit()
                        }
                        pill(row.change)
                    }.padding(.horizontal, 12).padding(.vertical, 8)
                    if row.id != rows.last?.id { Divider().padding(.leading, 56) }
                }
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(palette.stroke) }
            HStack {
                Label(StockShareOrigin.holdings.rawValue, systemImage: StockShareOrigin.holdings.symbol)
                Spacer()
                Text("腾讯行情 · 数据仅供参考")
            }.font(.caption).foregroundStyle(palette.muted)
        }
        .foregroundStyle(palette.ink)
        .padding(28)
        .frame(width: 550, alignment: .leading)
        .background(
            LinearGradient(colors: palette.dark ? [palette.window, palette.raised]
                           : [Color(red: 0.98, green: 0.96, blue: 0.92), Color(red: 0.93, green: 0.90, blue: 0.84)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .environment(\.colorScheme, scheme)
    }

    private func stage(_ rows: [Holding], total: Decimal) -> some View {
        let arrangement = rows.enumerated().sorted {
            let order = [2, 1, 3, 0, 4]
            return order[$0.offset] < order[$1.offset]
        }.map(\.element)
        return ZStack {
            Canvas { context, size in
                for index in 0..<3 {
                    let center = CGPoint(x: size.width * 0.5, y: size.height * 0.48 + CGFloat(index) * 9)
                    let ellipse = Path(ellipseIn: CGRect(x: center.x - size.width * 0.49, y: center.y - 24,
                                                          width: size.width * 0.98, height: 48))
                    context.stroke(ellipse, with: .color(gold.opacity(index == 1 ? 0.30 : 0.16)),
                                   style: StrokeStyle(lineWidth: 0.8, dash: index == 1 ? [3, 4] : []))
                }
            }
            HStack(alignment: .center, spacing: 4) {
                ForEach(arrangement) { row in
                    let weight = ratio(row.value, total: total)
                    let size = CGFloat(52 + min(1, weight * 2) * 44)
                    VStack(spacing: 8) {
                        token(row.id, size: size)
                        pill(row.change)
                    }.frame(maxWidth: .infinity)
                }
            }
        }.frame(height: 154)
    }

    private func token(_ symbol: String, size: CGFloat) -> some View {
        Circle().fill(.white)
            .overlay { Circle().strokeBorder(gold.opacity(0.8), lineWidth: size > 40 ? 3 : 1.5) }
            .overlay { LiteMark(symbol: symbol, size: size * 0.64, medallion: true).foregroundStyle(Color(white: 0.16)) }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: 5, y: size > 40 ? 5 : 1)
    }

    private func pill(_ value: Decimal?) -> some View {
        let color = palette.movement(value)
        return Text(percent(value, signed: true))
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .foregroundStyle(color)
            .padding(.vertical, 4).padding(.horizontal, 8)
            .background(color.opacity(0.13), in: Capsule())
    }

    private func percent(_ value: Decimal?, signed: Bool = false) -> String {
        guard let value else { return "—" }
        return (signed && value > 0 ? "+" : "") + value.formatted(.percent.precision(.fractionLength(2)))
    }

    private func ratio(_ value: Decimal?, total: Decimal) -> Double {
        guard let value, total > 0 else { return 0 }
        return min(1, max(0, NSDecimalNumber(decimal: value / total).doubleValue))
    }
}
