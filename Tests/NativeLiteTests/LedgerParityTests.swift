import XCTest
@testable import NativeLite

final class LedgerParityTests: XCTestCase {
    private func check(_ actual: Decimal?, _ raw: Substring, _ context: String,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let expected = try XCTUnwrap(Decimal(string: String(raw)), context, file: file, line: line)
        let value = try XCTUnwrap(actual, context, file: file, line: line)
        // Android uses DECIMAL128 for cost allocation. Swift Decimal has a different
        // representation, so compare well beyond any displayed monetary precision.
        let tolerance = max(Decimal(1), absDecimal(expected)) * Decimal(string: "0.0000000000000000000001")!
        XCTAssertLessThanOrEqual(absDecimal(value - expected), tolerance, context, file: file, line: line)
    }

    func testAndroidLedgerReplayOracle() throws {
        guard let path = ProcessInfo.processInfo.environment["NATIVE_LITE_LEDGER_ORACLE"] else {
            throw XCTSkip("Run scripts/test-ledger-parity.sh with the Android source")
        }
        try checkSamples(in:URL(fileURLWithPath:path,isDirectory:true),count:64)
    }

    func testBundledAndroidLedgerReplayOracle() throws {
        let directory=try XCTUnwrap(Bundle.module.url(forResource:"LedgerOracle",withExtension:nil,subdirectory:"Fixtures"))
        try checkSamples(in:directory,count:8)
    }

    private func checkSamples(in directory:URL,count:Int) throws {
        for sample in 0..<count {
            let stem = String(format: "%02d", sample)
            let entries = try LedgerCSV.decode(Data(contentsOf: directory.appendingPathComponent(stem + ".csv")))
            let state = try LedgerState.replay(entries)
            let expected = try String(contentsOf: directory.appendingPathComponent(stem + ".expected"), encoding: .utf8)
            let sales = Dictionary(uniqueKeysWithValues: state.sales.map { ($0.id.uuidString.lowercased(), $0) })
            var cashCount = 0, positionCount = 0, saleCount = 0
            for row in expected.split(separator: "\n") {
                let fields = row.split(separator: "|", omittingEmptySubsequences: false)
                let context = "sample " + stem + " " + String(row.prefix(50))
                switch fields.first {
                case "C":
                    XCTAssertEqual(fields.count, 3, context)
                    guard fields.count == 3, let currency = Currency(rawValue: String(fields[1])) else {
                        XCTFail(context); continue
                    }
                    try check(state.cash[currency], fields[2], context)
                    cashCount += 1
                case "P":
                    XCTAssertEqual(fields.count, 4, context)
                    guard fields.count == 4, let position = state.positions[String(fields[1])] else {
                        XCTFail(context); continue
                    }
                    try check(position.shares, fields[2], context)
                    try check(position.cost, fields[3], context)
                    positionCount += 1
                case "S":
                    XCTAssertEqual(fields.count, 4, context)
                    guard fields.count == 4, let sale = sales[String(fields[1]).lowercased()] else {
                        XCTFail(context); continue
                    }
                    try check(sale.releasedCost, fields[2], context)
                    try check(sale.pnl, fields[3], context)
                    saleCount += 1
                default:
                    XCTFail(context)
                }
            }
            XCTAssertEqual(cashCount, state.cash.count, stem)
            XCTAssertEqual(positionCount, state.positions.count, stem)
            XCTAssertEqual(saleCount, state.sales.count, stem)
        }
    }
}
