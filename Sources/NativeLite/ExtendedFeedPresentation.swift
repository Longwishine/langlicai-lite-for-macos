import Foundation

enum ExtendedFeedProvider:String,CaseIterable {
    case baidu, eastmoney, boats, tencent
    var title:String {
        switch self {
        case .baidu: return "百度股市通"
        case .eastmoney: return "东方财富"
        case .boats: return "BOATS"
        case .tencent: return "腾讯自选股"
        }
    }
    var role:String {
        switch self {
        case .baidu: return "首选"
        case .eastmoney: return "备用"
        case .boats: return "夜盘补价 · 可能需海外网络"
        case .tencent: return "补价"
        }
    }
    func matches(_ mark:ExtendedMark) -> Bool {
        switch self {
        case .baidu: return mark.source=="百度股市通" && !mark.snapshot
        case .eastmoney: return mark.source.hasPrefix("东方财富") && mark.snapshot
        case .boats: return mark.source=="BOATS" && !mark.snapshot
        case .tencent: return mark.source=="腾讯自选股" && !mark.snapshot
        }
    }
    static func forPhase(_ phase:ExchangeCalendar.Phase) -> [Self] {
        phase == .night ? [.baidu,.eastmoney,.boats,.tencent] : [.baidu,.eastmoney,.tencent]
    }
}

/// Only explicit provider evidence can establish a no-trade result.
enum ExtendedFeedEvidence:String,Equatable {
    case trade, snapshot, noTrade, noNight, unavailable
}

struct ExtendedFeedPresentation:Equatable {
    let status:String
    let detail:String
    let positive:Bool

    static func make(provider:ExtendedFeedProvider,phase:ExchangeCalendar.Phase,active:Bool,
                     advanced:Bool,expected:Int,marks:[ExtendedMark],evidence:[ExtendedFeedEvidence],requested:Bool) -> Self {
        guard active else { return .init(status:"非时段",detail:provider.role,positive:false) }
        guard advanced else { return .init(status:"仅盘中",detail:provider.role,positive:false) }
        guard expected>0 else { return .init(status:"无美股",detail:provider.role,positive:false) }
        let adopted=marks.filter { $0.phase==phase && provider.matches($0) }
        var details=[provider.role]
        let counts:[(ExtendedFeedEvidence,String)]=[(.trade,"成交"),(.snapshot,"快照"),(.noTrade,"暂无成交"),
                                                 (.noNight,"无夜盘"),(.unavailable,"不可用")]
        for (kind,label) in counts {
            let n=evidence.filter {$0==kind}.count
            if n>0 { details.append("\(label) \(n)") }
        }
        if !adopted.isEmpty {
            if provider == .eastmoney { details.append("无成交时间") }
            return .init(status:provider == .eastmoney ? "快照 \(adopted.count)/\(expected)" : "采用 \(adopted.count)/\(expected)",
                         detail:details.joined(separator:" · "),positive:provider != .eastmoney)
        }
        let status:String
        if evidence.count==expected && evidence.allSatisfy({$0 == .noNight}) { status="无夜盘" }
        else if evidence.count==expected && evidence.allSatisfy({$0 == .noTrade}) { status="暂无成交" }
        else if evidence.count==expected && evidence.allSatisfy({$0 == .unavailable}) { status="不可用" }
        else if evidence.contains(.snapshot) { status="有快照" }
        else if evidence.contains(.trade) { status="有报价" }
        else { status=requested ? "未采用" : "待请求" }
        return .init(status:status,detail:details.joined(separator:" · "),positive:false)
    }
}
