import SwiftUI

enum NewsArchive {
    private static func sourceOrder(_ item:NewsItem) -> Int {
        if item.id.hasPrefix("wscn:") { return 0 }
        if item.id.hasPrefix("jin10:") { return 1 }
        if item.id.hasPrefix("cls:") { return 2 }
        if item.id.hasPrefix("ths:") { return 3 }
        if item.id.hasPrefix("qq:") { return 4 }
        return 5
    }
    static func merge(_ fresh:[NewsItem], _ old:[NewsItem]) -> [NewsItem] {
        (fresh+old).filter {$0.url.scheme=="https" && $0.date<=Date().addingTimeInterval(300)}
            .uniqued(by:\.id).sorted {
                if $0.date != $1.date { return $0.date > $1.date }
                return sourceOrder($0) < sourceOrder($1)
            }
            .prefix(10000).map {$0}
    }
}
struct NewsPreferences: Codable {
    var custom: Set<String> = []
    var suppressed: Set<String> = []
    var blockedWords: Set<String> = []
    var blockedMedia: Set<String> = []
    static let media = ["华尔街见闻","财联社","同花顺","腾讯自选股","东财股吧","华尔街日报","彭博社","金融时报","路透社","CNBC","巴伦周刊","纽约时报","经济学人","南华早报","日经亚洲","美联社","MarketWatch","BBC","CNN","联合早报","华盛顿邮报","福布斯","财富","卫报","IBD","TechCrunch","Wired","MIT科技评论","Investing.com","亚洲新闻台","CBS财经","NPR商业","天空新闻","德国之声","France24","海峡时报"]
    static func key(_ s:String) -> String { s.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() }
    static func decode(_ raw:String) -> Self {
        (try? JSONDecoder().decode(Self.self,from:Data(raw.utf8))) ?? Self()
    }
    func encode() -> String {
        String(decoding:(try? JSONEncoder().encode(self)) ?? Data(),as:UTF8.self)
    }
    func allows(_ item:NewsItem) -> Bool {
        let source=Self.key(item.source), text=Self.key(item.title+" "+item.source+" "+(item.symbol ?? ""))
        if blockedMedia.contains(where:{ source.contains(Self.key($0)) }) { return false }
        if blockedMedia.contains("腾讯自选股") && source.hasPrefix("自选股") { return false }
        return !blockedWords.contains { text.contains(Self.key($0)) }
    }
    private static let holdingAliases:[String:[String]] = {
        guard let url=NativeResources.bundle.url(forResource:"holding_news_aliases",withExtension:"json"),
              let data=try? Data(contentsOf:url),
              let aliases=try? JSONDecoder().decode([String:[String]].self,from:data) else { return [:] }
        return aliases
    }()
    static func words(_ position:Position) -> [String] {
        let symbol=position.symbol.uppercased()
        return ([position.symbol] + (holdingAliases[symbol] ?? []) +
                [SecuritySearch.displayName(symbol) ?? "",position.name])
            .filter {!$0.isEmpty}.uniqued()
    }
    static func matches(_ text:String, word:String) -> Bool {
        NewsMatcher(words:[word]).matches(text)
    }
    func follows(_ item:NewsItem, positions:[Position]) -> Bool {
        if let s=item.symbol, positions.contains(where:{$0.symbol==s}), !suppressed.contains(Self.key(s)) { return true }
        let words=Array(custom) + positions.flatMap(Self.words).filter {!suppressed.contains(Self.key($0))}
        return words.contains { Self.matches(item.title,word:$0) }
    }
    func matcher(positions:[Position]) -> NewsMatcher {
        let automatic=positions.flatMap(Self.words).filter {!suppressed.contains(Self.key($0))}
        return NewsMatcher(words:Array(custom)+automatic)
    }
}
/// Shared Android normalization and ticker boundaries keep ordinary words such
/// as "on" and "app" from being interpreted as held securities.
struct NewsMatcher {
    private final class Node {
        var children:[Character:Node]=[:]
        var word:String?
    }
    private let root=Node()
    init(words:[String]) {
        for raw in words {
            let word=NewsTickerDirectory.normalize(raw).uppercased()
            guard word.count>=2 || (word.count==1 && word.first?.asciiValue.map { (65...90).contains($0) } == true) else { continue }
            var node=root
            for c in word {
                if node.children[c]==nil { node.children[c]=Node() }
                node=node.children[c]!
            }
            node.word=word
        }
    }
    func matches(_ text:String) -> Bool {
        let original=Array(NewsTickerDirectory.normalize(text))
        let upper=Array(String(original).uppercased())
        guard original.count==upper.count else { return false }
        for i in upper.indices {
            var node=root, j=i
            while j<upper.count, let next=node.children[upper[j]] {
                node=next; j+=1
                if let word=node.word, NewsTickerDirectory.accept(original,upper,i,j,word) { return true }
            }
        }
        return false
    }
}
