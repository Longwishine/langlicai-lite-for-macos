import XCTest
@testable import NativeLite

final class BoatsBatchQuotesTests:XCTestCase {
    private func date(_ text:String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from:text))
    }
    private func message(_ method:String,_ params:[Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject:["m":method,"p":params])
    }
    private func frame(_ bytes:Data) -> Data {
        Data("~m~\(bytes.count)~m~".utf8)+bytes
    }
    func testBatchesAreBoundedUniqueAndUSOnly() {
        let symbols=(0..<45).map {"S\($0)"}+["S1","600519","HK00700","bad","AAPL"]
        let batches=BoatsBatchQuotes.batches(symbols)
        XCTAssertEqual(batches.map(\.count),[20,20,6])
        XCTAssertEqual(Set(batches.flatMap {$0}).count,46)
        XCTAssertFalse(batches.flatMap {$0}.contains("HK00700"))
    }
    func testDecoderHandlesSplitAndCombinedFramesAndRejectsMalformedInput() throws {
        let first=try message("qsd",["session",["n":"BOATS:AAPL","s":"ok","v":["lp":123]]])
        let second=Data("~h~42".utf8)
        let bytes=frame(first)+frame(second)
        var decoder=BoatsBatchQuotes.Decoder()
        XCTAssertTrue(try decoder.append(bytes.prefix(7)).isEmpty)
        XCTAssertEqual(try decoder.append(bytes.dropFirst(7)),[first,second])
        XCTAssertThrowsError(try decoder.append(Data("bad".utf8)))
        var oversized=BoatsBatchQuotes.Decoder()
        XCTAssertThrowsError(try oversized.append(Data("~m~99999999~m~".utf8)))
    }
    func testPartialTicksRequireRequestedSessionVolumeAndNightTimestamp() throws {
        let now=try date("2026-12-08T03:30:00Z")
        let window=try XCTUnwrap(BoatsBatchQuotes.window(at:now))
        let close=try date("2026-12-07T21:00:00Z")
        let quote=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:99,sourceTime:close,fetchedAt:now)
        let stamp=now.addingTimeInterval(-30).timeIntervalSince1970
        var snapshot=BoatsBatchQuotes.Snapshot(session:"s",symbols:["AAPL","MSFT"])
        snapshot.consume(try message("qsd",["other",["n":"BOATS:AAPL","s":"ok","v":["lp":999]]]))
        snapshot.consume(try message("qsd",["s",["n":"BOATS:AAPL","s":"ok","v":["lp":105,"lp_time":stamp]]]))
        XCTAssertTrue(snapshot.marks(regular:["AAPL":quote],window:window,observedAt:now).isEmpty)
        snapshot.consume(try message("qsd",["s",["n":"BOATS:AAPL","s":"ok","v":["volume":1]]]))
        snapshot.consume(try message("qsd",["s",["n":"BOATS:OTHER","s":"ok","v":["lp":9,"lp_time":stamp,"volume":1]]]))
        let mark=try XCTUnwrap(snapshot.marks(regular:["AAPL":quote],window:window,observedAt:now)["AAPL"])
        XCTAssertEqual(mark.quote.price,105)
        XCTAssertEqual(mark.quote.previousClose,100)
        XCTAssertEqual(mark.quote.sourceTime,now.addingTimeInterval(-30))
        XCTAssertFalse(snapshot.complete)
        snapshot.consume(try message("quote_completed",["s","BOATS:MSFT"]))
        XCTAssertTrue(snapshot.complete)
        XCTAssertTrue(snapshot.marks(regular:["AAPL":quote],window:window,observedAt:window.end).isEmpty)
    }
    func testNightWindowAndInvalidPrices() throws {
        let now=try date("2026-12-08T03:30:00Z")
        let window=try XCTUnwrap(BoatsBatchQuotes.window(at:now))
        XCTAssertEqual(window.start,try date("2026-12-08T01:00:00Z"))
        XCTAssertEqual(window.end,try date("2026-12-08T09:00:00Z"))
        XCTAssertNil(BoatsBatchQuotes.window(at:window.end))
        let q=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:99,sourceTime:window.close,fetchedAt:now)
        for values:[String:Any] in [
            ["lp":-1,"lp_time":now.timeIntervalSince1970,"volume":1],
            ["lp":105,"lp_time":now.timeIntervalSince1970+1,"volume":1],
            ["lp":105,"lp_time":window.start.addingTimeInterval(-1).timeIntervalSince1970,"volume":1],
            ["lp":105,"lp_time":now.timeIntervalSince1970,"volume":0],
            ["lp":true,"lp_time":now.timeIntervalSince1970,"volume":1]
        ] {
            var snapshot=BoatsBatchQuotes.Snapshot(session:"s",symbols:["AAPL"])
            snapshot.consume(try message("qsd",["s",["n":"BOATS:AAPL","s":"ok","v":values]]))
            XCTAssertTrue(snapshot.marks(regular:["AAPL":q],window:window,observedAt:now).isEmpty)
        }
    }
}
