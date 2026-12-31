import XCTest
@testable import NativeLite

final class FinancialPlotTests:XCTestCase {
    private func day(_ year:Int,_ month:Int,_ day:Int,_ hour:Int=0,_ minute:Int=0,_ currency:Currency = .usd) -> Date {
        let c=ExchangeCalendar.calendar(currency)
        return c.date(from:DateComponents(year:year,month:month,day:day,hour:hour,minute:minute))!
    }
    private func bar(_ date:Date,_ open:Double,_ close:Double) -> TrendBar {
        TrendBar(date:date,open:open,high:max(open,close)+2,low:min(open,close)-1,close:close)
    }
    func testShortWindowsFillFromLeftThenAlignRight() {
        let t=day(2026,12,30,10)
        let short=FinancialPlot(bars:[bar(t,100,101),bar(t.addingTimeInterval(60),101,102)],range:.minutes5,markets:[.usd])
        XCTAssertEqual(short.start,t)
        XCTAssertEqual(short.end,t.addingTimeInterval(300))
        XCTAssertEqual(short.fraction(1),0.2,accuracy:0.00001)
        let long=FinancialPlot(bars:(0...10).map {bar(t.addingTimeInterval(Double($0)*60),100,101)},range:.minutes5,markets:[.usd])
        XCTAssertEqual(long.bars.count,6)
        XCTAssertEqual(long.fraction(0),0,accuracy:0.00001)
        XCTAssertEqual(long.fraction(5),1,accuracy:0.00001)
    }
    func testFullDayAndFiveDayUseSessionAndBreaks() {
        let a=day(2026,12,30,10), b=day(2026,12,30,11), c=day(2026,12,31,10)
        let full=FinancialPlot(bars:[bar(a,100,101),bar(b,101,102)],range:.day,markets:[.usd])
        XCTAssertEqual(full.start,day(2026,12,30,9,30))
        XCTAssertEqual(full.end,day(2026,12,30,16))
        let five=FinancialPlot(bars:[bar(a,100,101),bar(b,101,102),bar(c,102,103)],range:.fiveDays,markets:[.usd])
        XCTAssertTrue(five.startsSegment(0))
        XCTAssertTrue(five.startsSegment(1)) // A gap over ten minutes is never joined.
        XCTAssertTrue(five.startsSegment(2))
        XCTAssertEqual(five.fraction(1),1.0/7.0,accuracy:0.00001)
        XCTAssertEqual(five.fraction(2),1,accuracy:0.00001)
    }
    func testDailySlotsSkipHolidaysButKeepMissingTradingDays() {
        let bars=[bar(day(2026,12,23),100,101),bar(day(2026,12,28),101,100)]
        let p=FinancialPlot(bars:bars,range:.daily,markets:[.usd],fillCalendarGaps:true)
        XCTAssertEqual(p.slots.count,3) // Dec 23, 24 and 28
        XCTAssertEqual(p.bars.count,2)
        XCTAssertEqual(p.fraction(0),1.0/6,accuracy:0.00001)
        XCTAssertEqual(p.fraction(1),5.0/6,accuracy:0.00001)
    }
    func testWeightedCandlesCarryOnlyPastBars() {
        let d1=day(2026,12,28), d2=day(2026,12,29), d3=day(2026,12,30)
        let a=[bar(d1,100,102),bar(d2,102,99),bar(d3,99,105)]
        let b=[bar(d2,20,21),bar(d3,21,19)]
        let out=FinancialPlot.weightedCandles(series:[a,b],factors:[2,3],cash:10,range:.daily,markets:[.usd])
        XCTAssertEqual(out.count,2)
        XCTAssertEqual(out[0].open,10+102*2+20*3)
        XCTAssertEqual(out[0].close,10+99*2+21*3)
        XCTAssertEqual(out[0].high,10+104*2+23*3)
        XCTAssertEqual(out[0].low,10+98*2+19*3)
        XCTAssertTrue(FinancialPlot.weightedCandles(series:[a,[]],factors:[1,1],cash:0,range:.daily,markets:[.usd]).isEmpty)
    }
    func testClosedMarketCarriesCloseWithoutRepeatingOldOHLC() {
        let d1=day(2026,6,1), d2=day(2026,6,2), d3=day(2026,6,3)
        let a=[bar(d1,100,102),bar(d2,102,104)]
        let b=[bar(d1,20,21),bar(d3,22,23)]
        let out=FinancialPlot.weightedCandles(series:[a,b],factors:[1,1],cash:10,range:.daily,markets:[.usd])
        XCTAssertEqual(out.count,3)
        guard out.count==3 else { return }
        XCTAssertEqual(out[1].open,133)
        XCTAssertEqual(out[1].high,137)
        XCTAssertEqual(out[1].low,132)
        XCTAssertEqual(out[1].close,135)
        XCTAssertEqual(out[2].open,136)
        XCTAssertEqual(out[2].high,139)
        XCTAssertEqual(out[2].low,135)
        XCTAssertEqual(out[2].close,137)
    }
    func testPreviewCandlesHaveRealBodiesAndIndependentWicks() {
        for range in ["日K","周K","月K"] {
            let bars=PortfolioHistory.preview(totalUSD:10000,range:range,now:day(2026,12,30,12))
            XCTAssertEqual(bars.count,60)
            XCTAssertEqual(bars.last?.close ?? 0,10000,accuracy:0.0001)
            XCTAssertTrue(bars.contains {$0.close<$0.open})
            XCTAssertTrue(bars.contains {$0.close>$0.open})
            XCTAssertTrue(bars.allSatisfy {$0.high>max($0.open,$0.close) && $0.low<min($0.open,$0.close)})
            let p=FinancialPlot(bars:bars,range:FinancialRange(range),markets:[.usd])
            XCTAssertEqual(p.bars.count,60,range)
        }
    }
}

/// Calendar expectations were emitted by TrendProjectionOracle using Android's
/// unmodified TrendGrouping, TrendRanges, ExtendedSession and MarketCalendar.
/// Set NATIVE_LITE_TREND_ORACLE to fresh oracle output to compare a new checkout.
final class AndroidFinancialProjectionTests:XCTestCase {
    private static let recorded = """
2026-12-28T01:30:00Z|USD|4|2026-12-28
2026-12-28T01:30:00Z|USD|5|2026-12-28
2026-12-28T01:30:00Z|USD|6|2026-12-01
2026-12-28T07:30:00Z|USD|4|2026-12-28
2026-12-28T07:30:00Z|USD|5|2026-12-28
2026-12-28T07:30:00Z|USD|6|2026-12-01
2026-12-28T09:00:00Z|USD|4|2026-12-28
2026-12-28T09:00:00Z|USD|5|2026-12-28
2026-12-28T09:00:00Z|USD|6|2026-12-01
2026-12-26T01:30:00Z|USD|4|2026-12-25
2026-12-26T01:30:00Z|USD|5|2026-12-21
2026-12-26T01:30:00Z|USD|6|2026-12-01
2026-03-09T00:30:00Z|USD|4|2026-03-09
2026-03-09T00:30:00Z|USD|5|2026-03-09
2026-03-09T00:30:00Z|USD|6|2026-03-01
2027-01-01T01:30:00Z|USD|4|2026-12-31
2027-01-01T01:30:00Z|USD|5|2026-12-28
2027-01-01T01:30:00Z|USD|6|2026-12-01
2026-12-28T01:30:00Z|USD,HKD|4|2026-12-28
2026-12-28T01:30:00Z|USD,HKD|5|2026-12-28
2026-12-28T01:30:00Z|USD,HKD|6|2026-12-01
2026-12-28T01:30:00Z|USD,HKD,CNY|4|2026-12-28
2026-12-28T01:30:00Z|USD,HKD,CNY|5|2026-12-28
2026-12-28T01:30:00Z|USD,HKD,CNY|6|2026-12-01
2026-12-31T16:30:00Z|HKD|4|2027-01-01
2026-12-31T16:30:00Z|HKD|5|2026-12-28
2026-12-31T16:30:00Z|HKD|6|2027-01-01
2027-01-04T01:30:00Z|CNY|4|2027-01-04
2027-01-04T01:30:00Z|CNY|5|2027-01-04
2027-01-04T01:30:00Z|CNY|6|2027-01-01
2026-01-01T16:30:00Z|HKD|4|2026-01-02
2026-01-01T16:30:00Z|HKD|5|2025-12-29
2026-01-01T16:30:00Z|HKD|6|2026-01-01
2026-05-01T01:00:00Z|CNY|4|2026-05-01
2026-05-01T01:00:00Z|CNY|5|2026-04-27
2026-05-01T01:00:00Z|CNY|6|2026-05-01
"""

    func testAndroidCalendarKeys() throws {
        let oracle: String
        if let path=ProcessInfo.processInfo.environment["NATIVE_LITE_TREND_ORACLE"] {
            oracle=try String(contentsOfFile:path,encoding:.utf8)
        } else {
            oracle=Self.recorded
        }
        let iso=ISO8601DateFormatter()
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-MM-dd"
        var checked=0
        for line in oracle.split(separator:"\n") where !line.hasPrefix("slots|") {
            let fields=line.split(separator:"|").map(String.init)
            guard fields.count==4, let date=iso.date(from:fields[0]), let index=Int(fields[2]) else {
                XCTFail("Invalid oracle row: \(line)"); continue
            }
            let markets=Set(fields[1].split(separator:",").compactMap { code -> Currency? in
                switch code { case "USD": return .usd; case "HKD": return .hkd; case "CNY": return .cny; default: return nil }
            })
            let range:FinancialRange
            switch index { case 4: range = .daily; case 5: range = .weekly; case 6: range = .monthly
            default: XCTFail("Invalid interval"); continue }
            formatter.timeZone=ExchangeCalendar.calendar(FinancialPlot.groupingMarket(markets)).timeZone
            let key=FinancialPlot.key(date,range:range,markets:markets)
            XCTAssertEqual(formatter.string(from:key),fields[3],"Android row \(line)")
            checked+=1
        }
        XCTAssertGreaterThanOrEqual(checked,36)
    }

    func testAndroidTradingDaySlots() {
        let c=ExchangeCalendar.calendar(.usd)
        let first=c.date(from:DateComponents(year:2026,month:12,day:23))!
        let last=c.date(from:DateComponents(year:2026,month:12,day:28))!
        let slots=FinancialPlot.slots(observed:[first,last],range:.daily,markets:[.usd])
        XCTAssertEqual(slots.map { ExchangeCalendar.dayKey($0,.usd) },["2026-12-23","2026-12-24","2026-12-28"])
    }
}

extension FinancialPlotTests {
    func testStockLunchUsesTradingMinutesForPositionAndSegments() {
        for market in [Currency.cny,.hkd] {
            let c=ExchangeCalendar.calendar(market)
            func t(_ hour:Int,_ minute:Int) -> Date {
                c.date(from:DateComponents(year:2026,month:6,day:1,hour:hour,minute:minute))!
            }
            let close=market == .cny ? t(15,0) : t(16,0)
            let dates=[t(9,30),t(11,market == .cny ? 29 : 59),
                       t(13,0),t(13,1),close]
            // The last minute before lunch and the reopening are one trading minute apart.
            let bars=dates.map { bar($0,100,101) }
            for range in [FinancialRange.day,.fiveDays] {
                let plot=FinancialPlot(bars:bars,range:range,markets:[market],stock:true)
                let total=market == .cny ? 240.0 : 330.0
                let before=market == .cny ? 119.0 : 149.0
                XCTAssertEqual(plot.fraction(1),before/total,accuracy:0.00001)
                XCTAssertEqual(plot.fraction(2),(before+1)/total,accuracy:0.00001)
                XCTAssertFalse(plot.startsSegment(2),"Lunch seam should remain connected")
                XCTAssertEqual(plot.fraction(4),1,accuracy:0.00001)
            }
        }
    }

    func testStockFiveDaySessionSpacingAndMissingMinutes() {
        let dates=[day(2026,6,1,9,30,.cny),day(2026,6,1,15,0,.cny),
                   day(2026,6,2,9,30,.cny),day(2026,6,2,9,40,.cny)]
        let plot=FinancialPlot(bars:dates.map {bar($0,100,101)},range:.fiveDays,markets:[.cny],stock:true)
        XCTAssertEqual(plot.fraction(1),240.0/262,accuracy:0.00001)
        XCTAssertEqual(plot.fraction(2),252.0/262,accuracy:0.00001)
        XCTAssertTrue(plot.startsSegment(2))
        XCTAssertTrue(plot.startsSegment(3),"Ten missing trading minutes should break the line")
    }

    func testPrecomputedCandlesUseActualBarsAndRawFallbackKeepsMissingSlots() {
        let bars=[bar(day(2026,6,1),100,101),bar(day(2026,6,3),101,99)]
        let stock=FinancialPlot(bars:bars,range:.daily,markets:[.usd],stock:true)
        let portfolio=FinancialPlot(bars:bars,range:.daily,markets:[.usd],fillCalendarGaps:true)
        let precomputed=FinancialPlot(bars:bars,range:.daily,markets:[.usd])
        XCTAssertEqual(precomputed.slots.count,2)
        XCTAssertEqual(precomputed.fraction(0),0.25,accuracy:0.00001)
        XCTAssertEqual(precomputed.fraction(1),0.75,accuracy:0.00001)
        XCTAssertEqual(stock.slots.count,2)
        XCTAssertEqual(stock.fraction(0),0.25,accuracy:0.00001)
        XCTAssertEqual(stock.fraction(1),0.75,accuracy:0.00001)
        XCTAssertEqual(portfolio.slots.count,3)
        XCTAssertEqual(portfolio.fraction(0),1.0/6,accuracy:0.00001)
        XCTAssertEqual(portfolio.fraction(1),5.0/6,accuracy:0.00001)
    }

    func testPriceBoundsAndInvalidData() {
        let t=day(2026,6,1,10)
        let flat=TrendBar(date:t,open:100,high:100,low:100,close:100)
        let p=FinancialPlot(bars:[flat],range:.day,markets:[.usd])
        XCTAssertEqual(p.lower,99.98,accuracy:0.00001)
        XCTAssertEqual(p.upper,100.02,accuracy:0.00001)
        let wide=TrendBar(date:t,open:100,high:110,low:90,close:101)
        let scaled=FinancialPlot(bars:[wide],range:.day,markets:[.usd],rate:2)
        XCTAssertEqual(scaled.lower,176.4,accuracy:0.00001)
        XCTAssertEqual(scaled.upper,223.6,accuracy:0.00001)
        let invalid=TrendBar(date:t,open:100,high:99,low:90,close:101)
        let nan=TrendBar(date:t,open:100,high:.nan,low:90,close:101)
        XCTAssertTrue(FinancialPlot(bars:[invalid,nan],range:.day,markets:[.usd]).bars.isEmpty)
        XCTAssertTrue(FinancialPlot(bars:[flat],range:.day,markets:[.usd],rate:0).bars.isEmpty)
        XCTAssertTrue(FinancialPlot(bars:[flat],range:.day,markets:[.usd],rate:.infinity).bars.isEmpty)
    }

    func testHourWindowAndWeeklyOHLC() {
        let t=day(2026,6,1,10)
        let hourly=FinancialPlot(bars:[0,1800,3600,5400].map {bar(t.addingTimeInterval(Double($0)),100,101)},
                                 range:.hour,markets:[.usd])
        XCTAssertEqual(hourly.bars.count,3)
        XCTAssertEqual(hourly.start,t.addingTimeInterval(1800))
        XCTAssertEqual(hourly.end,t.addingTimeInterval(5400))
        XCTAssertEqual(hourly.fraction(1),0.5,accuracy:0.00001)
        let weekly=FinancialPlot(bars:[bar(t,100,103),bar(t.addingTimeInterval(86400),103,97),
                                       bar(day(2026,6,8),97,105)],range:.weekly,markets:[.usd])
        XCTAssertEqual(weekly.bars.count,2)
        XCTAssertEqual(weekly.bars[0].open,100)
        XCTAssertEqual(weekly.bars[0].close,97)
        XCTAssertEqual(weekly.bars[0].high,105)
        XCTAssertEqual(weekly.bars[0].low,96)
    }
    func testCompressedCursorFindsRealObservationAcrossClosedSessions() {
        let dates=[day(2026,6,1,10),day(2026,6,1,10,1),
                   day(2026,6,2,10),day(2026,6,3,10)]
        let plot=FinancialPlot(bars:dates.map {bar($0,100,101)},range:.fiveDays,markets:[.usd])
        XCTAssertEqual(plot.nearest(0.5),2)
        XCTAssertEqual(plot.nearest(to:dates[2]),2)
        XCTAssertEqual(plot.nearest(to:dates[0].addingTimeInterval(30)),0)
        XCTAssertEqual(plot.nearest(to:dates[3].addingTimeInterval(60)),3)
        XCTAssertNil(plot.nearest(to:Date(timeIntervalSince1970:.nan)))
        XCTAssertNil(FinancialPlot(bars:[],range:.day,markets:[.usd]).nearest(to:dates[0]))
    }
    func testCalendarGapsUseEachMarketsCivilDate() {
        let first=day(2026,4,30,0,0,.cny), last=day(2026,5,5,0,0,.cny)
        let slots=FinancialPlot.slots(observed:[first,last],range:.daily,markets:[.cny,.usd])
        XCTAssertEqual(slots.map {ExchangeCalendar.dayKey($0,.cny)},
                       ["2026-04-30","2026-05-01","2026-05-04","2026-05-05"])
    }
    func testOptionalQuarterAndYearSlotsAdvanceByPeriod() {
        let first=day(2025,1,1), last=day(2025,10,1)
        let quarters=FinancialPlot.slots(observed:[first,last],range:.quarterly,markets:[.usd])
        XCTAssertEqual(quarters.map {ExchangeCalendar.dayKey($0,.usd)},
                       ["2025-01-01","2025-04-01","2025-07-01","2025-10-01"])
        let years=FinancialPlot.slots(observed:[first,day(2027,1,1)],range:.yearly,markets:[.usd])
        XCTAssertEqual(years.map {ExchangeCalendar.dayKey($0,.usd)},["2025-01-01","2026-01-01","2027-01-01"])
    }
}
