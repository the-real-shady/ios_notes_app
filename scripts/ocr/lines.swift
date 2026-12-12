import Foundation
import ImageIO
import Vision

for path in CommandLine.arguments.dropFirst() {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    var request = RecognizeDocumentsRequest()
    let preferred = request.supportedRecognitionLanguages.filter {
        ["ru", "en"].contains($0.languageCode?.identifier ?? "")
    }
    if !preferred.isEmpty { request.textRecognitionOptions.recognitionLanguages = preferred }
    request.textRecognitionOptions.useLanguageCorrection = true
    request.textRecognitionOptions.automaticallyDetectLanguage = false
    request.textRecognitionOptions.maximumCandidateCount = 1
    request.barcodeDetectionOptions.enabled = false
    let documents = try await request.perform(on: data)
    let w = CGFloat(image.width), h = CGFloat(image.height)
    let boxes = documents.flatMap { $0.document.text.lines }.map { line in
        let rect = line.boundingRegion.boundingBox.cgRect
        return [rect.minX * w, (1 - rect.maxY) * h, rect.maxX * w, (1 - rect.minY) * h]
    }
    print(String(decoding: try JSONEncoder().encode(boxes), as: UTF8.self))
}
