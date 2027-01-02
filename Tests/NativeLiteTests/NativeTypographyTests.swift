import XCTest
import AppKit
@testable import NativeLite

final class NativeTypographyTests: XCTestCase {
    func testAndroidRegularUsesRegularWeight() {
        let font=NativeTypography.androidRegular(12)
        XCTAssertEqual(font.fontName,"Roboto-Regular")
    }
}
