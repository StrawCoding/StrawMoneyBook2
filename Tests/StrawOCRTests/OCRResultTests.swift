import XCTest
@testable import StrawOCR

final class OCRResultTests: XCTestCase {
    private func line(_ text: String, _ confidence: Double, x: Double = 0, y: Double) -> OCRLine {
        OCRLine(text: text, confidence: confidence, box: OCRRect(x: x, y: y, width: 0.3, height: 0.1))
    }

    func testReadingOrder() {
        let result = OCRResult(lines: [line("c", 1, y: 0.5), line("b", 1, x: 0.6, y: 0.11), line("a", 1, x: 0.1, y: 0.12)])
        XCTAssertEqual(result.text, "a\nb\nc")
    }

    func testConfidenceIsWeightedByCharacters() {
        let result = OCRResult(lines: [line("abc", 0.9, y: 0), line("d", 0.1, y: 0.5)])
        XCTAssertEqual(result.confidence, 0.7, accuracy: 1e-9)
        XCTAssertEqual(OCRResult(lines: []).confidence, 0)
    }

    func testFilteringAndClamping() {
        let result = OCRResult(lines: [line("keep", 2, y: 0), line("drop", -1, y: 0.5)])
        XCTAssertEqual(result.lines.map(\.confidence), [1, 0])
        XCTAssertEqual(result.filtered(minimumConfidence: 0.5).text, "keep")
    }
}
