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

    static func compareInk() async {
        let idle = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = idle }
        for n in 1...6 {
            do {
                let url = Example.msuPhoto.deletingLastPathComponent().appendingPathComponent("Страница-0\(n).png")
                let data = try Data(contentsOf: url)
                for _ in 0..<2 {
                    let start = ProcessInfo.processInfo.systemUptime
                    let blocks = try await TextRecognizer.blocks(data)
                    let time = ProcessInfo.processInfo.systemUptime - start
                    let record: [String: Any] = ["n": n, "mode": "auto", "time": time,
                       "blocks": blocks.map { ["y": 1 - $0.bounds.maxY, "h": $0.bounds.height, "text": $0.text] as [String: Any] }]
                    print("INK", String(decoding: try JSONSerialization.data(withJSONObject: record), as: UTF8.self))
                    fflush(stdout)
                }
            } catch { print("INK_ERROR", n, error) }
        }
        print("INK_DONE")
        fflush(stdout)
    }

    static func checkBlocks() async {
        if ProcessInfo.processInfo.arguments.contains("--ink") {
            await compareInk()
            return
        }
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
                let answer = try await session.transcribe(crop, draftText: blocks[i].text)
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

    enum DemoPhoto: String, CaseIterable {
        case printed = "Печатный текст"
        case manuscript = "Рукопись МГУ"

        var id: UUID {
            switch self {
            case .printed: UUID(uuidString: "A1B3BDA7-5E1C-44A1-9B72-4758549F1091")!
            case .manuscript: UUID(uuidString: "32FA8D78-A562-48F9-ACBA-80C33BD496B3")!
            }
        }

        @MainActor func data() throws -> Data {
            switch self {
            case .printed: try lecturePhoto(0)
            case .manuscript: try Data(contentsOf: Example.msuPhoto)
            }
        }
    }

    @MainActor enum Example: String, CaseIterable {
        case lecture = "Числовые ряды"
        case writing = "Рукопись в клетку"
        case msu = "Конспект МГУ"

        static let msuPhoto = URL.documentsDirectory.appendingPathComponent("HybridMSU/Страница-04.png")
        var count: Int { self == .lecture ? 2 : 1 }
        var available: Bool { self != .msu || FileManager.default.fileExists(atPath: Self.msuPhoto.path) }

        func load(into model: ScanViewModel) async {
            await model.addPages(count: count) { index in
                switch self {
                case .lecture: return try lecturePhoto(index)
                case .writing: return try resource("OCRBenchmarkHandwriting-002")
                case .msu: return try Data(contentsOf: Self.msuPhoto)
                }
            }
        }
    }

    private static func resource(_ name: String) throws -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    private static func lecturePhoto(_ index: Int) throws -> Data {
        let pages = [
            [
                "Числовые ряды",
                "Рассмотрим бесконечный ряд с положительными членами.",
                "Каждая следующая частичная сумма включает ещё одно слагаемое.",
                "Последовательность его частичных сумм не убывает.",
                "Для сходимости положительного ряда необходимо и достаточно,",
                "чтобы частичные суммы были ограничены сверху.",
                "S(n) = a(1) + … + a(n)"
            ], [
                "Признак сравнения",
                "Сравним два ряда с неотрицательными членами.",
                "Сравниваем члены с одинаковыми номерами.",
                "Члены первого ряда не больше членов второго.",
                "Если больший ряд сходится, то меньший тоже сходится.",
                "Если меньший ряд расходится, то больший расходится.",
                "0 ≤ a(n) ≤ b(n)"
            ]
        ]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1490, height: 720), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1490, height: 720))
            for (i, line) in pages[index].enumerated() {
                let font: UIFont
                switch i {
                case 0: font = .boldSystemFont(ofSize: 61)
                case pages[index].count - 1: font = .monospacedSystemFont(ofSize: 58, weight: .medium)
                default: font = .systemFont(ofSize: 41)
                }
                (line as NSString).draw(at: CGPoint(x: 55, y: 40 + i * 87),
                                       withAttributes: [.font: font, .foregroundColor: UIColor.black])
            }
        }
        guard let data = image.pngData() else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    static func runSample(into viewModel: ScanViewModel, save: () -> Void) async {
        let arguments = ProcessInfo.processInfo.arguments
        guard viewModel.pages.isEmpty, testDirectory != nil || arguments.contains("--ocr-sample") else { return }
        if arguments.contains("--msu") {
            await Example.msu.load(into: viewModel)
        } else if arguments.contains("--printed") {
            await Example.lecture.load(into: viewModel)
        } else {
            let samples = arguments.contains("--two-pages")
                ? ["OCRBenchmark-ru-lecture-clean", "OCRBenchmark-ru-data-clean"]
                : ["OCRBenchmark-ru-lecture-clean"]
            await viewModel.addPages(count: samples.count) { try resource(samples[$0]) }
        }
        guard viewModel.error == nil, !arguments.contains("--preview-only") else { return }
        await viewModel.recognizePages()
        if arguments.contains("--ocr-save"), viewModel.pendingCount == 0, !viewModel.pages.isEmpty { save() }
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
