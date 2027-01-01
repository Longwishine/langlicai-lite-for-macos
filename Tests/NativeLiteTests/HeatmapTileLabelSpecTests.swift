import XCTest
@testable import NativeLite

final class HeatmapTileLabelSpecTests:XCTestCase {
    // Same approximate metrics as Android WeekendQuotesTest:409-418.
    private func measure(_ text:String,_ size:Float) -> Float {
        text.utf16.reduce(0) {$0+($1>127 ? size : size*0.58)}
    }
    private func fit(_ text:String,_ size:Float,_ width:Float) -> String {
        if measure(text,size)<=width { return text }
        for n in stride(from:text.count,through:1,by:-1) {
            let candidate=String(text.prefix(n))+"…"
            if measure(candidate,size)<=width { return candidate }
        }
        return ""
    }
    private func spec(_ w:Float,_ h:Float,_ title:String,_ symbol:String?,_ pct:String="+1.8%",_ logo:Bool=true) -> HeatmapTileLabelSpec {
        .resolve(width:w,height:h,tileTitle:title,symbol:symbol,percentText:pct,hasLogo:logo,
                 measureText:measure,fitText:fit)
    }
    func testAndroidAShareAndUSCompressionExamples() {
        for (w,h): (Float,Float) in [(120,100),(70,55),(48,36),(34,32),(28,26),(22,20),(16,15),(14,13),(10,10)] {
            XCTAssertFalse(spec(w,h,"贵州茅台","600519").title.contains("600519"))
            XCTAssertFalse(spec(w,h,"长鑫科技","688825","+2.40%",false).title.contains("688825"))
        }
        let cn=spec(34,34,"贵州茅台","600519")
        XCTAssertTrue(cn.showLogo)
        XCTAssertEqual(cn.title,"")
        XCTAssertTrue(cn.showPct)
        XCTAssertEqual(spec(52,36,"贵州茅台","600519").title,"贵州茅台")
        let small=spec(20,20,"工商银行","601398","+0.5%")
        XCTAssertTrue(small.showLogo)
        XCTAssertEqual(small.title,"")
        XCTAssertFalse(small.showPct)
        XCTAssertEqual(small.logoGap,0)
        XCTAssertEqual(spec(34,34,"英伟达公司全称","NVDA","+2.1%").title,"NVDA")
    }
    func testThresholdsAndStackGeometry() {
        XCTAssertEqual(spec(15.99,100,"A","A").titleSize,0)
        XCTAssertEqual(spec(100,9.99,"A","A").titleSize,0)
        XCTAssertEqual(spec(.infinity,100,"A","A").titleSize,0)
        let large=spec(300,300,"Apple","AAPL")
        XCTAssertEqual(large.titleSize,15)
        XCTAssertEqual(large.pctSize,16)
        XCTAssertTrue(large.showLogo)
        XCTAssertEqual(large.logoSide,42)
        XCTAssertEqual(large.logoGap,4)
        XCTAssertEqual(large.stackHeight(),42+4+17+18)
        XCTAssertFalse(spec(300,300,"Group",nil).showLogo)
        XCTAssertFalse(spec(300,300,"Apple","AAPL","+1%",false).showLogo)
    }
    func testFitReservesEllipsisAndPreservesUnicode() {
        XCTAssertEqual(HeatmapTileTextMetrics.fit("ABCDEFG",size:10,maxWidth:30,measureText:measure),"ABC…")
        XCTAssertEqual(HeatmapTileTextMetrics.fit("贵州茅台",size:10,maxWidth:30,measureText:measure),"贵州…")
        XCTAssertEqual(HeatmapTileTextMetrics.fit("贵州",size:10,maxWidth:9,measureText:measure),"")
        XCTAssertEqual(HeatmapTileTextMetrics.fit("贵州",size:10,maxWidth:20,measureText:measure),"贵州")
        XCTAssertTrue(HeatmapTileLabelSpec.isAShareSymbol("600519"))
        XCTAssertFalse(HeatmapTileLabelSpec.isAShareSymbol("NVDA"))
    }
    func testNativeMetricsFitWithinWidth() {
        let metrics=HeatmapTileTextMetrics()
        for title in ["贵州茅台","NVIDIA Corporation","AAPL","腾讯控股"] {
            let fitted=metrics.fit(title,size:12,maxWidth:32)
            XCTAssertLessThanOrEqual(metrics.measure(fitted,size:12),32.01)
        }
    }
    func testMeasurementCachePreservesExactSizeAndEvictsBoundedly() {
        let cache=HeatmapTileTextMeasurementCache(capacity:2)
        var computations=0
        func measure(_ text:String,_ size:Float) -> Float {
            cache.value(text:text,size:size) { computations+=1; return size }
        }
        XCTAssertEqual(measure("AAPL",10),10)
        XCTAssertEqual(measure("AAPL",10),10)
        XCTAssertEqual(computations,1)
        XCTAssertEqual(measure("AAPL",Float(10).nextUp),Float(10).nextUp)
        XCTAssertEqual(computations,2)
        _=measure("NVDA",10)
        _=measure("AAPL",10)
        XCTAssertEqual(computations,4)
    }
    func testMeasurementCacheConcurrentAccess() {
        let cache=HeatmapTileTextMeasurementCache(capacity:32)
        DispatchQueue.concurrentPerform(iterations:2_000) { i in
            let key=i%80
            let value=cache.value(text:"tile-\(key)",size:12) { Float(key) }
            XCTAssertEqual(value,Float(key))
        }
    }
}
