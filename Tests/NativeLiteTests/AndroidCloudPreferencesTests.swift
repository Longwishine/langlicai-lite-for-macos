import XCTest
@testable import NativeLite

final class AndroidCloudPreferencesTests:XCTestCase {
    func testLegacyDefaultsAndFirstNormalizedDuplicatePreserveOrder() throws {
        let bytes=Data(#"""
        {"version":1,"watchlist":[
          {"symbol":"700","name":" 腾讯 ","addedPrice":123.45},
          {"symbol":"HK00700","name":"重复","addedPrice":"999"},
          {"symbol":" aapl "},
          {"symbol":"MSFT","currency":"","addedAt":null,"addedPrice":"  "}
        ],"newsKeywordsCustom":[" 芯片 ","","芯片"]}
        """#.utf8)
        let prefs=try AndroidCloudPreferences.decode(bytes)
        XCTAssertEqual(prefs.updatedAt,0)
        XCTAssertEqual(prefs.watchlist.map(\.symbol),["HK00700","AAPL","MSFT"])
        XCTAssertEqual(prefs.watchlist.map(\.currency),["HKD","USD","USD"])
        XCTAssertEqual(prefs.watchlist.map(\.name),["腾讯","AAPL","MSFT"])
        XCTAssertEqual(prefs.watchlist.map(\.addedAt),[0,0,0])
        XCTAssertEqual(prefs.watchlist[0].addedPrice,"123.45")
        XCTAssertNil(prefs.watchlist[2].addedPrice)
        XCTAssertEqual(prefs.newsKeywordsCustom,["芯片"])
        XCTAssertEqual(prefs.newsKeywordsHidden,[])
        XCTAssertEqual(prefs.newsBlockedWords,[])
        XCTAssertEqual(prefs.newsBlockedMedia,[])
        let restored=try prefs.applying(to:SavedPortfolio())
        XCTAssertEqual(restored.watchlist,["HK00700","AAPL","MSFT"])
    }
    func testMissingListAndInvalidRowsNeverClearExistingWatchlist() throws {
        for json in [
            #"{"version":1}"#,
            #"{"version":1,"watchlist":null}"#,
            #"{"version":1,"watchlist":[{"symbol":"AAPL"},{"symbol":"AAPL","addedPrice":"bad"}]}"#,
            #"{"version":1,"watchlist":[{"symbol":"BAD!"}]}"#,
            #"{"version":1,"watchlist":[{"symbol":"AAPL","addedPrice":-1}]}"#,
            #"{"version":1,"watchlist":[{"symbol":"AAPL","currency":"HKD"}]}"#
        ] {
            XCTAssertThrowsError(try AndroidCloudPreferences.decode(Data(json.utf8)),json)
        }
        let empty=try AndroidCloudPreferences.decode(Data(#"{"version":1,"watchlist":[]}"#.utf8))
        XCTAssertTrue(empty.watchlist.isEmpty)
    }
    @MainActor func testFilePreferencesRestorePreservesLedgerAndPersists() async throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let defaults=UserDefaults.standard, oldNews=defaults.object(forKey:"newsPreferences")
        defer {
            if let oldNews { defaults.set(oldNews,forKey:"newsPreferences") } else { defaults.removeObject(forKey:"newsPreferences") }
            try? FileManager.default.removeItem(at:directory)
        }
        let store=PortfolioStore(directory:directory)
        let entry=Entry(kind:.deposit,currency:.usd,amount:100)
        try store.add(entry)
        let file=Data(#"""
        {"version":1,"updatedAt":1700000000000,"watchlist":[
          {"symbol":"AAPL","name":"苹果","currency":"USD","addedPrice":"123.45","addedAt":1690000000123,"addedPriceSource":"displayed_quote"}
        ],"newsKeywordsCustom":["芯片"],"newsKeywordsHidden":[],"newsBlockedWords":[],"newsBlockedMedia":[]}
        """#.utf8)
        try store.restoreAndroidPreferences(AndroidCloudPreferences.decode(file))
        let reopened=PortfolioStore(directory:directory)
        XCTAssertEqual(reopened.data.entries,[entry])
        XCTAssertEqual(reopened.data.watchlist,["AAPL"])
        XCTAssertEqual(reopened.data.watchRecords?["AAPL"]?.addedPrice,Decimal(string:"123.45"))
        XCTAssertEqual(NewsPreferences.decode(defaults.string(forKey:"newsPreferences") ?? "").custom,["芯片"])
        XCTAssertEqual(reopened.localRecoveryItems.first?.scope,.full)
    }
    func testAndroidV1RoundTrip() throws {
        let fixture = Data(#"""
        {
          "version":1, "updatedAt":1700000000000,
          "watchlist":[
            {"symbol":"AAPL","name":"苹果","currency":"USD","addedPrice":"123.45","addedAt":1690000000123,"addedPriceSource":"displayed_quote"},
            {"symbol":"HK00700","name":"腾讯","currency":"HKD","addedAt":1680000000000},
            {"symbol":"600519","name":"茅台","currency":"CNY","addedAt":1680000000000}
          ],
          "newsKeywordsCustom":["芯片"],"newsKeywordsHidden":["MSFT"],
          "newsBlockedWords":["广告"],"newsBlockedMedia":["BBC"]
        }
        """#.utf8)
        let decoded=try AndroidCloudPreferences.decode(fixture)
        let original=SavedPortfolio(entries:[Entry(kind:.deposit,currency:.usd,amount:100)])
        let restored=try decoded.applying(to:original)
        XCTAssertEqual(restored.entries,original.entries)
        XCTAssertEqual(restored.watchlist,["AAPL","HK00700","600519"])
        XCTAssertEqual(restored.watchRecords?["AAPL"]?.addedPrice,Decimal(string:"123.45"))
        XCTAssertEqual(restored.watchRecords?["AAPL"]?.priceSource,"displayed_quote")
        XCTAssertEqual(decoded.news.blockedWords,["广告"])
        XCTAssertEqual(decoded.summary,"自选 3 只 · 关注词配置 2 项 · 屏蔽规则 2 项")
        let encoded=try JSONEncoder().encode(AndroidCloudPreferences.capture(restored,news:decoded.news))
        let again=try AndroidCloudPreferences.decode(encoded)
        XCTAssertEqual(again.watchlist.map(\.symbol),restored.watchlist)
        XCTAssertEqual(again.watchlist[0].addedAt,1690000000123)
        XCTAssertEqual(again.newsKeywordsCustom,["芯片"])
    }
    func testRejectsInvalidOrDuplicateWatchWithoutChangingPortfolio() throws {
        var prefs=AndroidCloudPreferences.capture(SavedPortfolio(watchlist:["AAPL"]),news:NewsPreferences())
        prefs.watchlist[0].addedPrice="1oops"
        XCTAssertThrowsError(try prefs.validate())
        prefs.watchlist[0].addedPrice=nil
        prefs.watchlist.append(prefs.watchlist[0])
        XCTAssertThrowsError(try prefs.applying(to:SavedPortfolio()))
        prefs.watchlist.removeLast()
        prefs.watchlist[0].currency="HKD"
        XCTAssertThrowsError(try prefs.validate())
        XCTAssertThrowsError(try AndroidCloudPreferences.decode(Data(repeating:0,count:2*1024*1024+1)))
    }
}
