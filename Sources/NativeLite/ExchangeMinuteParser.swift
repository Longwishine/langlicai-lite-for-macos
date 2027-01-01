import Foundation

/// Parses Tencent's yyyyMMdd + HHmm timestamps without constructing a date formatter per response.
struct ExchangeMinuteParser {
    private let calendar:Calendar
    private let day:Date
    private let stableOffset:Bool

    private static func digits<S:StringProtocol>(_ text:S,count:Int) -> Int? {
        guard text.utf8.count==count else { return nil }
        var value=0
        for byte in text.utf8 {
            guard (48...57).contains(byte) else { return nil }
            value=value*10+Int(byte-48)
        }
        return value
    }
    init?(date:String,calendar:Calendar) {
        let bytes=Array(date.utf8)
        guard bytes.count==8, bytes.allSatisfy({(48...57).contains($0)}),
              let year=Self.digits(String(decoding:bytes[0..<4],as:UTF8.self),count:4),
              let month=Self.digits(String(decoding:bytes[4..<6],as:UTF8.self),count:2),
              let dateNumber=Self.digits(String(decoding:bytes[6..<8],as:UTF8.self),count:2),
              let start=calendar.date(from:DateComponents(year:year,month:month,day:dateNumber)),
              calendar.component(.year,from:start)==year, calendar.component(.month,from:start)==month,
              calendar.component(.day,from:start)==dateNumber else { return nil }
        self.calendar=calendar
        let dayStart=calendar.startOfDay(for:start)
        day=dayStart
        let tomorrow=calendar.date(byAdding:.day,value:1,to:dayStart) ?? dayStart
        stableOffset=calendar.timeZone.secondsFromGMT(for:dayStart)==calendar.timeZone.secondsFromGMT(for:tomorrow.addingTimeInterval(-1))
    }
    func time<S:StringProtocol>(_ hhmm:S) -> Date? {
        guard let number=Self.digits(hhmm,count:4) else { return nil }
        let hour=number/100, minute=number%100
        guard hour<24, minute<60 else { return nil }
        if stableOffset { return day.addingTimeInterval(Double(hour*60+minute)*60) }
        guard let result=calendar.date(bySettingHour:hour,minute:minute,second:0,of:day),
              calendar.isDate(result,inSameDayAs:day), calendar.component(.hour,from:result)==hour,
              calendar.component(.minute,from:result)==minute else { return nil }
        return result
    }
}
