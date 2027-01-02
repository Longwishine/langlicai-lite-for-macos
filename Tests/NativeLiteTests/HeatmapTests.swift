import XCTest
import SwiftUI
@testable import NativeLite

final class HeatmapTests:XCTestCase {
    func testAndroidTilePaletteAndCalibratedDisplay() {
        func color(_ hex:UInt32) -> Color {
            Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
        }
        let values:[Double?]=[-4,-3,-2,-1,0,1,2,3,4,nil]
        let dark:[UInt32]=[0xc73d3a,0xa83e3b,0x863e3c,0x5f3b3c,0x44484e,0x2f5b47,0x257350,0x1d8a59,0x159f62,0x33363b]
        let light:[UInt32]=[0xc93b35,0xb54742,0x9b5652,0x816260,0x7a828e,0x4d7e67,0x2e8a61,0x1e9962,0x14a867,0x8f96a2]
        for i in values.indices {
            XCTAssertEqual(HeatmapPalette.color(values[i],dark:true),color(dark[i]))
            XCTAssertEqual(HeatmapPalette.color(values[i],dark:false),color(light[i]))
            XCTAssertEqual(HeatmapPalette.displayColor(values[i],dark:false),color(light[i]))
        }
        XCTAssertEqual(HeatmapPalette.displayColor(1,dark:true),color(0x37634d))
        XCTAssertEqual(HeatmapPalette.displayColor(nil,dark:true),color(0x3b3e41))
    }
    func testFullscreenStageUsesAvailableWindowHeightEvenWhenSmall() {
        XCTAssertEqual(HeatmapPageViewport.stageHeight(available:720,full:true,hasRoute:false),720)
        XCTAssertEqual(HeatmapPageViewport.stageHeight(available:180,full:true,hasRoute:true),180)
        XCTAssertEqual(HeatmapPageViewport.stageHeight(available:0,full:true,hasRoute:false),0)
        XCTAssertEqual(HeatmapPageViewport.stageHeight(available:720,full:false,hasRoute:false),529.5)
        XCTAssertEqual(HeatmapPageViewport.stageHeight(available:720,full:false,hasRoute:true),506.5)
    }
    func testIncrementalTrackpadPinchAndAnchor() {
        let size=CGSize(width:800,height:500)
        let first=CGPoint(x:200,y:100), second=CGPoint(x:400,y:250)
        let z1=HeatmapPageViewport.pinchZoom(1,delta:0.5)
        let p1=HeatmapPageViewport.zoomPan(.zero,from:1,to:z1,at:first,size:size)
        let z2=HeatmapPageViewport.pinchZoom(z1,delta:0.2)
        let p2=HeatmapPageViewport.zoomPan(p1,from:z1,to:z2,at:second,size:size)
        XCTAssertEqual(z2,1.8,accuracy:0.0001)
        XCTAssertEqual((second.x-p2.width)/z2,(second.x-p1.width)/z1,accuracy:0.0001)
        XCTAssertEqual((second.y-p2.height)/z2,(second.y-p1.height)/z1,accuracy:0.0001)
        XCTAssertEqual(HeatmapPageViewport.pinchZoom(1,delta:-0.5),1)
        XCTAssertEqual(HeatmapPageViewport.pinchZoom(9,delta:1),10)
        XCTAssertEqual(HeatmapPageViewport.pinchZoom(2,delta:.nan),2)
    }
    func testZoomPreservesPointerAndResizePreservesViewportFraction() {
        let size=CGSize(width:1000,height:600), point=CGPoint(x:400,y:250)
        let pan=HeatmapPageViewport.zoomPan(.zero,from:1,to:2,at:point,size:size)
        XCTAssertEqual(pan,CGSize(width:-400,height:-250))
        XCTAssertEqual((point.x-pan.width)/2,point.x,accuracy:0.0001)
        XCTAssertEqual((point.y-pan.height)/2,point.y,accuracy:0.0001)
        let resized=HeatmapPageViewport.resized(pan,from:size,to:CGSize(width:500,height:900),scale:2)
        XCTAssertEqual(resized,CGSize(width:-200,height:-375))
        XCTAssertEqual(HeatmapPageViewport.bounded(CGSize(width:20,height:-2000),size:size,scale:2),
                       CGSize(width:0,height:-600))
        XCTAssertEqual(HeatmapPageViewport.zoomPan(pan,from:2,to:1,at:point,size:size),.zero)
        XCTAssertEqual(HeatmapPageViewport.resized(pan,from:.zero,to:size,scale:2),.zero)
    }
    func testFullscreenResizeRoundTripKeepsZoomedRegion() {
        let normal=CGSize(width:720,height:400), full=CGSize(width:1200,height:800)
        let pan=CGSize(width:-300,height:-160)
        let expanded=HeatmapPageViewport.resized(pan,from:normal,to:full,scale:2.5)
        XCTAssertEqual(expanded.width,-500,accuracy:0.0001)
        XCTAssertEqual(expanded.height,-320,accuracy:0.0001)
        let restored=HeatmapPageViewport.resized(expanded,from:full,to:normal,scale:2.5)
        XCTAssertEqual(restored.width,pan.width,accuracy:0.0001)
        XCTAssertEqual(restored.height,pan.height,accuracy:0.0001)
    }
    func testRegularRefreshPreservesNewerSmartMarkAndUpdatesFundamentals() {
        let time=Date(timeIntervalSince1970:1000)
        let regular=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:99,
                          sourceTime:time,fetchedAt:time,capitalization:200)
        var extended=regular
        extended.price=105; extended.sourceTime=time.addingTimeInterval(60); extended.vendor="BOATS"
        var newer=regular
        newer.capitalization=220
        let merged=HeatmapQuoteMerge.regular(["AAPL":newer],into:["AAPL":extended],smart:true)
        XCTAssertEqual(merged["AAPL"]?.price,105)
        XCTAssertEqual(merged["AAPL"]?.sourceTime,extended.sourceTime)
        XCTAssertEqual(merged["AAPL"]?.capitalization,220)
        XCTAssertEqual(merged["AAPL"]?.vendor,"BOATS")
        XCTAssertEqual(HeatmapQuoteMerge.regular(["AAPL":newer],into:["AAPL":extended],smart:false)["AAPL"]?.price,105)
        XCTAssertEqual(HeatmapQuoteMerge.regular(["AAPL":newer],into:[:],smart:false)["AAPL"]?.price,100)
    }
    func testViewportKeepsScreenSpaceGuttersWhenZooming() {
        let tile=CGRect(x:10,y:20,width:80,height:40)
        let screen=HeatmapViewport.screenRect(tile,zoom:3,pan:CGSize(width:-15,height:-35))
        XCTAssertEqual(screen,CGRect(x:15,y:25,width:240,height:120))
        let inset=HeatmapViewport.inset(screen)
        XCTAssertEqual(inset.minX-screen.minX,0.55*HeatmapTileStack.pointsPerDP,accuracy:0.0001)
        XCTAssertEqual(screen.maxY-inset.maxY,0.55*HeatmapTileStack.pointsPerDP,accuracy:0.0001)
        let small=CGRect(x:0,y:0,width:2,height:3)
        XCTAssertEqual(HeatmapViewport.inset(small).width,1.68,accuracy:0.0001)
    }
    func testTreemapFillsBoundsAtPhoneAndDesktopSizes() {
        let items=(1...30).map { (CatalogStock(id:"S\($0)",name:"S\($0)",group:"G"),Double(31-$0)) }
        for bounds in [CGRect(x:0,y:0,width:320,height:650),CGRect(x:0,y:0,width:1100,height:420)] {
            let tiles=tileLayout(items,in:bounds)
            XCTAssertEqual(tiles.count,items.count)
            let area=tiles.reduce(CGFloat.zero) {$0+$1.rect.width*$1.rect.height}
            XCTAssertEqual(area,bounds.width*bounds.height,accuracy:0.01)
            for (i,tile) in tiles.enumerated() {
                XCTAssertTrue(bounds.insetBy(dx:-0.001,dy:-0.001).contains(tile.rect))
                for other in tiles.dropFirst(i+1) {
                    let overlap=tile.rect.intersection(other.rect)
                    XCTAssertTrue(overlap.isNull || overlap.width*overlap.height<0.001)
                }
            }
        }
    }
    func testHistoryAnchorsExcludeQuoteDayAndRespectExchangeCalendar() throws {
        let cal=ExchangeCalendar.calendar(.usd)
        let days=["2025-12-31","2026-01-02","2026-01-05","2026-01-06","2026-01-07",
                  "2026-01-08","2026-01-09","2026-01-12","2026-01-13","2026-01-14",
                  "2026-01-15","2026-01-16","2026-01-20"]
        let bars=days.enumerated().map { i,day in
            let date=cal.date(from:DateComponents(year:Int(day.prefix(4)),month:Int(day.dropFirst(5).prefix(2)),day:Int(day.suffix(2))))!
            return TrendBar(date:date,open:Double(i+1),high:Double(i+1),low:Double(i+1),close:Double(i+1))
        }
        let source=try XCTUnwrap(cal.date(from:DateComponents(year:2026,month:1,day:20,hour:15)))
        XCTAssertEqual(HeatmapHistory.anchor(bars,source:source,currency:.usd,period:"5D")?.close,8)
        XCTAssertEqual(HeatmapHistory.anchor(bars,source:source,currency:.usd,period:"10D")?.close,3)
        XCTAssertEqual(HeatmapHistory.anchor(bars,source:source,currency:.usd,period:"本周")?.close,12)
        XCTAssertEqual(HeatmapHistory.anchor(bars,source:source,currency:.usd,period:"本月")?.close,1)
        XCTAssertEqual(HeatmapHistory.anchor(bars,source:source,currency:.usd,period:"年初至今")?.close,1)
        XCTAssertNil(HeatmapHistory.anchor(Array(bars.prefix(3)),source:source,currency:.usd,period:"10D"))
    }
    private func ny(_ text:String) -> Date {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"America/New_York")
        f.dateFormat="yyyy-MM-dd HH:mm:ss"
        return f.date(from:text)!
    }
    func testHierarchy() {
        XCTAssertEqual(HeatmapHierarchy.path(to:"45"),["45"])
        XCTAssertEqual(HeatmapHierarchy.path(to:"4530"),["45","4530"])
        XCTAssertEqual(HeatmapHierarchy.path(to:"45301020"),["45","4530","45301020"])
        XCTAssertTrue(HeatmapHierarchy.path(to:"").isEmpty)
        let nvda=CatalogStock.us.first {$0.id=="NVDA"}
        XCTAssertEqual(nvda?.parentCode,"45")
        XCTAssertEqual(nvda?.groupCode,"4530")
        XCTAssertEqual(nvda?.leafCode,"45301020")
    }
    func testBatchSessionValidation() {
        let now=ny("2026-12-30 19:00:00"), stamp=ny("2026-12-30 18:59:00")
        let q=Quote(symbol:"AAPL",name:"苹果",price:100,previousClose:99,
                    sourceTime:ny("2026-12-30 16:00:00"),fetchedAt:now)
        let rows:[String:[Any]]=[
            "AAPL":["AAPL","NASDAQ",100,0,0,102,stamp.timeIntervalSince1970],
            "BAD":["BAD","NYSE",1,0,0,2,now.addingTimeInterval(5).timeIntervalSince1970],
            "OTHER":["OTHER","NYSE",1,0,0,2,stamp.timeIntervalSince1970]
        ]
        let marks=HeatmapBatchQuotes.parse(rows,regular:["AAPL":q,"BAD":q],phase:.post,now:now)
        XCTAssertEqual(marks.count,1)
        XCTAssertEqual(marks["AAPL"]?.quote.price,102)
        XCTAssertEqual(marks["AAPL"]?.quote.previousClose,100)
        XCTAssertEqual(marks["AAPL"]?.source,"TradingView")
        XCTAssertTrue(HeatmapBatchQuotes.parse(rows,regular:["AAPL":q],phase:.pre,now:now).isEmpty)
    }
    func testBookParsingAndIdentity() throws {
        let now=ny("2026-12-30 17:00:00")
        var f=Array(repeating:"",count:81)
        f[1]="苹果"; f[2]="AAPL"; f[3]="101"; f[4]="100"; f[5]="100.5"
        f[9]="100.9"; f[10]="12"; f[19]="101.1"; f[20]="15"
        f[30]="2026-12-30 16:00:00"; f[33]="102"; f[34]="99"; f[36]="200"
        let raw="v_usAAPL=\""+f.joined(separator:"~")+"\";"
        let data=try XCTUnwrap(HeatmapFundamentals.parse(raw,symbol:"AAPL",code:"usAAPL",now:now))
        XCTAssertEqual(data.open,Decimal(string:"100.5"))
        XCTAssertEqual(data.bids.first?.volume,12)
        XCTAssertEqual(data.asks.first?.price,Decimal(string:"101.1"))
        XCTAssertEqual(data.volume,200)
        XCTAssertNil(HeatmapFundamentals.parse(raw,symbol:"MSFT",code:"usAAPL",now:now))
    }
}
