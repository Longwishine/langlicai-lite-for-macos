import XCTest
@testable import NativeLite

final class SearchAndNewsTests: XCTestCase {
    func testSmartboxParsing() {
        let raw = #"v_hint="us~AAPL.OQ~Apple~0~GP^hk~00700~\u817e\u8baf\u63a7\u80a1~0~GP^sh~600519~贵州茅台~0~GP^us~SPY~SPDR~0~ETF^us~SPX~Index~0~ZS";"#
        let hits = SecuritySearch.parse(raw)
        XCTAssertEqual(hits.map(\.id),["AAPL","HK00700","600519","SPY"])
        XCTAssertEqual(hits[1].name,"腾讯控股")
        XCTAssertEqual(hits[3].category,"ETF")
        XCTAssertFalse(SecuritySearch.local("腾讯").isEmpty)
        XCTAssertFalse(SecuritySearch.local("600519").isEmpty)
    }
    func testTranslationParsing() {
        XCTAssertTrue(FinanceTranslation.isEnglish("Stocks rise ahead of earnings"))
        XCTAssertFalse(FinanceTranslation.isEnglish("美股上涨"))
        let data=Data(#"[[["股价","Stock"],["上涨","rises"]],null,"en"]"#.utf8)
        XCTAssertEqual(FinanceTranslation.parseGoogle(data),"股价上涨")
        XCTAssertNil(FinanceTranslation.parseGoogle(Data("{}".utf8)))
    }
    func testLiveSearchAndTranslation() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"] == "1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let hits=try await SecuritySearch.remote("腾讯")
        XCTAssertTrue(hits.contains {$0.id == "HK00700"})
        let translation=try await FinanceTranslation.translate("Stocks rise ahead of earnings")
        XCTAssertFalse(translation.isEmpty)
    }
    func testIndexIdentityAndWeatherFilters() {
        XCTAssertEqual(IndexSeries.tencent("s_usDJI"),"us.DJI")
        XCTAssertNil(IndexSeries.tencent("gzN225"))
        XCTAssertNotNil(IndexSeries.yahoo["gzN225"])
        let indexes=[
            MarketIndex(id:"sh000001",name:"上证",region:"asia",value:"3000",change:"1",status:"open"),
            MarketIndex(id:"hkHSI",name:"恒生",region:"asia",value:"20000",change:"-1",status:"open")
        ]
        XCTAssertEqual(WeatherPreferences.filtered(indexes,raw:"hkHSI").map(\.id),["sh000001"])
    }
    func testNewsRules() {
        let position=Position(symbol:"HK00700",name:"腾讯控股",currency:.hkd,shares:1,cost:100)
        let item=NewsItem(id:"test",title:"腾讯控股发布业绩",source:"华尔街见闻",url:URL(string:"https://example.com")!,date:Date(),symbol:nil)
        var rules=NewsPreferences()
        XCTAssertTrue(rules.follows(item,positions:[position]))
        rules.blockedWords.insert("业绩")
        XCTAssertFalse(rules.allows(item))
        XCTAssertEqual(NewsPreferences.decode(rules.encode()).blockedWords,["业绩"])
        XCTAssertFalse(NewsPreferences.matches("Vanguard funds",word:"V"))
    }
    func testNewsArchiveMerge() {
        let url=URL(string:"https://example.com/story")!
        let old=NewsItem(id:"a",title:"旧标题",source:"来源",url:url,date:Date().addingTimeInterval(-60),symbol:nil)
        let fresh=NewsItem(id:"a",title:"新标题",source:"来源",url:url,date:Date(),symbol:nil)
        let unsafe=NewsItem(id:"b",title:"链接",source:"来源",url:URL(string:"http://example.com")!,date:Date(),symbol:nil)
        let result=NewsArchive.merge([fresh,unsafe],[old])
        XCTAssertEqual(result.count,1)
        XCTAssertEqual(result.first?.title,"新标题")
    }
    func testNewsArchiveKeepsFeedOrderForEqualTimestamps() {
        let date=Date(), url=URL(string:"https://example.com/story")!
        func item(_ id:String) -> NewsItem {
            NewsItem(id:id,title:id,source:"来源",url:url,date:date,symbol:nil)
        }
        let result=NewsArchive.merge([item("cls:z"),item("cls:a"),item("jin10:1"),item("wscn:1")],
                                     [item("ths:1")])
        XCTAssertEqual(result.map(\.id),["wscn:1","jin10:1","cls:z","cls:a","ths:1"])
    }
    func testHeatmapBandsAndLayout() {
        XCTAssertEqual([nil,-4,-2.5,-1.5,-0.5,0,0.5,1.5,2.5,4].map(HeatmapPalette.band),
                       [0,-4,-3,-2,-1,0,1,2,3,4])
        let stocks=(1...12).map { CatalogStock(id:String($0),name:String($0),group:"行业") }
        let bounds=CGRect(x:0,y:0,width:320,height:480)
        let tiles=tileLayout(stocks.enumerated().map {($0.element,Double($0.offset+1))},in:bounds)
        XCTAssertEqual(tiles.count,stocks.count)
        XCTAssertEqual(tiles.reduce(0) {$0+$1.rect.width*$1.rect.height},bounds.width*bounds.height,accuracy:0.1)
    }
    func testHeatmapMissingWeightsUseAndroidFallbackPerLayout() {
        let stocks=["A","B","C"].map { CatalogStock(id:$0,name:$0,group:"行业") }
        let bounds=CGRect(x:0,y:0,width:320,height:480)
        let tiles=tileLayout([(stocks[0],100),(stocks[1],20),(stocks[2],0)],in:bounds)
        let areas=Dictionary(uniqueKeysWithValues:tiles.map {($0.stock.id,$0.rect.width*$0.rect.height)})
        XCTAssertEqual(areas["A"]!/areas["C"]!,20,accuracy:0.0001)
        XCTAssertEqual(areas["B"]!/areas["C"]!,4,accuracy:0.0001)
        let equal=tileLayout(stocks.map {($0,0)},in:bounds)
        XCTAssertEqual(equal.count,3)
        XCTAssertEqual(equal[0].rect.width*equal[0].rect.height,bounds.width*bounds.height/3,accuracy:0.1)
    }
    func testHeatmapCompactLabelKeepsPercentage() {
        let stock=CatalogStock(id:"AMD",name:"AMD",group:"半导体")
        let label=HeatmapTileLabel(stock:stock,value:-0.82,width:34.4,height:42,group:false)
        XCTAssertTrue(label.showPercent)
        XCTAssertLessThanOrEqual(label.logoSize,20)
        XCTAssertTrue(HeatmapTileLabel(stock:CatalogStock(id:"MU",name:"美光科技",group:"半导体"),
                                      value:-1.98,width:28.9,height:49,group:false).showPercent)
        XCTAssertFalse(HeatmapTileLabel(stock:stock,value:-0.82,width:20,height:20,group:false).showPercent)
    }
    func testHeatmapHeaderArrowRequiresRoomForTitle() {
        let wide=HeatmapHeaderLabel(title:"半导体与设备",width:170,height:20)
        XCTAssertEqual(wide.fitted,"半导体与设备")
        XCTAssertTrue(wide.showArrow)
        let narrow=HeatmapHeaderLabel(title:"医疗设备与服务",width:40,height:20)
        XCTAssertTrue(narrow.fitted.hasSuffix("…"))
        XCTAssertFalse(narrow.showArrow)
        XCTAssertEqual(HeatmapHeaderLabel(title:"行业",width:10,height:20).fitted,"")
    }
    func testLiveHeatmapHistory() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"] == "1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let quotes=try await MarketService.quotes(["AAPL","NVDA"])
        let a=try XCTUnwrap(quotes["AAPL"])
        let week=await HeatmapHistory.change(a,period:"本周")
        XCTAssertNotNil(week)
        XCTAssertTrue(quotes.values.allSatisfy {($0.capitalization ?? 0)>0})
    }
    func testSnapshotSettings() throws {
        let snapshot=NativeSnapshot.capture(SavedPortfolio())
        let decoded=try JSONDecoder().decode(NativeSnapshot.self,from:JSONEncoder().encode(snapshot))
        XCTAssertTrue(decoded.settings?.valid == true)
        let old=try JSONDecoder().decode(NativeSnapshot.self,from:JSONEncoder().encode(NativeSnapshot(portfolio:SavedPortfolio())))
        XCTAssertNil(old.settings)
    }
    func testLiveIndexHistory() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"] == "1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let minute=await IndexSeries.fetch("s_usDJI",period:"today")
        let daily=await IndexSeries.fetch("sh000001",period:"day")
        XCTAssertGreaterThan(minute.count,10)
        XCTAssertGreaterThan(daily.count,10)
        XCTAssertTrue(daily.allSatisfy {$0.low>0 && $0.high >= $0.low})
        let data=try await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/dayus/query?code=us.DJI")
        let root=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let all=try XCTUnwrap(root["data"] as? [String:Any])
        let index=try XCTUnwrap(all["us.DJI"] as? [String:Any])
        let days=try XCTUnwrap(index["data"] as? [[String:Any]])
        let expected=try XCTUnwrap(days.compactMap {$0["date"] as? String}.max())
        let fmt=DateFormatter(); fmt.timeZone=TimeZone(identifier:"America/New_York"); fmt.dateFormat="yyyyMMdd"
        XCTAssertEqual(minute.last.map {fmt.string(from:$0.date)},expected)
    }
    func testLiveDomesticSources() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"] == "1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        let items=await DomesticNews.fetch()
        let sources=Set(items.map(\.source))
        XCTAssertTrue(sources.contains("金十"))
        XCTAssertTrue(sources.contains("财联社"))
        XCTAssertTrue(sources.contains("同花顺"))
        XCTAssertTrue(items.allSatisfy { $0.url.scheme == "https" && DomesticNews.valid($0.date) })
        print("国内新闻来源：\(sources.sorted())，\(items.count) 条")
    }
}
