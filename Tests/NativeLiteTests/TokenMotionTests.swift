import XCTest
import AppKit
import CryptoKit
@testable import NativeLite

final class TokenMotionTests:XCTestCase {
    func testAndroidRenderedTokenBadgesCoverEveryPool() throws {
        for symbol in Set(TokenCatalog.us+TokenCatalog.cn+TokenCatalog.hk) {
            let url=try XCTUnwrap(TokenArtworkCatalog.url(for:symbol),symbol)
            let digest=SHA256.hash(data:try Data(contentsOf:url)).map {String(format:"%02x",$0)}.joined()
            XCTAssertEqual(digest,url.deletingPathExtension().lastPathComponent,symbol)
        }
    }
    @MainActor func testMarqueeRetainsLayersAcrossResize() async throws {
        let view=TokenMarqueeView()
        let window=NSWindow(contentRect:CGRect(x:0,y:0,width:400,height:300),
                            styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.contentView=view
        view.frame=CGRect(x:0,y:0,width:400,height:260)
        view.configure(rows:Array(repeating:["AAPL","MSFT","NVDA","GOOG"],count:4),running:false) {_ in}
        view.layout()
        let strips=try XCTUnwrap(view.layer?.sublayers).compactMap {$0.sublayers?.first}
        XCTAssertEqual(strips.count,4)
        let initial=try XCTUnwrap(strips.first?.sublayers)
        XCTAssertFalse(initial.isEmpty)
        view.setFrameSize(CGSize(width:1000,height:260)); view.layout()
        let grown=try XCTUnwrap(view.layer?.sublayers).compactMap {$0.sublayers?.first}
        XCTAssertEqual(grown.map(ObjectIdentifier.init),strips.map(ObjectIdentifier.init))
        let expanded=try XCTUnwrap(grown.first?.sublayers)
        XCTAssertEqual(expanded.count,TokenMotion.visibleColumns+4)
        XCTAssertEqual(expanded.map(ObjectIdentifier.init),initial.map(ObjectIdentifier.init))
        XCTAssertEqual(expanded[1].frame.minX-expanded[0].frame.minX,TokenMotion.naturalSlot,accuracy:0.001)
        view.setFrameSize(CGSize(width:350,height:260)); view.layout()
        XCTAssertEqual(strips.first?.sublayers?.count,expanded.count)
        view.viewWillStartLiveResize()
        let start=ProcessInfo.processInfo.systemUptime
        for n in 0..<240 {
            view.setFrameSize(CGSize(width:350+CGFloat(n%120)*5,height:260))
            view.layout()
        }
        let elapsed=ProcessInfo.processInfo.systemUptime-start
        view.viewDidEndLiveResize()
        XCTAssertEqual(strips.first?.sublayers?.count,expanded.count)
        print(String(format:"TOKEN live resize 240 layouts: %.2f ms",elapsed*1000))
        view.stop(); window.close()
    }
    func testTokenPoolAlwaysHasFourLanes() {
        XCTAssertEqual(TokenMotion.lanes([]).count,4)
        for width:CGFloat in [320,341,720,1100,1920] {
            let viewport=min(width,TokenMotion.marqueeWidth)
            XCTAssertEqual((viewport-2*TokenMotion.edgeWidth)/TokenMotion.marqueeSlot(width:viewport),4,accuracy:0.001)
        }
        XCTAssertEqual(TokenMotion.lanes(["A","B","C","D","E","F"]),
                       [["A","E"],["B","F"],["C"],["D"]])
    }
    func testAndroidMarqueeCadenceAndDirection() {
        let forward=TokenMotion.segment(elapsed:2.5,reverse:false,count:4)
        XCTAssertEqual(forward.index,0)
        XCTAssertEqual(forward.offset,37,accuracy:0.0001)
        let reverse=TokenMotion.segment(elapsed:2.5,reverse:true,count:4)
        XCTAssertEqual(reverse.index,3)
        XCTAssertEqual(reverse.offset,37,accuracy:0.0001)
        let next=TokenMotion.segment(elapsed:5,reverse:false,count:4)
        XCTAssertEqual(next.index,1); XCTAssertEqual(next.offset,0,accuracy:0.0001)
        let wrap=TokenMotion.segment(elapsed:20,reverse:true,count:4)
        XCTAssertEqual(wrap.index,3); XCTAssertEqual(wrap.offset,74,accuracy:0.0001)
        XCTAssertEqual(reverse.duration,2.5,accuracy:0.0001)
        XCTAssertEqual(TokenMotion.segment(elapsed:1,reverse:true,count:0).index,0)
    }
}
