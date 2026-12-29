import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

struct NewsShareView: View {
    let article: NewsArticle
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @State private var usesDark: Bool?
    @State private var preview: NSImage?
    @State private var png: Data?
    @State private var failure: String?
    private var scheme: ColorScheme { (usesDark ?? (systemScheme == .dark)) ? .dark : .light }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("快讯分享预览").font(.headline)
                Spacer()
                Picker("外观", selection: Binding(get: { scheme == .dark }, set: { usesDark = $0 })) {
                    Text("浅色").tag(false)
                    Text("深色").tag(true)
                }.pickerStyle(.segmented).frame(width: 128)
            }
            if let preview {
                Image(nsImage: preview).resizable().scaledToFit()
                    .frame(maxWidth: 390, maxHeight: 520)
                    .accessibilityLabel(article.title)
            }
            if let failure { Text(failure).foregroundStyle(.red).font(.caption) }
            HStack {
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("导出 PNG", systemImage: "square.and.arrow.up") { save() }
                    .disabled(png == nil)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 440)
        .padding(20)
        .task(id: scheme) {
            png = Self.render(article, scheme: scheme)
            preview = png.flatMap { NSImage(data: $0) }
            failure = preview == nil ? "无法生成快讯分享图。" : nil
        }
    }

    @MainActor
    static func render(_ article: NewsArticle, scheme: ColorScheme) -> Data? {
        let renderer = ImageRenderer(content: NewsShareArtwork(article: article, scheme: scheme, qr: qr(for: article.url)))
        renderer.scale = 2
        guard let image = renderer.cgImage, image.width == 1080 else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    private static func qr(for url: URL) -> CGImage? {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let code = filter.outputImage else { return nil }
        let padded = code.composited(over: CIImage(color: CIColor(red: 1, green: 1, blue: 1))
            .cropped(to: code.extent.insetBy(dx: -4, dy: -4)))
        return CIContext(options: [.useSoftwareRenderer: true]).createCGImage(padded, from: padded.extent)
    }

    @MainActor
    private func save() {
        guard let png else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "LangLiCai-News.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png.write(to: url, options: .atomic); failure = nil }
        catch { failure = error.localizedDescription }
    }
}

private struct NewsShareArtwork: View {
    let article: NewsArticle
    let scheme: ColorScheme
    let qr: CGImage?

    var body: some View {
        let palette = LitePalette(scheme)
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 9) {
                LiteMark(size: 29)
                Text("浪理财").font(.system(size: 16, weight: .semibold))
                Text("财经快讯").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.muted)
                Spacer()
                Text(article.source).font(.caption)
                    .lineLimit(1).foregroundStyle(palette.muted)
            }
            Divider().overlay(palette.stroke)
            Text(StockShareArtwork.beijingTime(article.date)).font(.caption.monospacedDigit())
                .foregroundStyle(palette.muted)
            Text(article.title)
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.35)
                .lineSpacing(6)
                .lineLimit(10)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(palette.stroke)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("浪理财 Lite").font(.system(size: 13, weight: .semibold))
                    Text("资讯来自公开信源 · 内容仅供参考，不构成投资建议")
                        .font(.system(size: 10)).foregroundStyle(palette.muted)
                }
                Spacer()
                if let qr {
                    Image(decorative: qr, scale: 1).interpolation(.none).resizable()
                        .scaledToFit().frame(width: 60, height: 60)
                }
            }
        }
        .padding(36)
        .frame(width: 540, alignment: .leading)
        .foregroundStyle(palette.ink)
        .background(palette.window)
    }
}
