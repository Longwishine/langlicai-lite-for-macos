import XCTest
import SwiftUI
import AppKit
@testable import NativeLite

final class WeatherArtworkTests:XCTestCase {
    func testAndroidScopeAndGeometry() {
        XCTAssertEqual(WeatherArtworkLayout.scope(title:"市场天气",holdings:false,globalRealtime:false),"交易中")
        XCTAssertEqual(WeatherArtworkLayout.scope(title:"全球天气",holdings:false,globalRealtime:false),"最近交易日")
        XCTAssertEqual(WeatherArtworkLayout.scope(title:"全球天气",holdings:false,globalRealtime:true),"交易中")
        XCTAssertNil(WeatherArtworkLayout.scope(title:"持仓天气",holdings:true,globalRealtime:true))
        XCTAssertEqual(WeatherArtworkLayout.metadata(scope:"交易中",holdings:false,count:12),"交易中 · 等权 · 12 个样本")
        XCTAssertEqual(WeatherArtworkLayout.metadata(scope:nil,holdings:true,count:3),"市值加权 · 3 个持仓")
        XCTAssertEqual(WeatherArtworkLayout.orbCenter,CGPoint(x:540,y:660))
        XCTAssertEqual(WeatherArtworkLayout.orbRadius,330)
        XCTAssertEqual(WeatherArtworkLayout.iconSize,340)
    }
    @MainActor func testScopeChangesExportAndKeepsPortraitSize() throws {
        let date=Date(timeIntervalSince1970:1_798_671_600)
        let score=WeatherScore(temperature:24,count:5,average:0.75)
        func image(_ scope:String) throws -> (CGImage,Data) {
            let view=WeatherArtwork(title:"全球天气",score:score,holdings:false,positive:4,worst:-1,
                                    dispersion:0.5,dark:true,scopeLabel:scope,generatedAt:date)
            let renderer=ImageRenderer(content:view)
            renderer.scale=2
            let image=try XCTUnwrap(renderer.cgImage)
            let bytes=try XCTUnwrap(NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]))
            return (image,bytes)
        }
        let live=try image("交易中"), recent=try image("最近交易日")
        XCTAssertEqual(live.0.width,1080)
        XCTAssertEqual(live.0.height,1920)
        XCTAssertNotEqual(live.1,recent.1)
    }
}
