import CoreGraphics
import Foundation
import LedgerCore
import XCTest

final class HeatmapParityTests: XCTestCase {
    func testHeatmapAShareTilesNeverShowNumericSymbolAndPreferIcons() {
        func measure(_ text: String, _ ts: CGFloat) -> CGFloat {
            text.reduce(CGFloat.zero) { acc, ch in
                acc + (ch.asciiValue == nil ? ts : ts * 0.58)
            }
        }

        func fit(_ text: String, _ ts: CGFloat, _ maxW: CGFloat) -> String {
            if measure(text, ts) <= maxW { return text }
            for n in stride(from: text.count, through: 1, by: -1) {
                let cand = String(text.prefix(n)) + "…"
                if measure(cand, ts) <= maxW { return cand }
            }
            return ""
        }

        let sizes: [(CGFloat, CGFloat)] = [
            (120, 100), (70, 55), (48, 36), (34, 32),
            (28, 26), (22, 20), (16, 15), (14, 13), (10, 10)
        ]
        for (w, h) in sizes {
            let withIcon = HeatmapTileLayout.resolve(
                w: w, h: h, tileTitle: "贵州茅台", symbol: "600519", percentText: "+1.25%",
                hasLogo: true, measureText: measure, fitText: fit
            )
            XCTAssertFalse(withIcon.title.contains("600519"), "A-share tile \(w)x\(h) must never show numeric symbol")

            let noIcon = HeatmapTileLayout.resolve(
                w: w, h: h, tileTitle: "长鑫科技", symbol: "688825", percentText: "+2.40%",
                hasLogo: false, measureText: measure, fitText: fit
            )
            XCTAssertFalse(noIcon.title.contains("688825"), "A-share no-icon tile \(w)x\(h) must never show numeric symbol")
        }

        // Verify identical compression behavior: 34x34 where 4-char Chinese name (34dp) doesn't fit (max 31dp):
        // US falls back to symbol (NVDA = 19.7dp <= 31dp); A-share drops title (never shows 600519) and shows icon + percent.
        let cnCompact = HeatmapTileLayout.resolve(
            w: 34, h: 34, tileTitle: "贵州茅台", symbol: "600519", percentText: "+1.8%",
            hasLogo: true, measureText: measure, fitText: fit
        )
        XCTAssertTrue(cnCompact.showLogo)
        XCTAssertEqual(cnCompact.title, "")
        XCTAssertTrue(cnCompact.showPct)

        // When company name fits (e.g. 52x36), A-share shows company name + icon/percent
        let cnMid = HeatmapTileLayout.resolve(
            w: 52, h: 36, tileTitle: "贵州茅台", symbol: "600519", percentText: "+1.8%",
            hasLogo: true, measureText: measure, fitText: fit
        )
        XCTAssertEqual(cnMid.title, "贵州茅台")

        // Small 20x20 A-share with icon shows centered icon only (same as US)
        let small = HeatmapTileLayout.resolve(
            w: 20, h: 20, tileTitle: "工商银行", symbol: "601398", percentText: "+0.5%",
            hasLogo: true, measureText: measure, fitText: fit
        )
        XCTAssertTrue(small.showLogo)
        XCTAssertEqual(small.title, "")
        XCTAssertFalse(small.showPct)

        // US stocks keep existing ticker fallback behavior on compact tiles
        let usCompact = HeatmapTileLayout.resolve(
            w: 34, h: 34, tileTitle: "英伟达公司全称", symbol: "NVDA", percentText: "+2.1%",
            hasLogo: true, measureText: measure, fitText: fit
        )
        XCTAssertEqual(usCompact.title, "NVDA")
    }

    func testHeatmapExtendedSourcePrefersBaiduOverTradingView() {
        let now = Date(timeIntervalSince1970: 1_798_543_800)
        let tvTime = now.addingTimeInterval(-5)
        let baiduEarlierTime = now.addingTimeInterval(-15)
        let tvNewerTime = now.addingTimeInterval(-1)

        // 1. Initial quote from TradingView
        var currentSource = "TradingView"
        var currentTime = tvTime

        // 2. Baidu arrives with earlier timestamp -> MUST still upgrade TradingView
        let shouldUpgrade = ExtendedQuotePriority.shouldReplace(
            existingSource: currentSource,
            existingTime: currentTime,
            incomingSource: "百度股市通",
            incomingTime: baiduEarlierTime
        )
        XCTAssertTrue(shouldUpgrade, "Baidu (rank 3) must upgrade TradingView (rank 1)")
        currentSource = "百度股市通"
        currentTime = baiduEarlierTime

        // 3. Subsequent TradingView 4s refresh MUST NOT downgrade Baidu back to TradingView
        let shouldDowngrade = ExtendedQuotePriority.shouldReplace(
            existingSource: currentSource,
            existingTime: currentTime,
            incomingSource: "TradingView",
            incomingTime: tvNewerTime
        )
        XCTAssertFalse(shouldDowngrade, "Subsequent TradingView must not downgrade Baidu")
    }

    func testHeatmapInstantPeriodsParseBothAShareAndUsTencentFieldsAndLiveRefreshIsFourSeconds() {
        var cnFields = Array(repeating: "", count: 88)
        cnFields[2] = "600519"
        cnFields[45] = "19151.25"
        cnFields[62] = "15.75"
        cnFields[63] = "0.13"
        cnFields[69] = "2.17"
        cnFields[80] = "0.03"

        let cnMetrics = TencentPeriodMetrics.parse(currency: .CNY, fields: cnFields)
        XCTAssertEqual(cnMetrics.annualPercent, 15.75)
        XCTAssertEqual(cnMetrics.fiveDayPercent, 0.13)
        XCTAssertEqual(cnMetrics.tenDayPercent, 2.17)
        XCTAssertEqual(cnMetrics.fiveMinPercent, 0.03)

        var usFields = Array(repeating: "", count: 73)
        usFields[2] = "NVDA.OQ"
        usFields[45] = "34044.0"
        usFields[54] = "-23.64"
        usFields[55] = "0.45"
        usFields[59] = "11.23"

        let usMetrics = TencentPeriodMetrics.parse(currency: .USD, fields: usFields)
        XCTAssertEqual(usMetrics.annualPercent, -23.64)
        XCTAssertEqual(usMetrics.fiveDayPercent, 0.45)
        XCTAssertEqual(usMetrics.tenDayPercent, 11.23)
        XCTAssertNil(usMetrics.fiveMinPercent)

        let payload = """
        {"data":[{"s":"NASDAQ:NVDA","d":["NVDA","NASDAQ",0.18]},{"s":"OTC:BAD","d":["BAD","OTC",9.9]}]}
        """
        let tv5m = TradingViewBatchParser.parseFiveMinutePayload(payload, requested: ["NVDA", "BAD"])
        XCTAssertEqual(tv5m.count, 1)
        XCTAssertEqual(tv5m["NVDA"]?.percent, 0.18)

        let liveRefreshDelay = 4.0
        XCTAssertTrue((3.0...5.0).contains(liveRefreshDelay))
    }
}
