#if canImport(Vision)
import CoreGraphics
import CoreText
import Foundation
import XCTest
@testable import StrawOCR

/// Runs on Apple platforms only, on images drawn here.
final class VisionTextRecognizerTests: XCTestCase {
    private func picture(_ text: String) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 900, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 900, height: 200))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 96, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ]
        context.textPosition = CGPoint(x: 40, y: 60)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)), context)
        return try XCTUnwrap(context.makeImage())
    }

    func testReadsDrawnText() async throws {
        let result = try await VisionTextRecognizer().recognize(picture("HELLO 2026"))
        XCTAssertTrue(result.text.contains("HELLO"), result.text)
        XCTAssertTrue(result.text.contains("2026"), result.text)
        XCTAssertGreaterThan(result.confidence, 0)
        XCTAssertLessThanOrEqual(result.confidence, 1)
    }

    func testBlankImageHasNoLines() async throws {
        let result = try await VisionTextRecognizer().recognize(picture(" "))
        XCTAssertEqual(result.lines, [])
    }

    func testRejectsWhatIsNotAnImage() async {
        do {
            _ = try await VisionTextRecognizer().recognize(imageData: Data([1, 2, 3]))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? OCRError, .invalidImage)
        }
    }
}
#endif
