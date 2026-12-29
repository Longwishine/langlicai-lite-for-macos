import AppKit
import SwiftUI

struct LitePalette {
    let dark: Bool

    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    var window: Color { dark ? rgb(18, 18, 20) : rgb(244, 245, 247) }
    var surface: Color { dark ? rgb(28, 28, 30) : .white }
    var raised: Color { dark ? rgb(36, 36, 39) : .white }
    var stroke: Color { dark ? rgb(58, 58, 62) : rgb(225, 228, 232) }
    var ink: Color { dark ? rgb(245, 245, 247) : rgb(22, 24, 28) }
    var muted: Color { dark ? rgb(154, 156, 162) : rgb(106, 112, 122) }
    var up: Color { dark ? rgb(125, 205, 158) : rgb(20, 142, 82) }
    var down: Color { dark ? rgb(232, 128, 122) : rgb(206, 62, 56) }

    func movement(_ value: Decimal?) -> Color {
        guard let value, value != 0 else { return muted }
        return value > 0 ? up : down
    }

    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }
}

struct LitePanel: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let radius: CGFloat

    func body(content: Content) -> some View {
        let palette = LitePalette(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(palette.surface, in: shape)
            .overlay { shape.strokeBorder(palette.stroke, lineWidth: 1).allowsHitTesting(false) }
    }
}

extension View {
    func litePanel(_ radius: CGFloat = 16) -> some View {
        modifier(LitePanel(radius: radius))
    }

    func liteHeading() -> some View {
        font(.system(size: 30, weight: .semibold))
            .tracking(-0.8)
            .accessibilityAddTraits(.isHeader)
    }
}

struct LiteMark: View {
    var symbol: String?
    var size: CGFloat
    var medallion = false

    var body: some View {
        Group {
            if let symbol, let image = Self.image(symbol, medallion: medallion) {
                Image(nsImage: image).resizable().scaledToFit()
            } else if let symbol {
                Text(String(symbol.prefix(3))).font(.system(size: size * 0.28, weight: .bold, design: .monospaced))
            } else if let image = Self.brand {
                Image(nsImage: image).resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let brand = Bundle.module.url(forResource: "LiteWave", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    private static func image(_ symbol: String, medallion: Bool) -> NSImage? {
        if medallion, let badge = badges[symbol] ?? (symbol == "GOOG" ? badges["GOOGL"] : nil) { return badge }
        return logos[symbol]
    }

    private static let logos = load(prefix: "stock_")
    private static let badges = load(prefix: "badge_")

    private static func load(prefix: String) -> [String: NSImage] {
        let symbols = ["AAPL", "MSFT", "NVDA", "GOOG", "GOOGL", "AMZN", "AVGO", "META", "TSLA", "LLY", "WMT", "JPM", "V"]
        return Dictionary(uniqueKeysWithValues: symbols.compactMap { symbol in
            guard let url = Bundle.module.url(forResource: prefix + symbol.lowercased(), withExtension: "png"),
                  let image = NSImage(contentsOf: url) else { return nil }
            return (symbol, image)
        })
    }
}
struct LiteDockButton: View {
    let icon: String
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let palette = LitePalette(scheme)
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected || hovering ? palette.ink : palette.muted)
                .frame(width: 44, height: 35)
                .background {
                    Capsule().fill(palette.ink.opacity(isSelected ? 0.12 : hovering ? 0.06 : 0))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: hovering)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isSelected)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(title)
    }
}
