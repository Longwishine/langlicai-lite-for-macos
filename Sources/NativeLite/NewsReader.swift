import SwiftUI
import WebKit
import AppKit
import CryptoKit

enum FinanceTranslation {
    static func isEnglish(_ text: String) -> Bool {
        let latin = text.unicodeScalars.filter { (65...90).contains($0.value) || (97...122).contains($0.value) }.count
        let han = text.unicodeScalars.filter { (0x4e00...0x9fff).contains($0.value) }.count
        return latin >= 8 && han * 3 < latin
    }
    static func parseGoogle(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with:data) as? [Any],
              let rows = root.first as? [[Any]] else { return nil }
        let value = rows.compactMap { $0.first as? String }.joined().trimmingCharacters(in:.whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
    static func parseYoudao(_ html:String) -> String? {
        func captures(_ pattern:String, in text:String) -> [String] {
            guard let regex=try? NSRegularExpression(pattern:pattern,options:[.dotMatchesLineSeparators]) else { return [] }
            let ns=text as NSString
            return regex.matches(in:text,range:NSRange(location:0,length:ns.length)).compactMap {
                $0.numberOfRanges>1 && $0.range(at:1).location != NSNotFound ? ns.substring(with:$0.range(at:1)) : nil
            }
        }
        guard let list=captures(#"<ul[^>]*id="translateResult"[^>]*>(.*?)</ul>"#,in:html).first else { return nil }
        let lines=captures(#"<li[^>]*>(.*?)</li>"#,in:list).map {
            MarketService.cleanHTML($0).replacingOccurrences(of:"&quot;",with:String(UnicodeScalar(34)!))
                .replacingOccurrences(of:"&#39;",with:"'").replacingOccurrences(of:"&lt;",with:"<")
                .replacingOccurrences(of:"&gt;",with:">")
        }.filter {!$0.isEmpty}
        return lines.isEmpty ? nil : lines.joined(separator:"\n")
    }
    private static func meaningful(_ value:String?, source:String) -> String? {
        guard let value=value?.trimmingCharacters(in:.whitespacesAndNewlines), !value.isEmpty,
              value != source, value.unicodeScalars.contains(where:{ (0x4e00...0x9fff).contains($0.value) }) else { return nil }
        return value
    }
    private static func youdao(_ title:String) async -> String? {
        var req=URLRequest(url:URL(string:"https://m.youdao.com/translate")!,timeoutInterval:15)
        req.httpMethod="POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8",forHTTPHeaderField:"Content-Type")
        req.setValue("https://m.youdao.com/translate",forHTTPHeaderField:"Referer")
        req.setValue("https://m.youdao.com",forHTTPHeaderField:"Origin")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148",forHTTPHeaderField:"User-Agent")
        let allowed=CharacterSet.alphanumerics
        let encoded=title.addingPercentEncoding(withAllowedCharacters:allowed) ?? ""
        req.httpBody=Data(("inputtext="+encoded+"&type=EN2ZH_CN").utf8)
        guard let (data,response)=try? await URLSession.shared.data(for:req),
              (response as? HTTPURLResponse)?.statusCode==200, data.count<1_000_000,
              let html=String(data:data,encoding:.utf8) else { return nil }
        return meaningful(parseYoudao(html),source:title)
    }
    // Only public article headlines are sent to translation services.
    static func translate(_ title:String) async throws -> String {
        guard isEnglish(title), title.count <= 1400 else { throw URLError(.badURL) }
        if let cached=await NewsTranslationCache.shared.value(for:title) { return cached }
        if let translated=await youdao(title) {
            await NewsTranslationCache.shared.store(translated,for:title)
            return translated
        }
        for client in ["it","at"] {
            try Task.checkCancellation()
            var parts=URLComponents(string:"https://translate.googleapis.com/translate_a/single")!
            parts.queryItems=[URLQueryItem(name:"client",value:client),URLQueryItem(name:"sl",value:"en"),
                              URLQueryItem(name:"tl",value:"zh-CN"),URLQueryItem(name:"dt",value:"t"),
                              URLQueryItem(name:"q",value:title)]
            if let url=parts.url, let data=try? await MarketService.request(url.absoluteString,referer:"https://translate.google.com/"),
               let translated=meaningful(parseGoogle(data),source:title) {
                await NewsTranslationCache.shared.store(translated,for:title)
                return translated
            }
        }
        throw URLError(.cannotParseResponse)
    }
}

actor NewsTranslationCache {
    static let shared=NewsTranslationCache()
    private let key="publicNewsTranslations.v1"
    private var values:[String:String] = UserDefaults.standard.dictionary(forKey:"publicNewsTranslations.v1") as? [String:String] ?? [:]
    private func hash(_ text:String) -> String {
        SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    func value(for text:String) -> String? { values[hash(text)] }
    func store(_ value:String,for text:String) {
        if values.count>=800 { values.removeAll() }
        values[hash(text)]=value
        UserDefaults.standard.set(values,forKey:key)
    }
}

struct NewsReader: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.windowDismiss) private var dismiss
    let item: NewsItem
    @StateObject private var web = ReaderNavigation()
    @State private var showLinkCopied = false
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Button { if web.canGoBack { web.back() } else { dismiss() } } label: {
                    Image(systemName:"chevron.left")
                }.help("返回")
                VStack(alignment:.leading,spacing:2) {
                    Text(item.source).font(.headline)
                    Text(item.date.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(Ink.muted)
                }
                Spacer()
                Button { store.bookmark(item) } label: {
                    Image(systemName:store.data.bookmarks.contains(where:{$0.id == item.id}) ? "bookmark.fill" : "bookmark")
                }.help("收藏")
                CopyImageButton { NewsArtwork(item:item,dark:scheme == .dark) }
                Menu {
                    Button("用浏览器打开") { NSWorkspace.shared.open(web.currentURL ?? item.url) }
                    Button("复制链接") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString((web.currentURL ?? item.url).absoluteString,forType:.string)
                        showLinkCopied = true
                    }
                    Button("关闭阅读器") { dismiss() }
                } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
            }.buttonStyle(.plain).padding(14)
            Divider()
            if web.failed {
                VStack(spacing:12) {
                    Text("网页暂不可用").foregroundStyle(Ink.muted)
                    Button("重试") { web.load(item.url) }
                    Button("用浏览器打开") { NSWorkspace.shared.open(item.url) }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ArticleWebView(url:item.url,navigation:web)
                    .overlay { if web.loading { ProgressView().padding(14).background(.regularMaterial,in:Capsule()) } }
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .windowSheet(isPresented:$showLinkCopied,width:380,height:190) {
            WindowNoticeContent(title:"链接已复制",message:"",actions:[("好",{ showLinkCopied=false })])
        }
    }
}

@MainActor final class ReaderNavigation: NSObject, ObservableObject, WKNavigationDelegate {
    weak var view: WKWebView?
    @Published var loading = true
    @Published var failed = false
    @Published var canGoBack = false
    var currentURL: URL? { view?.url }
    func load(_ url: URL) {
        guard url.scheme == "https" else { failed = true; return }
        failed = false; loading = true
        view?.load(URLRequest(url:url,cachePolicy:.useProtocolCachePolicy,timeoutInterval:25))
    }
    func back() { view?.goBack() }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true; failed = false }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false; canGoBack = webView.canGoBack }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finishFailure(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finishFailure(error) }
    private func finishFailure(_ error: Error) {
        if (error as? URLError)?.code == .cancelled { return }
        loading = false; failed = true; canGoBack = view?.canGoBack ?? false
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, url.scheme == "https", url.host != nil else { decisionHandler(.cancel); return }
        if navigationAction.targetFrame == nil {
            NSWorkspace.shared.open(url); decisionHandler(.cancel)
        } else { decisionHandler(.allow) }
    }
}
struct ArticleWebView: NSViewRepresentable {
    let url: URL
    let navigation: ReaderNavigation
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let web = WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate = navigation
        navigation.view = web
        navigation.load(url)
        return web
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
