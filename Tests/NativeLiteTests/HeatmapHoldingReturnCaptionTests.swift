import XCTest
@testable import NativeLite

final class HeatmapHoldingReturnCaptionTests:XCTestCase {
    func testOpeningAndQuoteTime() {
        let opened=Date(timeIntervalSince1970:0)
        let quoted=opened.addingTimeInterval(86400+3600)
        let utc=TimeZone(secondsFromGMT:0)!
        XCTAssertEqual(HeatmapHoldingReturnCaption.text(opened:opened,quoted:quoted,phase:"盘中",timeZone:utc),
                       "开仓至今 · 相对持仓成本 · 盘中 · 01-01 00:00 至 01-02 01:00")
    }
    func testMissingOrFutureOpeningDoesNotInventDate() {
        let quoted=Date(timeIntervalSince1970:0), utc=TimeZone(secondsFromGMT:0)!
        let missing=HeatmapHoldingReturnCaption.text(opened:nil,quoted:quoted,phase:"当前报价",timeZone:utc)
        XCTAssertEqual(missing,"开仓至今 · 相对持仓成本 · 当前报价 · 01-01 00:00")
        XCTAssertEqual(missing,HeatmapHoldingReturnCaption.text(opened:quoted.addingTimeInterval(60),
            quoted:quoted,phase:"当前报价",timeZone:utc))
    }
}
