import Foundation
import CoreFoundation

enum NightEvidenceSource:String,Codable,Hashable {
    case baidu, eastmoney, boats, tencent
}
enum NightEvidenceState:String,Codable {
    case trade, snapshot, noTrade, noNight, unavailable
}
enum NightEvidenceStatus:String,Codable {
    case trading, snapshot, noTrade, unavailable
}

/// A report belongs to one overnight window. Missing responses never prove no trade.
struct NightEvidenceReport:Codable,Equatable {
    let windowStart:Date
    let windowEnd:Date
    let observedAt:Date
    let sources:[NightEvidenceSource:NightEvidenceState]
    var status:NightEvidenceStatus {
        if sources.values.contains(.trade) { return .trading }
        if sources.values.contains(.snapshot) { return .snapshot }
        if sources[.baidu] == .noTrade && sources[.eastmoney] == .noTrade && sources[.boats] == .noTrade {
            return .noTrade
        }
        return .unavailable
    }
    func isCurrent(at now:Date) -> Bool {
        guard now>=windowStart, now<windowEnd, observedAt>=windowStart, observedAt<=now,
              now.timeIntervalSince(observedAt)<=120,
              let window=BoatsBatchQuotes.window(at:now) else { return false }
        return window.start==windowStart && window.end==windowEnd
    }
    static func make(sources:[NightEvidenceSource:NightEvidenceState],now:Date) -> Self? {
        guard let window=BoatsBatchQuotes.window(at:now) else { return nil }
        return Self(windowStart:window.start,windowEnd:window.end,observedAt:now,sources:sources)
    }
}

/// Each symbol owns its collector. Independent source tasks can safely report
/// their evidence without sharing mutable dictionaries.
actor NightEvidenceCollector {
    private var values:[NightEvidenceSource:NightEvidenceState]=[:]
    func record(_ source:NightEvidenceSource,_ state:NightEvidenceState) { values[source]=state }
    func snapshot() -> [NightEvidenceSource:NightEvidenceState] { values }
}

enum NightEvidencePolicy {
    static func baiduNoTrade(data:[String:Any]) -> Bool {
        func scalar(_ value:Any?) -> String? {
            if let text=value as? String { return text }
            if let number=value as? NSNumber,
               CFGetTypeID(number) != CFBooleanGetTypeID() { return number.stringValue }
            return nil
        }
        guard let sessions=data["sessionQuote"] as? [String:Any], let night=sessions["night"] as? [String:Any],
              scalar(night["type"])=="3",
              night["tradeSection"] as? String=="NIGHT",
              night["price"] as? String=="--", scalar(night["timestamp"])=="0",
              let details=data["detailInfos"] as? [Any], details.isEmpty else { return false }
        return true
    }
    static func eastmoneyState(data:Data,symbol:String,market:Int,now:Date) -> NightEvidenceState {
        guard let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any], root["rc"] as? Int==0,
              let row=root["data"] as? [String:Any],
              (row["f57"] as? String)?.uppercased()==symbol.replacingOccurrences(of:".",with:"_").uppercased(),
              row["f107"] as? Int==market, let precision=row["f59"] as? Int, (0...8).contains(precision),
              ExchangeCalendar.phase(now) == .night, row["f833"] as? Int==2 else { return .unavailable }
        guard let regularStamp=row["f86"] as? NSNumber, let day=ExchangeCalendar.latestClosed(now,.usd) else { return .unavailable }
        let close=ExchangeCalendar.close(day,.usd), stamp=Date(timeIntervalSince1970:regularStamp.doubleValue)
        guard stamp>=close.addingTimeInterval(-60), stamp<=now,
              ExchangeCalendar.calendar(.usd).isDate(stamp,inSameDayAs:day) else { return .unavailable }
        func text(_ key:String) -> String { row[key].map {String(describing:$0)} ?? "" }
        if let price=Decimal(string:text("f826")), price>0 { return .snapshot }
        let empty=Set(["-","--","0"])
        return ["f826","f827","f828"].allSatisfy {empty.contains(text($0))} ? .noTrade : .unavailable
    }
    static func boatsState(ticker:String,fields:[String:Double]?,window:BoatsBatchQuotes.Window,now:Date) -> NightEvidenceState {
        guard ticker.hasPrefix("BOATS:") else { return .unavailable }
        guard let fields else { return .noNight }
        guard let seconds=fields["lp_time"], seconds.isFinite, seconds>0 else { return .unavailable }
        let time=Date(timeIntervalSince1970:seconds)
        guard time>=window.start, time<=now, time<window.end else { return .unavailable }
        if fields["volume"]==0 { return .noTrade }
        if let volume=fields["volume"], volume>0, let price=fields["lp"], price>0 { return .trade }
        return .unavailable
    }
}
