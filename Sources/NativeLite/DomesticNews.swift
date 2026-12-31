import Foundation

enum DomesticNews {
    static func valid(_ date:Date) -> Bool { date.timeIntervalSince1970>=946684800 && date<=Date().addingTimeInterval(300) }
    static func date(_ text:String) -> Date? {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"Asia/Shanghai")
        f.dateFormat="yyyy-MM-dd HH:mm:ss"; return f.date(from:text)
    }
    static func https(_ text:String) -> URL? {
        let safe=text.hasPrefix("http://") ? "https://" + text.dropFirst(7) : text
        guard let url=URL(string:safe), url.scheme=="https", url.host != nil else { return nil }
        return url
    }
    static func clean(_ text:String) -> String {
        MarketService.cleanHTML(text).replacingOccurrences(of:"&quot;",with:"\"")
            .replacingOccurrences(of:"&#39;",with:"'").replacingOccurrences(of:"&lt;",with:"<")
            .replacingOccurrences(of:"&gt;",with:">").replacingOccurrences(of:"\\s+",with:" ",options:.regularExpression)
    }
    static func captures(_ pattern:String, _ text:String) -> [[String]] {
        guard let regex=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]) else { return [] }
        let ns=text as NSString
        return regex.matches(in:text,range:NSRange(location:0,length:ns.length)).map { match in
            (1..<match.numberOfRanges).map { i in
                let range=match.range(at:i)
                return range.location == NSNotFound ? "" : ns.substring(with:range)
            }
        }
    }
    static func jin10() async -> [NewsItem] {
        guard let data=try? await MarketService.request("https://flash-api.ushknews.com/get_flash_list_with_channel?max_time=&channel=",
            referer:"https://www.ushknews.com/",headers:["Origin":"https://www.ushknews.com","x-version":"1.0.0","x-app-id":"brCYec5s1ova317e"]),
            let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any], let rows=root["data"] as? [[String:Any]] else { return [] }
        return rows.compactMap { row in
            guard (row["type"] as? Int ?? 0)==0, let id=row["id"] as? String, let time=row["time"] as? String,
                  let stamp=date(time), valid(stamp) else { return nil }
            let body=row["data"] as? [String:Any] ?? [:]
            let raw=(body["content"] as? String).flatMap {$0.isEmpty ? nil : $0} ?? row["title"] as? String ?? ""
            let title=clean(raw)
            guard !title.isEmpty else { return nil }
            let url=https(body["source_link"] as? String ?? "") ?? https(body["link"] as? String ?? "") ??
                URL(string:"https://www.ushknews.com/#" + id)
            guard let url else { return nil }
            return NewsItem(id:"jin10:"+id,title:title,source:"金十",url:url,date:stamp,symbol:nil)
        }
    }
    static func cls() async -> [NewsItem] {
        guard let data=try? await MarketService.request("https://www.cls.cn/subject/1103",referer:"https://www.cls.cn/"),
              let html=String(data:data,encoding:.utf8) else { return [] }
        let pattern = #""article_id":(\d+).*?"article_title":"((?:\\.|[^"\\])*)".*?"article_time":(\d+)"#
        return captures(pattern,html).compactMap { fields in
            guard fields.count==3, let seconds=Double(fields[2]),
                  let decoded=try? JSONDecoder().decode(String.self,from:Data(("\"" + fields[1] + "\"").utf8)) else { return nil }
            let stamp=Date(timeIntervalSince1970:seconds), title=clean(decoded)
            guard valid(stamp), !title.isEmpty, let url=URL(string:"https://www.cls.cn/detail/"+fields[0]) else { return nil }
            return NewsItem(id:"cls:"+fields[0],title:title,source:"财联社",url:url,date:stamp,symbol:nil)
        }
    }
    static func ths() async -> [NewsItem] {
        for attempt in 0..<2 {
            guard !Task.isCancelled else { return [] }
            if let data=try? await MarketService.request("https://stock.10jqka.com.cn/usstock/mggsxw_list/",
                referer:"https://stock.10jqka.com.cn/usstock/mggsxw_list/",
                headers:["User-Agent":"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15",
                         "Accept-Language":"zh-CN,zh;q=0.9,en;q=0.7"]) {
                let items=parseTHS(MarketService.gbText(data))
                if !items.isEmpty { return items }
            }
            if attempt==0 { try? await Task.sleep(for:.milliseconds(300)) }
        }
        return []
    }
    static func parseTHS(_ html:String,now:Date=Date()) -> [NewsItem] {
        let pattern = #"<span\s+class="arc-title">\s*<a[^>]*title="([^"]+)"[^>]*href="([^"]+)"[^>]*>.*?</a>\s*<span>([^<]+)</span>"#
        let f=DateFormatter(); f.locale=Locale(identifier:"zh_CN"); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy MM月dd日 HH:mm"
        var cal=Calendar(identifier:.gregorian); cal.timeZone=f.timeZone
        let year=cal.component(.year,from:now)
        return captures(pattern,html).compactMap { fields in
            guard fields.count==3, let url=https(fields[1]), var stamp=f.date(from:"\(year) "+fields[2].trimmingCharacters(in:.whitespacesAndNewlines)) else { return nil }
            if stamp>now.addingTimeInterval(86400) { stamp=cal.date(byAdding:.year,value:-1,to:stamp) ?? stamp }
            let title=clean(fields[0])
            guard valid(stamp), !title.isEmpty else { return nil }
            return NewsItem(id:"ths:"+url.absoluteString,title:title,source:"同花顺",url:url,date:stamp,symbol:nil)
        }
    }
    static func fetch() async -> [NewsItem] {
        async let a=jin10()
        async let b=cls()
        async let c=ths()
        return await a+b+c
    }
}
