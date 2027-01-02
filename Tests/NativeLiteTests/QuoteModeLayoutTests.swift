import XCTest
@testable import NativeLite

final class QuoteModeLayoutTests:XCTestCase {
    @MainActor func testGlobalModePreservesPerSymbolChoices() async {
        let defaults=UserDefaults.standard
        let previous=defaults.object(forKey:"advanced")
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            if let previous { defaults.set(previous,forKey:"advanced") } else { defaults.removeObject(forKey:"advanced") }
            try? FileManager.default.removeItem(at:folder)
        }
        let store=PortfolioStore(directory:folder)
        store.advanced=true
        store.rowRegularOverrides=["AAPL":true,"MSFT":false]
        QuoteModeSelection.set(false,store:store)
        XCTAssertFalse(store.advanced)
        XCTAssertEqual(store.rowRegularOverrides,["AAPL":true,"MSFT":false])
        QuoteModeSelection.set(true,store:store)
        XCTAssertTrue(store.advanced)
        XCTAssertEqual(store.rowRegularOverrides,["AAPL":true,"MSFT":false])
    }
    func testPickerWidths() {
        for width:CGFloat in [250,319,400,700,1060] {
            let result=QuoteModeLayout.widths(width)
            XCTAssertEqual(result.advanced+result.standard+9.375,width,accuracy:0.001)
            XCTAssertEqual(result.advanced/result.standard,1.56/0.88,accuracy:0.001)
        }
        XCTAssertEqual(QuoteModeLayout.widths(0).advanced,0)
    }
    func testSessionLabels() throws {
        let formatter=ISO8601DateFormatter()
        for (date,label) in [
            ("2026-12-30T15:00:00Z","盘中"),
            ("2026-12-30T22:00:00Z","盘后"),
            ("2026-12-31T07:00:00Z","夜盘"),
            ("2026-12-30T13:00:00Z","盘前"),
            ("2027-01-01T17:00:00Z","周末"),
            ("2027-01-02T17:00:00Z","周末")
        ] {
            XCTAssertEqual(QuoteModeLayout.session(try XCTUnwrap(formatter.date(from:date))),label)
        }
    }
    func testCompactLayoutUsesPickerWidth() {
        XCTAssertTrue(QuoteModeLayout.compact(320))
        XCTAssertFalse(QuoteModeLayout.compact(400))
    }
}
