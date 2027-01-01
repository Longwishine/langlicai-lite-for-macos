import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class HoldingsWeatherTests:XCTestCase {
    @MainActor func testCompactWeatherRendersWithSyntheticQuotes() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let cal=ExchangeCalendar.calendar(.usd)
        let now=try XCTUnwrap(cal.date(from:DateComponents(year:2026,month:12,day:30,hour:11)))
        var fixture=SavedPortfolio()
        for (symbol,price) in [("AAPL",Decimal(110)),("MSFT",Decimal(90))] {
            fixture.entries.append(Entry(kind:.buy,currency:.usd,symbol:symbol,name:symbol,
                date:now.addingTimeInterval(-86400),amount:100,shares:1,price:100))
            fixture.quotes[symbol]=Quote(symbol:symbol,name:symbol,price:price,previousClose:100,
                sourceTime:now.addingTimeInterval(-60),fetchedAt:now)
        }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try JSONEncoder().encode(fixture).write(to:folder.appendingPathComponent("portfolio.json"))
        let store=PortfolioStore(directory:folder)
        let renderer=ImageRenderer(content:HoldingsWeather(now:now).environmentObject(store).frame(width:400))
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,400)
        XCTAssertGreaterThan(image.height,130)
        if let path=ProcessInfo.processInfo.environment["NATIVE_WEATHER_PREVIEW"] {
            let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
            try png.write(to:URL(fileURLWithPath:path))
        }
    }
    @MainActor func testWideWeatherRendersWithoutQuotes() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        let renderer=ImageRenderer(content:HoldingsWeather(wide:true,fillHeight:true)
            .environmentObject(store).frame(width:480,height:200))
        let image=try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width,480)
        XCTAssertEqual(image.height,200)
    }
    func testDistributionUsesValidSamplesAndNormalizedWeights() throws {
        let d=try XCTUnwrap(WeatherDistribution([(4,0.2),(-2,0.1),(0,0.1),(.nan,1),(1,0),(1,.infinity)]))
        XCTAssertEqual(d.count,3)
        XCTAssertEqual(d.positive,2)
        XCTAssertEqual(d.negative,1)
        XCTAssertEqual(d.worst,-2)
        XCTAssertEqual(d.largestWeight,0.5,accuracy:1e-12)
        XCTAssertEqual(d.dispersion,sqrt(6.75),accuracy:1e-12)
        XCTAssertNil(WeatherDistribution([(1,0),(.nan,1)]))
    }
    private func ny(_ text:String) -> Date {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.timeZone=TimeZone(identifier:"America/New_York")
        f.dateFormat="yyyy-MM-dd HH:mm"
        return f.date(from:text)!
    }
    func testWeatherRequiresCurrentQuoteAndExtendedTrade() throws {
        let position=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:200)
        let regular=Quote(symbol:"AAPL",name:"Apple",price:110,previousClose:100,
                          sourceTime:ny("2026-12-30 10:59"),fetchedAt:ny("2026-12-30 11:00"))
        func samples(_ now:Date,_ quote:Quote,_ marks:[String:ExtendedMark]=[:],advanced:Bool=true) -> [(Double,Double)] {
            HoldingsWeatherSamples.calculate(positions:[position],regular:["AAPL":quote],extended:marks,
                weekend:[:],archive:[:],fx:nil,advanced:advanced,now:now)
        }
        let day=try XCTUnwrap(samples(ny("2026-12-30 11:00"),regular).first)
        XCTAssertEqual(day.0,10,accuracy:0.0001)
        XCTAssertEqual(day.1,220,accuracy:0.0001)
        XCTAssertTrue(samples(ny("2026-12-31 11:00"),regular).isEmpty)
        let night=ny("2026-12-30 21:00")
        XCTAssertTrue(samples(night,regular).isEmpty)
        XCTAssertFalse(samples(night,regular,advanced:false).isEmpty)
        var quote=regular
        quote.price=115; quote.previousClose=110; quote.sourceTime=ny("2026-12-30 20:59")
        let mark=ExtendedMark(quote:quote,phase:.night,start:ny("2026-12-30 16:00"),source:"BOATS")
        XCTAssertEqual(try XCTUnwrap(samples(night,regular,["AAPL":mark]).first).0,500.0/110,accuracy:0.0001)
        var snapshot=mark; snapshot.snapshot=true
        XCTAssertTrue(samples(night,regular,["AAPL":snapshot]).isEmpty)
    }
}
