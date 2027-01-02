import Foundation

/// Local issuer matching for news. Exact symbols precede aliases and held issuers precede the catalog.
enum NewsTickerDirectory {
    private final class Node {
        var children:[Character:Node]=[:]
        var word:String?
    }
    private final class Index {
        let root=Node()
        var reverse:[String:[String]]=[:]
        init(_ entries:[String:[String]]) {
            for symbol in entries.keys.sorted() {
                for raw in ([symbol]+(entries[symbol] ?? [])) {
                    let word=NewsTickerDirectory.normalize(raw).uppercased()
                    guard !word.isEmpty else { continue }
                    if !(reverse[word] ?? []).contains(symbol) { reverse[word,default:[]].append(symbol) }
                    var node=root
                    for c in word {
                        if node.children[c]==nil { node.children[c]=Node() }
                        node=node.children[c]!
                    }
                    node.word=word
                }
            }
        }
        func matches(_ text:String) -> (exact:[String],aliases:[String]) {
            let original=Array(NewsTickerDirectory.normalize(text))
            let upper=Array(String(original).uppercased())
            guard original.count==upper.count else { return ([],[]) }
            var exact:[String]=[], aliases:[String]=[], i=0
            while i<upper.count {
                var node=root, j=i, hit:(String,Int)?
                while j<upper.count, let next=node.children[upper[j]] {
                    node=next; j += 1
                    if let word=node.word, NewsTickerDirectory.accept(original,upper,i,j,word) { hit=(word,j) }
                }
                if let (word,end)=hit {
                    let choices=reverse[word] ?? []
                    if choices.contains(word) { exact.append(word) }
                    if let first=choices.first { aliases.append(first) }
                    i=end
                } else { i += 1 }
            }
            return (exact,aliases)
        }
    }
    private static let common=Set("ON NOW WELL SO LOW FAST IT ALL A I AI BE AT CAN ARE FOR OR IN IS BY TO AN GO OPEN CAT APP COST SHOP ARM DE MA GE T O V C F".split(separator:" ").map(String.init))
    private static let whitespace=try! NSRegularExpression(pattern:#"[\s\u00a0]+"#)
    private static let dashes=try! NSRegularExpression(pattern:"[–‑—]")
    private static let hongKong=try! NSRegularExpression(pattern:#"(?<![a-z0-9])(?:HK(?:EX)?[.: ]*([0-9]{1,5})|([0-9]{1,5})[.]HK)(?![a-z0-9])"#,options:.caseInsensitive)
    private static let mainland=try! NSRegularExpression(pattern:#"(?<![a-z0-9])(?:SH|SZ|BJ)[.: ]?([0-9]{6})(?![a-z0-9])"#,options:.caseInsensitive)
    private static let shareClass=try! NSRegularExpression(pattern:#"(?<![a-z0-9])(BRK|BF)[ /-]([AB])(?![a-z0-9])"#,options:.caseInsensitive)
    static func normalize(_ raw:String) -> String {
        var text=raw.precomposedStringWithCompatibilityMapping
        func replaceFixed(_ regex:NSRegularExpression,_ replacement:String) {
            text=regex.stringByReplacingMatches(in:text,range:NSRange(location:0,length:(text as NSString).length),withTemplate:replacement)
        }
        replaceFixed(dashes,"-")
        text=text.replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:"\u{200B}",with:"")
        replaceFixed(whitespace," ")
        text=text.trimmingCharacters(in:.whitespacesAndNewlines)
        func replace(_ re:NSRegularExpression,_ transform:([String])->String) {
            let ns=text as NSString
            for match in re.matches(in:text,range:NSRange(location:0,length:ns.length)).reversed() {
                let fields=(0..<match.numberOfRanges).map { i -> String in
                    let r=match.range(at:i); return r.location==NSNotFound ? "" : ns.substring(with:r)
                }
                text=(text as NSString).replacingCharacters(in:match.range,with:transform(fields))
            }
        }
        replace(hongKong) {
            let digits=$0[1].isEmpty ? $0[2] : $0[1]
            return "HK"+String(repeating:"0",count:5-digits.count)+digits
        }
        replace(mainland) {$0[1]}
        replace(shareClass) {$0[1]+"."+$0[2]}
        return text
    }
    private static func ascii(_ c:Character) -> Bool {
        guard let n=c.asciiValue else { return false }
        return (65...90).contains(n) || (48...57).contains(n)
    }
    static func accept(_ original:[Character],_ upper:[Character],_ start:Int,_ end:Int,_ word:String) -> Bool {
        if start>0 && ascii(upper[start]) && ascii(upper[start-1]) { return false }
        if end<upper.count && ascii(upper[end-1]) && ascii(upper[end]) { return false }
        if word.count==1 || common.contains(word) {
            let before=String(upper[max(0,start-12)..<start]), after=String(upper[end..<min(upper.count,end+12)])
            if ["$","NYSE:","NASDAQ:","AMEX:","US:","BOATS:"].contains(where:{before.hasSuffix($0)}) ||
                [".US",".OQ",".N",".O",".AM"].contains(where:{after.hasPrefix($0)}) { return true }
            if word=="ARM" && String(original[start..<end])=="Arm" { return true }
            if word.count==1 || String(original[start..<end]) != word { return false }
            if ["APP","AI","ON","IT"].contains(word) {
                return before.hasSuffix("(") || after.hasPrefix("股") || after.hasPrefix("盘")
            }
        }
        return true
    }
    private static let entries:[String:[String]] = {
        var result=SecuritySearch.aliases
        if let url=NativeResources.bundle.url(forResource:"news_security_aliases",withExtension:"json"),
           let data=try? Data(contentsOf:url), let aliases=try? JSONDecoder().decode([String:[String]].self,from:data) {
            for (symbol,names) in aliases { result[symbol]=(names+(result[symbol] ?? [])).uniqued() }
        }
        // Android's news directory uses the US heatmap catalog plus issuer aliases.
        for hit in CatalogStock.us {
            if !hit.name.isEmpty && hit.name != hit.id { result[hit.id,default:[]].append(hit.name) }
            if result[hit.id]==nil { result[hit.id]=[] }
        }
        return result
    }()
    private static let known=Index(entries)
    final class Matcher {
        private let held:Index
        init(positions:[Position]) {
            held=Index(Dictionary(positions.map { p in
                (p.symbol,([p.name]+(entries[p.symbol] ?? [])).uniqued())
            },uniquingKeysWith:{a,b in a+b}))
        }
        func tickers(_ title:String,fallback:String?=nil,limit:Int=3) -> [String] {
        guard limit>0 else { return [] }
        let a=held.matches(title), b=known.matches(title)
        var result=(a.exact+a.aliases+b.exact+b.aliases).uniqued()
        if let fallback, validSymbol(fallback), !result.contains(fallback) { result.append(fallback) }
        let pattern=#"(?:\$|(?:NASDAQ|NYSE|AMEX):)\s*([A-Z]{1,6}(?:[.][AB])?)(?![a-zA-Z0-9])|(?<![a-zA-Z0-9])([A-Z]{1,6})[.]US(?![a-zA-Z0-9])"#
        if result.count<limit, let re=try? NSRegularExpression(pattern:pattern) {
            let text=normalize(title) as NSString
            for m in re.matches(in:text as String,range:NSRange(location:0,length:text.length)) {
                let r=m.range(at:1).location != NSNotFound ? m.range(at:1) : m.range(at:2)
                if r.location != NSNotFound { result.append(text.substring(with:r)) }
            }
        }
        return Array(result.uniqued().prefix(limit))
        }
    }
    static func tickers(_ title:String, fallback:String?=nil) -> [String] {
        Matcher(positions:[]).tickers(title,fallback:fallback)
    }
}
