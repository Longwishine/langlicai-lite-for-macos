import XCTest
@testable import NativeLite

final class AndroidPortfolioAssetTests:XCTestCase {
    func testAndroidV1SnapshotAndMissingQuotes() throws {
        let date=Date(timeIntervalSince1970:1_700_000_000)
        let state=try LedgerState.replay([
            Entry(kind:.deposit,currency:.usd,date:date,amount:1000),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"Apple",date:date,amount:200,shares:2,price:100)
        ])
        let quote=Quote(symbol:"AAPL",name:"Apple",price:120,previousClose:110,sourceTime:date,fetchedAt:date)
        let fx=FX(cny:7,hkd:7.8,sourceTime:date)
        func object(_ bytes:Data) throws -> [String:Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        }
        let json=try object(AndroidPortfolioAsset.encode(state:state,quotes:["AAPL":quote],fx:fx,advanced:true,now:date))
        XCTAssertEqual(json["schemaVersion"] as? Int,1)
        XCTAssertEqual(json["kind"] as? String,"stockAccountHoldings")
        XCTAssertEqual(json["quoteMode"] as? String,"extended")
        let positions=try XCTUnwrap(json["positions"] as? [[String:Any]])
        XCTAssertEqual(positions.first?["quantity"] as? String,"2")
        XCTAssertEqual(positions.first?["tencentQuoteCode"] as? String,"usAAPL")
        XCTAssertEqual(positions.first?["market"] as? String,"US")
        let cash=try XCTUnwrap(json["cash"] as? [[String:String]])
        XCTAssertEqual(cash.first?["amount"],"800")
        let reference=try XCTUnwrap(json["referenceValuation"] as? [String:Any])
        XCTAssertEqual(reference["amountMinor"] as? String,"728000")
        XCTAssertEqual(reference["currency"] as? String,"CNY")
        XCTAssertNotNil(reference["oldestQuoteAt"] as? String)
        XCTAssertNotNil(reference["fxAt"] as? String)
        let missing=try object(AndroidPortfolioAsset.encode(state:state,quotes:[:],fx:fx,advanced:false,now:date))
        XCTAssertTrue(missing["referenceValuation"] is NSNull)
        XCTAssertEqual(missing["quoteMode"] as? String,"regular")
        let noFX=try object(AndroidPortfolioAsset.encode(state:state,quotes:["AAPL":quote],fx:nil,advanced:false,now:date))
        XCTAssertTrue(noFX["referenceValuation"] is NSNull)
    }
}
