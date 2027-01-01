import XCTest
import CoreText
@testable import NativeLite

final class HeatmapCanvasTypographyTests:XCTestCase {
    func testSubpixelSizesReuseTheSameFontAndMeasurement() {
        XCTAssertEqual(HeatmapTextRaster.size(12.001),12)
        XCTAssertEqual(HeatmapTextRaster.size(12.02),12)
        XCTAssertEqual(HeatmapTextRaster.size(12.04),12.0625)
        XCTAssertEqual(HeatmapTextRaster.size(.nan),0)
        let metrics=HeatmapTileTextMetrics()
        XCTAssertEqual(metrics.measure("英伟达",size:12.001),metrics.measure("英伟达",size:12.02))
        XCTAssertEqual(HeatmapCanvasTypography.measure("NVDA",size:12.001),
                       HeatmapCanvasTypography.measure("NVDA",size:12.02))
        let sizes=(0..<1000).map {HeatmapTextRaster.size(8+CGFloat($0)*0.001)}
        XCTAssertLessThanOrEqual(Set(sizes).count,17)
    }
    func testAndroidFontAndWeightAreAvailable() {
        let font=HeatmapCanvasTypography.latinFont(15)
        let name=CTFontCopyPostScriptName(font) as String
        XCTAssertTrue(name.lowercased().contains("roboto"),name)
        let variations=CTFontCopyVariation(font) as? [NSNumber:NSNumber]
        XCTAssertEqual(variations?[NSNumber(value:0x77676874)]?.intValue,700)
    }
    func testStackUsesAndroidBaselinesAndLogoGap() {
        let s=HeatmapTileLabelSpec(showLogo:true,logoSide:42,logoGap:4,title:"AAPL",
                                  titleSize:15,showPct:true,pctSize:16)
        let k=HeatmapTileStack.pointsPerDP
        let bounds=CGRect(x:10,y:20,width:150,height:120)
        let stack=HeatmapTileStack(spec:s,bounds:bounds)
        let top=bounds.midY-81*k/2
        XCTAssertEqual(stack.logoRect!.width,42*k,accuracy:0.001)
        XCTAssertEqual(stack.logoRect!.minY,top,accuracy:0.001)
        XCTAssertEqual(stack.titleBaseline!,top+(46+15*0.86)*k,accuracy:0.001)
        XCTAssertEqual(stack.percentBaseline!,top+(46+17+16*0.88)*k,accuracy:0.001)
    }
    func testMeasuredMixedTextFitsAndIsStable() {
        let m=HeatmapTileTextMetrics()
        for text in ["NVDA","贵州茅台","美光科技","-1.98%","AAPL"] {
            let width=m.measure(text,size:12)
            XCTAssertGreaterThan(width,0)
            XCTAssertEqual(width,Float(HeatmapCanvasTypography.measure(text,size:12)),accuracy:0.001)
            let fitted=m.fit(text,size:12,maxWidth:30)
            XCTAssertLessThanOrEqual(m.measure(fitted,size:12),30.001)
        }
    }
}
