import XCTest
@testable import NativeLite

final class LedgerCSVMetadataTests:XCTestCase {
    private func csv(date:String="2023-11-14T22:13:20.123Z",
                     stamp:String="1700000000.123456789",verified:String="false") -> Data {
        let header=LedgerCSV.columns.joined(separator:",")
        let row=["1","11111111-1111-1111-1111-111111111111","1","deposit",date,stamp,
                 "","","0","0","100","", "false","us","CNY",verified]
        return Data((header+"\n"+row.joined(separator:",")+"\n").utf8)
    }
    func testUnverifiedMarketAndPreciseTimestampRoundTrip() throws {
        let entries=try LedgerCSV.decode(csv())
        let entry=try XCTUnwrap(entries.first)
        XCTAssertEqual(entry.marketVerified,false)
        XCTAssertEqual(entry.sourceMarket,"us")
        XCTAssertEqual(entry.sourceTimestamp,"1700000000.123456789")
        let restored=try XCTUnwrap(LedgerCSV.decode(LedgerCSV.encode(entries)).first)
        XCTAssertEqual(restored,entry)
    }
    func testRejectsMismatchedOrMalformedDatesAndFlags() throws {
        XCTAssertThrowsError(try LedgerCSV.decode(csv(date:"2023-11-14T22:13:21Z")))
        XCTAssertThrowsError(try LedgerCSV.decode(csv(date:"2023-02-30T22:13:20Z")))
        XCTAssertThrowsError(try LedgerCSV.decode(csv(verified:"maybe")))
        XCTAssertThrowsError(try LedgerCSV.decode(csv(stamp:"1700000000.125")))
        XCTAssertNoThrow(try LedgerCSV.decode(csv(stamp:"1700000000.124999999")))
        XCTAssertNoThrow(try LedgerCSV.decode(csv(date:"2023-11-15T00:13:20.123+02:00")))
    }
    func testLegacyJSONWithoutMetadataStillDecodes() throws {
        let entry=Entry(kind:.deposit,currency:.usd,date:Date(timeIntervalSince1970:1_700_000_000),amount:100)
        let encoded=try JSONEncoder().encode(entry)
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:encoded) as? [String:Any])
        for key in ["sourceMarket","marketVerified","sourceTimestamp"] { object.removeValue(forKey:key) }
        let legacy=try JSONDecoder().decode(Entry.self,from:JSONSerialization.data(withJSONObject:object))
        XCTAssertEqual(legacy,entry)
        XCTAssertNoThrow(try LedgerCSV.decode(LedgerCSV.encode([legacy])))
    }
    func testEditedDateDoesNotReuseStaleTimestamp() throws {
        var entry=try XCTUnwrap(LedgerCSV.decode(csv()).first)
        entry.date=entry.date.addingTimeInterval(60)
        let restored=try XCTUnwrap(LedgerCSV.decode(LedgerCSV.encode([entry])).first)
        XCTAssertEqual(restored.date.timeIntervalSince1970,entry.date.timeIntervalSince1970,accuracy:0.001)
    }
}
