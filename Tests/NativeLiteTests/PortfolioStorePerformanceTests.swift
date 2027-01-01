import XCTest
import Combine
@testable import NativeLite

final class PortfolioStorePerformanceTests:XCTestCase {
    private func time(_ hour:Int,_ minute:Int,_ second:Int=0) -> Date {
        ExchangeCalendar.calendar(.usd).date(from:DateComponents(
            year:2026,month:6,day:1,hour:hour,minute:minute,second:second))!
    }
    private func quote(_ price:Decimal,_ date:Date) -> Quote {
        Quote(symbol:"AAPL",name:"Apple",price:price,previousClose:90,sourceTime:date,fetchedAt:date)
    }
    @MainActor private func makeStore() throws -> (PortfolioStore,URL) {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var saved=SavedPortfolio()
        saved.entries=[
            Entry(kind:.deposit,currency:.usd,date:time(9,0),amount:1000),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"Apple",date:time(10,0),amount:100,shares:1,price:100)
        ]
        saved.quotes=["AAPL":quote(100,time(16,0))]
        try JSONEncoder().encode(saved).write(to:folder.appendingPathComponent("portfolio.json"))
        return (PortfolioStore(directory:folder),folder)
    }
    @MainActor func testUnchangedQuoteDoesNotPublishButChangedMetadataDoes() throws {
        let (store,folder)=try makeStore()
        defer { try? FileManager.default.removeItem(at:folder) }
        var publications=0
        let subscription=store.objectWillChange.sink { _ in publications+=1 }
        var same=quote(100,time(16,0))
        same.fetchedAt=time(16,1)
        store.acceptRegularQuotes(["AAPL":same])
        XCTAssertEqual(publications,0)
        same.previousClose=95
        store.acceptRegularQuotes(["AAPL":same])
        XCTAssertEqual(publications,1)
        XCTAssertEqual(store.data.quotes["AAPL"]?.previousClose,95)
        store.acceptRegularQuotes(["AAPL":quote(80,time(15,59))])
        XCTAssertEqual(publications,1)
        withExtendedLifetime(subscription) {}
    }
    @MainActor func testSnapshotRespectsFutureMarksAndBackwardClock() throws {
        let (store,folder)=try makeStore()
        defer { try? FileManager.default.removeItem(at:folder) }
        let original=store.advanced
        defer { store.advanced=original }
        store.advanced=true
        let stamp=time(17,0,10)
        store.extendedQuotes=["AAPL":ExtendedMark(quote:quote(110,stamp),phase:.post,start:time(16,0),source:"test")]
        XCTAssertEqual(store.valuationQuotes(at:stamp.addingTimeInterval(-1))["AAPL"]?.price,100)
        XCTAssertEqual(store.valuationQuotes(at:stamp)["AAPL"]?.price,110)
        XCTAssertEqual(store.valuationQuotes(at:stamp.addingTimeInterval(-1))["AAPL"]?.price,100)
        store.extendedQuotes=[:]
        XCTAssertEqual(store.valuationQuotes(at:stamp)["AAPL"]?.price,100)
    }
    @MainActor func testValuationInvalidatesForQuotesAndPreview() throws {
        let (store,folder)=try makeStore()
        defer { try? FileManager.default.removeItem(at:folder) }
        let original=store.advanced
        let originalCurrency=store.currency
        defer { store.advanced=original; store.currency=originalCurrency }
        store.advanced=false
        store.currency = .usd
        XCTAssertEqual(store.valuation.market,100)
        store.acceptRegularQuotes(["AAPL":quote(120,time(16,1))])
        XCTAssertEqual(store.valuation.market,120)
        store.setPreview(true)
        XCTAssertNotEqual(store.valuation.market,120)
        store.acceptRegularQuotes(["AAPL":quote(999,time(16,2))])
        store.setPreview(false)
        XCTAssertEqual(store.valuation.market,120)
    }
}
