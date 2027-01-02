import Foundation
// Synthetic selection-only benchmark. Input is sorted and grouped by day.
// This excludes networking, JSON parsing and chart rendering.
let calendar:Calendar = { var c=Calendar(identifier:.gregorian); c.timeZone=TimeZone(identifier:"America/New_York")!; return c }()
let start=calendar.date(from:DateComponents(year:2026,month:6,day:1,hour:9,minute:30))!
let days=(0..<5).map { d in (0..<391).map { start.addingTimeInterval(Double(d*86400+$0*60)) } }
let points=days.flatMap {$0}
func oldSelection(_ points:[Date]) -> [Date] {
 let days=Set(points.map {calendar.startOfDay(for:$0)}).sorted()
 let allowed=Set(days.suffix(1))
 return points.filter {allowed.contains(calendar.startOfDay(for:$0))}
}
func newSelection(_ days:[[Date]]) -> [Date] {
 let validDays=Set(days.compactMap {$0.first.map {calendar.startOfDay(for:$0)}})
 guard let cutoff=validDays.max() else { return [] }
 return Array(days.flatMap {$0}.drop(while:{$0<cutoff}))
}
precondition(oldSelection(points)==newSelection(days))
for (name,op) in [("old",{oldSelection(points)}),("new",{newSelection(days)})] {
 let begin=ProcessInfo.processInfo.systemUptime
 var count=0
 for _ in 0..<20 { count+=op().count }
 print("\(name) \((ProcessInfo.processInfo.systemUptime-begin)*1000) ms, count \(count)")
}
