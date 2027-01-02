import XCTest
@testable import NativeLite

final class SessionClockParityTests:XCTestCase {
    func testAndroidClockOracle() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_CLOCK_ORACLE"] else {
            throw XCTSkip("Run scripts/test-session-clock-parity.sh with the Android source")
        }
        let lines=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        XCTAssertGreaterThan(lines.count,10_000)
        var mismatches=0
        for line in lines {
            let f=line.split(separator:"|").map(String.init)
            guard f.count==4, let ms=Double(f[0]) else { XCTFail("Invalid oracle row"); continue }
            let date=Date(timeIntervalSince1970:ms/1000)
            let phase=ExchangeCalendar.phase(date).rawValue
            let window=ExchangeCalendar.weekendWindow(date)
            let actual=[phase,window.map {String(Int64($0.0.timeIntervalSince1970*1000))} ?? "-",
                        window.map {String(Int64($0.1.timeIntervalSince1970*1000))} ?? "-"]
            if actual != Array(f.dropFirst()) {
                if mismatches<12 { XCTFail("Clock \(f[0]): Swift \(actual), Android \(Array(f.dropFirst()))") }
                mismatches+=1
            }
        }
        XCTAssertEqual(mismatches,0)
    }
}
