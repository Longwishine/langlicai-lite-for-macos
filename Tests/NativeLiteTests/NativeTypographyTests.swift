import XCTest
import AppKit
@testable import NativeLite

final class NativeTypographyTests: XCTestCase {
    func testAndroidRegularUsesRegularWeight() {
        let font=NativeTypography.androidRegular(12)
        XCTAssertEqual(font.fontName,"Roboto-Regular")
    }
    func testPortfolioAxisMeasuresTheSameRobotoFaceItDraws() {
        let size=FinancialAxisDensity.fontSize
        let font=NativeTypography.androidRegular(size)
        for label in ["0.02","12,345.67","123,456,789.00"] {
            let width=(label as NSString).size(withAttributes:[.font:font]).width
            XCTAssertEqual(FinancialAxisDensity.labelWidth(label),width,accuracy:0.0001)
        }
        let width=FinancialAxisDensity.axisWidth(labels:["12,345.67"],availableWidth:500)
        XCTAssertEqual(width,FinancialAxisDensity.labelWidth("12,345.67")+10*TokenMotion.displayScale,accuracy:0.0001)
        XCTAssertLessThanOrEqual(FinancialAxisDensity.axisWidth(labels:["123,456,789.00"],availableWidth:40),40*0.38)
    }

}
