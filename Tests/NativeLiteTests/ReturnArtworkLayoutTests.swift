import XCTest
import SwiftUI
@testable import NativeLite

final class ReturnArtworkLayoutTests:XCTestCase {
    func testAccountLogoMatchesAndroidSquareAndCenter() {
        let logo=ReturnArtworkLayout.accountLogo
        XCTAssertEqual(logo.width,logo.height)
        XCTAssertEqual(logo.minX*2,345)
        XCTAssertEqual(logo.minY*2,615)
        XCTAssertEqual(logo.width*2,390)
        XCTAssertEqual(logo.midX,270)
        XCTAssertEqual(logo.midY,405)
    }
    @MainActor func testAccountArtworkRendersAtExportSize() throws {
        let renderer=ImageRenderer(content:ReturnArtwork(title:"总资产",rate:"+1.23%",account:true,sample:true))
        renderer.scale=2
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,1080)
        XCTAssertEqual(image.height,1920)
    }
}
