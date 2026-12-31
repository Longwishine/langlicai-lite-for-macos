import XCTest
import AppKit
@testable import NativeLite

final class NativeTypographyTests:XCTestCase {
    func testShareBrandArtworkIsBundled() throws {
        let url=try XCTUnwrap(NativeResources.bundle.url(forResource:"share_brand_logo_dark",withExtension:"png",subdirectory:"Artwork"))
        let image=try XCTUnwrap(NSImage(contentsOf:url))
        XCTAssertEqual(image.size.width,image.size.height)
        XCTAssertGreaterThanOrEqual(image.size.width,256)
    }
    func testBundledHeadingFontRegisters() {
        NativeTypography.register()
        XCTAssertNotNil(NSFont(name:"NotoSansCJKsc-Bold",size:23))
        XCTAssertNotNil(NativeResources.bundle.url(forResource:"LICENSE",withExtension:nil,subdirectory:"Fonts"))
    }
}
