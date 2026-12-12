import ImageIO
import Foundation
import Vision

enum TextRecognizer {
    static func recognize(_ image: Data, languageCorrection: Bool = true) async throws -> String {
        if #available(iOS 26, macOS 26, *) {
            do {
                return try await recognizeDocument(image, languageCorrection: languageCorrection)
            } catch {
                try Task.checkCancellation()
                // The document recognizer can fail to initialize on some systems.
            }
        }

        return try await recognizeText(image, languageCorrection: languageCorrection)
    }

    @available(iOS 26, macOS 26, *)
    private static func recognizeDocument(_ image: Data, languageCorrection: Bool) async throws -> String {
        var request = RecognizeDocumentsRequest()
        let supported = request.supportedRecognitionLanguages
        let preferred = ["ru", "en"].compactMap { language in
            supported.first { $0.languageCode?.identifier == language }
        }
        if !preferred.isEmpty { request.textRecognitionOptions.recognitionLanguages = preferred }
        request.textRecognitionOptions.useLanguageCorrection = languageCorrection
        request.textRecognitionOptions.automaticallyDetectLanguage = false
        request.textRecognitionOptions.maximumCandidateCount = 1
        request.barcodeDetectionOptions.enabled = false

        return try await request.perform(on: image)
            .map { $0.document.text.transcript }
            .joined(separator: "\n")
    }

    private static func recognizeText(_ image: Data, languageCorrection: Bool) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = languageCorrection
            let supported = try request.supportedRecognitionLanguages()
            let preferred = ["ru", "en"].compactMap { language in
                supported.first { $0 == language || $0.hasPrefix(language + "-") }
            }
            if !preferred.isEmpty { request.recognitionLanguages = preferred }
            try VNImageRequestHandler(data: image).perform([request])
            return (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
        }.value
    }
}

struct ScanBlock: Identifiable {
    let id = UUID()
    var text: String
    let bounds: CGRect // Vision coordinates, bottom-left origin

    func crop(from image: CGImage) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let rect = CGRect(x: bounds.minX * w, y: (1 - bounds.maxY) * h,
                          width: bounds.width * w, height: bounds.height * h)
        return image.cropping(to: rect.integral.intersection(CGRect(x: 0, y: 0, width: w, height: h)))
    }
}

extension TextRecognizer {
    static func blocks(_ data: Data) async throws -> [ScanBlock] {
        guard let image = normalizedImage(data) else { throw CocoaError(.fileReadCorruptFile) }
        if #available(iOS 26, *) {
            var request = RecognizeDocumentsRequest()
            request.textRecognitionOptions.recognitionLanguages = request.supportedRecognitionLanguages.filter {
                ["ru", "en"].contains($0.languageCode?.identifier ?? "")
            }
            request.textRecognitionOptions.automaticallyDetectLanguage = false
            request.barcodeDetectionOptions.enabled = false
            if let docs = try? await request.perform(on: image) {
                let lines = docs.flatMap { $0.document.text.lines }.map {
                    ScanBlock(text: $0.transcript, bounds: $0.boundingBox.cgRect)
                }
                if !lines.isEmpty { return group(lines) }
            }
        }
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = try request.supportedRecognitionLanguages().filter {
            $0.hasPrefix("ru") || $0.hasPrefix("en")
        }
        try VNImageRequestHandler(cgImage: image).perform([request])
        return group((request.results ?? []).compactMap { line in
            guard let value = line.topCandidates(1).first else { return nil }
            return ScanBlock(text: value.string, bounds: line.boundingBox)
        })
    }

    static func normalizedImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3000
        ] as CFDictionary)
    }

    static func group(_ lines: [ScanBlock]) -> [ScanBlock] {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        var groups: [ScanBlock] = []
        for line in lines where !line.text.isEmpty {
            let box = line.bounds
            if let last = groups.last {
                let gap = last.bounds.minY - box.maxY
                let combined = last.bounds.union(box)
                if gap < 0.032 && (combined.height < 0.145 || box.maxY > last.bounds.minY + 0.004) {
                    groups[groups.count - 1] = ScanBlock(text: last.text + "\n" + line.text, bounds: combined)
                    continue
                }
            }
            groups.append(line)
        }
        return groups.map { block in
            let band = CGRect(x: 0, y: block.bounds.minY, width: 1, height: block.bounds.height)
            return ScanBlock(text: block.text, bounds: band.insetBy(dx: 0, dy: -0.009).intersection(unit))
        }
    }
}
