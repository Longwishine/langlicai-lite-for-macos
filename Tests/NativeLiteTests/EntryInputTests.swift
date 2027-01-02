import XCTest
@testable import NativeLite

final class EntryInputTests:XCTestCase {
    func testExactTradeTotal() {
        XCTAssertEqual(EntryInput.tradeTotal(shares:"12.5",price:"24.69"),Decimal(string:"308.625"))
        XCTAssertEqual(EntryInput.tradeTotal(shares:"0.000000000000000000000001",price:"0.000000000000000000000001"),
                       Decimal(string:"0.000000000000000000000000000000000000000000000001"))
        XCTAssertEqual(EntryInput.tradeTotal(shares:"10000000000000000000",price:"10000000000000000000"),
                       Decimal(string:"100000000000000000000000000000000000000"))
        XCTAssertEqual(EntryInput.tradeTotal(shares:"12345678901234567890123456789012",price:"1"),
                       Decimal(string:"12345678901234567890123456789012"))
    }
    func testTradeTotalRejectsLossAndAndroidPrecisionLimit() {
        let nines=String(repeating:"9",count:20)
        XCTAssertNil(EntryInput.tradeTotal(shares:nines,price:nines))
        XCTAssertNil(EntryInput.tradeTotal(shares:String(repeating:"9",count:32),price:String(repeating:"9",count:32)))
        // BigDecimal precision counts trailing zeros in the unscaled product.
        let padded="1."+String(repeating:"0",count:20)
        XCTAssertNil(EntryInput.tradeTotal(shares:padded,price:padded))
        XCTAssertNil(EntryInput.tradeTotal(shares:"0",price:"1"))
        XCTAssertNil(EntryInput.tradeTotal(shares:"1",price:"invalid"))
    }
    func testCurrencyHintDoesNotChangeSelection() {
        XCTAssertNil(EntryInput.currencyHint(symbol:"700",currency:.hkd))
        XCTAssertNil(EntryInput.currencyHint(symbol:"600000",currency:.cny))
        XCTAssertNil(EntryInput.currencyHint(symbol:"AAPL",currency:.usd))
        XCTAssertNil(EntryInput.currencyHint(symbol:"",currency:.usd))
        XCTAssertEqual(EntryInput.currencyHint(symbol:"AAPL",currency:.hkd),"证券代码对应 USD，请检查币种")
        XCTAssertEqual(EntryInput.currencyHint(symbol:"700",currency:.usd),"证券代码对应 HKD，请检查币种")
    }
    func testTotalFormatting() {
        XCTAssertEqual(EntryInput.displayTotal(Decimal(string:"308.625")!),"308.625")
        XCTAssertEqual(EntryInput.displayTotal(Decimal(string:"0.123456789")!),"0.12345679")
    }
    func testOptionalFieldsPreserveEmptyNamesAndTrimWhitespace() {
        XCTAssertEqual(EntryInput.optionalText("  \n "),"")
        XCTAssertEqual(EntryInput.optionalText("  Apple  "),"Apple")
        XCTAssertEqual(EntryInput.optionalText("  note\n"),"note")
    }
    func testPositiveDecimal() {
        XCTAssertEqual(EntryInput.positiveDecimal(" 12.50 "),Decimal(string:"12.50"))
        XCTAssertEqual(EntryInput.positiveDecimal("100"),100)
        XCTAssertNotNil(EntryInput.positiveDecimal("0.000000000000000000000001"))
        for invalid in ["","0","-1","1e3","12x5","1,000","1.2.3","0.0000000000000000000000001",String(repeating:"9",count:33)] {
            XCTAssertNil(EntryInput.positiveDecimal(invalid),invalid)
        }
    }
}
