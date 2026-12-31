import XCTest
@testable import NativeLite

final class ExtraMarketIndicesTests:XCTestCase {
    func testParseAndReject() {
        let parent=MarketIndex(id:"sh000001",name:"上证指数",region:"asia",value:"3500",change:"1",status:"close")
        var fields=Array(repeating:"",count:33)
        fields[1]="沪深300"; fields[3]="3950.52"; fields[32]="0.98"
        let text="v_sh000300=\"" + fields.joined(separator:"~") + "\";v_bad=\"x\";"
        let now=Date()
        let rows=ExtraMarketIndices.parse(text,base:[parent],at:now)
        XCTAssertEqual(rows.count,1)
        XCTAssertEqual(rows.first?.id,"sh000300")
        XCTAssertEqual(rows.first?.status,"close")
        XCTAssertEqual(rows.first?.fetchedAt,now)
        XCTAssertTrue(ExtraMarketIndices.parse(text,base:[parent,rows[0]],at:now).isEmpty)
        XCTAssertTrue(ExtraMarketIndices.parse("v_sh000300=\"bad\";",base:[parent],at:now).isEmpty)
    }
    func testLiveExtra() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else { throw XCTSkip("需显式启用公网测试") }
        let base=try await MarketService.indices()
        let extra=await ExtraMarketIndices.fetch(base:base)
        XCTAssertNotNil(extra)
        XCTAssertFalse(extra?.isEmpty ?? true)
        print("中港补充指数：\(extra?.count ?? 0)")
    }
}
