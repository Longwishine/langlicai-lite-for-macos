import XCTest
@testable import NativeLite

final class AdvisorTests:XCTestCase {
    func testPublicQueryExcludesPrivateText() {
        let query=AdvisorService.publicQuery("我的账户余额 928374，英伟达和微软的财报")
        XCTAssertTrue(query.contains("NVDA"))
        XCTAssertTrue(query.contains("MSFT"))
        XCTAssertFalse(query.contains("928374"))
        XCTAssertFalse(query.contains("账户余额"))
    }
    func testEvidenceRequiresUniqueSecureSources() {
        let rows:[[String:Any]]=[
            ["url":"https://example.com/a","title":"公告","content":"正文"],
            ["url":"https://example.com/a","title":"重复"],
            ["url":"javascript:alert(1)"],
            ["url":"http://example.com/b"],
            ["url":"https://example.org/b","summary":"摘要"]
        ]
        let result=AdvisorService.sanitize(rows)
        XCTAssertEqual(result.count,2)
        XCTAssertEqual(result.first?["snippet"],"正文")
        XCTAssertEqual(result.last?["snippet"],"摘要")
    }
    func testLegacyHistoryDecoding() throws {
        let data=Data(#"[{"id":"00000000-0000-0000-0000-000000000001","question":"问题","answer":"回答","sources":[]}]"#.utf8)
        let messages=try JSONDecoder().decode([AdvisorMessage].self,from:data)
        XCTAssertEqual(messages.first?.question,"问题")
        XCTAssertNil(messages.first?.date)
    }
}
