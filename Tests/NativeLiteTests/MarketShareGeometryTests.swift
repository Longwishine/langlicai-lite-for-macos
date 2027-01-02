import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class MarketShareGeometryTests: XCTestCase {
    @MainActor func testAndroidGridAndExportBudget() throws {
        for count in [1, 3, 4, 12, 27] {
            let items=(0..<count).map { i in
                MarketIndex(id:"s_usINX\(i)",name:"指数\(i)",region:"美国",value:"6000",change:"1.25",status:"open")
            }
            let artwork=MarketIndicesArtwork(items:items,dark:true)
            let renderer=ImageRenderer(content:artwork)
            renderer.scale=1
            let image=try XCTUnwrap(renderer.cgImage)
            let rows=(count+2)/3
            let expectedHeight=(800+rows*212+max(0,rows-1)*16)/2
            XCTAssertEqual(image.width,600)
            XCTAssertEqual(image.height,expectedHeight)
            let scale=artwork.exportScale
            XCTAssertLessThanOrEqual(600*CGFloat(expectedHeight)*scale*scale,16_000_001)
            XCTAssertLessThanOrEqual(CGFloat(expectedHeight)*scale,16_000)
        }
    }
}
