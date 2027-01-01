import XCTest
import CoreText
@testable import NativeLite

final class HeatmapCanvasTypographyTests:XCTestCase {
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
