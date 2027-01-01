import XCTest
import Combine
@testable import NativeLite

final class HeatmapQuotePerformanceTests:XCTestCase {
    private func quotes(_ count:Int,now:Date) -> [Quote] {
        (0..<count).map { i in
            Quote(symbol:"S\(i)",name:"Stock \(i)",price:Decimal(100+i),previousClose:100,
                  sourceTime:now.addingTimeInterval(-1),fetchedAt:now,capitalization:1e9)
        }
    }
    @MainActor func testLegacyPerQuoteRefreshBaseline() {
        let now=Date(), input=quotes(526,now:now), book=HeatmapQuoteBook()
        var events=0
        let observer=book.objectWillChange.sink { events+=1 }
        let start=DispatchTime.now().uptimeNanoseconds
        // Reproduce the former per-ticker publication and full-table selection.
        for quote in input {
            book.regularQuotes[quote.symbol]=quote
            book.refresh(now:now)
        }
        let elapsed=Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
        withExtendedLifetime(observer) {}
        XCTAssertEqual(book.quotes.count,526)
        print(String(format:"HEATMAP legacy 526: %.2f ms, %d objectWillChange events",elapsed,events))
    }
    @MainActor func testBatchRefreshPublishesOnce() {
        let now=Date(), input=quotes(526,now:now), book=HeatmapQuoteBook()
        let batch=Dictionary(uniqueKeysWithValues:input.map {($0.symbol,$0)})
        var events=0
        let observer=book.objectWillChange.sink { events+=1 }
        let start=DispatchTime.now().uptimeNanoseconds
        book.applyRegular(batch,now:now)
        let elapsed=Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
        XCTAssertEqual(book.quotes.count,526)
        XCTAssertEqual(events,1)
        book.applyRegular(batch,now:now)
        XCTAssertEqual(events,1,"Identical responses should be silent")
        withExtendedLifetime(observer) {}
        print(String(format:"HEATMAP batch 526: %.2f ms, %d objectWillChange events",elapsed,events))
    }
    @MainActor func testContextAndSmartBatchPublishOnlyChanges() {
        let calendar=ExchangeCalendar.calendar(.usd)
        let now=calendar.date(from:DateComponents(year:2026,month:6,day:1,hour:8))!
        let stamp=now.addingTimeInterval(-30)
        let close=calendar.date(from:DateComponents(year:2026,month:5,day:29,hour:16))!
        let book=HeatmapQuoteBook()
        var events=0
        let observer=book.objectWillChange.sink { events+=1 }
        book.updateContext(scope:"美股",period:"1D",smart:true,positions:[:],fx:nil,weights:[:])
        XCTAssertEqual(events,1)
        book.updateContext(scope:"美股",period:"1D",smart:true,positions:[:],fx:nil,weights:[:])
        XCTAssertEqual(events,1)
        let regular=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:95,sourceTime:close,fetchedAt:now)
        book.applyRegular(["AAPL":regular],now:now)
        var smart=regular
        smart.price=110; smart.previousClose=100; smart.sourceTime=stamp; smart.vendor="TradingView"
        let before=events
        book.applySmart(["AAPL":smart],now:now)
        XCTAssertEqual(events,before+1)
        XCTAssertEqual(book.quotes["AAPL"]?.price,110)
        book.applySmart(["AAPL":smart],now:now)
        XCTAssertEqual(events,before+1)
        book.refresh(now:now.addingTimeInterval(2*3600))
        XCTAssertEqual(book.quotes["AAPL"]?.price,100)
        withExtendedLifetime(observer) {}
    }
    @MainActor func testCancelledLoaderDoesNotPublishAfterReturning() async {
        let now=Date()
        let symbols=(0..<180).map {"S\($0)"}
        var publications=0
        let task=Task { @MainActor in
            await HeatmapProgressLoader.fetch(symbols,request:{ batch in
                if batch.first=="S60" { try await Task.sleep(for:.milliseconds(10)) }
                if batch.first=="S120" { try await Task.sleep(for:.seconds(2)) }
                return Dictionary(uniqueKeysWithValues:batch.map { symbol in
                    (symbol,Quote(symbol:symbol,name:symbol,price:100,previousClose:99,sourceTime:now,fetchedAt:now))
                })
            },progress:{ _ in publications+=1 })
        }
        try? await Task.sleep(for:.milliseconds(30))
        task.cancel()
        _=await task.value
        let atReturn=publications
        try? await Task.sleep(for:.milliseconds(160))
        XCTAssertEqual(publications,atReturn)
    }
}
