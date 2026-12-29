#if DEBUG
import AppKit
import LedgerCore
import SwiftUI

@MainActor
enum StockShareReview {
    static func run(to destination: URL) -> Never {
        do {
            _ = NSApplication.shared
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            guard ["MSFT", "GOOG", "601066", "SPY"].allSatisfy({ HeatmapArtwork.icon(for: $0) != nil }) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let now = Date(timeIntervalSince1970: 1_798_516_800)
            let ledger = try Ledger(entries: [
                Entry(kind: .buy, date: now.addingTimeInterval(-88 * 86_400), currency: .USD,
                      symbol: "MSFT", amount: 360, shares: 1, price: 360)
            ])
            let quote = MarketQuote(price: 420, previousClose: 417, timestamp: now,
                                    capitalization: nil, turnover: nil, name: "微软",
                                    vendor: "MSFT.OQ", session: .overnight)
            for origin in [StockShareOrigin.picks, .holdings] {
                guard let metrics = StockShareMetrics(origin: origin, price: quote.price,
                                                      sessionBasis: quote.previousClose, sessionLabel: "夜盘",
                                                      position: ledger.positions["MSFT"], now: now) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let share = StockShare(symbol: "MSFT", name: quote.name, currency: .USD,
                                       quote: quote, capturedAt: now, metrics: metrics)
                for scheme in [ColorScheme.dark, .light] {
                    let renderer = ImageRenderer(content: StockShareArtwork(share: share, scheme: scheme, hidesAmounts: false))
                    renderer.scale = 2
                    guard let image = renderer.cgImage, image.width == 1080, image.height == 1920,
                          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    let source = origin == .picks ? "mypicks" : "myholdings"
                    let mode = scheme == .dark ? "dark" : "light"
                    try png.write(to: destination.appendingPathComponent(source + "-" + mode + ".png"), options: .atomic)
                }
            }
            let account = try Ledger(entries: [
                Entry(kind: .deposit, date: now.addingTimeInterval(-90 * 86_400), currency: .USD, amount: 15_000),
                Entry(kind: .buy, date: now.addingTimeInterval(-89 * 86_400), currency: .USD, symbol: "AAPL",
                      amount: 4200, shares: 20, price: 210),
                Entry(kind: .buy, date: now.addingTimeInterval(-88 * 86_400), currency: .USD, symbol: "MSFT",
                      amount: 3600, shares: 10, price: 360)
            ])
            var trend = PortfolioTrend()
            for (index, dollars) in [14_500, 14_742, 14_650, 15_239, 15_084, 15_370, 15_908].enumerated() {
                trend.record(currency: .USD, at: Date.now.addingTimeInterval(Double(index - 6) * 86_400),
                             amount: Decimal(dollars))
            }
            let apple = MarketQuote(price: 236, previousClose: 233, timestamp: now,
                                    capitalization: nil, turnover: nil, name: "苹果")
            let fixtureQuotes = ["MSFT": quote, "AAPL": apple]
            let rates = TencentExchangeRates(usdCny: 7, usdHkd: Decimal(string: "7.8")!, sourceTime: now)
            let converted = AccountValuation(ledger: account, quotes: fixtureQuotes, currency: .CNY, rates: rates)
            let missingRate = AccountValuation(ledger: account, quotes: fixtureQuotes, currency: .CNY, rates: nil)
            let missingQuote = AccountValuation(ledger: account, quotes: ["MSFT": quote], currency: .USD, rates: nil)
            guard converted.total == 112_840, converted.profit == 7_840,
                  missingRate.total == nil, missingRate.missingRates,
                  missingQuote.total == nil, missingQuote.missingQuotes == 1, missingQuote.cash == 7_200 else {
                throw CocoaError(.fileWriteUnknown)
            }
            let sampleTime = Date(timeIntervalSince1970: 1_798_558_200) // 2026-12-29 15:30 UTC
            let fresh = MarketQuote(price: 420, previousClose: 417, timestamp: sampleTime.addingTimeInterval(-60),
                                    capitalization: nil, turnover: nil, name: "微软")
            let freshApple = MarketQuote(price: 236, previousClose: 233, timestamp: sampleTime.addingTimeInterval(-90),
                                         capitalization: nil, turnover: nil, name: "苹果")
            guard AccountValuation.sampleDate(ledger: account, quotes: ["MSFT": fresh, "AAPL": freshApple],
                                              now: sampleTime) == fresh.timestamp,
                  AccountValuation.sampleDate(ledger: account, quotes: ["MSFT": fresh, "AAPL": apple],
                                              now: sampleTime) == nil else {
                throw CocoaError(.fileWriteUnknown)
            }
            for scheme in [ColorScheme.dark, .light] {
                let preview = VStack(spacing: 4) {
                    OverviewView(ledger: account, quotes: fixtureQuotes, trend: trend, previewsTokens: true)
                    HStack(spacing: 4) {
                        ForEach(Array(["wallet.pass", "chart.pie", "globe.asia.australia", "square.grid.3x3.topleft.filled",
                                       "newspaper", "slider.horizontal.3"].enumerated()), id: \.offset) { index, icon in
                            LiteDockButton(icon: icon, title: icon, isSelected: index == 0) {}
                        }
                    }
                    .padding(6)
                    .background(LitePalette(scheme).surface, in: Capsule())
                    .overlay { Capsule().strokeBorder(LitePalette(scheme).stroke) }
                    .padding(.bottom, 13)
                }
                .frame(width: 920, height: 880)
                .background(LitePalette(scheme).window)
                .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: preview)
                renderer.scale = 1
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try png.write(to: destination.appendingPathComponent(scheme == .dark ? "overview-dark.png" : "overview-light.png"),
                              options: .atomic)
            }
            let heatmap = HeatmapView.reviewFixture()
                .frame(width: 1080, height: 700)
                .background(LitePalette(.dark).window)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: heatmap)
            renderer.scale = 1
            guard let image = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try png.write(to: destination.appendingPathComponent("heatmap-dark.png"), options: .atomic)
            guard let heatmapShare = HeatmapView.reviewSharePNG() else {
                throw CocoaError(.fileWriteUnknown)
            }
            try heatmapShare.write(to: destination.appendingPathComponent("heatmap-share-dark.png"), options: .atomic)
            guard let link = URL(string: "https://example.com/markets"),
                  let story = NewsShareView.render(NewsArticle(id: "sample", title: "环球市场早报：本周关注企业财报与经济数据",
                                                               url: link, date: now, source: "合成预览"), scheme: .dark) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try story.write(to: destination.appendingPathComponent("news-share-dark.png"), options: .atomic)
            let realized = RealizedShare(currency: .USD, grouped: true, results: [840, -125, 0],
                                         symbols: [.init(symbol: "MSFT", profit: 840, currency: .USD),
                                                   .init(symbol: "AAPL", profit: -125, currency: .USD)], capturedAt: now)
            guard let realizedPNG = RealizedShareView.render(realized, scheme: .dark, hidesAmounts: false) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try realizedPNG.write(to: destination.appendingPathComponent("realized-share-dark.png"), options: .atomic)
            let sold = try Ledger(entries: [
                Entry(kind: .buy, date: now.addingTimeInterval(-86_400), currency: .USD, symbol: "MSFT",
                      amount: 360, shares: 1, price: 360),
                Entry(kind: .sell, date: now, currency: .USD, symbol: "MSFT",
                      amount: 420, shares: 1, price: 420)
            ])
            guard let sale = sold.sales.first, let settlement = SettlementShare(sale: sale, capturedAt: now) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let settlementRenderer = ImageRenderer(content: StockShareArtwork(settlement: settlement, scheme: .dark,
                                                                              hidesAmounts: true))
            settlementRenderer.scale = 2
            guard let settlementImage = settlementRenderer.cgImage,
                  settlementImage.width == 1080, settlementImage.height == 1920,
                  let settlementPNG = NSBitmapImageRep(cgImage: settlementImage).representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try settlementPNG.write(to: destination.appendingPathComponent("settlement-share-dark.png"), options: .atomic)
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(EXIT_FAILURE)
        }
    }
}
#endif
