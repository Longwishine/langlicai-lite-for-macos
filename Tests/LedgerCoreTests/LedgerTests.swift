import Foundation
import LedgerCore
import XCTest

final class LedgerTests: XCTestCase {
    func testWeightedCostAndRealizedProfit() throws {
        let date = Date(timeIntervalSince1970: 1000)
        let ledger = try Ledger(entries: [
            Entry(kind: .deposit, date: date, currency: .USD, amount: 1000),
            Entry(kind: .buy, date: date, currency: .USD, symbol: "AAPL", amount: 100, shares: 10, price: 10),
            Entry(kind: .buy, date: date, currency: .USD, symbol: "AAPL", amount: 200, shares: 10, price: 20),
            Entry(kind: .sell, date: date, currency: .USD, symbol: "AAPL", amount: 100, shares: 5, price: 20),
            Entry(kind: .withdrawal, date: date, currency: .USD, amount: 500, voided: true)
        ])
        XCTAssertEqual(ledger.cash[.USD], 800)
        XCTAssertEqual(ledger.positions["AAPL"]?.shares, 15)
        XCTAssertEqual(ledger.positions["AAPL"]?.cost, 225)
        XCTAssertEqual(ledger.realized[.USD], 25)
    }

    func testRejectsSaleWithoutPosition() {
        let sale = Entry(kind: .sell, currency: .HKD, symbol: "700", amount: 10, shares: 1, price: 10)
        XCTAssertEqual(sale.symbol, "HK00700")
        XCTAssertThrowsError(try Ledger(entries: [sale]))
    }
}
