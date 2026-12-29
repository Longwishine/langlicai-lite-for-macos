import Foundation
import LedgerCore
import XCTest

final class StockShareTests: XCTestCase {
    func testHeldPickUsesOpeningBasisButKeepsPickFooter() throws {
        let opened = Date(timeIntervalSince1970: 864_000)
        let now = opened.addingTimeInterval(3 * 86_400)
        let ledger = try Ledger(entries: [
            Entry(kind: .buy, date: opened, currency: .USD, symbol: "MSFT", amount: 200, shares: 2, price: 100)
        ])
        let position = try XCTUnwrap(ledger.positions["MSFT"])
        let picks = try XCTUnwrap(StockShareMetrics(origin: .picks, price: 125, sessionBasis: 120,
                                                   sessionLabel: "夜盘", addedPrice: 80, position: position, now: now))
        let holding = try XCTUnwrap(StockShareMetrics(origin: .holdings, price: 125, sessionBasis: 120,
                                                      sessionLabel: "夜盘", position: position, now: now))
        XCTAssertEqual(picks.origin.rawValue, "MyPicks Watchlist")
        XCTAssertEqual(holding.origin.rawValue, "MyHoldings Watchlist")
        XCTAssertEqual(picks.title, "开仓至今涨跌幅 · 已开仓 3天")
        XCTAssertEqual(holding.title, "已持仓 3 天")
        XCTAssertTrue(picks.heldBadge)
        XCTAssertFalse(holding.heldBadge)
        XCTAssertEqual(picks.basis, 100)
        XCTAssertEqual(picks.basisLabel, "开仓价")
        XCTAssertEqual(picks.secondaryLabel, "夜盘涨跌")
        XCTAssertEqual(holding.secondary, 50)
    }

    func testMissingWatchlistBasisFallsBackToSessionQuote() throws {
        let picks = try XCTUnwrap(StockShareMetrics(origin: .picks, price: 125, sessionBasis: 100, sessionLabel: nil))
        XCTAssertEqual(picks.rate, Decimal(string: "0.25"))
        XCTAssertEqual(picks.basisLabel, "昨收")
        XCTAssertEqual(picks.title, "最新涨跌幅")
    }
}
