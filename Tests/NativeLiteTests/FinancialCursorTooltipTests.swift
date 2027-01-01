import XCTest
@testable import NativeLite

final class FinancialCursorTooltipTests:XCTestCase {
    func testPlacementStaysInsidePlotAndAvoidsCursorWhenSpaceAllows() {
        let plot=CGRect(x:5,y:11,width:620,height:160)
        for point in [CGPoint(x:10,y:20),CGPoint(x:610,y:150),CGPoint(x:300,y:80)] {
            let placement=FinancialTooltipPlacement(plotRect:plot,cursor:point,candle:true,hasNote:true)
            XCTAssertTrue(plot.contains(placement.rect))
            XCTAssertFalse(placement.rect.contains(point))
            XCTAssertEqual(placement.columns,3)
        }
    }
    func testNarrowPlacementReflowsOHLC() {
        let compact=FinancialTooltipPlacement(plotRect:CGRect(x:5,y:11,width:180,height:160),
            cursor:CGPoint(x:90,y:20),candle:true,hasNote:false)
        XCTAssertEqual(compact.columns,2)
        let narrow=FinancialTooltipPlacement(plotRect:CGRect(x:5,y:11,width:130,height:160),
            cursor:CGPoint(x:60,y:130),candle:true,hasNote:true)
        XCTAssertEqual(narrow.columns,1)
        XCTAssertGreaterThan(narrow.rect.height,compact.rect.height)
        XCTAssertTrue(CGRect(x:5,y:11,width:130,height:160).contains(narrow.rect))
    }
    func testContentPrioritizesCloseAndExplainsCarriedOrPartialValues() {
        let date=Date(timeIntervalSince1970:1_780_321_800)
        var bar=TrendBar(date:date,open:100,high:110,low:90,close:105)
        bar.valuationInputs=[TrendValuationInput(positionIndex:0,currency:.usd,observedAt:date.addingTimeInterval(-60),
            source:"腾讯",carried:true)]
        let plot=FinancialPlot(bars:[bar],range:.daily,markets:[.usd])
        let candle=FinancialTooltipContent(bar:bar,plot:plot,range:.daily)
        XCTAssertEqual(candle.title,"收盘估值")
        XCTAssertEqual(candle.value,FinancialPlot.number(105))
        XCTAssertEqual(candle.details.map {$0.0},["开","高","低"])
        XCTAssertEqual(candle.note,"含沿用报价")
        bar.source="部分估值 1/2"
        let line=FinancialTooltipContent(bar:bar,plot:plot,range:.day)
        XCTAssertEqual(line.title,"组合估值")
        XCTAssertTrue(line.details.isEmpty)
        XCTAssertEqual(line.note,"部分持仓估值")
        XCTAssertTrue(FinancialTooltipContent(bar:bar,plot:plot,range:.weekly).date.hasPrefix("周起 "))
    }
}
