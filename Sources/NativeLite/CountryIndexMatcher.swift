import Foundation

struct NewsIndexCapsule: Identifiable {
    let flagCode:String
    let label:String
    let indexCode:String
    let indexName:String
    var id:String { indexCode }
    var flag:String {
        String(String.UnicodeScalarView(flagCode.unicodeScalars.compactMap { UnicodeScalar(127397 + Int($0.value)) }))
    }
}
enum CountryIndexMatcher {
    private struct Rule {
        let capsule:NewsIndexCapsule
        let patterns:[NSRegularExpression]
        init(_ flag:String,_ label:String,_ code:String,_ name:String,_ expressions:[(String,Bool)]) {
            capsule=NewsIndexCapsule(flagCode:flag,label:label,indexCode:code,indexName:name)
            patterns=expressions.compactMap { try? NSRegularExpression(pattern:$0.0,options:$0.1 ? [.caseInsensitive] : []) }
        }
    }
    private static let indexRules:[Rule] = [
        Rule("US", "纳指", "s_usIXIC", "纳斯达克综合", [(#"纳指|纳斯达克|\bNasdaq\b|\bIXIC\b|\bNDX\b"#, true)]),
        Rule("US", "道指", "s_usDJI", "道琼斯工业", [(#"道指|道琼斯|\bDow\s+Jones\b|\bDow\b|\bDJIA\b"#, true)]),
        Rule("US", "标普500", "s_usINX", "标普500", [(#"标普\s*500|标普|\bS&P\s*500\b|\bS&P\b|\bSPX\b"#, true)]),
        Rule("CN", "上证", "sh000001", "上证指数", [(#"上证指数|上证综指|上证|\bShanghai\s+Composite\b|\bSSE\b"#, true)]),
        Rule("CN", "沪深300", "sh000300", "沪深300", [(#"沪深\s*300|\bCSI\s*300\b"#, true)]),
        Rule("CN", "深证", "sz399001", "深证成指", [(#"深证成指|深成指|深指"#, true)]),
        Rule("CN", "创业板", "sz399006", "创业板指", [(#"创业板指|创业板"#, true)]),
        Rule("CN", "科创50", "sh000688", "科创50", [(#"科创\s*50|科创板|\bSTAR\s*50\b"#, true)]),
        Rule("HK", "恒指", "hkHSI", "恒生指数", [(#"恒生指数|恒指|\bHang\s+Seng\b|\bHSI\b"#, true)]),
        Rule("HK", "恒科", "hkHSTECH", "恒生科技", [(#"恒生科技|恒科指|\bHSTECH\b"#, true)]),
        Rule("TW", "台股加权", "gzTWII", "台湾加权", [(#"台湾加权|\bTAIEX\b|\bTWII\b"#, true)]),
        Rule("JP", "日经225", "gzN225", "日经225", [(#"日经\s*225|日经指数|日经|\bNikkei\b"#, true)]),
        Rule("KR", "韩国KOSPI", "gzKS11", "韩国综合", [(#"韩国综合|\bKOSPI\b"#, true)]),
        Rule("IN", "孟买30", "gzENSEX", "印度孟买SENSEX", [(#"\bSENSEX\b|孟买\s*30|\bNifty\b"#, true)]),
        Rule("SG", "海峡时报", "gzFTSTI", "富时海峡时报", [(#"海峡时报|\bSTI\b"#, true)]),
        Rule("GB", "富时100", "ukUKX", "富时100", [(#"富时\s*100|\bFTSE\s*100\b|\bFTSE\b"#, true)]),
        Rule("DE", "德国DAX", "ftDAX30", "德国DAX30", [(#"德国\s*DAX|\bDAX\b"#, true)]),
        Rule("FR", "法国CAC", "gzFCHI", "法国CAC40", [(#"法国\s*CAC|\bCAC\s*40\b"#, true)]),
        Rule("EU", "欧洲50", "ftE3X", "泛欧绩优300", [(#"欧洲斯托克|\bStoxx\s*50\b|\bEuro\s*Stoxx\b"#, true)]),
    ]
    private static let countryRules:[Rule] = [
        Rule("US", "美国", "s_usINX", "标普500", [(#"美国|美股|\bUnited\s+States\b|\bAmerica\b|\bAmerican\b"#, true),
            (#"(?<![A-Za-z])(?:U\.S\.A?\.?|USA|US)(?![A-Za-z])"#, false)]),
        Rule("CN", "中国", "sh000001", "上证指数", [(#"中国|A股|\bChina\b|\bChinese\b"#, true)]),
        Rule("HK", "中国香港", "hkHSI", "恒生指数", [(#"香港|港股|\bHong\s+Kong\b"#, true)]),
        Rule("TW", "中国台湾", "gzTWII", "台湾加权", [(#"台湾|台股|\bTaiwan\b"#, true)]),
        Rule("JP", "日本", "gzN225", "日经225", [(#"日本|日股|\bJapan\b|\bJapanese\b"#, true)]),
        Rule("KR", "韩国", "gzKS11", "韩国综合", [(#"韩国|韩股|\bSouth\s+Korea\b|\bKorea\b|\bKorean\b"#, true)]),
        Rule("IN", "印度", "gzENSEX", "印度孟买SENSEX", [(#"印度|\bIndia\b|\bIndian\b"#, true)]),
        Rule("SG", "新加坡", "gzFTSTI", "富时海峡时报", [(#"新加坡|\bSingapore\b"#, true)]),
        Rule("MY", "马来西亚", "ftFBMKLCI", "富时隆综", [(#"马来西亚|\bMalaysia\b"#, true)]),
        Rule("GB", "英国", "ukUKX", "富时100", [(#"英国|\bUnited\s+Kingdom\b|\bBritain\b|\bBritish\b"#, true),
            (#"(?<![A-Za-z])(?:U\.K\.|UK)(?![A-Za-z])"#, false)]),
        Rule("DE", "德国", "ftDAX30", "德国DAX30", [(#"德国|德股|\bGermany\b|\bGerman\b"#, true)]),
        Rule("FR", "法国", "gzFCHI", "法国CAC40", [(#"法国|\bFrance\b|\bFrench\b"#, true)]),
        Rule("IT", "意大利", "ftFTSEMIB", "富时意大利MIB", [(#"意大利|\bItaly\b|\bItalian\b"#, true)]),
        Rule("NL", "荷兰", "gzAEX", "荷兰AEX", [(#"荷兰|\bNetherlands\b|\bDutch\b"#, true)]),
        Rule("ES", "西班牙", "gzIBEX", "西班牙IBEX35", [(#"西班牙|\bSpain\b|\bSpanish\b"#, true)]),
        Rule("EU", "欧洲", "ftE3X", "泛欧绩优300", [(#"欧洲|欧元区|\bEurope\b|\bEuropean\b|\bEurozone\b"#, true)]),
        Rule("CA", "加拿大", "gzGSPTSE", "加拿大S&P/TSX", [(#"加拿大|\bCanada\b|\bCanadian\b"#, true)]),
        Rule("MX", "墨西哥", "gzMXX", "墨西哥MXX", [(#"墨西哥|\bMexico\b|\bMexican\b"#, true)]),
        Rule("AU", "澳大利亚", "gzS51", "标普澳交所200", [(#"澳大利亚|澳洲|\bAustralia\b|\bAustralian\b"#, true)]),
    ]
    static func detect(_ text:String, limit:Int=3) -> [NewsIndexCapsule] {
        guard !text.isEmpty, limit>0 else { return [] }
        let range=NSRange(text.startIndex..<text.endIndex,in:text)
        func first(_ rule:Rule) -> Int? {
            rule.patterns.compactMap { $0.firstMatch(in:text,range:range)?.range.location }.min()
        }
        var hits:[(Int,NewsIndexCapsule)]=[], indices=Set<String>(), flags=Set<String>()
        for rule in indexRules {
            guard let pos=first(rule), indices.insert(rule.capsule.indexCode).inserted else { continue }
            hits.append((pos,rule.capsule)); flags.insert(rule.capsule.flagCode)
        }
        for rule in countryRules {
            guard !flags.contains(rule.capsule.flagCode), let pos=first(rule),
                  indices.insert(rule.capsule.indexCode).inserted else { continue }
            hits.append((pos,rule.capsule)); flags.insert(rule.capsule.flagCode)
        }
        return hits.sorted { $0.0 < $1.0 }.prefix(limit).map { $0.1 }
    }
}
