import XCTest
@testable import NativeLite

final class NightQuotePolicyTests:XCTestCase {
    private func date(_ ms:String) -> Date { Date(timeIntervalSince1970:(Double(ms) ?? 0)/1000) }
    private func decimal(_ text:String) -> Decimal? {
        text=="-" ? nil : Decimal(string:text,locale:Locale(identifier:"en_US_POSIX"))
    }
    private func tick(_ text:String) -> NightQuotePolicy.Tick? {
        let parts=text.split(separator:",",omittingEmptySubsequences:false).map(String.init)
        guard parts.count==4, let price=decimal(parts[1]) else { return nil }
        return .init(ticker:parts[0],price:price,time:date(parts[2]),volume:decimal(parts[3]))
    }
    private func regular(_ text:String) -> NightQuotePolicy.Regular? {
        let parts=text.split(separator:",",omittingEmptySubsequences:false).map(String.init)
        guard parts.count==3, let price=decimal(parts[1]) else { return nil }
        return .init(ticker:parts[0]=="-" ? nil : parts[0],price:price,time:date(parts[2]))
    }
    func testAndroidOracle() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_NIGHT_ORACLE"] else {
            throw XCTSkip("Run scripts/test-night-quote-parity.sh with the Android checkout")
        }
        let rows=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        XCTAssertEqual(rows.count,2048)
        var valid=0
        for (index,row) in rows.enumerated() {
            let f=row.split(separator:"|",omittingEmptySubsequences:false).map(String.init)
            guard f.count==6 else { XCTFail("Invalid row \(index)"); continue }
            let primary=f[4].split(separator:";").compactMap { tick(String($0)) }
            let actual=NightQuotePolicy.select(symbol:f[0],boat:tick(f[2]),primary:primary,
                                                scanner:regular(f[3]),now:date(f[1]))
            if f[5]=="-" { XCTAssertNil(actual,"case \(index)"); continue }
            valid+=1
            let expected=f[5].split(separator:",",omittingEmptySubsequences:false).map(String.init)
            guard expected.count==8, let actual else { XCTFail("case \(index) missing selection"); continue }
            XCTAssertEqual(actual.price,decimal(expected[0]),"case \(index)")
            XCTAssertEqual(actual.baseline,decimal(expected[1]),"case \(index)")
            XCTAssertEqual(actual.time,date(expected[2]),"case \(index)")
            XCTAssertEqual(actual.start,date(expected[3]),"case \(index)")
            XCTAssertEqual(actual.phase,expected[4]=="PREMARKET" ? .pre : .night,"case \(index)")
            XCTAssertEqual(actual.frozen,expected[5]=="true","case \(index)")
            XCTAssertEqual(actual.cached,expected[6]=="true","case \(index)")
            XCTAssertEqual(actual.source,expected[7],"case \(index)")
        }
        XCTAssertGreaterThan(valid,100)
    }
    func testAntVolumeBaselineAndFrozenWindow() throws {
        let parse=ISO8601DateFormatter()
        let now=try XCTUnwrap(parse.date(from:"2026-12-08T03:30:00Z"))
        let window=try XCTUnwrap(NightQuotePolicy.window(at:now))
        let boat=NightQuotePolicy.Tick(ticker:"BOATS:ANT",price:105,time:now,volume:0)
        XCTAssertNil(NightQuotePolicy.select(symbol:"ANT",boat:boat,primary:[],scanner:nil,now:now))
        var traded=boat; traded.volume=1
        let noBase=try XCTUnwrap(NightQuotePolicy.select(symbol:"ANT",boat:traded,primary:[],scanner:nil,now:now))
        XCTAssertNil(noBase.baseline)
        let close=NightQuotePolicy.Regular(ticker:"NASDAQ:ANT",price:100,time:window.close)
        let primary=NightQuotePolicy.Tick(ticker:"NASDAQ:ANT",price:101,time:window.close,volume:0)
        XCTAssertEqual(NightQuotePolicy.select(symbol:"ANT",boat:traded,primary:[primary],scanner:close,now:now)?.baseline,100)
        var withVolume=primary; withVolume.volume=1
        XCTAssertEqual(NightQuotePolicy.select(symbol:"ANT",boat:traded,primary:[withVolume],scanner:close,now:now)?.baseline,101)
        let pre=window.end.addingTimeInterval(3600)
        let frozen=try XCTUnwrap(NightQuotePolicy.select(symbol:"ANT",boat:traded,primary:[],scanner:close,now:pre))
        XCTAssertTrue(frozen.frozen)
        XCTAssertEqual(frozen.phase,.pre)
        XCTAssertTrue(frozen.cached)
        XCTAssertNil(NightQuotePolicy.window(at:window.end.addingTimeInterval(6*3600)))
    }
}
