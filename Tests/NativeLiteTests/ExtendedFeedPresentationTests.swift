import XCTest
@testable import NativeLite

final class ExtendedFeedPresentationTests:XCTestCase {
    private func row(_ provider:ExtendedFeedProvider,expected:Int=2,marks:[ExtendedMark]=[],
                     evidence:[ExtendedFeedEvidence]=[],active:Bool=true,advanced:Bool=true,
                     requested:Bool=true) -> ExtendedFeedPresentation {
        ExtendedFeedPresentation.make(provider:provider,phase:.night,active:active,advanced:advanced,
                                      expected:expected,marks:marks,evidence:evidence,requested:requested)
    }
    func testSnapshotIsNeverReportedAsTrade() {
        let now=Date()
        let quote=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:nil,sourceTime:.distantPast,fetchedAt:now)
        let mark=ExtendedMark(quote:quote,phase:.night,start:now,source:"东方财富",snapshot:true)
        let result=row(.eastmoney,marks:[mark],evidence:[.snapshot,.noTrade])
        XCTAssertEqual(result.status,"快照 1/2")
        XCTAssertFalse(result.positive)
        XCTAssertTrue(result.detail.contains("无成交时间"))
        XCTAssertEqual(row(.baidu,marks:[mark]).status,"未采用")
    }
    func testOnlyCompleteExplicitEvidenceEstablishesNoTrade() {
        XCTAssertEqual(row(.boats,evidence:[.noTrade,.noTrade]).status,"暂无成交")
        XCTAssertEqual(row(.boats,evidence:[.noNight,.noNight]).status,"无夜盘")
        XCTAssertEqual(row(.boats,evidence:[.unavailable,.unavailable]).status,"不可用")
        XCTAssertEqual(row(.boats,evidence:[.noTrade]).status,"未采用")
        XCTAssertTrue(row(.boats,evidence:[.noTrade]).detail.contains("暂无成交 1"))
        XCTAssertEqual(row(.boats,requested:false).status,"待请求")
        XCTAssertEqual(row(.boats,active:false).status,"非时段")
        XCTAssertEqual(row(.boats,advanced:false).status,"仅盘中")
    }
}
