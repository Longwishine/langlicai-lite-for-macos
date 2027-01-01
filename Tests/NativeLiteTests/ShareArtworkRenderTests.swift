import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class ShareArtworkRenderTests:XCTestCase {
    @MainActor func testUnknownMiniCoinKeepsDarkTickerOnPorcelain() throws {
        let renderer=ImageRenderer(content:ShareMiniCoin(symbol:"ZZZUNKNOWN",diameter:40,dark:true))
        renderer.scale=2
        let bitmap=NSBitmapImageRep(cgImage:try XCTUnwrap(renderer.cgImage))
        var darkPixels=0
        for y in 28..<52 {
            for x in 23..<57 {
                if let color=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB),
                   color.alphaComponent>0.8, max(color.redComponent,color.greenComponent,color.blueComponent)<0.35 {
                    darkPixels+=1
                }
            }
        }
        XCTAssertGreaterThan(darkPixels,20)
    }
    @MainActor func testShareArtworkRendersAtExportSize() throws {
        let item=NewsItem(id:"test",title:"英伟达发布季度业绩。市场关注数据中心业务增长。",source:"Reuters",
                          url:URL(string:"https://example.com/story")!,date:Date(timeIntervalSince1970:1700000000),symbol:"NVDA")
        let score=WeatherScore(temperature:24,count:5,average:0.75)
        let market=MarketIndex(id:"s_usINX",name:"标普500",region:"美国",value:"6000",change:"1.25",status:"交易中")
        func render<V:View>(_ view:V,_ name:String) throws -> NSBitmapImageRep {
            let renderer=ImageRenderer(content:view)
            renderer.scale=2
            let image=try XCTUnwrap(renderer.nsImage)
            let data=try XCTUnwrap(image.tiffRepresentation)
            let rep=try XCTUnwrap(NSBitmapImageRep(data:data))
            XCTAssertGreaterThan(rep.pixelsWide,0)
            if let dir=ProcessInfo.processInfo.environment["SHARE_ART_PREVIEW"] {
                let png=try XCTUnwrap(rep.representation(using:.png,properties:[:]))
                try png.write(to:URL(fileURLWithPath:dir).appendingPathComponent(name+".png"))
            }
            return rep
        }
        let picks=["AAPL","MSFT","NVDA","AMZN","GOOGL","META","TSLA","AMD"].enumerated().map { i,s in
            WatchArtworkRow(symbol:s,name:s,value:String(format:"%+.2f%%",Double(4-i)),price:"$100.00",positive:i<5,held:i<2)
        }
        for dark in [false,true] {
            let suffix=dark ? "-dark" : "-light"
            let watch=try render(WatchlistArtwork(rows:picks,sinceAdded:false,filter:"全部",dark:dark,sample:false),"watchlist"+suffix)
            XCTAssertEqual(watch.pixelsWide,1080)
            XCTAssertEqual(CGFloat(watch.pixelsHigh),WatchlistArtwork(rows:picks,sinceAdded:false,filter:"全部",dark:dark,sample:false).estimatedHeight*2)
            let ret=try render(ReturnArtwork(title:"英伟达",rate:"+12.34%",symbol:"NVDA",amount:"+$123.45",
                                             cost:"$100",price:"$112.34",dark:dark),"return"+suffix)
            XCTAssertEqual(ret.pixelsWide,1080); XCTAssertEqual(ret.pixelsHigh,1920)
            let weather=try render(WeatherArtwork(title:"市场天气",score:score,holdings:false,positive:4,worst:-1,dispersion:0.5,dark:dark),"weather"+suffix)
            XCTAssertEqual(weather.pixelsWide,1080); XCTAssertEqual(weather.pixelsHigh,1920)
            _=try render(NewsArtwork(item:item,dark:dark,related:["NVDA"]),"news"+suffix)
            _=try render(MarketIndicesArtwork(items:[market],dark:dark),"market"+suffix)
            let realized=try render(RealizedArtwork(title:"已实现收益",currency:.usd,net:120,gain:150,loss:-30,
                wins:3,losses:1,showAmounts:true,dark:dark,top:[RealizedShareRow(symbol:"AAPL",pnl:120,currency:.usd)]),"realized"+suffix)
            XCTAssertEqual(realized.pixelsWide,1080); XCTAssertEqual(realized.pixelsHigh,1920)
            let sale=Sale(id:UUID(),symbol:"AAPL",name:"Apple",currency:.usd,date:Date(),shares:2,pnl:20,releasedCost:200,proceeds:220,price:110)
            _=try render(RealizedArtwork(title:"Apple · AAPL",currency:.usd,net:20,gain:100,loss:110,wins:0,losses:0,
                showAmounts:true,dark:dark,settlement:sale),"settlement"+suffix)
        }
    }
}
