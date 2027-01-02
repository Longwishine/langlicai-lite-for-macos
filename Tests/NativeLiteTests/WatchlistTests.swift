import XCTest
import CoreGraphics
import AppKit
@testable import NativeLite

final class WatchlistTests:XCTestCase {
    func testPointerEventsSeparateClicksHoldsAndCancelledDrags() {
        var pointer=WatchPointerTracker()
        let start=CGPoint(x:20,y:30)
        pointer.down(at:start)
        XCTAssertEqual(pointer.up(at:start),.click)
        pointer.down(at:start)
        XCTAssertEqual(pointer.move(to:CGPoint(x:22,y:31)),.none)
        XCTAssertEqual(pointer.hold(at:CGPoint(x:22,y:31)),.begin)
        XCTAssertEqual(pointer.up(at:start),.finish)
        pointer.down(at:start)
        XCTAssertEqual(pointer.hold(at:start),.begin)
        XCTAssertEqual(pointer.move(to:CGPoint(x:120,y:130)),.move)
        XCTAssertEqual(pointer.cancel(),.cancel)
        XCTAssertEqual(pointer.up(at:start),.none)
        pointer.down(at:start)
        XCTAssertEqual(pointer.move(to:CGPoint(x:40,y:30)),.cancel)
        XCTAssertEqual(pointer.hold(at:start),.none)
        XCTAssertEqual(pointer.up(at:start),.none)
    }
    func testLongPressNeverOpensDetailOnRelease() {
        XCTAssertEqual(WatchPressPolicy.action(longPress:false),.detail)
        XCTAssertEqual(WatchPressPolicy.action(longPress:false,dragging:true),.none)
        XCTAssertEqual(WatchPressPolicy.action(longPress:false,recentLongPress:true),.none)
        XCTAssertEqual(WatchPressPolicy.action(longPress:true),.menu)
        XCTAssertEqual(WatchPressPolicy.action(longPress:true,distance:9),.menu)
        XCTAssertEqual(WatchPressPolicy.action(longPress:true,distance:10),.none)
        XCTAssertEqual(WatchPressPolicy.action(longPress:true,distance:150,changedSlot:true),.reorder)
        XCTAssertEqual(WatchPressPolicy.action(longPress:true,changedSlot:true,cancelled:true),.none)
    }
    @MainActor func testLocalScrollContainerMovesAndClampsAtDocumentEnd() throws {
        _ = NSApplication.shared
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:240,height:300),
                            styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        defer { window.close() }
        let scroll=NSScrollView(frame:NSRect(x:0,y:0,width:240,height:300))
        scroll.hasVerticalScroller=false
        window.contentView=scroll
        let document=NSView(frame:NSRect(x:0,y:0,width:240,height:1200))
        let probe=NSView(frame:document.bounds)
        document.addSubview(probe)
        scroll.documentView=document
        scroll.tile()
        let controller=WatchDragScroll()
        controller.probe=probe
        let clip=scroll.contentView
        clip.scroll(to:NSPoint(x:0,y:300))
        scroll.reflectScrolledClipView(clip)
        let before=clip.bounds
        let bottom=clip.isFlipped ? before.maxY-2 : before.minY+2
        let point=clip.convert(NSPoint(x:before.midX,y:bottom),to:nil)
        XCTAssertNotNil(controller.scroll(atWindowPoint:point))
        XCTAssertNotEqual(clip.bounds.origin,before.origin)
        let middle=clip.convert(NSPoint(x:clip.bounds.midX,y:clip.bounds.midY),to:nil)
        XCTAssertNil(controller.scroll(atWindowPoint:middle))
        for _ in 0..<200 {
            let b=clip.bounds
            let edge=clip.isFlipped ? b.maxY-2 : b.minY+2
            let p=clip.convert(NSPoint(x:b.midX,y:edge),to:nil)
            if controller.scroll(atWindowPoint:p)==nil { break }
        }
        let end=clip.bounds
        let endPoint=clip.convert(NSPoint(x:end.midX,y:clip.isFlipped ? end.maxY-2 : end.minY+2),to:nil)
        XCTAssertNil(controller.scroll(atWindowPoint:endPoint))
        controller.stop()
    }
    func testEdgeScrollSpeedAndBounds() {
        XCTAssertEqual(WatchDragScrollPolicy.step(y:250,height:500),0)
        XCTAssertEqual(WatchDragScrollPolicy.step(y:0,height:500),-9)
        XCTAssertEqual(WatchDragScrollPolicy.step(y:500,height:500),9)
        XCTAssertLessThan(WatchDragScrollPolicy.step(y:16,height:500),WatchDragScrollPolicy.step(y:48,height:500))
        XCTAssertGreaterThan(WatchDragScrollPolicy.step(y:484,height:500),WatchDragScrollPolicy.step(y:452,height:500))
        XCTAssertEqual(WatchDragScrollPolicy.step(y:-1,height:500),-9)
        XCTAssertEqual(WatchDragScrollPolicy.step(y:501,height:500),9)
        XCTAssertEqual(WatchDragScrollPolicy.step(y:.nan,height:500),0)
        XCTAssertEqual(WatchDragScrollPolicy.step(y:0,height:0),0)
    }
    func testScrolledPointerCanTargetAnOffscreenSlot() {
        let symbols=(0..<30).map { "S\($0)" }
        let frames=Dictionary(uniqueKeysWithValues:symbols.enumerated().map { index,symbol in
            (symbol,CGRect(x:0,y:CGFloat(index*60),width:200,height:60))
        })
        XCTAssertEqual(WatchlistOrdering.target(visible:symbols,frames:frames,source:"S1",
            translation:CGSize(width:0,height:1200),grid:false,fallback:"S1"),"S21")
        XCTAssertEqual(WatchlistOrdering.offset(for:"S1",visible:symbols,frames:frames,source:"S1",
            target:"S21",translation:CGSize(width:0,height:1200),grid:false),CGSize(width:0,height:1200))
    }
    func testDragHitTestingInSingleAndDoubleColumns() {
        let symbols=["A","B","C","D"]
        let grid=["A":CGRect(x:0,y:0,width:100,height:60),
                  "B":CGRect(x:110,y:0,width:100,height:60),
                  "C":CGRect(x:0,y:70,width:100,height:60),
                  "D":CGRect(x:110,y:70,width:100,height:60)]
        XCTAssertEqual(WatchlistOrdering.target(visible:symbols,frames:grid,source:"A",
            translation:CGSize(width:110,height:70),grid:true,fallback:"A"),"D")
        XCTAssertEqual(WatchlistOrdering.target(visible:symbols,frames:grid,source:"A",
            translation:CGSize(width:110,height:70),grid:false,fallback:"A"),"C")
        XCTAssertEqual(WatchlistOrdering.target(visible:symbols,frames:grid,source:"A",
            translation:CGSize(width:0,height:300),grid:true,fallback:"A"),"D")
        XCTAssertEqual(WatchlistOrdering.offset(for:"B",visible:symbols,frames:grid,source:"A",target:"D",
            translation:CGSize(width:110,height:70),grid:true),CGSize(width:-110,height:0))
        XCTAssertEqual(WatchlistOrdering.offset(for:"A",visible:symbols,frames:grid,source:"A",target:"D",
            translation:CGSize(width:110,height:70),grid:false),CGSize(width:0,height:70))
    }
    @MainActor func testFilteredReorderPersistsWithoutMovingHiddenSymbols() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let store=PortfolioStore(directory:directory)
        for symbol in ["TSLA","AMZN","NVDA","MSFT","AAPL"] { store.toggleWatch(symbol) }
        let visible=["AAPL","NVDA","TSLA"]
        store.reorderWatch(visible:WatchlistOrdering.moved(visible,from:"AAPL",to:"TSLA"))
        XCTAssertEqual(PortfolioStore(directory:directory).data.watchlist,["NVDA","MSFT","TSLA","AMZN","AAPL"])
    }
    func testFilteredReorderPreservesHiddenSlots() {
        let all=["A","B","C","D","E"]
        XCTAssertEqual(WatchlistOrdering.apply(all,visible:["E","A","C"]),["E","B","A","D","C"])
        XCTAssertEqual(WatchlistOrdering.apply(all,visible:["A","A"]),all)
        XCTAssertEqual(WatchlistOrdering.apply(all,visible:["A","X"]),all)
        XCTAssertEqual(WatchlistOrdering.moved(["A","C","E"],from:"A",to:"E"),["C","E","A"])
    }
    func testLegacyPortfolioDecoding() throws {
        let data=Data(#"{"entries":[],"watchlist":["AAPL"],"quotes":{},"bookmarks":[],"samples":[]}"#.utf8)
        let saved=try JSONDecoder().decode(SavedPortfolio.self,from:data)
        XCTAssertEqual(saved.watchlist,["AAPL"])
        XCTAssertNil(saved.watchRecords)
        XCTAssertNil(saved.regularOnlyWatchlist)
    }
}
