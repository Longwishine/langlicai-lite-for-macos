import CoreGraphics
import Foundation

public struct HeatmapTileLayout: Sendable {
    public static func isAShareSymbol(_ symbol: String?) -> Bool {
        guard let symbol, symbol.count == 6 else { return false }
        return symbol.allSatisfy(\.isNumber)
    }

    public struct Spec: Equatable, Sendable {
        public let showLogo: Bool
        public let logoSide: CGFloat
        public let logoGap: CGFloat
        public let title: String
        public let titleSize: CGFloat
        public let showPct: Bool
        public let pctSize: CGFloat

        public init(
            showLogo: Bool,
            logoSide: CGFloat,
            logoGap: CGFloat,
            title: String,
            titleSize: CGFloat,
            showPct: Bool,
            pctSize: CGFloat
        ) {
            self.showLogo = showLogo
            self.logoSide = logoSide
            self.logoGap = logoGap
            self.title = title
            self.titleSize = titleSize
            self.showPct = showPct
            self.pctSize = pctSize
        }
    }

    public static func defaultMeasureText(_ text: String, textSize: CGFloat) -> CGFloat {
        text.reduce(CGFloat.zero) { acc, ch in
            acc + (ch.asciiValue == nil ? textSize : textSize * 0.58)
        }
    }

    public static func defaultFitText(_ text: String, textSize: CGFloat, maxW: CGFloat) -> String {
        if defaultMeasureText(text, textSize: textSize) <= maxW { return text }
        for n in stride(from: text.count, through: 1, by: -1) {
            let candidate = String(text.prefix(n)) + "…"
            if defaultMeasureText(candidate, textSize: textSize) <= maxW {
                return candidate
            }
        }
        return ""
    }

    public static func resolve(
        w: CGFloat,
        h: CGFloat,
        tileTitle: String,
        symbol: String?,
        percentText: String,
        hasLogo: Bool,
        measureText: ((String, CGFloat) -> CGFloat)? = nil,
        fitText: ((String, CGFloat, CGFloat) -> String)? = nil
    ) -> Spec {
        let measure = measureText ?? defaultMeasureText
        let fit = fitText ?? { text, ts, maxW in
            if measure(text, ts) <= maxW { return text }
            for n in stride(from: text.count, through: 1, by: -1) {
                let candidate = String(text.prefix(n)) + "…"
                if measure(candidate, ts) <= maxW { return candidate }
            }
            return ""
        }

        if w < 16 || h < 10 {
            return Spec(showLogo: false, logoSide: 0, logoGap: 0, title: "", titleSize: 0, showPct: false, pctSize: 0)
        }
        let rawSize = min(w / 5.0, h / 3.6)
        let size = min(max(rawSize, 8.0), 15.0)
        let fallbackLabel = isAShareSymbol(symbol) ? tileTitle : symbol
        let name: String
        if let symbol, let fallbackLabel, measure(tileTitle, size) > w - 5.0 {
            name = fallbackLabel
        } else {
            name = tileTitle
        }
        let showName = symbol == nil || measure(name, size) <= w - 3.0
        let title = showName ? fit(name, size, w - 3.0) : ""
        let pctW = max(1.0, measure(percentText, size))
        let pctSize = min(size + 1.0, (w - 3.0) * size / pctW)
        let showPct = pctSize >= 8.0 && (title.isEmpty || h >= size + pctSize + 6.0)
        let textH = (title.isEmpty ? 0.0 : size + 2.0) + (showPct ? pctSize + 2.0 : 0.0)
        let side = min(min(w * 0.67, h - textH - 6.0), 42.0)
        let logoOnly = title.isEmpty && !showPct
        let showLogo = hasLogo && symbol != nil && side >= (logoOnly ? 10.0 : 15.0)
        return Spec(
            showLogo: showLogo,
            logoSide: showLogo ? side : 0.0,
            logoGap: (showLogo && !logoOnly) ? 4.0 : 0.0,
            title: title,
            titleSize: size,
            showPct: showPct,
            pctSize: pctSize
        )
    }
}
