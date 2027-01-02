import XCTest
@testable import NativeLite

final class HoldingsSnapshotTests: XCTestCase {
    func testScrolledOrderSurvivesQuoteUpdatesAndAddsNewPositions() {
        var state=LedgerState()
        let a=Position(symbol:"AAPL",name:"",currency:.usd,shares:1,cost:10)
        let b=Position(symbol:"MSFT",name:"",currency:.usd,shares:1,cost:10)
        let c=Position(symbol:"NVDA",name:"",currency:.usd,shares:1,cost:10)
        state.positions=[a.id:a,b.id:b,c.id:c]
        let rows=HoldingsSnapshot(state:state,quotes:[
            "AAPL":quote("AAPL","Apple",10),"MSFT":quote("MSFT","Microsoft",30),
            "NVDA":quote("NVDA","Nvidia",20)],fx:nil,currency:.usd).rows
        let previous=[a.id,b.id,"removed"]
        XCTAssertEqual(HoldingDisplayOrder.resolve(rows,previous:previous,atTop:false).map(\.id),[a.id,b.id,c.id])
        XCTAssertEqual(HoldingDisplayOrder.resolve(rows,previous:previous,atTop:true).map(\.id),[b.id,c.id,a.id])
    }
    func testEqualValuesSortBySymbolBeforeCurrency() {
        var state=LedgerState()
        let a=Position(symbol:"ZZZ",name:"",currency:.cny,shares:1,cost:10)
        let b=Position(symbol:"AAA",name:"",currency:.usd,shares:1,cost:10)
        state.positions=[a.id:a,b.id:b]
        let fx=FX(cny:7,hkd:8,sourceTime:Date())
        let rows=HoldingsSnapshot(state:state,quotes:["ZZZ":quote("ZZZ","",70),"AAA":quote("AAA","",10)],
                                  fx:fx,currency:.usd).rows
        XCTAssertEqual(rows.map(\.position.symbol),["AAA","ZZZ"])
    }
    private func quote(_ symbol: String, _ name: String, _ price: Decimal) -> Quote {
        Quote(symbol:symbol,name:name,price:price,previousClose:nil,sourceTime:Date(),fetchedAt:Date())
    }

    func testCrossCurrencyRankingProfitAndCashWeight() throws {
        var state = LedgerState()
        let us = Position(symbol:"AAPL",name:"AAPL",currency:.usd,shares:2,cost:100)
        let cn = Position(symbol:"600000",name:"浦发银行",currency:.cny,shares:100,cost:500)
        state.positions = [us.id:us,cn.id:cn]
        state.cash = [.usd:50,.cny:70]
        let fx = FX(cny:7,hkd:8,sourceTime:Date())
        let snapshot = HoldingsSnapshot(state:state,quotes:[
            "AAPL":quote("AAPL","苹果",75),"600000":quote("600000","浦发",7)
        ],fx:fx,currency:.usd)
        XCTAssertEqual(snapshot.rows.map(\.position.symbol),["AAPL","600000"])
        XCTAssertEqual(snapshot.rows[0].name,"苹果")
        XCTAssertEqual(snapshot.rows[1].name,"浦发银行")
        XCTAssertEqual(snapshot.rows[0].market,150)
        XCTAssertEqual(snapshot.rows[0].pnl,50)
        XCTAssertEqual(snapshot.rows[1].market,100)
        XCTAssertEqual(snapshot.rows[1].nativePnl,200)
        XCTAssertEqual(snapshot.rows[1].pnl,Decimal(200)/7)
        XCTAssertEqual(snapshot.rows[0].weight,Decimal(150)/310)
        XCTAssertEqual(snapshot.rows[1].weight,Decimal(100)/310)
    }

    func testMissingQuoteOrExchangeRateMakesWeightsUnavailable() {
        var state = LedgerState()
        let a = Position(symbol:"AAPL",name:"",currency:.usd,shares:1,cost:20)
        let b = Position(symbol:"00005",name:"",currency:.hkd,shares:1,cost:50)
        state.positions = [a.id:a,b.id:b]
        let quotes = ["AAPL":quote("AAPL","Apple",30)]
        let missingQuote = HoldingsSnapshot(state:state,quotes:quotes,fx:nil,currency:.usd)
        XCTAssertNil(missingQuote.rows.first(where:{$0.position.symbol=="AAPL"})?.weight)
        XCTAssertNil(missingQuote.rows.first(where:{$0.position.symbol=="00005"})?.market)
        let missingFX = HoldingsSnapshot(state:state,quotes:quotes.merging(["00005":quote("00005","汇丰",70)]) {$1},fx:nil,currency:.usd)
        XCTAssertNil(missingFX.rows.first(where:{$0.position.symbol=="AAPL"})?.weight)
        XCTAssertEqual(missingFX.rows.first(where:{$0.position.symbol=="00005"})?.nativePnl,20)
    }

    func testNegativeCashDoesNotReduceAllocationAndTiesAreStable() {
        var state = LedgerState()
        let a = Position(symbol:"AAPL",name:"",currency:.usd,shares:1,cost:20)
        let b = Position(symbol:"MSFT",name:"",currency:.usd,shares:1,cost:40)
        state.positions = [a.id:a,b.id:b]
        state.cash = [.usd:-100]
        let snapshot = HoldingsSnapshot(state:state,quotes:[
            "AAPL":quote("AAPL","Apple",30),"MSFT":quote("MSFT","Microsoft",30)
        ],fx:nil,currency:.usd)
        XCTAssertEqual(snapshot.rows.map(\.position.symbol),["AAPL","MSFT"])
        XCTAssertEqual(snapshot.rows.map(\.weight),[Decimal(string:"0.5"),Decimal(string:"0.5")])
        XCTAssertEqual(snapshot.rows[1].pnl,-10)
    }
}
