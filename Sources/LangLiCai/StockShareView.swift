import AppKit
import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct StockShare: Identifiable {
    let id = UUID()
    let symbol: String
    let name: String?
    let currency: Currency
    let quote: MarketQuote
    let capturedAt: Date
    let metrics: StockShareMetrics
}

struct SettlementShare: Identifiable {
    let sale: Sale
    let capturedAt: Date
    var id: UUID { sale.id }

    init?(sale: Sale, capturedAt: Date = .now) {
        guard sale.releasedCost > 0, sale.entry.shares > 0 else { return nil }
        self.sale = sale
        self.capturedAt = capturedAt
    }
}

struct StockShareView: View {
    private let share: StockShare?
    private let settlement: SettlementShare?

    init(share: StockShare) {
        self.share = share
        settlement = nil
    }

    init(settlement: SettlementShare) {
        share = nil
        self.settlement = settlement
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @State private var hidesAmounts = true
    @State private var dark: Bool?
    @State private var error: String?

    private var scheme: ColorScheme { (dark ?? (systemScheme == .dark)) ? .dark : .light }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(settlement == nil ? (share?.symbol ?? "") + " 分享预览" : "卖出交割单预览").font(.headline)
                Spacer()
                Picker("外观", selection: Binding(get: { scheme == .dark }, set: { dark = $0 })) {
                    Text("浅色").tag(false)
                    Text("深色").tag(true)
                }.pickerStyle(.segmented).frame(width: 128)
                if settlement != nil || share?.metrics.origin == .holdings { Toggle("隐藏盈亏金额", isOn: $hidesAmounts) }
            }
            artwork
                .scaleEffect(0.49)
                .frame(width: 265, height: 471)
                .accessibilityElement(children: .contain)
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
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

    @ViewBuilder private var artwork: some View {
        if let settlement {
            StockShareArtwork(settlement: settlement, scheme: scheme, hidesAmounts: hidesAmounts)
        } else if let share {
            StockShareArtwork(share: share, scheme: scheme, hidesAmounts: hidesAmounts)
        }
    }

    @MainActor
    private func export() {
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            error = "无法生成分享图片。"
            return
        }
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.png]
        if let settlement {
            dialog.nameFieldStringValue = "\(settlement.sale.entry.symbol)-settlement.png"
        } else if let share {
            dialog.nameFieldStringValue = "\(share.symbol)-\(share.metrics.origin.rawValue.replacingOccurrences(of: " ", with: "-")).png"
        }
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct StockShareArtwork: View {
    private let symbol: String
    private let name: String?
    private let currency: Currency
    private let capturedAt: Date
    private let session: MarketCalendar.Session?
    private let origin: StockShareOrigin?
    private let title: String?
    private let rate: Decimal
    private let basis: Decimal
    private let basisLabel: String
    private let priceValue: Decimal
    private let priceLabel: String
    private let detail: Decimal?
    private let detailLabel: String?
    let scheme: ColorScheme
    let hidesAmounts: Bool

    init(share: StockShare, scheme: ColorScheme, hidesAmounts: Bool) {
        symbol = share.symbol
        name = share.name
        currency = share.currency
        capturedAt = share.capturedAt
        session = share.quote.session
        origin = share.metrics.origin
        title = share.metrics.title
        rate = share.metrics.rate
        basis = share.metrics.basis
        basisLabel = share.metrics.basisLabel
        priceValue = share.quote.price
        priceLabel = "现价"
        detail = share.metrics.secondary
        detailLabel = share.metrics.secondaryLabel
        self.scheme = scheme
        self.hidesAmounts = hidesAmounts
    }

    init(settlement: SettlementShare, scheme: ColorScheme, hidesAmounts: Bool) {
        let sale = settlement.sale
        symbol = sale.entry.symbol
        name = sale.entry.name
        currency = sale.entry.currency
        capturedAt = settlement.capturedAt
        session = nil
        origin = nil
        title = "已实现收益率"
        rate = sale.profit / sale.releasedCost
        basis = sale.releasedCost / sale.entry.shares
        basisLabel = "买入均价"
        priceValue = sale.entry.price
        priceLabel = "卖出价"
        detail = sale.profit
        detailLabel = "已实现盈亏"
        self.scheme = scheme
        self.hidesAmounts = hidesAmounts
    }

    private var dark: Bool { scheme == .dark }
    private var palette: LitePalette { LitePalette(scheme) }
    private var warm: Color {
        dark ? Color(red: 0.89, green: 0.73, blue: 0.59) : Color(red: 0.55, green: 0.41, blue: 0.30)
    }
    private var rule: Color { warm.opacity(dark ? 0.22 : 0.35) }
    private var detailIsMoney: Bool { origin == nil || origin == .holdings }
    private var secondary: Decimal? {
        detailIsMoney && hidesAmounts ? nil : detail
    }
    private var baseline: CGFloat { secondary == nil ? 737.5 : 682.5 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            orbit
                .frame(width: 540, height: 390)
                .offset(y: 215)
            coin.position(x: 267.5, y: 407.5)
            masthead.offset(x: 40, y: 42)
            horizontalRule(y: 89)
            header.offset(x: 40, y: 100)
            returns.offset(x: 38, y: baseline - 92)
            let amountDivider = baseline + 33
            if let secondary {
                horizontalRule(y: amountDivider)
                HStack {
                    Text(detailLabel ?? "").font(.system(size: 14)).foregroundStyle(palette.muted)
                    Spacer()
                    Text(detailIsMoney ? money(secondary, signed: true) : percent(secondary))
                        .font(.system(size: 24, weight: .semibold)).monospacedDigit()
                }
                .frame(width: 460)
                .offset(x: 40, y: amountDivider + 18)
            }
            let priceDivider = amountDivider + (secondary == nil ? 0 : 63)
            horizontalRule(y: priceDivider)
            HStack(alignment: .top, spacing: 23) {
                price(basisLabel, value: basis)
                Rectangle().fill(rule).frame(width: 1, height: 43).padding(.top, 3)
                price(priceLabel, value: priceValue)
            }
            .frame(width: 460)
            .offset(x: 40, y: priceDivider + 21)
            horizontalRule(y: 898)
            footer.offset(x: 40, y: 914)
        }
        .frame(width: 540, height: 960)
        .foregroundStyle(palette.ink)
        .environment(\.colorScheme, scheme)
        .clipped()
    }

    private var backdrop: some View {
        ZStack {
            if dark {
                Color(red: 13 / 255, green: 14 / 255, blue: 16 / 255)
            } else {
                LinearGradient(colors: [Color(red: 0.985, green: 0.976, blue: 0.965),
                                        Color(red: 0.930, green: 0.906, blue: 0.875)],
                               startPoint: .top, endPoint: .bottom)
            }
            RadialGradient(colors: [warm.opacity(dark ? 0.11 : 0.16), .clear],
                           center: UnitPoint(x: 0.50, y: 0.42), startRadius: 8, endRadius: 340)
        }
    }

    private var orbit: some View {
        ZStack {
            ForEach(0..<15, id: \.self) { index in
                let distance = CGFloat(index - 7)
                Ellipse()
                    .stroke(
                        AngularGradient(colors: [.clear, warm.opacity(0.65), warm.opacity(0.12),
                                                 .clear, warm.opacity(0.42), .clear], center: .center),
                        lineWidth: index == 7 ? 1.05 : 0.48
                    )
                    .frame(width: 680 + distance * 2.6, height: 188 - distance * 1.6)
                    .rotationEffect(.degrees(-24))
                    .opacity(index == 7 ? 0.83 : 0.2 - Double(abs(index - 7)) * 0.018)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var coin: some View {
        let diameter: CGFloat = 253
        return ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.48), Color(red: 0.87, green: 0.79, blue: 0.69),
                                               Color(white: 0.48)], startPoint: .leading, endPoint: .trailing))
                .offset(y: 8)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 1), Color(white: 0.93), Color(white: 0.99)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(
                AngularGradient(colors: [warm, .white, warm.opacity(0.65), .white, warm], center: .center),
                lineWidth: 4
            )
            Circle().strokeBorder(.white.opacity(0.76), lineWidth: 2).padding(6)
            LiteMark(symbol: symbol, size: diameter * 0.59, medallion: true).foregroundStyle(Color(white: 0.16))
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(x: 1, y: 0.88)
        .rotationEffect(.degrees(-22))
        .shadow(color: .black.opacity(dark ? 0.6 : 0.23), radius: 21, x: 1, y: 22)
    }

    private var masthead: some View {
        HStack(spacing: 8) {
            LiteMark(size: 28)
            Text("浪理财").font(.system(size: 16, weight: .semibold))
            Rectangle().fill(rule).frame(width: 1, height: 14)
            Text("Langlicai").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.muted)
            Spacer()
            Text(Self.beijingTime(capturedAt)).font(.system(size: 13, weight: .medium))
                .monospacedDigit().foregroundStyle(palette.muted)
        }.frame(width: 460)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Color.clear.frame(height: 17)
            HStack(alignment: .center) {
                Text(symbol).font(.system(size: 45, weight: .semibold)).tracking(-1.9).lineLimit(1)
                Spacer()
                if let session {
                    sessionPill(session)
                }
            }
            if let name, name != symbol {
                Text(name).font(.system(size: 16)).foregroundStyle(palette.muted)
            }
        }.frame(width: 460, alignment: .leading)
    }

    private func sessionPill(_ session: MarketCalendar.Session) -> some View {
        let glyph: String
        switch session {
        case .overnight: glyph = "moon.stars.fill"
        case .premarket: glyph = "sunrise"
        case .postmarket: glyph = "sunset"
        default: glyph = "clock"
        }
        let ink = dark ? Color(red: 184 / 255, green: 206 / 255, blue: 1)
            : Color(red: 41 / 255, green: 78 / 255, blue: 168 / 255)
        let background = dark ? Color(red: 35 / 255, green: 43 / 255, blue: 61 / 255)
            : Color(red: 233 / 255, green: 239 / 255, blue: 253 / 255)
        let stroke = dark ? Color(red: 59 / 255, green: 77 / 255, blue: 112 / 255)
            : Color(red: 200 / 255, green: 214 / 255, blue: 247 / 255)
        return Label(session.rawValue, systemImage: glyph)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(background, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(stroke, lineWidth: 0.8) }
    }

    private var returns: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title ?? " ").font(.system(size: 15, weight: .medium)).foregroundStyle(warm)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(percent(rate).dropLast()))
                    .font(.system(size: 72, weight: .semibold)).tracking(-3.8)
                Text("%").font(.system(size: 42, weight: .medium))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: 464, alignment: .leading)
        }
    }

    private var footer: some View {
        HStack {
            if let origin {
                WatchlistMasthead(origin: origin, palette: palette)
            } else {
                Text("浪理财 · 个人投资组合看板").font(.system(size: 11, weight: .semibold))
            }
            Spacer()
            Text(origin == nil ? "按卖出流水结转计算" : "行情数据仅供参考").font(.system(size: 11))
        }
        .foregroundStyle(palette.muted)
        .frame(width: 460)
    }

    private func horizontalRule(y: CGFloat) -> some View {
        Rectangle().fill(rule).frame(width: 460, height: 0.7).offset(x: 40, y: y)
    }

    private func price(_ title: String, value: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(palette.muted)
            Text(money(value)).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.55)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func percent(_ value: Decimal) -> String {
        (value > 0 ? "+" : "") + value.formatted(.percent.precision(.fractionLength(2)))
    }

    private func money(_ value: Decimal, signed: Bool = false) -> String {
        let symbol = currency == .CNY ? "¥" : currency == .HKD ? "HK$" : "$"
        let sign = value < 0 ? "−" : signed && value > 0 ? "+" : ""
        return sign + symbol + abs(value).formatted(.number.precision(.fractionLength(2...6)))
    }

    static func beijingTime(_ time: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "Asia/Shanghai")
        format.dateFormat = "yyyy/MM/dd HH:mm"
        return format.string(from: time)
    }
}

struct WatchlistMasthead: View {
    let origin: StockShareOrigin
    let palette: LitePalette

    var body: some View {
        let letters = Array(origin.rawValue)
        let accents = letters.indices.filter { letters[$0].lowercased() == "i" }
        let title = letters.indices.reduce(into: AttributedString()) { result, index in
            var letter = AttributedString(String(letters[index]))
            letter.foregroundColor = index == accents.first ? palette.down
                : index == accents.last ? palette.up : palette.muted
            result += letter
        }
        HStack(spacing: 5) {
            Image(systemName: origin.symbol)
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(palette.window)
                .frame(width: 14, height: 14)
                .background(palette.ink, in: RoundedRectangle(cornerRadius: 4))
            Text(title).font(.system(size: 11, weight: .bold))
        }
    }
}
