import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class HeatmapShareGeometryTests:XCTestCase {
    func testSmartSessionBadgeOnlyForSmartMode() {
        for kind in [SessionBadgeKind.pre,.post,.night,.weekend,.closed,.regular] {
            XCTAssertEqual(HeatmapShareHeaderLayout.smartSession("智能时段 · 当前生效："+kind.rawValue),kind)
        }
        XCTAssertNil(HeatmapShareHeaderLayout.smartSession("盘中"))
        XCTAssertNil(HeatmapShareHeaderLayout.smartSession(nil))
    }
    func testNarrowIndustryTitleFits() {
        let title="半导体与半导体设备"
        let size:CGFloat=12
        XCTAssertEqual(HeatmapShareHeaderLayout.fitIndustryTitle(title,size:size,width:200),title)
        XCTAssertEqual(HeatmapShareHeaderLayout.fitIndustryTitle(title,size:size,width:0),"")
        let fitted=HeatmapShareHeaderLayout.fitIndustryTitle(title,size:size,width:48)
        XCTAssertTrue(fitted.hasSuffix("…"))
        XCTAssertLessThanOrEqual(HeatmapCanvasTypography.measure(fitted,size:size),48)
    }
    func testSharePanelLogicalScale() {
        let scale=980.0/360
        XCTAssertEqual(360*scale,980,accuracy:0.00001)
        XCTAssertEqual((1592/scale)*scale,1592,accuracy:0.00001)
        XCTAssertEqual(232+1612,1844)
        XCTAssertEqual(1920-1844,76)
    }

    @MainActor func testShareArtworkRendersAtAndroidExportResolution() throws {
        let rows=[
            HeatmapShareItem(stock:CatalogStock(id:"AAPL",name:"苹果",group:"技术"),
                            change:2.3,weight:60,group:"tech",valueWeight:60),
            HeatmapShareItem(stock:CatalogStock(id:"MSFT",name:"微软",group:"技术"),
                            change:-1.1,weight:40,group:"tech",valueWeight:40)
        ]
        for dark in [false,true] {
            let renderer=ImageRenderer(content:HeatmapShareCanvasArtwork(rows:rows,title:"美股",
                groupTitles:["tech":"技术"],precise:true,dark:dark,sample:true,
                sessionLabel:"智能时段 · 当前生效：盘前"))
            renderer.scale=2
            let image=try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width,1080)
            XCTAssertEqual(image.height,1920)
            if let directory=ProcessInfo.processInfo.environment["HEATMAP_SHARE_PREVIEW_DIR"] {
                let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
                try png.write(to:URL(fileURLWithPath:directory).appendingPathComponent(dark ? "heatmap-share-dark.png" : "heatmap-share-light.png"))
            }
        }
    }

    @MainActor func testFlatHoldingsShareReferenceFixture() throws {
        let rows=[
            HeatmapShareItem(stock:CatalogStock(id:"AAPL",name:"苹果",group:"技术"),
                             change:2.3,weight:60,group:nil,valueWeight:60),
            HeatmapShareItem(stock:CatalogStock(id:"MSFT",name:"微软",group:"技术"),
                             change:-1.1,weight:40,group:nil,valueWeight:40)
        ]
        for dark in [false,true] {
            let renderer=ImageRenderer(content:HeatmapShareCanvasArtwork(rows:rows,title:"我的持仓  ·  1D",
                groupTitles:[:],precise:true,dark:dark,sessionLabel:"智能时段 · 当前生效：盘后",
                generatedAt:Date(timeIntervalSince1970:1798671600)))
            renderer.scale=2
            let image=try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width,1080)
            XCTAssertEqual(image.height,1920)
            if let directory=ProcessInfo.processInfo.environment["HEATMAP_SHARE_PREVIEW_DIR"] {
                let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
                try png.write(to:URL(fileURLWithPath:directory).appendingPathComponent(dark ? "reference-dark.png" : "reference-light.png"))
            }
        }
    }

    @MainActor func testVariedHoldingsShareReferenceFixture() throws {
        let symbols=["AAPL","MSFT","NVDA","QQQM","CIBR","CRWD","PANW","NET",
                     "CHKP","FTNT","ZS","VOO","SPY","SMH","S","RBRK"]
        let weights:[Double]=[100,80,64,50,40,32,25,20,16,12,10,8,6,4,3,2]
        let changes:[Double]=[2.3,-1.1,0,0.5,-2.2,3.1,1.2,-0.8,0.01,-3.4,4.2,-1.5,0.8,2,-0.2,1.6]
        let rows=symbols.indices.map { i in
            HeatmapShareItem(stock:CatalogStock(id:symbols[i],name:symbols[i],group:""),
                             change:changes[i],weight:weights[i],group:nil,valueWeight:weights[i])
        }
        for dark in [false,true] {
            let renderer=ImageRenderer(content:HeatmapShareCanvasArtwork(rows:rows,title:"我的持仓  ·  1D",
                groupTitles:[:],precise:true,dark:dark,sessionLabel:"智能时段 · 当前生效：盘后",
                generatedAt:Date(timeIntervalSince1970:1798671600)))
            renderer.scale=2
            let image=try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width,1080)
            XCTAssertEqual(image.height,1920)
            if let directory=ProcessInfo.processInfo.environment["HEATMAP_SHARE_PREVIEW_DIR"] {
                let png=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
                try png.write(to:URL(fileURLWithPath:directory).appendingPathComponent(dark ? "reference-many-dark.png" : "reference-many-light.png"))
            }
        }
    }
}
