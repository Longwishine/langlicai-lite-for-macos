import XCTest
@testable import NativeLite

final class AndroidWeatherParityTests:XCTestCase {
    func testAndroidWeatherScoring() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_WEATHER_ORACLE"] else {
            throw XCTSkip("Run scripts/test-weather-parity.sh with the Android source")
        }
        let rows=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        XCTAssertEqual(rows.count,512)
        for (index,row) in rows.enumerated() {
            let fields=row.split(separator:"|",omittingEmptySubsequences:false)
            guard fields.count==10 else { XCTFail("case \(index)"); continue }
            let samples:[(Double,Double)]=fields[1].split(separator:";").compactMap { pair in
                let parts=pair.split(separator:",")
                guard parts.count==2, let change=Double(parts[0]), let weight=Double(parts[1]) else { return nil }
                return (change,weight)
            }
            let score=WeatherScore.calculate(samples,holdings:fields[0]=="true")
            let count=Int(fields[3]) ?? -1
            if count==0 {
                XCTAssertNil(score,"case \(index)")
                XCTAssertNil(WeatherDistribution(samples),"case \(index)")
                continue
            }
            let actual=try XCTUnwrap(score,"case \(index)")
            let distribution=try XCTUnwrap(WeatherDistribution(samples),"case \(index)")
            XCTAssertEqual(actual.temperature,Int(fields[2]),"case \(index)")
            XCTAssertEqual(actual.count,count,"case \(index)")
            XCTAssertEqual(distribution.positive,Int(fields[4]),"case \(index)")
            XCTAssertEqual(actual.title,String(fields[9]),"case \(index)")
            for (value,field) in [(actual.average,5),(distribution.worst,6),(distribution.dispersion,7),(distribution.largestWeight,8)] {
                let expected=try XCTUnwrap(Double(fields[field]),"case \(index)")
                XCTAssertEqual(value,expected,accuracy:max(1,abs(expected))*1e-10,"case \(index), field \(field)")
            }
        }
    }
}
