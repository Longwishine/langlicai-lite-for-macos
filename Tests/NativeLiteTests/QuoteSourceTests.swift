import XCTest
@testable import NativeLite

final class QuoteSourceTests:XCTestCase {
    func testBatchQuoteDatesKeepMarketTimeZones() throws {
        func line(_ code:String,_ symbol:String,_ timestamp:String) -> String {
            var fields=Array(repeating:"",count:46)
            fields[1]=symbol; fields[2]=symbol; fields[3]="101"; fields[4]="100"; fields[30]=timestamp
            return "v_\(code)=\"\(fields.joined(separator:"~"))\";"
        }
        let raw=line("usAAPL","AAPL","2026-12-30 16:00:00")
            + line("hk00700","HK00700","2026/12/30 16:00:00")
            + line("sh600000","600000","20261230150000")
            + line("usMSFT","MSFT","2099-12-30 16:00:00")
        let iso=ISO8601DateFormatter()
        let now=try XCTUnwrap(iso.date(from:"2027-01-01T00:00:00Z"))
        let quotes=MarketService.parseQuotes(raw,requested:["usAAPL":"AAPL","hk00700":"HK00700","sh600000":"600000","usMSFT":"MSFT"],now:now)
        XCTAssertEqual(quotes.count,3)
        XCTAssertEqual(quotes["AAPL"]?.sourceTime,iso.date(from:"2026-12-30T21:00:00Z"))
        XCTAssertEqual(quotes["HK00700"]?.sourceTime,iso.date(from:"2026-12-30T08:00:00Z"))
        XCTAssertEqual(quotes["600000"]?.sourceTime,iso.date(from:"2026-12-30T07:00:00Z"))
        XCTAssertNil(quotes["MSFT"])
    }
    func testDisplaySourceDoesNotExposeExchangeTickerAsProvider() {
        var quote=Quote(symbol:"AON",name:"怡安保险",price:325.8,previousClose:331.05,sourceTime:Date(),fetchedAt:Date(),vendor:"AON.N")
        XCTAssertEqual(quote.displaySource,"腾讯行情")
        quote.vendor="BOATS"
        XCTAssertEqual(quote.displaySource,"BOATS")
        quote.vendor="东方财富快照"
        XCTAssertEqual(quote.displaySource,"东方财富快照")
    }
}
