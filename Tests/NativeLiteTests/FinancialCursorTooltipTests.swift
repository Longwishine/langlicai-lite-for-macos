import XCTest
@testable import NativeLite

final class FinancialCursorTooltipTests:XCTestCase {
    func testIntradayTooltipUsesRangePrecisionAndAxisRemainsInteractive() throws {
        let date=try XCTUnwrap(Calendar.current.date(from:DateComponents(year:2026,month:12,day:7,hour:10,minute:5,second:15)))
        let bar=TrendBar(date:date,open:100,high:100,low:100,close:100)
        for (range,stamp):(FinancialRange,String) in [(.minutes5,"10:05:15"),(.hour,"10:05"),(.day,"10:05"),(.fiveDays,"12/07 10:05")] {
            let plot=FinancialPlot(bars:[bar],range:range,markets:[.usd])
            XCTAssertEqual(FinancialTooltipContent(bar:bar,plot:plot,range:range).date,stamp)
        }
        let rect=CGRect(x:5,y:10,width:100,height:80), axis=CGPoint(x:115,y:95)
        XCTAssertTrue(FinancialHoverGeometry.accepts(axis,plotRect:rect,range:.day))
        XCTAssertFalse(FinancialHoverGeometry.accepts(axis,plotRect:rect,range:.daily))
        XCTAssertFalse(FinancialHoverGeometry.accepts(CGPoint(x:CGFloat.nan,y:0),plotRect:rect,range:.day))
    }
    func testCachedLabelsKeepExchangeTimeZonesSeparate() {
        let date=Date(timeIntervalSince1970:1_780_321_800)
        let us=ExchangeCalendar.calendar(.usd).timeZone, hk=ExchangeCalendar.calendar(.hkd).timeZone
        let a=FinancialDateLabels.shared.string(date,zone:us,pattern:"yyyy-MM-dd HH:mm")
        let b=FinancialDateLabels.shared.string(date,zone:hk,pattern:"yyyy-MM-dd HH:mm")
        XCTAssertNotEqual(a,b)
        XCTAssertEqual(FinancialDateLabels.shared.string(date,zone:us,pattern:"yyyy-MM-dd HH:mm"),a)
    }
    func testPlacementStaysInsidePlotAndAvoidsCursorWhenSpaceAllows() {
        let plot=CGRect(x:5,y:11,width:620,height:160)
        for point in [CGPoint(x:10,y:20),CGPoint(x:610,y:150),CGPoint(x:300,y:80)] {
            let placement=FinancialTooltipPlacement(plotRect:plot,cursor:point,candle:true,hasNote:true)
            XCTAssertTrue(plot.contains(placement.rect))
            XCTAssertFalse(placement.rect.contains(point))
            XCTAssertEqual(placement.columns,3)
        }
    }
    func testTooltipCentersOnCursorAndClampsAtEdges() {
        let plot=CGRect(x:5,y:11,width:620,height:160)
        func placement(_ x:CGFloat) -> CGRect {
            FinancialTooltipPlacement(plotRect:plot,cursor:CGPoint(x:x,y:40),candle:true,hasNote:false).rect
        }
        XCTAssertEqual(placement(310).midX,310,accuracy:0.001)
        XCTAssertEqual(placement(6).minX,plot.minX+4,accuracy:0.001)
        XCTAssertEqual(placement(624).maxX,plot.maxX-4,accuracy:0.001)
    }
    func testCandleBodyMinimumIsCenteredOnOpenAndClose() {
        let flat=FinancialCandleGeometry.body(x:20,openY:50,closeY:50,width:4,stock:false)
        XCTAssertEqual(flat.midY,50,accuracy:0.001)
        XCTAssertEqual(flat.height,1.3,accuracy:0.001)
        let thin=FinancialCandleGeometry.body(x:20,openY:50,closeY:50.4,width:4,stock:false)
        XCTAssertEqual(thin.midY,50.2,accuracy:0.001)
        let normal=FinancialCandleGeometry.body(x:20,openY:50,closeY:60,width:4,stock:false)
        XCTAssertEqual(normal.minY,50,accuracy:0.001)
        XCTAssertEqual(normal.height,10,accuracy:0.001)
    }
    func testStockCandleKeepsAndroidMinimumBelowTopEdge() {
        for (open,close) in [(50.0,50.0),(50.0,50.4),(50.4,50.0)] {
            let body=FinancialCandleGeometry.body(x:20,openY:open,closeY:close,width:4,stock:true)
            XCTAssertEqual(body.minY,50,accuracy:0.001)
            XCTAssertEqual(body.height,1,accuracy:0.001)
        }
        let normal=FinancialCandleGeometry.body(x:20,openY:60,closeY:50,width:4,stock:true)
        XCTAssertEqual(normal.height,10,accuracy:0.001)
        XCTAssertEqual(FinancialCandleGeometry.wickWidth(stock:true),1)
        XCTAssertEqual(FinancialCandleGeometry.wickWidth(stock:false),0.9)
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
        XCTAssertEqual(FinancialTooltipContent(bar:bar,plot:plot,range:.day,currency:.cny).value,
                       Currency.cny.mark+FinancialPlot.number(105))
        let cny=FinancialTooltipContent(bar:bar,plot:plot,range:.daily,currency:.cny)
        XCTAssertEqual(cny.details.map {$0.1},[100,110,90].map {Currency.cny.mark+FinancialPlot.number(Double($0))})
        let hkd=FinancialTooltipContent(bar:bar,plot:plot,range:.daily,currency:.hkd)
        XCTAssertTrue(hkd.details.allSatisfy {$0.1.hasPrefix(Currency.hkd.mark)})
        XCTAssertTrue(FinancialTooltipContent(bar:bar,plot:plot,range:.weekly).date.hasPrefix("周起 "))
    }
}
