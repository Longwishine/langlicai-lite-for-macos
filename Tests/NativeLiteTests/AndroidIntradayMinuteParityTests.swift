import XCTest
@testable import NativeLite

final class AndroidIntradayMinuteParityTests:XCTestCase {
    func testAndroidTradingMinuteOracle() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_INTRADAY_ORACLE"] else {
            throw XCTSkip("Run scripts/test-intraday-minute-parity.sh with the Android checkout")
        }
        let lines=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        XCTAssertEqual(lines.count,264)
        for line in lines {
            let fields=line.split(separator:"|")
            guard fields.count==3, let currency=Currency(rawValue:String(fields[0])),
                  let millis=Double(fields[1]), let expected=Int(fields[2]) else {
                XCTFail("Invalid oracle row"); continue
            }
            let date=Date(timeIntervalSince1970:millis/1000)
            XCTAssertEqual(CompactIntradayProjection.tradingMinute(date,currency:currency),expected,String(line))
        }
    }
}
