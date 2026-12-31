import Foundation

enum NewsSources {
    static let feeds: [(String,String)] = [
        ("华尔街日报","https://feeds.content.dowjones.io/public/rss/RSSMarketsMain"),
        ("彭博社","https://feeds.bloomberg.com/markets/news.rss"),
        ("金融时报","https://www.ft.com/markets?format=rss"),
        ("CNBC","https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=20910258"),
        ("纽约时报","https://rss.nytimes.com/services/xml/rss/nyt/Business.xml"),
        ("经济学人","https://www.economist.com/finance-and-economics/rss.xml"),
        ("MarketWatch","https://feeds.content.dowjones.io/public/rss/mw_topstories"),
        ("BBC","https://feeds.bbci.co.uk/news/business/rss.xml"),
        ("南华早报","https://www.scmp.com/rss/5/feed"),
        ("卫报","https://www.theguardian.com/uk/business/rss"),
        ("福布斯","https://www.forbes.com/business/feed/"),
        ("财富","https://fortune.com/feed/"),
        ("TechCrunch","https://techcrunch.com/feed/"),
        ("Wired","https://www.wired.com/feed/category/business/latest/rss"),
        ("MIT科技评论","https://www.technologyreview.com/feed/"),
        ("Investing.com","https://www.investing.com/rss/news_25.rss"),
        ("亚洲新闻台","https://www.channelnewsasia.com/api/v1/rss-outbound-feed?_format=xml&category=6936"),
        ("CBS财经","https://www.cbsnews.com/latest/rss/moneywatch"),
        ("NPR商业","https://feeds.npr.org/1006/rss.xml"),
        ("天空新闻","https://feeds.skynews.com/feeds/rss/business.xml"),
        ("德国之声","https://rss.dw.com/xml/rss-en-bus"),
        ("France24","https://www.france24.com/en/business-tech/rss"),
        ("海峡时报","https://www.straitstimes.com/news/business/rss.xml"),
        ("联合早报","https://www.zaobao.com.sg/rss/finance.xml"),
    ]
}

final class RSSReader: NSObject, XMLParserDelegate {
    var items: [NewsItem] = []
    let source: String
    private var inside=false, field="", buffer="", values: [String:String]=[:]
    init(source: String) { self.source=source }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String] = [:]) {
        if name == "item" || name == "entry" { inside=true; values=[:] }
        if inside {
            field=name; buffer=""
            if name == "link", let href=attributes["href"] { values["link"]=href }
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inside { buffer += string } }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { if inside { buffer += String(decoding:data,as:UTF8.self) } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard inside else { return }
        if name == "item" || name == "entry" {
            let title=MarketService.cleanHTML(values["title"] ?? "")
            let raw=values["link"] ?? ""
            let stamp=values["pubDate"] ?? values["published"] ?? values["updated"] ?? ""
            if !title.isEmpty, let url=URL(string:raw), url.scheme=="https", let date=Self.date(stamp), date<=Date().addingTimeInterval(300) {
                items.append(NewsItem(id:"rss:"+url.absoluteString,title:title,source:source,url:url,date:date,symbol:nil))
            }
            inside=false
        } else if name == field, !buffer.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            values[name]=buffer.trimmingCharacters(in:.whitespacesAndNewlines)
        }
    }
    static func date(_ raw: String) -> Date? {
        if let date=ISO8601DateFormatter().date(from:raw) { return date }
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
        for pattern in ["EEE, dd MMM yyyy HH:mm:ss Z","EEE, d MMM yyyy HH:mm:ss z","dd MMM yyyy HH:mm:ss Z","yyyy-MM-dd'T'HH:mm:ssXXXXX"] {
            f.dateFormat=pattern
            if let d=f.date(from:raw) { return d }
        }
        return nil
    }
}
extension NewsSources {
    static func original() async -> [NewsItem] {
        await withTaskGroup(of:[NewsItem].self,returning:[NewsItem].self) { group in
            var next=0
            func start(_ i: Int) {
                let (source,url)=feeds[i]
                group.addTask {
                    guard let data=try? await MarketService.request(url) else { return [] }
                    let reader=RSSReader(source:source), parser=XMLParser(data:data)
                    parser.shouldResolveExternalEntities=false; parser.delegate=reader
                    guard parser.parse() else { return [] }
                    return Array(reader.items.prefix(35))
                }
            }
            while next<min(6,feeds.count) { start(next); next += 1 }
            var all: [NewsItem]=[]
            for await rows in group {
                all += rows
                if next<feeds.count { start(next); next += 1 }
            }
            return all.uniqued(by:\.id).sorted {$0.date>$1.date}.prefix(300).map {$0}
        }
    }
    static func forum(_ symbols: [String]) async -> [NewsItem] {
        let unique=Array(symbols.uniqued().prefix(12))
        if unique.count>1 {
            return await withTaskGroup(of:[NewsItem].self,returning:[NewsItem].self) { group in
                var next=0, rows:[NewsItem]=[]
                func start(_ i:Int) { let symbol=unique[i]; group.addTask { await forum([symbol]) } }
                while next<min(4,unique.count) { start(next); next += 1 }
                for await result in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    rows += result
                    if next<unique.count { start(next); next += 1 }
                }
                return rows.uniqued(by:\.id).sorted {$0.date>$1.date}
            }
        }
        var all: [NewsItem]=[]
        for symbol in symbols.prefix(12) {
            let code: String
            if symbol.hasPrefix("HK") { code=String(symbol.dropFirst(2)) }
            else { code=symbol }
            var req=URLRequest(url:URL(string:"https://guba.eastmoney.com/interface/GetData.aspx")!,timeoutInterval:15)
            req.httpMethod="POST"; req.setValue("application/x-www-form-urlencoded; charset=UTF-8",forHTTPHeaderField:"Content-Type")
            req.setValue("https://guba.eastmoney.com/list,\(code).html",forHTTPHeaderField:"Referer")
            req.setValue("https://guba.eastmoney.com",forHTTPHeaderField:"Origin")
            req.setValue("Mozilla/5.0",forHTTPHeaderField:"User-Agent")
            let param="code=\(code)&ps=40&p=1&type=0&sort=1"
            var allowed=CharacterSet.alphanumerics; allowed.insert(charactersIn:"-._~")
            req.httpBody=Data(("param="+(param.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")+"&path=webarticlelist/api/Article/ArticleListForMobile&env=2").utf8)
            guard let (data,response)=try? await URLSession.shared.data(for:req), (response as? HTTPURLResponse)?.statusCode==200,
                  data.count<=2_097_152, let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let rows=root["re"] as? [[String:Any]] else { continue }
            let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy-MM-dd HH:mm:ss"
            for row in rows {
                let type=row["post_type"] as? Int ?? -1
                guard [0,20].contains(type), (row["post_top_status"] as? Int ?? 0)==0,
                      let id=row["post_id"] as? String, let date=f.date(from:row["post_publish_time"] as? String ?? ""),
                      date<=Date().addingTimeInterval(300) else { continue }
                let title=MarketService.cleanHTML((row["post_title"] as? String ?? "").isEmpty ? row["post_content"] as? String ?? "" : row["post_title"] as? String ?? "")
                guard title.count>=6, let url=URL(string:"https://guba.eastmoney.com/news,\(code),\(id).html") else { continue }
                all.append(NewsItem(id:"guba:"+id,title:String(title.prefix(160)),source:"东财股吧 · "+symbol,url:url,date:date,symbol:symbol))
            }
        }
        return all.uniqued(by:\.id).sorted {$0.date>$1.date}
    }
}
