import Foundation
import SwiftUI
import WebKit

struct NewsArticle: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let url: URL
    let date: Date
    let source: String
}

private actor NewsArchive {
    private var revision = 0
    private var articles: [NewsArticle]?

    func snapshot() throws -> [NewsArticle] {
        if let articles { return articles }
        let url = try location()
        let stored: [NewsArticle] = FileManager.default.fileExists(atPath: url.path)
            ? try JSONDecoder().decode([NewsArticle].self, from: Data(contentsOf: url))
            : []
        articles = stored
        return stored
    }

    func refresh() async throws -> [NewsArticle] {
        let started = revision
        let fetched = try await NewsFeed.fetch()
        try Task.checkCancellation()
        guard started == revision else { return try snapshot() }
        var merged: [String: NewsArticle] = [:]
        for article in try snapshot() + fetched { merged[article.id] = article }
        let ordered = merged.values.sorted { $0.date > $1.date }
        try persist(ordered)
        return ordered
    }

    func remove(id: String?) throws -> [NewsArticle] {
        let updated = try snapshot().filter { id != nil && $0.id != id }
        try persist(updated)
        return updated
    }

    private func persist(_ new: [NewsArticle]) throws {
        try JSONEncoder().encode(new).write(to: try location(), options: .atomic)
        revision += 1
        articles = new
    }

    private func location() throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let directory = root.appendingPathComponent("LangLiCaiLite", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("news-v1.json")
    }
}

private enum NewsFeed {
    static func fetch() async throws -> [NewsArticle] {
        async let wall = try? wallStreet()
        async let cls = try? clsNews()
        let combined = await (wall ?? []) + (cls ?? [])
        guard !combined.isEmpty else { throw URLError(.resourceUnavailable) }
        return combined
    }

    private static func request(_ address: String, referer: String) async throws -> Data {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2_097_152 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }

    private static func wallStreet() async throws -> [NewsArticle] {
        let data = try await request("https://api-one-wscn.awtmt.com/apiv1/content/lives?channel=us-stock-channel&limit=100",
                                     referer: "https://wallstreetcn.com/live/us-stock")
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any],
              let rows = payload["items"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        return rows.compactMap { row in
            let headline = (row["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let id = row["id"] as? NSNumber,
                  let address = row["uri"] as? String, let url = URL(string: address), url.scheme == "https",
                  let seconds = row["display_time"] as? NSNumber else { return nil }
            return article(id: "wscn:\(id)", title: headline.isEmpty ? row["content_text"] as? String ?? "" : headline,
                           url: url, date: Date(timeIntervalSince1970: seconds.doubleValue), source: "华尔街见闻")
        }
    }

    private static func clsNews() async throws -> [NewsArticle] {
        let data = try await request("https://www.cls.cn/subject/1103", referer: "https://www.cls.cn/")
        guard let html = String(data: data, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
        let pattern = #""article_id":(\d+).*?"article_title":("(?:\\.|[^"\\])*").*?"article_time":(\d+)"#
        let matcher = try NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
        let text = html as NSString
        return matcher.matches(in: html, range: NSRange(location: 0, length: text.length)).compactMap { match in
            let id = text.substring(with: match.range(at: 1))
            let titleData = Data(text.substring(with: match.range(at: 2)).utf8)
            guard let title = try? JSONDecoder().decode(String.self, from: titleData),
                  let seconds = Double(text.substring(with: match.range(at: 3))),
                  let url = URL(string: "https://www.cls.cn/detail/" + id) else { return nil }
            return article(id: "cls:" + id, title: title, url: url,
                           date: Date(timeIntervalSince1970: seconds), source: "财联社")
        }
    }

    private static func article(id: String, title: String, url: URL, date: Date, source: String) -> NewsArticle? {
        let plain = title.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty, date.timeIntervalSince1970 > 0, date.timeIntervalSinceNow <= 86_400 else { return nil }
        return NewsArticle(id: id, title: String(plain.prefix(450)), url: url, date: date, source: source)
    }
}

struct NewsView: View {
    let holdingSymbols: Set<String>
    @State private var archive = NewsArchive()
    @State private var articles: [NewsArticle] = []
    @State private var query = ""
    @State private var holdingsOnly = false
    @State private var limit = 80
    @State private var selection: NewsArticle?
    @State private var sharing: NewsArticle?
    @State private var error: String?
    @State private var loading = false
    @State private var confirmsClear = false
    @AppStorage("news.keywords.v1") private var keywords = ""
    @State private var showsKeywords = false

    private var results: [NewsArticle] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let phrases = keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let tickers = holdingSymbols.map { NSRegularExpression.escapedPattern(for: $0) }
        let pattern = tickers.isEmpty ? nil : try? NSRegularExpression(
            pattern: "(?<![A-Z0-9])(?:" + tickers.joined(separator: "|") + ")(?![A-Z0-9])",
            options: [.caseInsensitive]
        )
        return articles.filter { article in
            guard term.isEmpty || article.title.localizedCaseInsensitiveContains(term)
                    || article.source.localizedCaseInsensitiveContains(term) else { return false }
            guard holdingsOnly else { return true }
            return phrases.contains(where: { article.title.localizedCaseInsensitiveContains($0) })
                || pattern?.firstMatch(in: article.title, range: NSRange(article.title.startIndex..., in: article.title)) != nil
        }
    }

    var body: some View {
        let filtered = results
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("财经快讯").liteHeading()
                Spacer()
                Button("刷新", systemImage: "arrow.clockwise") { Task { await refresh() } }.disabled(loading)
                Button("关注词", systemImage: "text.magnifyingglass") { showsKeywords = true }
                Button("清空历史", systemImage: "trash") { confirmsClear = true }.disabled(articles.isEmpty)
            }
            HStack {
                TextField("搜索标题或来源", text: $query)
                Toggle("持仓与关注词", isOn: $holdingsOnly)
            }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.caption) }
            if loading && articles.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView("暂无快讯", systemImage: "newspaper")
            } else {
                List {
                    ForEach(filtered.prefix(limit)) { article in
                        Button {
                            selection = article
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(article.title).lineLimit(2)
                                Text(article.source + " · " + article.date.formatted(.dateTime.month().day().hour().minute()))
                                    .foregroundStyle(.secondary).font(.caption)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("分享快讯", systemImage: "square.and.arrow.up") { sharing = article }
                            Button("移除此条", role: .destructive) { remove(article.id) }
                        }
                    }
                    if filtered.count > limit { Button("加载更多") { limit += 80 } }
                }.listStyle(.plain)
            }
        }
        .padding(24)
        .sheet(item: $selection) { article in NewsReader(article: article) }
        .sheet(item: $sharing) { article in NewsShareView(article: article) }
        .sheet(isPresented: $showsKeywords) {
            VStack(alignment: .leading, spacing: 15) {
                Text("关注词").font(.headline)
                TextField("关键词，以逗号分隔", text: $keywords)
                Button("完成") { showsKeywords = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width: 440)
        }
        .confirmationDialog("清空本地快讯历史？", isPresented: $confirmsClear) {
            Button("清空历史", role: .destructive) { remove(nil) }
        }
        .task {
            do { articles = try await archive.snapshot() }
            catch { self.error = "无法读取本地快讯历史。" }
            if articles.isEmpty { await refresh() }
        }
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            articles = try await archive.refresh()
            error = nil
        } catch {
            if !Task.isCancelled { self.error = "快讯刷新失败。" }
        }
    }

    private func remove(_ id: String?) {
        Task {
            do { articles = try await archive.remove(id: id) }
            catch { self.error = "无法更新本地快讯历史。" }
        }
    }
}

private struct NewsReader: View {
    let article: NewsArticle
    @State private var showsShare = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(article.source).font(.headline)
                Spacer()
                Button("分享快讯", systemImage: "square.and.arrow.up") { showsShare = true }
                Link("浏览器打开", destination: article.url)
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding([.top, .horizontal])
            ReaderWebView(url: article.url)
        }
        .frame(minWidth: 640, minHeight: 480)
        .sheet(isPresented: $showsShare) { NewsShareView(article: article) }
    }
}

private struct ReaderWebView: NSViewRepresentable {
    let url: URL
    func makeCoordinator() -> Navigation { Navigation() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Navigation: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.request.url?.scheme == "https" ? .allow : .cancel
        }
    }
}
