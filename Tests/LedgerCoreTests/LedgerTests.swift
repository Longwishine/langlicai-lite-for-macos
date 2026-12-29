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

extension LedgerTests {
    func testCSVQuotedFieldsAndMerge() throws {
        let entry = Entry(kind: .deposit, date: Date(timeIntervalSince1970: 1000), currency: .CNY,
                          amount: 100, note: "备注,\"引号\"\n第二行")
        let decoded = try LedgerCSV.decode(LedgerCSV.encode([entry]))
        XCTAssertEqual(decoded.first?.note, entry.note)
        XCTAssertEqual(try LedgerCSV.merge([entry], with: decoded), [entry])
        var conflicting = entry
        conflicting.amount = 200
        XCTAssertThrowsError(try LedgerCSV.merge([entry], with: [conflicting]))
    }
}

extension LedgerTests {
    func testBackdatedSaleSettlesInCSVSequence() throws {
        let buy = Entry(kind: .buy, date: Date(timeIntervalSince1970: 2000),
                        currency: .USD, symbol: "AAPL", amount: 10, shares: 1, price: 10)
        let sale = Entry(kind: .sell, date: Date(timeIntervalSince1970: 1000),
                         currency: .USD, symbol: "AAPL", amount: 15, shares: 1, price: 15)
        let imported = try LedgerCSV.decode(LedgerCSV.encode([buy, sale]))
        XCTAssertEqual(try Ledger(entries: imported).sales.first?.profit, 5)
    }
}
