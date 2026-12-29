import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct RealizedShare: Identifiable {
    struct SymbolResult: Identifiable {
        var id: String { currency.rawValue + ":" + symbol }
        let symbol: String
        let profit: Decimal
        let currency: Currency
    }

    let id = UUID()
    let currency: Currency
    let grouped: Bool
    let results: [Decimal]
    let symbols: [SymbolResult]
    let capturedAt: Date
    var fxSourceTime: Date? = nil

    var gains: [Decimal] { results.filter { $0 > 0 } }
    var losses: [Decimal] { results.filter { $0 < 0 } }
    var winRate: Decimal {
        let decided = gains.count + losses.count
        return decided == 0 ? 0 : Decimal(gains.count) / Decimal(decided)
    }
}

struct RealizedShareView: View {
    let share: RealizedShare
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @State private var dark: Bool?
    @State private var hidesAmounts = true
    @State private var error: String?

    private var scheme: ColorScheme { (dark ?? (systemScheme == .dark)) ? .dark : .light }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("已实现收益分享预览").font(.headline)
                Spacer()
                Picker("外观", selection: Binding(get: { scheme == .dark }, set: { dark = $0 })) {
                    Text("浅色").tag(false)
                    Text("深色").tag(true)
                }.pickerStyle(.segmented).frame(width: 128)
                Toggle("隐藏金额", isOn: $hidesAmounts)
            }
            RealizedShareArtwork(share: share, scheme: scheme, hidesAmounts: hidesAmounts)
                .scaleEffect(0.49)
                .frame(width: 265, height: 471)
                .accessibilityElement(children: .contain)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("导出 PNG", systemImage: "square.and.arrow.up") { export() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    @MainActor
    static func render(_ share: RealizedShare, scheme: ColorScheme, hidesAmounts: Bool) -> Data? {
        let renderer = ImageRenderer(content: RealizedShareArtwork(share: share, scheme: scheme, hidesAmounts: hidesAmounts))
        renderer.scale = 2
        guard let image = renderer.cgImage, image.width == 1080, image.height == 1920 else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    @MainActor
    private func export() {
        guard let data = Self.render(share, scheme: scheme, hidesAmounts: hidesAmounts) else {
            error = "无法生成已实现收益分享图。"
            return
        }
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.png]
        dialog.nameFieldStringValue = "LangLiCai-Realized-\(share.currency.rawValue).png"
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct RealizedShareArtwork: View {
    let share: RealizedShare
    let scheme: ColorScheme
    let hidesAmounts: Bool

    private var palette: LitePalette { LitePalette(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                LiteMark(size: 28)
                Text("浪理财").font(.system(size: 16, weight: .semibold))
                Text("Langlicai").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.muted)
                Spacer()
                Text(StockShareArtwork.beijingTime(share.capturedAt)).font(.system(size: 13))
                    .foregroundStyle(palette.muted)
            }
            rule
            VStack(alignment: .leading, spacing: 7) {
                Text("累计已实现收益").font(.system(size: 33, weight: .semibold))
                Text("按卖出流水结转统计 · " + share.currency.rawValue + (share.grouped ? " · 按标的" : " · 逐笔"))
                    .font(.system(size: 14)).foregroundStyle(palette.muted)
            }
            .padding(.vertical, 10)
            VStack(alignment: .leading, spacing: 9) {
                label("累计净盈亏")
                amount(share.results.reduce(0, +), size: 52)
                let winRate = share.winRate.formatted(.percent.precision(.fractionLength(2)))
                label("胜率 \(winRate)  (\(share.gains.count) 盈 / \(share.losses.count) 亏)")
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { panel }
            HStack(spacing: 12) {
                metric("盈利总计", values: share.gains)
                metric("亏损总计", values: share.losses)
            }
            if !share.symbols.isEmpty {
                label("主要已结转标的").padding(.top, 15)
                ForEach(share.symbols.prefix(4)) { result in
                    HStack(spacing: 16) {
                        LiteMark(symbol: result.symbol, size: 42, medallion: true)
                        Text(result.symbol).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 12)
                        amount(result.profit, size: 23, currency: result.currency)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 66)
                    .background { panel }
                }
            }
            Spacer(minLength: 0)
            rule
            HStack {
                Text("浪理财 · 个人投资组合看板")
                Spacer()
                Text(share.fxSourceTime.map { "腾讯汇率 · " + StockShareArtwork.beijingTime($0) } ?? "按卖出流水结转计算 · 仅供参考")
            }
            .font(.system(size: 11))
            .foregroundStyle(palette.muted)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 38)
        .frame(width: 540, height: 960)
        .foregroundStyle(palette.ink)
        .background(palette.window)
        .environment(\.colorScheme, scheme)
    }

    private var rule: some View { Rectangle().fill(palette.stroke).frame(height: 0.75) }

    private var panel: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(palette.surface)
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(palette.stroke) }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundStyle(palette.muted)
    }

    private func metric(_ title: String, values: [Decimal]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label("\(title) · \(values.count)\(share.grouped ? "只" : "笔")")
            amount(values.reduce(0, +), size: 28)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { panel }
    }

    private func amount(_ value: Decimal, size: CGFloat, currency: Currency? = nil) -> some View {
        let sign = value < 0 ? "−" : value > 0 ? "+" : ""
        let format = abs(value).formatted(.currency(code: (currency ?? share.currency).rawValue).precision(.fractionLength(2)))
        return Text(hidesAmounts ? "••••" : sign + format)
            .font(.system(size: size, weight: .semibold)).monospacedDigit()
            .foregroundStyle(hidesAmounts ? palette.muted : palette.movement(value))
            .lineLimit(1).minimumScaleFactor(0.5)
    }
}
