import AppKit
@preconcurrency import Vision

public enum OCRManager {
    private static let maximumTextRecognitionDimension = 3600

    /// Resumes a `CheckedContinuation` at most once and lets task cancellation unblock it.
    private final class ContinuationBox<Success: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Success, Error>?
        private var request: VNRequest?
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

        func attachRequest(_ request: VNRequest) {
            lock.lock()
            let cancelImmediately = didCancel
            self.request = request
            lock.unlock()
            if cancelImmediately {
                request.cancel()
            }
        }

        func cancel() {
            lock.lock()
            didCancel = true
            let request = request
            self.request = nil
            let continuation = continuation
            self.continuation = nil
            lock.unlock()
            request?.cancel()
            continuation?.resume(throwing: CancellationError())
        }

        func resume(with result: Result<Success, Error>) {
            lock.lock()
            request = nil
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
                    let items = observations.compactMap { observation -> (text: String, origin: CGPoint)? in
                        guard let text = observation.topCandidates(1).first?.string else { return nil }
                        return (text: text, origin: observation.boundingBox.origin)
                    }
                    box.resume(with: .success(Self.formatLines(items)))
                }

                request.recognitionLevel = recognitionLevel
                request.usesLanguageCorrection = usesLanguageCorrection
                request.automaticallyDetectsLanguage = true
                if let languages {
                    request.recognitionLanguages = languages
                }
                box.attachRequest(request)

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
        guard let cgImage = preparedCGImage(from: image, maxPixelDimension: 2400) else {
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
                box.attachRequest(request)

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

    /// Sorts Vision text observations (bottom-left origin) top-to-bottom using row anchor y
    /// (strict weak ordering), sorts each row left-to-right, joins words with " " and rows with "\n".
    static func formatLines(_ items: [(text: String, origin: CGPoint)], yThreshold: CGFloat = 0.02) -> String {
        let byY = items.sorted {
            if $0.origin.y != $1.origin.y { return $0.origin.y > $1.origin.y }
            return $0.origin.x < $1.origin.x
        }
        var rows: [[(text: String, origin: CGPoint)]] = []
        for item in byY {
            if let lastRow = rows.last,
               let anchorY = lastRow.first?.origin.y,
               abs(anchorY - item.origin.y) <= yThreshold
            {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { row in
            row.sorted { $0.origin.x < $1.origin.x }
                .map(\.text)
                .joined(separator: " ")
        }.joined(separator: "\n")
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
