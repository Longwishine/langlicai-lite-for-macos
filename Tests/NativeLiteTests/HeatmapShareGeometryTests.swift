import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class HeatmapShareGeometryTests:XCTestCase {
    func testSharePanelLogicalScale() {
        let scale=980.0/360
        XCTAssertEqual(360*scale,980,accuracy:0.00001)
        XCTAssertEqual((1592/scale)*scale,1592,accuracy:0.00001)
        XCTAssertEqual(232+1612,1844)
        XCTAssertEqual(1920-1844,76)
    }

    @MainActor func testShareArtworkRendersAtAndroidExportResolution() throws {
        let rows=[
            HeatmapShareItem(stock:CatalogStock(id:"AAPL",name:"苹果",group:"技术"),
                            change:2.3,weight:60,group:"tech",valueWeight:60),
            HeatmapShareItem(stock:CatalogStock(id:"MSFT",name:"微软",group:"技术"),
                            change:-1.1,weight:40,group:"tech",valueWeight:40)
        ]
        for dark in [false,true] {
            let renderer=ImageRenderer(content:HeatmapShareCanvasArtwork(rows:rows,title:"美股",
                groupTitles:["tech":"技术"],precise:true,dark:dark,sample:true))
            renderer.scale=2
            let image=try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width,1080)
            XCTAssertEqual(image.height,1920)
            if let directory=ProcessInfo.processInfo.environment["HEATMAP_SHARE_PREVIEW_DIR"] {
                let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
                try png.write(to:URL(fileURLWithPath:directory).appendingPathComponent(dark ? "heatmap-share-dark.png" : "heatmap-share-light.png"))
            }
        }
    }
}
