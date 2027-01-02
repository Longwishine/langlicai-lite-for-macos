import XCTest
@testable import NativeLite

final class FinancialCursorTooltipTests:XCTestCase {
    func testCaptionUsesBundledAndroidRegularFont() {
        let font=NativeTypography.androidRegular(FinancialCaptionMetrics.font)
        XCTAssertTrue(font.fontName.lowercased().contains("roboto"),font.fontName)
        XCTAssertEqual(font.pointSize,FinancialCaptionMetrics.font,accuracy:0.001)
    }
    func testIntradayTooltipUsesRangePrecisionAndAxisRemainsInteractive() throws {
        let date=try XCTUnwrap(Calendar.current.date(from:DateComponents(year:2026,month:12,day:7,hour:10,minute:5,second:15)))
        let bar=TrendBar(date:date,open:100,high:100,low:100,close:100)
        for (range,stamp):(FinancialRange,String) in [(.minutes5,"10:05:15"),(.hour,"10:05"),(.day,"10:05"),(.fiveDays,"12/07 10:05")] {
            let plot=FinancialPlot(bars:[bar],range:range,markets:[.usd])
            XCTAssertEqual(FinancialTooltipContent(bar:bar,plot:plot,range:range).date,stamp)
        }
        let rect=CGRect(x:5,y:10,width:100,height:80), axis=CGPoint(x:115,y:95)
        XCTAssertTrue(FinancialHoverGeometry.accepts(axis,plotRect:rect,range:.day))
        XCTAssertTrue(FinancialHoverGeometry.accepts(axis,plotRect:rect,range:.daily))
        XCTAssertFalse(FinancialHoverGeometry.accepts(CGPoint(x:CGFloat.nan,y:0),plotRect:rect,range:.day))
    }
    func testCandleAxisSelectsNearestEndpoint() {
        let start=Date(timeIntervalSince1970:1_780_321_800)
        let bars=(0..<3).map { i in
            TrendBar(date:start.addingTimeInterval(Double(i)*86400),open:100,high:102,low:99,close:101)
        }
        let plot=FinancialPlot(bars:bars,range:.daily,markets:[.usd])
        XCTAssertEqual(plot.nearest(-0.2),0)
        XCTAssertEqual(plot.nearest(1.2),plot.bars.count-1)
        XCTAssertFalse(FinancialHoverGeometry.accepts(.zero,plotRect:.zero,range:.daily))
    }
    func testPinnedCandleSurvivesTimestampAdvancingWithinPeriod() throws {
        let calendar=ExchangeCalendar.calendar(.usd)
        let monday=try XCTUnwrap(calendar.date(from:DateComponents(year:2027,month:1,day:4,hour:16)))
        let tuesday=try XCTUnwrap(calendar.date(byAdding:.day,value:1,to:monday))
        let nextWeek=try XCTUnwrap(calendar.date(byAdding:.day,value:7,to:monday))
        func bar(_ date:Date,_ close:Double) -> TrendBar {
            TrendBar(date:date,open:100,high:110,low:90,close:close)
        }
        var cursor=FinancialCursorState()
        _=cursor.tap(monday)
        let refreshed=FinancialPlot(bars:[bar(tuesday,105)],range:.weekly,markets:[.usd])
        XCTAssertEqual(cursor.reconcile(refreshed)?.close,105)
        XCTAssertEqual(cursor.pinnedDate,tuesday)
        XCTAssertNil(cursor.tap(tuesday))
        _=cursor.tap(monday)
        XCTAssertNil(cursor.reconcile(FinancialPlot(bars:[bar(nextWeek,105)],range:.weekly,markets:[.usd])))
        XCTAssertNil(FinancialPlot(bars:[bar(tuesday,105)],range:.day,markets:[.usd]).observation(matching:monday))
    }
    func testCachedLabelsKeepExchangeTimeZonesSeparate() {
        let date=Date(timeIntervalSince1970:1_780_321_800)
        let us=ExchangeCalendar.calendar(.usd).timeZone, hk=ExchangeCalendar.calendar(.hkd).timeZone
        let a=FinancialDateLabels.shared.string(date,zone:us,pattern:"yyyy-MM-dd HH:mm")
        let b=FinancialDateLabels.shared.string(date,zone:hk,pattern:"yyyy-MM-dd HH:mm")
        XCTAssertNotEqual(a,b)
        XCTAssertEqual(FinancialDateLabels.shared.string(date,zone:us,pattern:"yyyy-MM-dd HH:mm"),a)
    }
    func testCaptionPlacementClampsToChartAndMovesAwayFromPrice() {
        let area=CGRect(x:0,y:12,width:620,height:160)
        let lines=["12/28    60,000.00","开61,000.00   高62,000.00   低59,000.00"]
        for point in [CGPoint(x:0,y:20),CGPoint(x:620,y:150),CGPoint(x:300,y:80)] {
            let rect=FinancialCaptionPlacement(area:area,cursor:point,lines:lines).rect
            XCTAssertTrue(area.contains(rect))
            let height=43*FinancialCaptionMetrics.scale
            XCTAssertEqual(rect.height,height,accuracy:0.001)
            XCTAssertEqual(rect.minY,point.y>area.midY ? area.minY : area.maxY-height,accuracy:0.001)
        }
        let narrow=CGRect(x:0,y:0,width:80,height:40)
        let rect=FinancialCaptionPlacement(area:narrow,cursor:.zero,lines:lines).rect
        XCTAssertTrue(narrow.contains(rect))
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
        XCTAssertEqual(line.captionLines.count,1)
        XCTAssertFalse(line.captionLines.contains("部分持仓估值"))
        XCTAssertEqual(FinancialTooltipContent(bar:bar,plot:plot,range:.day,currency:.cny).value,
                       Currency.cny.mark+FinancialPlot.number(105))
        let cny=FinancialTooltipContent(bar:bar,plot:plot,range:.daily,currency:.cny)
        XCTAssertEqual(cny.details.map {$0.1},[100,110,90].map {FinancialPlot.number(Double($0))})
        XCTAssertTrue(cny.captionLines[0].hasSuffix(Currency.cny.mark+FinancialPlot.number(105)))
        XCTAssertTrue(cny.captionLines[1].contains("开 "+FinancialPlot.number(100)))
        let hkd=FinancialTooltipContent(bar:bar,plot:plot,range:.daily,currency:.hkd)
        XCTAssertTrue(hkd.value.hasPrefix(Currency.hkd.mark))
        XCTAssertTrue(hkd.captionLines[1].contains("低 "+FinancialPlot.number(90)))
        XCTAssertEqual(candle.captionLines.count,2)
        XCTAssertTrue(candle.captionLines[1].hasPrefix("开"))
        XCTAssertEqual(FinancialTooltipContent(bar:bar,plot:plot,range:.weekly).date,plot.label(bar.date,pattern:"MM/dd"))
    }
}
