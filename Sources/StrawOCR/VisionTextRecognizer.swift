#if canImport(Vision)
import Foundation
import ImageIO
import Vision

/// On-device text recognition with Apple Vision (iOS 15+, macOS 12+). Nothing leaves the device.
public struct VisionTextRecognizer: TextRecognizing {
    public init() {}

    /// Any format ImageIO reads; the orientation stored in the file is honoured.
    public func recognize(imageData: Data, options: OCROptions = OCROptions()) async throws -> OCRResult {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw OCRError.invalidImage }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        return try await recognize(image, orientation: orientation, options: options)
    }

    public func recognize(_ image: CGImage, orientation: CGImagePropertyOrientation = .up,
                          options: OCROptions = OCROptions()) async throws -> OCRResult {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = options.level == .fast ? .fast : .accurate
        request.usesLanguageCorrection = options.usesLanguageCorrection
        // What is supported depends on the system version and the level.
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let languages = options.languages.filter(supported.contains)
        if !languages.isEmpty { request.recognitionLanguages = languages }

        let job = Job(request: request, image: image, orientation: orientation)
        let lines = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<[OCRLine], Error>) in
                // `perform` blocks, so it stays off the caller's thread.
                DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try job.run() }) }
            }
        } onCancel: {
            job.request.cancel()
        }
        try Task.checkCancellation()
        return OCRResult(lines: lines).filtered(minimumConfidence: options.minimumConfidence)
    }

    /// One request and its image. Used by a single queue; only `cancel()` is called from elsewhere.
    private final class Job: @unchecked Sendable {
        let request: VNRecognizeTextRequest
        private let image: CGImage
        private let orientation: CGImagePropertyOrientation

        init(request: VNRecognizeTextRequest, image: CGImage, orientation: CGImagePropertyOrientation) {
            self.request = request
            self.image = image
            self.orientation = orientation
        }

        func run() throws -> [OCRLine] {
            do {
                try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
            } catch {
                throw OCRError.recognitionFailed(error.localizedDescription)
            }
            return (request.results ?? []).compactMap { observation in
                guard let best = observation.topCandidates(1).first else { return nil }
                // Vision measures from the bottom left.
                let box = observation.boundingBox
                return OCRLine(text: best.string, confidence: Double(best.confidence),
                               box: OCRRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            }
        }
    }
}
#endif
