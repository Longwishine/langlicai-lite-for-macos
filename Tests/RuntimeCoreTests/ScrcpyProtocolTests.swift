import Foundation
import RuntimeCore
import XCTest

final class ScrcpyProtocolTests: XCTestCase {
    func testEncodeTouchEventLengthAndFields() {
        let data = ScrcpyProtocol.encodeTouchEvent(
            action: ScrcpyProtocol.touchActionDown,
            pointerId: -1,
            x: 800,
            y: 600,
            width: 1600,
            height: 1200,
            pressure: 0xFFFF,
            actionButton: 1,
            buttons: 1
        )
        XCTAssertEqual(data.count, 32)
        XCTAssertEqual(data[0], ScrcpyProtocol.controlTypeInjectTouchEvent)
        XCTAssertEqual(data[1], ScrcpyProtocol.touchActionDown)
    }

    func testEncodeScrollEventLengthAndFields() {
        let data = ScrcpyProtocol.encodeScrollEvent(
            x: 400,
            y: 300,
            width: 1600,
            height: 1200,
            hScrollNormalized: 0.0,
            vScrollNormalized: -0.5,
            buttons: 0
        )
        XCTAssertEqual(data.count, 21)
        XCTAssertEqual(data[0], ScrcpyProtocol.controlTypeInjectScrollEvent)
    }

    func testEncodeStartAppPacket() {
        let data = ScrcpyProtocol.encodeStartApp("com.langlicai.portfolio")
        XCTAssertEqual(data[0], ScrcpyProtocol.controlTypeStartApp)
        XCTAssertEqual(Int(data[1]), "com.langlicai.portfolio".utf8.count)
        XCTAssertEqual(data.count, 2 + "com.langlicai.portfolio".utf8.count)
    }

    func testSplitAnnexBNALUs() {
        let packet = Data([
            0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0x00, 0x1E,
            0x00, 0x00, 0x00, 0x01, 0x68, 0xCE, 0x38, 0x80,
            0x00, 0x00, 0x01, 0x65, 0x88, 0x84
        ])
        let nalus = ScrcpyProtocol.splitAnnexBNALUs(packet)
        XCTAssertEqual(nalus.count, 3)
        XCTAssertEqual(nalus[0][0] & 0x1F, 7) // SPS
        XCTAssertEqual(nalus[1][0] & 0x1F, 8) // PPS
        XCTAssertEqual(nalus[2][0] & 0x1F, 5) // IDR
    }
}
