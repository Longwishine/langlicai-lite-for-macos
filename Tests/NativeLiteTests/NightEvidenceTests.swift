import XCTest
@testable import NativeLite

final class NightEvidenceTests:XCTestCase {
    private func ny(_ day:Int,_ hour:Int,_ minute:Int=0) -> Date {
        ExchangeCalendar.calendar(.usd).date(from:DateComponents(year:2026,month:12,day:day,hour:hour,minute:minute))!
    }
    func testNoTradeRequiresThreeIndependentExplicitSources() throws {
        let now=ny(30,21)
        let incomplete=try XCTUnwrap(NightEvidenceReport.make(sources:[.baidu:.noTrade,.eastmoney:.noTrade,.boats:.noNight],now:now))
        XCTAssertEqual(incomplete.status,.unavailable)
        let complete=try XCTUnwrap(NightEvidenceReport.make(sources:[.baidu:.noTrade,.eastmoney:.noTrade,.boats:.noTrade],now:now))
        XCTAssertEqual(complete.status,.noTrade)
        XCTAssertTrue(complete.isCurrent(at:now.addingTimeInterval(119)))
        XCTAssertFalse(complete.isCurrent(at:now.addingTimeInterval(121)))
        XCTAssertFalse(complete.isCurrent(at:ny(31,6)))
        XCTAssertFalse(complete.isCurrent(at:now.addingTimeInterval(-1)))
        let snapshot=try XCTUnwrap(NightEvidenceReport.make(sources:[.eastmoney:.snapshot],now:now))
        XCTAssertEqual(snapshot.status,.snapshot)
        let trade=try XCTUnwrap(NightEvidenceReport.make(sources:[.boats:.trade,.eastmoney:.snapshot],now:now))
        XCTAssertEqual(trade.status,.trading)
        let decoded=try JSONDecoder().decode(NightEvidenceReport.self,from:JSONEncoder().encode(complete))
        XCTAssertEqual(decoded,complete)
    }
    func testBaiduRequiresExplicitEmptyNightResponse() {
        let empty:[String:Any]=["sessionQuote":["night":["type":"3","tradeSection":"NIGHT","price":"--","timestamp":0]],
                                "detailInfos":[]]
        XCTAssertTrue(NightEvidencePolicy.baiduNoTrade(data:empty))
        let strings:[String:Any]=["sessionQuote":["night":["type":3,"tradeSection":"NIGHT","price":"--","timestamp":"0"]],
                                  "detailInfos":[]]
        XCTAssertTrue(NightEvidencePolicy.baiduNoTrade(data:strings))
        let boolean:[String:Any]=["sessionQuote":["night":["type":"3","tradeSection":"NIGHT","price":"--","timestamp":false]],
                                  "detailInfos":[]]
        XCTAssertFalse(NightEvidencePolicy.baiduNoTrade(data:boolean))
        XCTAssertFalse(NightEvidencePolicy.baiduNoTrade(data:["detailInfos":[]]))
        var incomplete=empty; incomplete["detailInfos"]=[["price":"10"]]
        XCTAssertFalse(NightEvidencePolicy.baiduNoTrade(data:incomplete))
    }
    func testBoatsEvidenceDoesNotConfuseMissingWithZeroVolume() throws {
        let now=ny(30,21), window=try XCTUnwrap(BoatsBatchQuotes.window(at:now))
        let stamp=now.addingTimeInterval(-5).timeIntervalSince1970
        XCTAssertEqual(NightEvidencePolicy.boatsState(ticker:"BOATS:QQQ",fields:nil,window:window,now:now),.noNight)
        XCTAssertEqual(NightEvidencePolicy.boatsState(ticker:"BOATS:QQQ",fields:[:],window:window,now:now),.unavailable)
        XCTAssertEqual(NightEvidencePolicy.boatsState(ticker:"BOATS:QQQ",fields:["lp_time":stamp,"volume":0],window:window,now:now),.noTrade)
        XCTAssertEqual(NightEvidencePolicy.boatsState(ticker:"BOATS:QQQ",fields:["lp_time":stamp,"volume":1,"lp":500],window:window,now:now),.trade)
        XCTAssertEqual(NightEvidencePolicy.boatsState(ticker:"BOATS:QQQ",fields:["lp_time":stamp-86400,"volume":0],window:window,now:now),.unavailable)
    }
    func testEastmoneyNoTradeRequiresMatchingCurrentSession() throws {
        let now=ny(30,21)
        func payload(_ symbol:String="QQQ",_ phase:Int=2,_ price:Any="-") throws -> Data {
            try JSONSerialization.data(withJSONObject:["rc":0,"data":["f57":symbol,"f107":105,"f59":2,
                "f833":phase,"f826":price,"f827":"-","f828":"-","f86":ny(30,16).timeIntervalSince1970]])
        }
        XCTAssertEqual(NightEvidencePolicy.eastmoneyState(data:try payload(),symbol:"QQQ",market:105,now:now),.noTrade)
        XCTAssertEqual(NightEvidencePolicy.eastmoneyState(data:try payload("SPY"),symbol:"QQQ",market:105,now:now),.unavailable)
        XCTAssertEqual(NightEvidencePolicy.eastmoneyState(data:try payload("QQQ",5),symbol:"QQQ",market:105,now:now),.unavailable)
        XCTAssertEqual(NightEvidencePolicy.eastmoneyState(data:try payload("QQQ",2,50100),symbol:"QQQ",market:105,now:now),.snapshot)
    }
}
