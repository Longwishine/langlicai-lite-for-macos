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
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(EXIT_FAILURE)
        }
    }
}
#endif
