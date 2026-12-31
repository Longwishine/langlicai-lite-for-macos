import XCTest
@testable import NativeLite

final class QuoteSourceTests:XCTestCase {
    func testDisplaySourceDoesNotExposeExchangeTickerAsProvider() {
        var quote=Quote(symbol:"AON",name:"怡安保险",price:325.8,previousClose:331.05,sourceTime:Date(),fetchedAt:Date(),vendor:"AON.N")
        XCTAssertEqual(quote.displaySource,"腾讯行情")
        quote.vendor="BOATS"
        XCTAssertEqual(quote.displaySource,"BOATS")
        quote.vendor="东方财富快照"
        XCTAssertEqual(quote.displaySource,"东方财富快照")
    }
}
