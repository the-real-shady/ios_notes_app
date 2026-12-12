#if DEBUG
import SwiftData
import UIKit

@MainActor
enum DebugOCR {
    static let benchmarkExampleID = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!

    static var testDirectory: URL? {
        guard ProcessInfo.processInfo.arguments.contains("--photo-e2e") else { return nil }
        return URL.temporaryDirectory.appendingPathComponent("PhotoE2E")
    }

    static func checkBlocks() async {
        let session = LocalModelSession()
        let root = URL.documentsDirectory.appendingPathComponent("HybridMSU")
        let idle = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = idle }
        for n in 1...6 {
            do {
                let start = ProcessInfo.processInfo.systemUptime
                let data = try Data(contentsOf: root.appendingPathComponent("Страница-0\(n).png"))
                let blocks = try await TextRecognizer.blocks(data)
                let i = blocks.count / 2
                guard !blocks.isEmpty, let image = TextRecognizer.normalizedImage(data),
                      let crop = blocks[i].crop(from: image) else { print("EMPTY", n); continue }
                print("VISION", n, blocks.count, i, blocks[i].bounds, String(reflecting: blocks[i].text))
                fflush(stdout)
                let answer = try await session.transcribe(crop)
                print("TRANSCRIPT", n, ProcessInfo.processInfo.systemUptime - start, String(reflecting: answer))
            } catch { print("BLOCK_ERROR", n, error.localizedDescription) }
            fflush(stdout)
        }
        print("BLOCKS_DONE")
        fflush(stdout)
    }

    static func logSavedScan(_ note: Note) {
        if testDirectory != nil { print("OCR", note.rawText); fflush(stdout) }
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.arguments.contains("--ocr-sample") else { return }
        print("KONSPEKT_OCR pages=\(note.pageCount) text=\(String(reflecting:note.rawText))")
        #endif
    }

    static func shouldOpenOriginal() -> Bool {
        ProcessInfo.processInfo.arguments.contains("--show-original")
    }

    static func runSample(into viewModel: ScanViewModel, save: () -> Void) async {
        let arguments = ProcessInfo.processInfo.arguments
        guard viewModel.pages.isEmpty else { return }
        if testDirectory != nil {
            if arguments.contains("--printed") {
                let text = """
                § 2. Знакопостоянные ряды
                Рассмотрим ряд с неотрицательными членами.
                Конечное число первых членов не влияет на сходимость.
                Частичные суммы такого ряда не убывают.
                Для сходимости ряда необходимо и достаточно, чтобы
                его частичные суммы были ограничены сверху.
                S = a + b + c
                """
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let image = UIGraphicsImageRenderer(size: CGSize(width: 1450, height: 600), format: format).image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 1450, height: 600))
                    (text as NSString).draw(at: CGPoint(x: 35, y: 35), withAttributes: [.font: UIFont.systemFont(ofSize: 44), .foregroundColor: UIColor.black])
                }
                await viewModel.addPages(count: 1) { _ in image.pngData() ?? Data() }
                if arguments.contains("--ocr-save"), !viewModel.pages.isEmpty { save() }
                return
            }
            if arguments.contains("--msu") {
                await viewModel.addPages(count: 1) { _ in
                    try Data(contentsOf: URL.documentsDirectory.appendingPathComponent("HybridMSU/Страница-04.png"))
                }
                if arguments.contains("--ocr-save"), !viewModel.pages.isEmpty { save() }
                return
            }
            let samples = arguments.contains("--two-pages")
                ? ["OCRBenchmark-ru-lecture-clean", "OCRBenchmark-ru-data-clean"]
                : ["OCRBenchmark-ru-lecture-clean"]
            await viewModel.addPages(count: samples.count) { i in
                guard let url = Bundle.main.url(forResource: samples[i], withExtension: "png") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                return try Data(contentsOf: url)
            }
            guard viewModel.pages.count == samples.count else {
                print("PHOTO_E2E import failed")
                return
            }
            if arguments.contains("--ocr-save") { save() }
            return
        }
        guard arguments.contains("--ocr-sample") else { return }
        await importSample(into: viewModel)
        if arguments.contains("--ocr-save"), !viewModel.pages.isEmpty { save() }
    }

    static func importSample(into viewModel: ScanViewModel) async {
        let size = CGSize(width: 1000, height: 700)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let text = "Ряды Фурье\n\nПериодическая функция\nКоэффициенты ряда\n\nFourier series"
            (text as NSString).draw(in: CGRect(x: 70, y: 70, width: 860, height: 560),
                withAttributes: [.font: UIFont.systemFont(ofSize: 56), .foregroundColor: UIColor.black])
        }
        await viewModel.addPages(count: 1) { _ in
            guard let data = image.pngData() else { throw CocoaError(.fileReadCorruptFile) }
            return data
        }
    }

    #if targetEnvironment(simulator)
    private struct BenchmarkExample: Decodable {
        let id: UUID
        let title: String
        let pages: [Page]

        struct Page: Decodable {
            let image: String
            let text: String
        }
    }

    static func seedBenchmarks(in context: ModelContext, originals: URL, insert: (Note, [Data]) throws -> Note) throws {
        guard let manifest = Bundle.main.url(forResource: "OCRBenchmarkExamples", withExtension: "json") else { return }
        let examples = try JSONDecoder().decode([BenchmarkExample].self, from: Data(contentsOf: manifest))
        for example in examples.reversed() {
            try seedBenchmark(example, in: context, originals: originals, insert: insert)
        }
    }

    private static func seedBenchmark(
        _ example: BenchmarkExample, in context: ModelContext, originals: URL,
        insert: (Note, [Data]) throws -> Note
    ) throws {
        let id = example.id
        let descriptor = FetchDescriptor<StoredNote>(predicate: #Predicate { $0.id == id })
        guard try context.fetchCount(descriptor) == 0 else { return }
        let images = try example.pages.map { page in
            guard let url = Bundle.main.url(forResource: page.image, withExtension: nil) else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try Data(contentsOf: url)
        }
        let note = Note(id: id, title: example.title, subject: "Пример OCR", pageCount: example.pages.count,
                        updatedLabel: "", summary: [],
                        rawText: example.pages.map(\.text).joined(separator: "\n\n"))
        // A previous launch may have stopped between writing the image and committing the record.
        let folder = originals.appendingPathComponent(id.uuidString)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        _ = try insert(note, images)
    }
    #endif
}
#endif
