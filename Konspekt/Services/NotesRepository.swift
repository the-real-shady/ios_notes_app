import Combine
import Foundation
import SwiftData

@Model
final class StoredNote {
    @Attribute(.unique) var id: UUID
    var title: String
    var subject: String
    var pageCount: Int
    var updatedAt: Date
    var summary: [String]
    var needsSummary: Bool?
    var formulaData: Data
    var rawText: String
    var originalCount: Int
    var cloudGenerated: Bool?
    var sourceChanged: Bool?
    var questionData: Data?
    var reviewPages: [Int]?

    init(note: Note) throws {
        id = note.id
        title = note.title
        subject = note.subject
        pageCount = note.pageCount
        updatedAt = .now
        summary = note.summary
        needsSummary = note.needsSummary
        formulaData = try JSONEncoder().encode(note.formulas)
        rawText = note.rawText
        originalCount = note.originals.count
        cloudGenerated = note.cloudGenerated
        sourceChanged = note.sourceChanged
        questionData = try note.questions.map { try JSONEncoder().encode($0) }
        reviewPages = note.reviewPages
    }

    func note(in root: URL) throws -> Note {
        let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
        var note = Note(id: id, title: title, subject: subject, pageCount: pageCount,
                    updatedLabel: updatedAt.formatted(.relative(presentation: .named).locale(Locale(identifier: "ru_RU"))),
                    summary: summary, formulas: try JSONDecoder().decode([NoteFormula].self, from: formulaData),
                    rawText: rawText, originals: (0..<originalCount).map { folder.appendingPathComponent("\($0).image") },
                    needsSummary: needsSummary ?? false)
        // Older stores did not record the generator. Protect already finished scans.
        note.cloudGenerated = cloudGenerated ?? (originalCount > 0 && !note.needsSummary && (!summary.isEmpty || !note.formulas.isEmpty))
        note.sourceChanged = sourceChanged ?? false
        note.questions = questionData.flatMap { try? JSONDecoder().decode([ReviewQuestion].self, from: $0) }
        note.reviewPages = reviewPages ?? []
        return note
    }
}

@MainActor
final class NotesRepository: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published var openError: String?
    private var context: ModelContext?
    private let originals: URL

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("Notes", isDirectory: true),
         includeExamples: Bool = true) {
        originals = directory.appendingPathComponent("Originals", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
            let schema = Schema([StoredNote.self])
            let configuration = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Notes.store"),
                                                   cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(container)
            context.autosaveEnabled = false
            self.context = context
            #if DEBUG && targetEnvironment(simulator)
            if includeExamples {
                try DebugOCR.seedBenchmarks(in: context, originals: originals, insert: insert)
            }
            #endif
            let stored = try context.fetch(FetchDescriptor<StoredNote>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
            notes = try stored.map { try $0.note(in: originals) }
        } catch {
            context = nil
            openError = "Не удалось открыть хранилище конспектов."
        }
        #if DEBUG
        if includeExamples {
            let ids = Set(notes.map(\.id))
            notes.append(contentsOf: Self.examples.filter { !ids.contains($0.id) })
        }
        #else
        notes.removeAll { $0.id.isSampleNote }
        #endif
    }

    var subjects: [String] {
        Array(Set(notes.map(\.subject))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func subjectName(_ value: String) -> String {
        let name = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if name.isEmpty { return "Без предмета" }
        return subjects.first { $0.localizedCaseInsensitiveCompare(name) == .orderedSame } ?? name
    }

    func delete(_ id: UUID) throws {
        guard let context, note(id: id) != nil else { throw CocoaError(.fileNoSuchFile) }
        let folder = originals.appendingPathComponent(id.uuidString)
        let trash = originals.appendingPathComponent(".removed-" + UUID().uuidString)
        let files = FileManager.default
        let hasPhotos = files.fileExists(atPath: folder.path)
        if hasPhotos { try files.moveItem(at: folder, to: trash) }
        do {
            let query = FetchDescriptor<StoredNote>(predicate: #Predicate { $0.id == id })
            for stored in try context.fetch(query) { context.delete(stored) }
            try context.save()
        } catch {
            context.rollback()
            if hasPhotos { try files.moveItem(at: trash, to: folder) }
            throw error
        }
        notes.removeAll { $0.id == id }
        if hasPhotos { try files.removeItem(at: trash) }
    }

    func addScan(_ pages: [ScannedPage], title customTitle: String = "", subject: String = "Без предмета") throws -> Note {
        guard !pages.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let text = pages.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        let name = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = Note(title: name.isEmpty ? ScannedPage.suggestedTitle(for: pages) : name, subject: subjectName(subject), pageCount: pages.count,
                        updatedLabel: "только что", summary: [], formulas: ScanText.formulas(in: pages.map(\.text)), rawText: text,
                        needsSummary: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        var prepared = note
        let cloud = pages.compactMap(\.cloud)
        if !cloud.isEmpty {
            guard cloud.count == pages.count else { throw RouterError.incomplete }
            if name.isEmpty, let first = cloud.first, !first.title.isEmpty {
                prepared.title = first.title
            }
            prepared.summary = CloudPage.joinedSummary(cloud)
            prepared.formulas = cloud.enumerated().flatMap { index, page in
                page.formulas.map { NoteFormula(text: $0, page: index + 1) }
            }
            prepared.questions = CloudPage.questions(from: cloud)
            prepared.cloudGenerated = true
            prepared.reviewPages = cloud.indices.filter { cloud[$0].summary.isEmpty }.map { $0 + 1 }
            prepared.needsSummary = false
        }
        let saved = try insertPages(prepared, pages: pages)
        notes.insert(saved, at: 0)
        return saved
    }

    func note(id: UUID) -> Note? { notes.first { $0.id == id } }

    func updateText(_ text: String, for id: UUID, title: String? = nil, subject: String? = nil) throws {
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let textChanged = notes[index].rawText != text
        let topic = subject.map(subjectName) ?? notes[index].subject
        guard topic != notes[index].subject || textChanged || (!name.isEmpty && name != notes[index].title) else { return }
        let descriptor = FetchDescriptor<StoredNote>(predicate: #Predicate { $0.id == id })
        var updated = notes[index]
        updated.subject = topic
        if !name.isEmpty { updated.title = name }
        if textChanged {
            updated.rawText = text
            updated.sourceChanged = updated.cloudGenerated || !updated.summary.isEmpty || !updated.formulas.isEmpty || updated.questions?.isEmpty == false
            updated.needsSummary = !updated.cloudGenerated && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !updated.sourceChanged && !updated.cloudGenerated {
                updated.formulas = Self.editedFormulas(text, note: updated)
            }
        }
        updated.updatedLabel = "только что"
        do {
            if let stored = try context.fetch(descriptor).first {
                stored.title = updated.title
                stored.subject = topic
                stored.rawText = text
                stored.formulaData = try JSONEncoder().encode(updated.formulas)
                stored.summary = updated.summary
                stored.needsSummary = updated.needsSummary
                stored.sourceChanged = updated.sourceChanged
                stored.cloudGenerated = updated.cloudGenerated
                stored.updatedAt = .now
            } else {
                context.insert(try StoredNote(note: updated))
            }
            try context.save()
            notes.remove(at: index)
            notes.insert(updated, at: 0)
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func editedFormulas(_ text: String, note: Note) -> [NoteFormula] {
        let previous = Dictionary(grouping: note.formulas, by: \.text)
        return ScanText.formulas(in: [text]).map { formula in
            let matches = previous[formula.text] ?? []
            let page = note.pageCount == 1 ? 1 : (matches.count == 1 ? matches[0].page : 0)
            return NoteFormula(text: formula.text, page: page)
        }
    }

    func regenerate(_ id: UUID, generate: (String) async throws -> CloudPage = OpenRouter.regenerate) async throws {
        guard let context, let source = note(id: id), source.cloudGenerated,
              !source.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw RouterError.incomplete }
        let result = try await generate(source.rawText)
        try Task.checkCancellation()
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index] == source,
              !result.summary.isEmpty || !result.formulas.isEmpty,
              let stored = try context.fetch(FetchDescriptor<StoredNote>(predicate: #Predicate { $0.id == id })).first
        else { throw RouterError.incomplete }

        var updated = source
        updated.summary = result.summary
        updated.questions = CloudPage.questions(from: [result])
        let old = Dictionary(grouping: source.formulas, by: \.text)
        updated.formulas = result.formulas.map { text in
            let matches = old[text] ?? []
            let page = source.pageCount == 1 ? 1 : (matches.count == 1 ? matches[0].page : 0)
            return NoteFormula(text: text, page: page)
        }
        updated.sourceChanged = false
        updated.reviewPages = []
        do {
            stored.summary = updated.summary
            stored.formulaData = try JSONEncoder().encode(updated.formulas)
            stored.questionData = try updated.questions.map { try JSONEncoder().encode($0) }
            stored.sourceChanged = false
            stored.reviewPages = []
            try context.save()
            notes[index] = updated
        } catch {
            context.rollback()
            throw error
        }
    }

    func saveSummary(_ summary: [String], for id: UUID, source: String) throws {
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        guard let index = notes.firstIndex(where: { $0.id == id }),
              notes[index].needsSummary, notes[index].rawText == source else { return }
        let descriptor = FetchDescriptor<StoredNote>(predicate: #Predicate { $0.id == id })
        guard let stored = try context.fetch(descriptor).first else { throw CocoaError(.fileWriteUnknown) }
        do {
            var updated = notes[index]
            if updated.sourceChanged {
                updated.formulas = Self.editedFormulas(source, note: updated)
                stored.formulaData = try JSONEncoder().encode(updated.formulas)
            }
            updated.sourceChanged = false
            updated.summary = summary
            updated.needsSummary = false
            stored.sourceChanged = false
            stored.summary = summary
            stored.needsSummary = false
            try context.save()
            notes[index] = updated
        } catch {
            context.rollback()
            throw error
        }
    }

    #if DEBUG
    func installDemoPhotos() throws {
        for photo in DebugOCR.DemoPhoto.allCases.reversed() where note(id: photo.id) == nil {
            let note = Note(id: photo.id, title: photo.rawValue, subject: "Демо", pageCount: 1,
                            updatedLabel: "только что", summary: [], rawText: "")
            let saved = try insert(note, images: [photo.data()])
            notes.insert(saved, at: 0)
        }
    }
    #endif

    #if DEMO
    func addDemoSource(_ note: Note, images: [Data]) throws {
        let saved = try insert(note, images: images)
        notes.insert(saved, at: 0)
    }
    #endif

    private func insert(_ note: Note, images: [Data]) throws -> Note {
        try insertPages(note, pages: images.map { ScannedPage(photo: $0) })
    }

    private func insertPages(_ note: Note, pages: [ScannedPage]) throws -> Note {
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        var saved = note
        let folder = originals.appendingPathComponent(note.id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            saved.originals = try pages.enumerated().map { index, page in
                let url = folder.appendingPathComponent("\(index).image")
                try page.storeOriginal(at: url)
                return url
            }
            context.insert(try StoredNote(note: saved))
            try context.save()
            return saved
        } catch {
            context.rollback()
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }


    #if DEBUG
    static let examples: [Note] = [
        Note(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, title: "Ряды Фурье", subject: "Матанализ", pageCount: 6, updatedLabel: "вчера",
             summary: ["Кусочно-гладкая 2π-периодическая функция раскладывается в тригонометрический ряд.", "В точке разрыва ряд сходится к среднему односторонних пределов.", "Равенство Парсеваля связывает сумму квадратов коэффициентов с интегралом."],
             formulas: [NoteFormula(text: "f(x) ~ a₀/2 + Σ (aₙ cos nx + bₙ sin nx)", page: 2), NoteFormula(text: "aₙ = (1/π) ∫ f(x) cos nx dx", page: 3)],
             rawText: "Ряды Фурье\n\nКусочно-гладкая периодическая функция может быть представлена в виде тригонометрического ряда.\n\nКоэффициенты ряда вычисляются с помощью интегралов."),
        Note(id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, title: "Собственные числа", subject: "Линейная алгебра", pageCount: 4, updatedLabel: "2 дня назад", summary: ["Собственный вектор при преобразовании сохраняет направление.", "Собственные значения находятся из характеристического уравнения."], rawText: "Собственные значения и собственные векторы линейного оператора."),
        Note(id: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!, title: "Графы и деревья", subject: "Дискретка", pageCount: 8, updatedLabel: "5 дней назад", summary: ["Дерево — связный граф без циклов.", "В дереве на n вершинах n − 1 ребро."], rawText: "Графы, деревья, вершины и рёбра."),
        Note(id: UUID(uuidString: "00000000-0000-4000-8000-000000000004")!, title: "Пределы функций", subject: "Матанализ", pageCount: 5, updatedLabel: "неделю назад", summary: ["Предел описывает поведение функции вблизи точки."], rawText: "Предел функции и его основные свойства.")
    ]
    #endif
}

enum DemoLibrary {
    #if DEMO
    private static let ids = (1...3).map { UUID(uuidString: "9E31B28C-9599-4B5F-84DB-7A20119143A\($0)")! }

    @MainActor static func install(notes: NotesRepository, study: StudyRepository) throws {
        let defaults = UserDefaults.standard
        let keyFile = URL.temporaryDirectory.appendingPathComponent("konspekt-setup")
        if FileManager.default.fileExists(atPath: keyFile.path) {
            defer { try? FileManager.default.removeItem(at: keyFile) }
            try RouterKey.save(String(contentsOf: keyFile, encoding: .utf8))
            defaults.set(true, forKey: "cloudScan")
        }
        guard !defaults.bool(forKey: "installedDemoV1") else { return }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("Demo") else { throw CocoaError(.fileNoSuchFile) }
        func data(_ name: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(name)) }
        for (prefix, title) in [("fresh6", "Признаки сходимости"), ("eq6", "Числовые ряды")] {
            let note: Note
            if let existing = notes.notes.first(where: { $0.title == title && $0.cloudGenerated }) {
                note = existing
            } else {
                let pages = try (0..<6).map { index in
                    let file = "\(prefix)-\(index)"
                    let result = try JSONDecoder().decode(CloudPage.self, from: data(file + ".json"))
                    var page = ScannedPage(image: try data(file + ".jpg"), text: result.text)
                    page.cloud = result
                    return page
                }
                note = try notes.addScan(pages, title: title, subject: "Матанализ")
            }
            _ = try study.createDeck(for: note)
        }
        let samples = [
            ("Печатный текст", ["print-0.png", "print-1.png"]),
            ("Рукопись МГУ", ["eq6-3.jpg"]),
            ("Числовые ряды · МГУ", (0..<6).map { "eq6-\($0).jpg" })
        ]
        for (id, sample) in zip(ids, samples) where notes.note(id: id) == nil {
            let note = Note(id: id, title: sample.0, subject: "Демо", pageCount: sample.1.count,
                            updatedLabel: "только что", summary: [], rawText: "")
            try notes.addDemoSource(note, images: sample.1.map(data))
        }
        defaults.set(true, forKey: "installedDemoV1")
    }
    #endif

    static func isSource(_ id: UUID) -> Bool {
        #if DEMO
        ids.contains(id)
        #else
        false
        #endif
    }
}
