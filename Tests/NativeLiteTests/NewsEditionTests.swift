import XCTest
@testable import NativeLite

final class NewsEditionTests: XCTestCase {
    func testHeadlineSplitting() {
        XCTAssertEqual(NewsHeadline.split("  【市场关注的最新消息】  后续内容  "),
                       NewsHeadline(title:"市场关注的最新消息",summary:"后续内容"))
        let sentence=String(repeating:"市场资讯",count:4)+"。"
        let tail=String(repeating:"更多消息",count:10)
        XCTAssertEqual(NewsHeadline.split(sentence+tail),NewsHeadline(title:sentence,summary:tail))
        XCTAssertEqual(NewsHeadline.split("短标题。内容"),NewsHeadline(title:"短标题。内容"))
        XCTAssertEqual(NewsHeadline.split("【短】新闻"),NewsHeadline(title:"【短】新闻"))
    }
    func testEditionDates() {
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let now=Date(timeIntervalSince1970:1_735_819_200)
        XCTAssertEqual(NewsEditionClock.dayLabel(now,now:now,calendar:calendar),"今天")
        XCTAssertEqual(NewsEditionClock.dayLabel(now.addingTimeInterval(-86400),now:now,calendar:calendar),"昨天")
        XCTAssertNotEqual(NewsEditionClock.dayLabel(now.addingTimeInterval(-172800),now:now,calendar:calendar),"昨天")
    }
    func testYoudaoParsing() {
        let html=#"<ul id="translateResult"><li><p>股价上涨</p></li><li>利润增长 &amp; 收入增加</li></ul>"#
        XCTAssertEqual(FinanceTranslation.parseYoudao(html),"股价上涨\n利润增长 & 收入增加")
        XCTAssertNil(FinanceTranslation.parseYoudao("<html>Unavailable</html>"))
    }
    func testLongHeadlineTranslation() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let title="Should a 35-year-old buy a mobile home? Can you sue your landlord for not fixing the elevator? These were our most-read Dollar Signs columns"
        let value=try await FinanceTranslation.translate(title)
        XCTAssertTrue(value.unicodeScalars.contains {(0x4e00...0x9fff).contains($0.value)})
    }
    func testCountryMatching() {
        XCTAssertEqual(CountryIndexMatcher.detect("美国纳指与日本日经上涨").map(\.indexCode),["s_usIXIC","gzN225"])
        XCTAssertEqual(CountryIndexMatcher.detect("香港恒生科技与恒指").map(\.indexCode),["hkHSTECH","hkHSI"])
        XCTAssertTrue(CountryIndexMatcher.detect("Unrelated words").isEmpty)
        XCTAssertEqual(CountryIndexMatcher.detect("China and US markets",limit:1).count,1)
    }
    func testLegacyPortfolioNewsLikes() throws {
        let bytes=try JSONEncoder().encode(SavedPortfolio())
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        json.removeValue(forKey:"likedNews")
        let legacy=try JSONDecoder().decode(SavedPortfolio.self,from:JSONSerialization.data(withJSONObject:json))
        XCTAssertNil(legacy.likedNews)
        XCTAssertTrue(legacy.bookmarks.isEmpty)
    }
}
