import XCTest
import AppKit
import QuartzCore
@testable import NativeLite

private final class TestSystemGlass:NSView {
    @objc dynamic var cornerRadius:CGFloat=0
    @objc dynamic var effectIsInteractive=true
    @objc dynamic var contentView:NSView?
}

final class DockNavigationLayoutTests:XCTestCase {
    func testSystemGlassConfigurationAndUnavailableClass() async {
        await MainActor.run {
            XCTAssertNil(DockMaterialSurface.makeSystemGlass(viewType:nil))
            XCTAssertNil(DockMaterialSurface.makeSystemGlass(viewType:NSView.self))
            let glass=DockMaterialSurface.makeSystemGlass(viewType:TestSystemGlass.self) as? TestSystemGlass
            XCTAssertNotNil(glass)
            XCTAssertEqual(glass?.cornerRadius,29)
            XCTAssertEqual(glass?.effectIsInteractive,false)
            if let glass {
                let content=NSView()
                DockMaterialSurface.embed(content,in:glass)
                XCTAssertTrue(glass.contentView === content)
            }
            if #unavailable(macOS 26.0) {
                XCTAssertTrue(DockMaterialSurface.make() is NSVisualEffectView)
            }
        }
    }
    func testLensFollowsSelectedSlotAtEveryWindowWidth() {
        for width:CGFloat in [320,341,560,720] {
            let slot=DockNavigationLayout.slot(width:width,count:LitePage.allCases.count)
            for page in LitePage.allCases {
                let x=DockNavigationLayout.center(index:page.rawValue,width:width,count:LitePage.allCases.count)
                XCTAssertEqual(x,slot*(CGFloat(page.rawValue)+0.5),accuracy:0.001)
                XCTAssertGreaterThan(x,0)
                XCTAssertLessThan(x,width)
            }
            XCTAssertLessThanOrEqual(DockNavigationLayout.lensWidth(slot:slot),slot)
        }
    }
    func testSmallWidthsRemainFinite() {
        XCTAssertEqual(DockNavigationLayout.slot(width:0,count:0),1)
        XCTAssertEqual(DockNavigationLayout.lensWidth(slot:1),1)
    }
    func testAndroidDockDimensions() {
        XCTAssertEqual(DockNavigationLayout.maxWidth,525,accuracy:0.001)
        XCTAssertEqual(DockNavigationLayout.height,58.125,accuracy:0.001)
        XCTAssertEqual(DockNavigationLayout.lensHeight,50.625,accuracy:0.001)
        let slot=DockNavigationLayout.slot(width:525,count:6)
        XCTAssertEqual(slot,87.5,accuracy:0.001)
        XCTAssertEqual(DockNavigationLayout.lensWidth(slot:slot),80,accuracy:0.001)
        XCTAssertEqual(DockNavigationLayout.index(at:87.5,width:525,count:6),1)
    }
    func testPointerClampsAndSelectsEveryTab() {
        let count=LitePage.allCases.count
        for width:CGFloat in [320,341,720,1100] {
            XCTAssertEqual(DockNavigationLayout.index(at:-100,width:width,count:count),0)
            XCTAssertEqual(DockNavigationLayout.index(at:width+100,width:width,count:count),count-1)
            for index in 0..<count {
                let center=DockNavigationLayout.center(index:index,width:width,count:count)
                XCTAssertEqual(DockNavigationLayout.index(at:center,width:width,count:count),index)
            }
            XCTAssertEqual(DockNavigationLayout.clampedX(-100,width:width,count:count),
                           DockNavigationLayout.center(index:0,width:width,count:count))
        }
    }
    func testRetainedGlassTrackingAndResize() async {
        await MainActor.run {
            let glass=DockGlassView(frame:NSRect(x:0,y:0,width:341,height:58))
            glass.configure(page:0,dark:true,transparent:false,reduced:true,resizing:false)
            glass.layout()
            XCTAssertEqual(glass.subviews.filter { $0 is NSVisualEffectView }.count,1)
            XCTAssertNotNil(glass.layer?.shadowPath)
            let material=glass.subviews.compactMap { $0 as? NSVisualEffectView }.first
            glass.configure(page:0,dark:true,transparent:false,reduced:true,resizing:true)
            XCTAssertEqual(material?.isHidden,true)
            XCTAssertEqual(glass.layer?.shadowOpacity,0)
            glass.setFrameSize(NSSize(width:720,height:58))
            glass.layout()
            glass.configure(page:0,dark:false,transparent:false,reduced:true,resizing:false)
            XCTAssertEqual(material?.isHidden,false)
            let start=ProcessInfo.processInfo.systemUptime
            for i in 0..<10_000 {
                glass.track(x:CGFloat(i % 720),velocity:400)
            }
            let elapsed=ProcessInfo.processInfo.systemUptime-start
            glass.finish(page:3)
            print("Dock retained layer tracking: 10000 updates in \(elapsed) seconds")
            XCTAssertTrue(elapsed.isFinite)
        }
    }
    func testInteractionLightIsRetainedAndRespectsAccessibility() async {
        await MainActor.run {
            let glass=DockGlassView(frame:NSRect(x:0,y:0,width:400,height:58))
            glass.configure(page:0,dark:true,transparent:false,reduced:false,resizing:false)
            glass.layout()
            let light=glass.glint
            XCTAssertEqual(light.type,.radial)
            glass.beginPress(at:CGPoint(x:35,y:29))
            XCTAssertEqual(light.opacity,1)
            glass.track(x:110,velocity:400,point:CGPoint(x:110,y:34))
            XCTAssertTrue(light === glass.glint)
            glass.finish(page:1)
            XCTAssertEqual(light.opacity,0)
            glass.configure(page:1,dark:true,transparent:false,reduced:true,resizing:false)
            glass.beginPress(at:CGPoint(x:110,y:29))
            XCTAssertEqual(light.opacity,0)
            glass.configure(page:1,dark:true,transparent:true,reduced:false,resizing:false)
            glass.beginPress(at:CGPoint(x:110,y:29))
            XCTAssertEqual(light.opacity,0)
        }
    }
    func testMotionAndResizeChangesStopActiveAnimations() async {
        await MainActor.run {
            let glass=DockGlassView(frame:NSRect(x:0,y:0,width:400,height:58))
            glass.configure(page:0,dark:true,transparent:false,reduced:false,resizing:false)
            glass.layout()
            let lens=glass.subviews.last?.layer?.sublayers?.first
            XCTAssertNotNil(lens)
            glass.configure(page:1,dark:true,transparent:false,reduced:false,resizing:false)
            XCTAssertNotNil(lens?.animation(forKey:"position"))
            glass.configure(page:1,dark:true,transparent:false,reduced:true,resizing:false)
            XCTAssertNil(lens?.animation(forKey:"position"))
            XCTAssertNil(lens?.animation(forKey:"transform"))
            glass.configure(page:1,dark:true,transparent:false,reduced:false,resizing:false)
            glass.configure(page:2,dark:true,transparent:false,reduced:false,resizing:true)
            XCTAssertNil(lens?.animation(forKey:"position"))
            XCTAssertEqual(lens?.shadowOpacity,0)
            glass.beginPress(at:CGPoint(x:100,y:29))
            XCTAssertNil(lens?.animation(forKey:"transform"))
            glass.configure(page:2,dark:true,transparent:false,reduced:false,resizing:false)
            XCTAssertGreaterThan(lens?.shadowOpacity ?? 0,0)
        }
    }
}
