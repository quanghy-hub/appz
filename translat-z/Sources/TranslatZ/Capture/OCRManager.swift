import AppKit
@preconcurrency import Vision

public enum OCRManager {
    private static let maximumTextRecognitionDimension = 3600

    /// Resumes a `CheckedContinuation` at most once and lets task cancellation unblock it.
    private final class ContinuationBox<Success: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Success, Error>?
        private var didCancel = false

        func attach(_ continuation: CheckedContinuation<Success, Error>) {
            lock.lock()
            self.continuation = continuation
            let cancelImmediately = didCancel
            lock.unlock()
            if cancelImmediately {
                cancel()
            }
        }

        func cancel() {
            lock.lock()
            didCancel = true
            let continuation = continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(throwing: CancellationError())
        }

        func resume(with result: Result<Success, Error>) {
            lock.lock()
            let continuation = continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(with: result)
        }
    }

    public static let defaultRecognitionLanguages = ["vi-VN", "en-US"]

    public static func recognizeText(
        in image: NSImage,
        languages: [String]? = defaultRecognitionLanguages
    ) async throws -> String {
        guard let cgImage = preparedCGImage(from: image, maxPixelDimension: maximumTextRecognitionDimension) else {
            throw NSError(domain: "OCRManager", code: 400, userInfo: [NSLocalizedDescriptionKey: L10n.string("capture.ocr.imageUnreadable")])
        }

        return try await recognizeText(
            in: cgImage,
            recognitionLevel: .accurate,
            usesLanguageCorrection: true,
            languages: languages
        )
    }

    private static func recognizeText(
        in cgImage: CGImage,
        recognitionLevel: VNRequestTextRecognitionLevel,
        usesLanguageCorrection: Bool,
        languages: [String]? = defaultRecognitionLanguages
    ) async throws -> String {
        let box = ContinuationBox<String>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                box.attach(continuation)
                let request = VNRecognizeTextRequest { request, error in
                    if let error {
                        box.resume(with: .failure(error))
                        return
                    }

                    let observations = request.results as? [VNRecognizedTextObservation] ?? []
                    // Vision bounding boxes have origin at bottom-left: y=0 at bottom, y=1 at top.
                    // Sort top-to-bottom (descending boundingBox.origin.y), then left-to-right (ascending boundingBox.origin.x).
                    let sortedObservations = observations.sorted { lhs, rhs in
                        // If observations are roughly on the same line, compare x
                        let lhsY = lhs.boundingBox.origin.y
                        let rhsY = rhs.boundingBox.origin.y
                        let yThreshold: CGFloat = 0.02
                        if abs(lhsY - rhsY) > yThreshold {
                            return lhsY > rhsY
                        }
                        return lhs.boundingBox.origin.x < rhs.boundingBox.origin.x
                    }

                    let text = sortedObservations
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")

                    box.resume(with: .success(text))
                }

                request.recognitionLevel = recognitionLevel
                request.usesLanguageCorrection = usesLanguageCorrection
                request.automaticallyDetectsLanguage = true
                if let languages {
                    request.recognitionLanguages = languages
                }

                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                        try handler.perform([request])
                    } catch {
                        box.resume(with: .failure(error))
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    public static func recognizeQRCode(in image: NSImage) async throws -> String? {
        guard let cgImage = preparedCGImage(from: image, maxPixelDimension: 1600) else {
            throw NSError(domain: "OCRManager", code: 400, userInfo: [NSLocalizedDescriptionKey: L10n.string("capture.ocr.imageUnreadable")])
        }

        let box = ContinuationBox<String?>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                box.attach(continuation)
                let request = VNDetectBarcodesRequest { request, error in
                    if let error {
                        box.resume(with: .failure(error))
                        return
                    }

                    let observations = request.results as? [VNBarcodeObservation] ?? []
                    box.resume(with: .success(observations.compactMap(\.payloadStringValue).first))
                }

                request.symbologies = [.qr]

                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                        try handler.perform([request])
                    } catch {
                        box.resume(with: .failure(error))
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    static func preparedCGImage(from image: NSImage, maxPixelDimension: Int) -> CGImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let largestDimension = max(source.width, source.height)
        guard largestDimension > maxPixelDimension else {
            return source
        }

        let scale = CGFloat(maxPixelDimension) / CGFloat(largestDimension)
        let width = max(1, Int(CGFloat(source.width) * scale))
        let height = max(1, Int(CGFloat(source.height) * scale))

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return source
        }

        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
