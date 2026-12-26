#if canImport(UIKit)
import UIKit
import Vision

/// 傳入圖片，輸出辨識到的文字（每行一列；沒有文字回傳空字串）。iOS 15+，只在本機處理。
public func imageToText(_ image: UIImage) async throws -> String {
    guard let cgImage = image.cgImage else { return "" }
    let orientation: CGImagePropertyOrientation
    switch image.imageOrientation {
    case .up: orientation = .up
    case .down: orientation = .down
    case .left: orientation = .left
    case .right: orientation = .right
    case .upMirrored: orientation = .upMirrored
    case .downMirrored: orientation = .downMirrored
    case .leftMirrored: orientation = .leftMirrored
    case .rightMirrored: orientation = .rightMirrored
    @unknown default: orientation = .up
    }
    return try await withCheckedThrowingContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hant", "en-US"]
            do {
                try VNImageRequestHandler(cgImage: cgImage, orientation: orientation).perform([request])
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                done.resume(returning: lines.joined(separator: "\n"))
            } catch {
                done.resume(throwing: error)
            }
        }
    }
}
#endif
