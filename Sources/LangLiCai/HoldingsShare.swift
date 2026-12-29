import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct HoldingsShare: View {
    let positions: [Position]
    let quotes: [String: MarketQuote]
    @Environment(\.dismiss) private var dismiss
    @State private var hidesAmounts = true
    @State private var exportError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("持仓组合分享卡").font(.headline)
                Spacer()
                Toggle("隐藏账户金额", isOn: $hidesAmounts)
            }
            ScrollView { artwork }
                .frame(maxHeight: 490)
            if let exportError { Text(exportError).foregroundStyle(.red).font(.caption) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("导出 PNG", systemImage: "square.and.arrow.up") { export() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 570)
    }

    private var artwork: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if let url = Bundle.module.url(forResource: "LiteWave", withExtension: "png"),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(width: 34, height: 34).accessibilityHidden(true)
                }
                Text("MyHoldings · 持仓组合").font(.title2.bold())
            }
            Divider().overlay(.white.opacity(0.18))
            ForEach(positions, id: \.symbol) { position in
                let quote = quotes[position.symbol]
                let change = quote.flatMap { position.cost > 0 ? ($0.price * position.shares - position.cost) / position.cost : nil }
                HStack {
                    VStack(alignment: .leading) {
                        Text(position.symbol).font(.headline)
                        Text(position.currency.rawValue).foregroundStyle(.white.opacity(0.65))
                    }
                    Spacer()
                    if !hidesAmounts {
                        Text(quote.map { ($0.price * position.shares).formatted() } ?? "—")
                    }
                    Text(change?.formatted(.percent.precision(.fractionLength(2))) ?? "—")
                        .foregroundStyle(change.map { $0 >= 0 ? Color.red : Color.green } ?? .white.opacity(0.65))
                        .frame(width: 85, alignment: .trailing)
                }
                .monospacedDigit()
            }
            Divider().overlay(.white.opacity(0.18))
            Text("浪理财 Lite  ·  腾讯盘中报价")
                .font(.caption).foregroundStyle(.white.opacity(0.65))
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 520, alignment: .leading)
        .background(Color(white: 0.08))
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    private func export() {
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            exportError = "无法生成分享图片。"
            return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.png]
        save.nameFieldStringValue = "LangLiCai-MyHoldings.png"
        guard save.runModal() == .OK, let url = save.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }
}
