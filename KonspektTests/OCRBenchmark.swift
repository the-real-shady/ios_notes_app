import CoreImage
import UIKit
import XCTest
@testable import Konspekt

@MainActor
final class OCRBenchmark: XCTestCase {
    func testBenchmark() async throws {
        try await runBenchmark(variants: ["baseline"], repetitions: 3)
    }

    func testPreprocessing() async throws {
        guard ProcessInfo.processInfo.environment["OCR_VARIANTS"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_OCR_VARIANTS=1 for the comparison.")
        }
        try await runBenchmark(variants: ["baseline", "no-correction", "contrast", "upscale", "upscale-sharpen"], repetitions: 2)
    }

    func testHandwriting() async throws {
        guard ProcessInfo.processInfo.environment["OCR_HANDWRITING"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_OCR_HANDWRITING=1 to run the handwriting benchmark.")
        }
        struct Sample: Decodable {
            let id: String
            let group: String
            let reference: String
        }
        let directoryName = ProcessInfo.processInfo.environment["OCR_HANDWRITING_VERIFIED"] == "1"
            ? "OCRHandwritingVerified" : "OCRHandwriting"
        let directory = URL.documentsDirectory.appendingPathComponent(directoryName)
        let samples = try JSONDecoder().decode([Sample].self,
            from: Data(contentsOf: directory.appendingPathComponent("handwriting-manifest.json")))
        for sample in samples {
            let data = try Data(contentsOf: directory.appendingPathComponent(sample.id))
            for variant in (directoryName == "OCRHandwritingVerified"
                            ? ["baseline", "no-correction", "contrast", "upscale", "upscale-sharpen"]
                            : ["baseline", "no-correction", "contrast"]) {
                let start = ProcessInfo.processInfo.systemUptime
                let input = try preprocess(data, variant: variant)
                let text = try await TextRecognizer.recognize(input, languageCorrection: variant != "no-correction")
                let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                let row: [String: Any] = ["id": sample.id, "group": sample.group, "reference": sample.reference,
                                          "text": text, "ms": elapsed, "variant": variant]
                let json = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
                print("OCR_HAND " + String(decoding: json, as: UTF8.self))
            }
        }
    }

    private func runBenchmark(variants: [String], repetitions: Int) async throws {
        let pages = [
            ("ru-lecture", "Ряды Фурье\nПериодические функции\nКоэффициенты ряда находят интегрированием.\nВ точке разрыва берут среднее двух пределов."),
            ("ru-data", "Лабораторная работа № 4\nТемпература воды: 23,5 °C.\nПервый замер: 18 секунд.\nВторой замер: 21 секунда."),
            ("en-lecture", "Fourier series\nA periodic function can be expanded into a series.\nEach coefficient is calculated by integration.\nAt a jump, the series converges to the midpoint."),
            ("mixed", "Лабораторная работа / Lab notes\nОбразец B-17: 25,8 °C.\nSampling rate: 44.1 kHz.\nПогрешность: ±0,05 мм.")
        ]
        for (page, reference) in pages {
            for condition in ["clean", "skew-low-contrast", "small-blurred"] {
                let data = try makeImage(reference, condition: condition)
                if ProcessInfo.processInfo.environment["OCR_EXPORT_IMAGES"] == "1" {
                    let folder = URL.documentsDirectory.appendingPathComponent("OCRBenchmarkImages")
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let ext = condition == "small-blurred" ? "jpg" : "png"
                    try data.write(to: folder.appendingPathComponent("\(page)-\(condition).\(ext)"))
                }
                for run in 1...repetitions {
                    for variant in (run.isMultiple(of: 2) ? Array(variants.reversed()) : variants) {
                        let start = ProcessInfo.processInfo.systemUptime
                        let input = try preprocess(data, variant: variant)
                        let text = try await TextRecognizer.recognize(input, languageCorrection: variant != "no-correction")
                        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                        let row: [String: Any] = ["page": page, "condition": condition, "run": run,
                                                  "reference": reference, "text": text, "ms": elapsed, "variant": variant]
                        let json = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])
                        print("OCR_BENCH " + String(decoding: json, as: UTF8.self))
                    }
                }
            }
        }
    }

    private let imageContext = CIContext()

    private func preprocess(_ data: Data, variant: String) throws -> Data {
        guard variant != "baseline", variant != "no-correction" else { return data }
        var image = try XCTUnwrap(CIImage(data: data))
        if variant == "contrast" {
            image = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.65])
        } else {
            image = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: 2.0])
            if variant == "upscale-sharpen" {
                image = image.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.65])
            }
        }
        let cgImage = try XCTUnwrap(imageContext.createCGImage(image, from: image.extent))
        return try XCTUnwrap(UIImage(cgImage: cgImage).pngData())
    }

    private func makeImage(_ text: String, condition: String) throws -> Data {
        let small = condition == "small-blurred"
        let skewed = condition == "skew-low-contrast"
        let size = small ? CGSize(width: 720, height: 480) : CGSize(width: 1440, height: 960)
        let bounds = CGRect(origin: .zero, size: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: skewed ? 0.79 : 1, alpha: 1).setFill()
            context.fill(bounds)
            let graphics = context.cgContext
            graphics.translateBy(x: size.width * 0.09, y: size.height * 0.22)
            if skewed { graphics.rotate(by: 8 * .pi / 180) }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: small ? 16 : 43),
                .foregroundColor: UIColor(white: skewed ? 0.47 : 0.07, alpha: 1)
            ]
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                (line as NSString).draw(at: CGPoint(x: 0, y: CGFloat(index) * (small ? 35 : 80)),
                                         withAttributes: attributes)
            }
        }
        guard small else { return try XCTUnwrap(image.pngData()) }
        let source = try XCTUnwrap(CIImage(image: image))
        let blurred = source.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.6])
        let cgImage = try XCTUnwrap(CIContext().createCGImage(blurred, from: source.extent))
        return try XCTUnwrap(UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.32))
    }
}
