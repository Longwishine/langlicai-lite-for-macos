import XCTest
@testable import NativeLite

final class HeatmapSettingsTests:XCTestCase {
    func testFlatGroupingForcesStocksAndRestoresPendingPreference() {
        var draft=HeatmapSettingsDraft(grouping:"二级行业",area:"总市值",precise:false)
        XCTAssertTrue(draft.canEditPrecision)
        draft.selectGrouping("不分行业")
        XCTAssertFalse(draft.canEditPrecision)
        XCTAssertTrue(draft.precise)
        draft.setPrecise(false)
        XCTAssertTrue(draft.precise)
        draft.selectGrouping("一级行业")
        XCTAssertTrue(draft.canEditPrecision)
        XCTAssertFalse(draft.precise)
        draft.setPrecise(true)
        draft.selectGrouping("不分行业")
        draft.selectGrouping("二级行业")
        XCTAssertTrue(draft.precise)
    }
    func testDraftChangesDoNotModifyAppliedSettingsUntilCopied() {
        let applied=HeatmapSettingsDraft(grouping:"二级行业",area:"总市值",precise:false)
        var draft=applied
        draft.selectArea("成交额")
        draft.selectGrouping("一级行业")
        XCTAssertEqual(applied.area,"总市值")
        XCTAssertEqual(applied.grouping,"二级行业")
        XCTAssertEqual(draft.area,"成交额")
        XCTAssertEqual(draft.grouping,"一级行业")
        draft.selectArea("未知")
        draft.selectGrouping("未知")
        XCTAssertEqual(draft.area,"成交额")
        XCTAssertEqual(draft.grouping,"一级行业")
    }
    func testInitialFlatModeIsAlwaysPrecise() {
        var draft=HeatmapSettingsDraft(grouping:"不分行业",area:"成交额",precise:false)
        XCTAssertTrue(draft.precise)
        XCTAssertFalse(draft.canEditPrecision)
        draft.selectGrouping("二级行业")
        XCTAssertFalse(draft.precise)
    }
}
