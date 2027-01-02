import XCTest
import AppKit
import CoreText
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

    func testShareLabelsUseAndroidFacesAndEllipsize() {
        XCTAssertEqual(NativeTypography.androidMedium(20).fontName,"Roboto-Medium")
        XCTAssertEqual(NativeTypography.androidBold(20).fontName,"Roboto-Bold")
        let title="A very long issuer name with a ticker (AAPL)"
        let full=ShareCanvas.textLine(title,size:29,rgb:0xffffff,bold:true,maxWidth:1000)
        let short=ShareCanvas.textLine(title,size:29,rgb:0xffffff,bold:true,maxWidth:120)
        XCTAssertGreaterThan(CTLineGetTypographicBounds(full,nil,nil,nil),120)
        XCTAssertLessThanOrEqual(CTLineGetTypographicBounds(short,nil,nil,nil),120.01)
        XCTAssertGreaterThan(CTLineGetTypographicBounds(short,nil,nil,nil),0)
    }
}
