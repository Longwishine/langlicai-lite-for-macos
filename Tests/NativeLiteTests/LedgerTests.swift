import XCTest
@testable import NativeLite
final class LedgerTests: XCTestCase {
    func testHoldingAgeStartsAtReopeningAndIgnoresVoids() throws {
        let day:TimeInterval=86400
        let t=Date(timeIntervalSince1970:1_700_000_000)
        let buy=Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:t,amount:100,shares:1,price:100)
        let sell=Entry(kind:.sell,currency:.usd,symbol:"AAPL",date:t.addingTimeInterval(day),amount:100,shares:1,price:100)
        var reopened=buy
        reopened.id=UUID(); reopened.date=t.addingTimeInterval(3*day)
        var voided=buy
        voided.id=UUID(); voided.voided=true
        let state=try LedgerState.replay([buy,sell,reopened,voided])
        let position=try XCTUnwrap(state.holdings.first)
        XCTAssertEqual(state.heldDays(position,now:t.addingTimeInterval(5.5*day)),2)
        XCTAssertNil(state.heldDays(position,now:t))
    }
    func testQuoteMoneyRetainsMarketPrecision() {
        XCTAssertEqual(quoteMoney(Decimal(string:"1.23456")!,.cny),"¥1.23456")
        XCTAssertEqual(quoteMoney(Decimal(string:"1234.5")!,.usd),"$1,234.50")
    }
    func testReplayAndCSV() throws {
        let entries = [
            Entry(kind:.deposit,currency:.usd,amount:1000),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"Apple",amount:200,shares:2,price:100),
            Entry(kind:.sell,currency:.usd,symbol:"AAPL",name:"Apple",amount:150,shares:1,price:150)
        ]
        let state = try LedgerState.replay(entries)
        XCTAssertEqual(state.cash[.usd],950)
        XCTAssertEqual(state.holdings.first?.cost,100)
        XCTAssertEqual(state.sales.first?.pnl,50)
        let decoded = try LedgerCSV.decode(LedgerCSV.encode(entries))
        XCTAssertEqual(decoded.map(\.id),entries.map(\.id))
        XCTAssertEqual(try LedgerState.replay(decoded).cash[.usd],950)
    }
    @MainActor func testEditingAndVoidingPersistAtomically() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        let deposit=Entry(kind:.deposit,currency:.usd,amount:1000)
        var buy=Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"Apple",amount:200,shares:2,price:100)
        try store.add(deposit); try store.add(buy)
        buy.amount=300; buy.shares=3
        try store.updateEntry(buy)
        XCTAssertEqual(store.state.cash[.usd],700)
        var invalid=buy; invalid.amount=0; invalid.shares=0
        XCTAssertThrowsError(try store.updateEntry(invalid))
        XCTAssertEqual(store.state.cash[.usd],700)
        try store.setVoided(buy.id,true)
        XCTAssertEqual(store.state.cash[.usd],1000)
        let reopened=PortfolioStore(directory:folder)
        XCTAssertTrue(try XCTUnwrap(reopened.data.entries.first {$0.id==buy.id}).voided)
        try reopened.setVoided(buy.id,false)
        XCTAssertEqual(reopened.state.holdings.first?.shares,3)
    }
    func testRejectOversell() {
        XCTAssertThrowsError(try LedgerState.replay([Entry(kind:.sell,currency:.usd,symbol:"AAPL",amount:100,shares:1,price:100)]))
    }
}
