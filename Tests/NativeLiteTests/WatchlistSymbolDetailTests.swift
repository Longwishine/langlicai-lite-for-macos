import XCTest
import SwiftUI
@testable import NativeLite

final class WatchlistSymbolDetailTests:XCTestCase {
    @MainActor func testPreviewInspectorRendersAtPanelHeight() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let store=PortfolioStore(directory:directory)
        store.setPreview(true)
        let view=WatchlistSymbolDetail(symbol:"AAPL",close:{},panelHeight:480)
            .environmentObject(store).frame(width:490)
        let renderer=ImageRenderer(content:view)
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,490)
        XCTAssertGreaterThan(image.height,480)
        XCTAssertLessThan(image.height,650)
        XCTAssertTrue(store.preview)
    }
}
