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
        var document: [ScanBlock] = []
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
                document = group(lines)
                let text = lines.map(\.text).joined(separator: "\n")
                if !lines.isEmpty && !ScanText.fragmented(text) { return document }
            }
        }
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        if let russian = try? request.supportedRecognitionLanguages().first(where: { $0.hasPrefix("ru") }) {
            request.recognitionLanguages = [russian]
        }
        guard let lines = try? readLines(request, image), !lines.isEmpty else { return document }
        return coverGaps(group(readingOrder(lines)))
    }

    static func readingOrder(_ lines: [ScanBlock]) -> [ScanBlock] {
        var rows: [[ScanBlock]] = []
        for line in lines.sorted(by: { $0.bounds.midY > $1.bounds.midY }) {
            if let first = rows.last?.first,
               first.bounds.midY - line.bounds.midY < min(first.bounds.height, line.bounds.height) * 0.45 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.map { row in
            let parts = row.sorted { $0.bounds.minX < $1.bounds.minX }
            return ScanBlock(text: parts.map(\.text).joined(separator: " "),
                             bounds: parts.reduce(CGRect.null) { $0.union($1.bounds) })
        }
    }

    private static func readLines(_ request: VNRecognizeTextRequest, _ image: CGImage) throws -> [ScanBlock] {
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { line in
            guard let value = line.topCandidates(1).first else { return nil }
            return ScanBlock(text: value.string, bounds: line.boundingBox)
        }
    }

    // Expand only into nearby whitespace. Keep the original OCR text and reading order.
    static func coverGaps(_ blocks: [ScanBlock]) -> [ScanBlock] {
        blocks.enumerated().map { i, block in
            let box = block.bounds
            let above = i == 0 ? 1 : blocks[i - 1].bounds.minY
            let below = i + 1 == blocks.count ? 0 : blocks[i + 1].bounds.maxY
            let top = min(0.03, max(0, above - box.maxY) * (i == 0 ? 1 : 0.5))
            let bottom = min(0.03, max(0, box.minY - below) * (i + 1 == blocks.count ? 1 : 0.5))
            return ScanBlock(text: block.text, bounds: CGRect(x: 0, y: box.minY - bottom,
                                                              width: 1, height: box.height + top + bottom))
        }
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
                let heading = line.text.range(of: #"^\d{1,2}(?:\.\d+)?\s*\.?\s+\p{Lu}\p{Ll}{3,}"#, options: .regularExpression) != nil
                let newParagraph = last.bounds.height > 0.075 && box.height > 0.038 &&
                    box.minX < 0.16 && box.midY < last.bounds.minY
                if (heading && box.minX < 0.3 && box.midY < last.bounds.minY) || newParagraph {
                    groups.append(line)
                    continue
                }
                let gap = last.bounds.minY - box.maxY
                let combined = last.bounds.union(box)
                if gap < 0.032 && (combined.height < 0.145 || (combined.height < 0.19 && box.maxY > last.bounds.minY + 0.004)) {
                    groups[groups.count - 1] = ScanBlock(text: last.text + "\n" + line.text, bounds: combined)
                    continue
                }
            }
            groups.append(line)
        }
        let bands = groups.map { block in
            let band = CGRect(x: 0, y: block.bounds.minY, width: 1, height: block.bounds.height)
            return ScanBlock(text: block.text, bounds: band.insetBy(dx: 0, dy: -0.009).intersection(unit))
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--trace-blocks") {
            for (stage, items) in [("line", lines), ("group", groups), ("band", bands)] {
                for item in items {
                    let r = item.bounds
                    print("SCAN_BOX", stage, r.minX, r.minY, r.width, r.height)
                }
            }
            fflush(stdout)
        }
        #endif
        return bands
    }
}
