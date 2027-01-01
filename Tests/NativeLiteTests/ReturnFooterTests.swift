import XCTest
import AppKit
import SwiftUI
@testable import NativeLite

final class ReturnFooterTests: XCTestCase {
    func testWatchlistFooterKinds() {
        XCTAssertEqual(ReturnFooterKind(label:"MyHoldings Watchlist"),.holding)
        XCTAssertEqual(ReturnFooterKind(label:"MyPicks Watchlist"),.pick)
        XCTAssertEqual(ReturnFooterKind(label:"浪理财 · 个人投资组合看板"),.plain)
    }
    @MainActor func testRenderWatchlistFooter() throws {
        for dark in [false,true] {
            for label in ["MyHoldings Watchlist","MyPicks Watchlist"] {
                let artwork=ReturnArtwork(title:"苹果",rate:"+12.34%",symbol:"AAPL",amount:"+$123.45",
                    cost:"$100",price:"$112.34",rateTitle:"已持仓 12 天",amountLabel:"未实现盈亏",
                    dark:dark,footerLabel:label,generatedAt:Date(timeIntervalSince1970:1798671600))
                let renderer=ImageRenderer(content:artwork)
                renderer.scale=2
                let image=try XCTUnwrap(renderer.cgImage)
                XCTAssertEqual(image.width,1080); XCTAssertEqual(image.height,1920)
                if let directory=ProcessInfo.processInfo.environment["NATIVE_LITE_RETURN_OUTPUT"] {
                    let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
                    let kind=label.contains("Holdings") ? "holding" : "pick"
                    try png.write(to:URL(fileURLWithPath:directory).appendingPathComponent("\(kind)-\(dark ? "dark" : "light").png"))
                }
            }
        }
    }
}
