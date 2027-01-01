import XCTest
import AppKit
@testable import NativeLite

final class MarketLayoutTests:XCTestCase {
    func testWorldMapProjectionGroupsVenuesAndKeepsMovement() {
        func index(_ id:String,_ change:String) -> MarketIndex {
            MarketIndex(id:id,name:id,region:"",value:"",change:change,status:"")
        }
        let projection=WorldMap.Projection(indices:[index("s_usINX","1.2"),index("s_usDJI","-0.2"),
            index("gzN225","-0.5"),index("unknown","3")])
        XCTAssertEqual(projection.dots.count,2)
        XCTAssertEqual(Set(projection.dots.map(\.movement)),Set([-1,1]))
        XCTAssertTrue(projection.dots.allSatisfy {$0.paths.count==3})
    }
    func testTradingPulseUsesRetainedAnimationAndStops() async {
        await MainActor.run {
            let dot=IndexPulseDot(frame:NSRect(x:0,y:0,width:4.3,height:4.3))
            dot.setPulsing(true)
            XCTAssertNotNil(dot.layer?.animation(forKey:"tradingPulse"))
            dot.setPulsing(true)
            XCTAssertEqual(dot.layer?.animationKeys()?.count,1)
            dot.setPulsing(false)
            XCTAssertNil(dot.layer?.animation(forKey:"tradingPulse"))
            XCTAssertEqual(dot.layer?.opacity,0.9)
        }
    }
    func testWorldMapUsesAvailableDesktopWidth() {
        XCTAssertEqual(MarketMapLayout.height(wide:false),150*0.9375)
        XCTAssertEqual(MarketMapLayout.height(wide:true),210*0.9375)
    }
    func testMapBreadthOmitsMissingAndNonFiniteChanges() {
        let breadth=MarketMapBreadth(changes:["1.2","-0.3","0","—","nan","inf",""])
        XCTAssertEqual(breadth.up,1); XCTAssertEqual(breadth.flat,1)
        XCTAssertEqual(breadth.down,1); XCTAssertEqual(breadth.total,3)
        XCTAssertEqual(MarketMapBreadth(changes:["—"]).total,0)
    }
    func testMapZoomAndPanStayWithinViewport() {
        let size=CGSize(width:320,height:140)
        XCTAssertEqual(WorldMapViewport.scale(0.1),1)
        XCTAssertEqual(WorldMapViewport.scale(10),4.5)
        XCTAssertEqual(WorldMapViewport.clamp(CGSize(width:400,height:-100),zoom:2,size:size),CGSize(width:160,height:-70))
        XCTAssertEqual(WorldMapViewport.clamp(CGSize(width:40,height:40),zoom:1,size:size),.zero)
    }
    func testWeatherArtworkThresholds() {
        XCTAssertEqual(WeatherGlyph.resource(for:3),"extreme_rain")
        XCTAssertEqual(WeatherGlyph.resource(for:9),"thunderstorms_rain")
        XCTAssertEqual(WeatherGlyph.resource(for:20),"overcast")
        XCTAssertEqual(WeatherGlyph.resource(for:21),"cloudy")
        XCTAssertEqual(WeatherGlyph.resource(for:28),"clear_day")
        XCTAssertEqual(WeatherGlyph.resource(for:36),"sun_hot")
    }
    func testDomesticHeadlineParser() {
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"zh_CN")
        formatter.timeZone=TimeZone(identifier:"Asia/Shanghai")
        formatter.dateFormat="MM月dd日 HH:mm"
        let now=Date(), stamp=formatter.string(from:now)
        let html="<span class=\"arc-title\"><a title=\"市场测试\" href=\"http://example.com/story\">市场测试</a><span>\(stamp)</span></span>"
        let items=DomesticNews.parseTHS(html,now:now)
        XCTAssertEqual(items.first?.title,"市场测试")
        XCTAssertEqual(items.first?.url.scheme,"https")
        XCTAssertEqual(items.first?.source,"同花顺")
        XCTAssertTrue(DomesticNews.parseTHS("invalid",now:now).isEmpty)
    }
}
