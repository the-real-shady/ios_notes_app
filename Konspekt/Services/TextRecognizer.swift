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
