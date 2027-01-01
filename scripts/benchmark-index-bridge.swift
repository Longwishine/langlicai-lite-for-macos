import Foundation
for n in [390,1500,3000] {
 let values=Array(repeating:100.0,count:n)
 let data=try JSONSerialization.data(withJSONObject:["open":values,"high":values,"low":values,"close":values])
 let quote=try JSONSerialization.jsonObject(with:data) as! [String:Any]
 let closes=quote["close"] as! [Any]
 var checksum=0.0
 var start=ProcessInfo.processInfo.systemUptime
 for i in 0..<n {
  func value(_ key:String) -> Double {
   guard let a=quote[key] as? [Any],i<a.count,let v=a[i] as? Double,v>0 else { return 100 }
   return v
  }
  checksum += value("open")+value("high")+value("low")
 }
 let old=ProcessInfo.processInfo.systemUptime-start
 start=ProcessInfo.processInfo.systemUptime
 let opens=quote["open"] as? [Any], highs=quote["high"] as? [Any], lows=quote["low"] as? [Any]
 for i in 0..<n {
  func value(_ a:[Any]?) -> Double {
   guard let a,i<a.count,let v=a[i] as? Double,v>0 else { return 100 }
   return v
  }
  checksum += value(opens)+value(highs)+value(lows)
 }
 let new=ProcessInfo.processInfo.systemUptime-start
 print("points=\(closes.count) old_ms=\(old*1000) new_ms=\(new*1000) checksum=\(checksum)")
}
