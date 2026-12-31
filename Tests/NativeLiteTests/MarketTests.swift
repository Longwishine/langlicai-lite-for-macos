import XCTest
@testable import NativeLite

final class MarketTests: XCTestCase {
    func ny(_ text: String) -> Date {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"America/New_York")
        f.dateFormat="yyyy-MM-dd HH:mm"; return f.date(from:text)!
    }
    func testAndroidSessionOracle() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_SESSION_ORACLE"] else {
            throw XCTSkip("Run scripts/test-session-parity.sh with the Android source")
        }
        let lines=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        let expected=Dictionary(uniqueKeysWithValues:lines.map { line in
            let fields=line.split(separator:"|").map(String.init)
            return (fields[0],Array(fields.dropFirst()))
        })
        func e(_ kind:EntryKind,_ symbol:String,_ date:String,_ amount:Decimal,_ shares:Decimal=0,_ price:Decimal=0) -> Entry {
            Entry(kind:kind,currency:.usd,symbol:symbol,date:ny(date),amount:amount,shares:shares,price:price)
        }
        let now=ny("2026-12-30 11:00")
        let quote=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,sourceTime:ny("2026-12-30 10:59"),fetchedAt:now)
        let cases:[(String,[Entry],[String:Quote])]=[
            ("partial",[
                e(.deposit,"","2026-12-28 10:00",1000),e(.buy,"AAPL","2026-12-28 10:01",100,1,100),
                e(.buy,"MSFT","2026-12-28 10:02",100,1,100)],["AAPL":quote]),
            ("roundtrip",[
                e(.deposit,"","2026-12-29 10:00",1000),e(.deposit,"","2026-12-30 09:45",200),
                e(.buy,"AAPL","2026-12-30 09:50",100,1,100),e(.sell,"AAPL","2026-12-30 10:30",110,1,110)],[:]),
            ("sold",[
                e(.deposit,"","2026-12-28 10:00",1000),e(.buy,"AAPL","2026-12-28 10:01",100,1,100),
                e(.sell,"AAPL","2026-12-30 10:30",105,1,105)],["AAPL":quote])
        ]
        for (name,entries,quotes) in cases {
            let fields=try XCTUnwrap(expected[name])
            let result=SessionPerformance.calculate(entries:entries,quotes:quotes,extended:[:],fx:nil,currency:.usd,now:now)
            XCTAssertEqual(result.amount,try XCTUnwrap(Decimal(string:fields[0])),name)
            XCTAssertEqual(result.opening,try XCTUnwrap(Decimal(string:fields[1])),name)
            XCTAssertEqual(result.hasMarks,(Int(fields[2]) ?? 0)>0,name)
            XCTAssertEqual(result.unavailable,Int(fields[3]),name)
        }
    }
    func testCalendar() {
        XCTAssertFalse(ExchangeCalendar.tradingDay(ny("2026-12-25 12:00"),.usd))
        XCTAssertFalse(ExchangeCalendar.tradingDay(ny("2027-03-26 12:00"),.usd))
        XCTAssertTrue(ExchangeCalendar.tradingDay(ny("2026-12-30 12:00"),.usd))
        XCTAssertEqual(ExchangeCalendar.phase(ny("2026-12-30 19:00")),.post)
        XCTAssertEqual(ExchangeCalendar.phase(ny("2026-12-30 21:00")),.night)
        XCTAssertEqual(ExchangeCalendar.phase(ny("2026-12-30 08:00")),.pre)
        XCTAssertEqual(ExchangeCalendar.phase(ny("2026-12-30 11:00")),.regular)
        XCTAssertEqual(ExchangeCalendar.phase(ny("2026-12-26 12:00")),.closed)
    }
    func testOverviewSessionBadgeFollowsTradingAndExposure() {
        XCTAssertEqual(SessionBadgeKind.overview(entries:[],advanced:true,now:ny("2026-12-30 08:00")),.pre)
        XCTAssertEqual(SessionBadgeKind.overview(entries:[],advanced:true,now:ny("2026-12-30 17:00")),.post)
        XCTAssertEqual(SessionBadgeKind.overview(entries:[],advanced:true,now:ny("2026-12-30 21:00")),.night)
        XCTAssertNil(SessionBadgeKind.overview(entries:[],advanced:false,now:ny("2026-12-30 17:00")))
        let held=[Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-23 10:00"),amount:100,shares:1,price:100)]
        XCTAssertEqual(SessionBadgeKind.overview(entries:held,advanced:true,now:ny("2026-12-26 12:00")),.weekend)
        XCTAssertNil(SessionBadgeKind.overview(entries:[],advanced:true,now:ny("2026-12-26 12:00")))
    }
    func testTradeDuringSession() {
        let now=ny("2026-12-30 11:00")
        let entries=[
            Entry(kind:.deposit,currency:.usd,date:ny("2026-12-28 10:00"),amount:1000),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-29 10:00"),amount:270,shares:3,price:90),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-30 10:00"),amount:210,shares:2,price:105)
        ]
        let q=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,sourceTime:ny("2026-12-30 10:59"),fetchedAt:now)
        let r=SessionPerformance.calculate(entries:entries,quotes:["AAPL":q],extended:[:],fx:nil,currency:.usd,now:now)
        XCTAssertTrue(r.complete); XCTAssertTrue(r.hasMarks)
        XCTAssertEqual(r.amount,40); XCTAssertEqual(r.opening,1030)
    }
    func testMissingExtendedDoesNotBecomeFreshTrade() {
        let now=ny("2026-12-30 21:00")
        let entries=[Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-29 10:00"),amount:100,shares:1,price:100)]
        let q=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,sourceTime:ny("2026-12-30 16:00"),fetchedAt:now)
        let r=SessionPerformance.calculate(entries:entries,quotes:["AAPL":q],extended:[:],fx:nil,currency:.usd,now:now)
        XCTAssertFalse(r.complete); XCTAssertFalse(r.hasMarks)
    }
    func testPartialSessionKeepsAvailableMarksAndIgnoresOldSales() {
        let now=ny("2026-12-30 11:00")
        let entries=[
            Entry(kind:.deposit,currency:.usd,date:ny("2026-12-01 10:00"),amount:1000),
            Entry(kind:.buy,currency:.usd,symbol:"OLD",date:ny("2026-12-01 10:01"),amount:100,shares:1,price:100),
            Entry(kind:.sell,currency:.usd,symbol:"OLD",date:ny("2026-12-02 10:00"),amount:110,shares:1,price:110),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-28 10:00"),amount:100,shares:1,price:100),
            Entry(kind:.buy,currency:.usd,symbol:"MSFT",date:ny("2026-12-28 10:01"),amount:100,shares:1,price:100)
        ]
        let q=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,sourceTime:ny("2026-12-30 10:59"),fetchedAt:now)
        let r=SessionPerformance.calculate(entries:entries,quotes:["AAPL":q],extended:[:],fx:nil,currency:.usd,now:now)
        XCTAssertTrue(r.hasMarks); XCTAssertFalse(r.complete); XCTAssertTrue(r.conversionComplete)
        XCTAssertEqual(r.unavailable,1); XCTAssertEqual(r.amount,10)
    }
    func testSessionRoundTripWithoutQuoteAndCashFlowBasis() {
        let now=ny("2026-12-30 11:00")
        let entries=[
            Entry(kind:.deposit,currency:.usd,date:ny("2026-12-29 10:00"),amount:1000),
            Entry(kind:.deposit,currency:.usd,date:ny("2026-12-30 09:45"),amount:200),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-30 09:50"),amount:100,shares:1,price:100),
            Entry(kind:.sell,currency:.usd,symbol:"AAPL",date:ny("2026-12-30 10:30"),amount:110,shares:1,price:110)
        ]
        let r=SessionPerformance.calculate(entries:entries,quotes:[:],extended:[:],fx:nil,currency:.usd,now:now)
        XCTAssertTrue(r.hasMarks); XCTAssertEqual(r.amount,10); XCTAssertEqual(r.opening,1000)
    }
    func testWeekendRequiresActualMarkAndIncludesRecentSoldSymbols() {
        let now=ny("2026-12-26 12:00")
        let entries=[
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",date:ny("2026-12-23 10:00"),amount:100,shares:1,price:100),
            Entry(kind:.sell,currency:.usd,symbol:"AAPL",date:ny("2026-12-25 10:00"),amount:105,shares:1,price:105),
            Entry(kind:.buy,currency:.usd,symbol:"MSFT",date:ny("2026-12-23 10:00"),amount:100,shares:1,price:100)
        ]
        let quotes=Dictionary(uniqueKeysWithValues:["AAPL","MSFT"].map {
            ($0,Quote(symbol:$0,name:$0,price:100,previousClose:99,sourceTime:ny("2026-12-24 13:00"),fetchedAt:now))
        })
        let state=try! LedgerState.replay(entries)
        XCTAssertEqual(QuoteUniverse.symbols(entries:entries,holdings:state.holdings,watchlist:[],now:now),Set(["AAPL","MSFT"]))
        let missing=WeekendMarket.performance(entries:entries,quotes:quotes,weekend:[:],fx:nil,currency:.usd,now:now)
        XCTAssertNotNil(missing); XCTAssertFalse(missing!.hasMarks)
        let live=["MSFT":WeekendQuote(price:110,time:now,source:"测试")]
        let result=WeekendMarket.performance(entries:entries,quotes:quotes,weekend:live,fx:nil,currency:.usd,now:now)
        XCTAssertEqual(result?.amount,10); XCTAssertEqual(result?.unavailable,1)
        XCTAssertTrue(result?.hasMarks == true)
    }
    func testInheritedExtendedKeepsOriginalTime() {
        let stamp=ny("2026-12-29 01:00"), now=ny("2026-12-29 06:00")
        let q=Quote(symbol:"AAPL",name:"Apple",price:105,previousClose:100,sourceTime:stamp,fetchedAt:stamp)
        let mark=ExtendedMark(quote:q,phase:.night,start:ny("2026-12-28 16:00"),source:"BOATS")
        let archive=ExtendedArchive.merge([:],["AAPL":mark],now:now)
        let inherited=ExtendedArchive.inherited(archive["AAPL"] ?? [:],now:now)
        XCTAssertEqual(inherited?.quote.sourceTime,stamp)
        XCTAssertTrue(inherited?.source.contains("继承估值") == true)
        XCTAssertNil(ExtendedArchive.inherited(archive["AAPL"] ?? [:],now:ny("2027-01-05 06:00")))
        var snapshot=mark; snapshot.snapshot=true
        XCTAssertTrue(ExtendedArchive.merge([:],["AAPL":snapshot],now:now).isEmpty)
    }
    func testMoneyAndCSVQuotes() throws {
        XCTAssertEqual(money(59921.85,.cny),"¥59,921.85")
        let e=Entry(kind:.deposit,currency:.cny,date:ny("2026-12-30 11:00"),amount:100,note:"a,\"b\"\nc")
        let decoded=try LedgerCSV.decode(LedgerCSV.encode([e]))
        XCTAssertEqual(decoded.first?.note,e.note)
        XCTAssertThrowsError(try LedgerCSV.decode(Data("bad,csv".utf8)))
    }
}

extension MarketTests {
    func testBackupIntegrity() throws {
        let entries=[Entry(kind:.deposit,currency:.usd,date:ny("2026-12-29 10:00"),amount:1000,note:"测试")]
        let backup=LedgerBackup.encode(entries)
        XCTAssertEqual(try LedgerBackup.decode(backup).first?.amount,1000)
        var broken=backup
        broken[broken.count-1] ^= 1
        XCTAssertThrowsError(try LedgerBackup.decode(broken))
        if let folder=ProcessInfo.processInfo.environment["NATIVE_LITE_INTEROP_DIR"] {
            try backup.write(to:URL(fileURLWithPath:folder).appendingPathComponent("native.llbackup"))
            let android=URL(fileURLWithPath:folder).appendingPathComponent("android.csv")
            if FileManager.default.fileExists(atPath:android.path) {
                XCTAssertEqual(try LedgerCSV.decode(Data(contentsOf:android)).first?.amount,1000)
            }
        }
    }
}
