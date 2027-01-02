import XCTest
import CoreImage
import AppKit
@testable import NativeLite

final class NewsArtworkQRTests: XCTestCase {
    func testShareCodeEncodesHttpAndHttpsOnWhite() throws {
        for address in ["https://example.com/story", "http://example.com/news"] {
            let image = try XCTUnwrap(NewsArtwork.qr(try XCTUnwrap(URL(string: address))))
            var rect = CGRect(origin: .zero, size: image.size)
            let cg = try XCTUnwrap(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
            let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
            let codes = detector.features(in: CIImage(cgImage: cg)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
            XCTAssertTrue(codes.contains(address))
        }
    }
}
