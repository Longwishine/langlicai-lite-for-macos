import XCTest
@testable import NativeLite

final class NewsDeletionTests:XCTestCase {
    func testChineseTitleWrappingPreservesText() {
        let title="韩国2026年消费者物价指数上涨2.7%（2025年）。"
        let wrapped=NewsHeadline.wrappingTitle(title)
        XCTAssertTrue(wrapped.contains("\u{200B}"))
        XCTAssertEqual(wrapped.replacingOccurrences(of:"\u{200B}",with:""),title)
    }
    @MainActor func testDeletePersistsOnlySelectedStoryAndMarks() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        let first=NewsItem(id:"fixture:1",title:"第一条",source:"测试",url:URL(string:"https://example.com/1")!,date:Date(),symbol:nil)
        let second=NewsItem(id:"fixture:2",title:"第二条",source:"测试",url:URL(string:"https://example.com/2")!,date:Date(),symbol:nil)
        store.mergeNews([first,second])
        store.bookmark(first); store.bookmark(second)
        try store.deleteNews(first.id)
        let reopened=PortfolioStore(directory:folder)
        XCTAssertEqual(reopened.news.map(\.id),[second.id])
        XCTAssertEqual(reopened.data.bookmarks.map(\.id),[second.id])
    }
}
