import Foundation
import ImageIO
import UIKit

private final class ImportedPhoto {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    init(_ data: Data) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
    deinit { try? FileManager.default.removeItem(at: url) }
}

enum PhotoPreview {
    static func thumbnail(_ source: CGImageSource?) -> UIImage? {
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 400,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

struct ScannedPage: Identifiable {
    private(set) var id = UUID()
    private var file: ImportedPhoto?
    private var restoredURL: URL?
    let image: Data
    var fileBacked: Bool { file != nil || restoredURL != nil }

    static func imported(_ bytes: Data) async throws -> ScannedPage {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  CGImageSourceGetCount(source) > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let file = try ImportedPhoto(bytes)
            var page = ScannedPage(photo: try Data(contentsOf: file.url, options: .alwaysMapped))
            page.file = file
            return page
        }.value
    }

    func storeOriginal(at url: URL) throws {
        if let original = file?.url ?? restoredURL, (try? FileManager.default.linkItem(at: original, to: url)) != nil { return }
        try image.write(to: url, options: [.atomic, .completeFileProtection])
    }
    var blocks: [ScanBlock]
    var needsOCR = false
    var cloud: CloudPage?

    static func suggestedTitle(for pages: [ScannedPage]) -> String {
        guard let text = pages.lazy.map(\.text).first(where: { !$0.isEmpty }) else { return "Новый конспект" }
        for raw in text.split(whereSeparator: \.isNewline).prefix(3) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.count <= 65, ScanText.kind(line) == .heading,
                  line.filter(\.isLetter).count >= 5,
                  !line.contains(where: { "=∑∫√≤≥≠→⇔∞".contains($0) }) else { continue }
            if ScanText.fragmented(text) && line.split(separator: " ").count < 2 { continue }
            return line
        }
        return "Новый конспект"
    }

    init(restoring url: URL, id: UUID) throws {
        self.init(photo: try Data(contentsOf: url, options: .alwaysMapped), id: id)
        restoredURL = url
    }

    init(photo: Data, id: UUID = UUID()) {
        self.init(image: photo, text: "")
        self.id = id
        needsOCR = true
    }
    var text: String {
        get { blocks.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n") }
        set { blocks = [ScanBlock(text: newValue, bounds: CGRect(x: 0, y: 0, width: 1, height: 1))] }
    }

    init(image: Data, text: String) {
        self.image = image
        self.blocks = []
        self.text = text
    }

    init(image: Data, blocks: [ScanBlock]) {
        self.image = image
        self.blocks = blocks
        if blocks.isEmpty { self.text = "" }
    }
}

@MainActor
final class ScanViewModel: ObservableObject {
    @Published private(set) var pages: [ScannedPage] = []
    @Published private(set) var progress: (current: Int, total: Int)?
    @Published private(set) var recognizing = false
    var pendingCount: Int { pages.filter(\.needsOCR).count }
    @Published var title = ""
    @Published var subject = ""
    @Published var error: String?

    private struct Draft: Codable {
        let ids: [UUID]
        let completed: [UUID: CloudPage]
        let title: String
        var subject: String?
    }

    private var draftFolder: URL?
    private var manifest: URL? { draftFolder?.appendingPathComponent("draft.json") }
    private var savedIDs = Set<UUID>()
    private var didOpenDraft = false
    @Published private(set) var draftUnavailable = false

    func openDraft(in folder: URL) {
        guard !didOpenDraft, pages.isEmpty else { return }
        didOpenDraft = true
        draftFolder = folder
        guard let manifest, FileManager.default.fileExists(atPath: manifest.path) else { return }
        do {
            let draft = try JSONDecoder().decode(Draft.self, from: Data(contentsOf: manifest))
            let ids = Set(draft.ids)
            guard !ids.isEmpty, ids.count == draft.ids.count, ids.isSuperset(of: draft.completed.keys) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            pages = try draft.ids.map { id in
                let url = folder.appendingPathComponent(id.uuidString)
                return try ScannedPage(restoring: url, id: id)
            }
            savedIDs = ids
            completed = draft.completed
            title = draft.title
            subject = draft.subject ?? ""
        } catch {
            draftUnavailable = true
            self.error = "Не удалось открыть черновик."
        }
    }

    func saveDraft() throws {
        guard let folder = draftFolder, let manifest, !draftUnavailable else { return }
        guard !pages.isEmpty else { try clearDraft(); return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ids = pages.map(\.id)
        for page in pages where !savedIDs.contains(page.id) {
            try page.storeOriginal(at: folder.appendingPathComponent(page.id.uuidString))
        }
        let draft = Draft(ids: ids, completed: completed, title: title, subject: subject)
        try JSONEncoder().encode(draft).write(to: manifest, options: [.atomic, .completeFileProtection])
        for removed in savedIDs.subtracting(ids) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(removed.uuidString))
        }
        savedIDs = Set(ids)
    }

    func clearDraft() throws {
        if let folder = draftFolder, FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        savedIDs = []
        draftUnavailable = false
        error = nil
    }

    private func checkpoint() {
        guard !savedIDs.isEmpty else { return }
        do { try saveDraft() }
        catch { self.error = "Не удалось обновить черновик. Проверьте свободное место." }
    }

    var needsReview: Bool {
        pages.contains { !$0.needsOCR && ($0.text.isEmpty || ScanText.fragmented($0.text)) }
    }

    var isImporting: Bool { progress != nil }
    var suggestedTitle: String {
        ScannedPage.suggestedTitle(for: pages)
    }

    func addPages(count: Int, loadImage: (Int) async throws -> Data) async {
        guard !isImporting else { return }
        error = nil
        defer { progress = nil }

        var failures = 0
        for index in 0..<count {
            guard !Task.isCancelled else { return }
            progress = (index + 1, count)
            do {
                let image = try await loadImage(index)
                let page = try await ScannedPage.imported(image)
                try Task.checkCancellation()
                pages.append(page)
                checkpoint()
            } catch is CancellationError {
                return
            } catch {
                failures += 1
            }
        }
        if failures > 0 {
            error = "Не удалось загрузить фото: \(failures). Выберите их ещё раз."
        }
    }

    @Published private var completed: [UUID: CloudPage] = [:]
    var completedCount: Int { completed.count }
    func isComplete(_ page: ScannedPage) -> Bool { completed[page.id] != nil }

    func cloudPages(read: (Data) async throws -> CloudPage) async throws -> [ScannedPage] {
        try await cloudPages(readWithContext: { image, _ in try await read(image) })
    }

    func cloudPages(readWithContext: (Data, CloudPage?) async throws -> CloudPage = OpenRouter.read) async throws -> [ScannedPage] {
        guard !isImporting, !pages.isEmpty else { throw RouterError.photo }
        error = nil
        recognizing = true
        defer { recognizing = false; progress = nil }
        try Task.checkCancellation()
        try saveDraft()
        var result = pages
        for i in result.indices {
            try Task.checkCancellation()
            progress = (i + 1, result.count)
            let id = result[i].id
            if completed[id] == nil {
                let answer = try await readWithContext(result[i].image, i > 0 ? result[i - 1].cloud : nil)
                completed[id] = answer
                try saveDraft()
            }
            try Task.checkCancellation()
            guard let page = completed[id] else { throw RouterError.incomplete }
            result[i].text = page.text
            result[i].cloud = page
            result[i].needsOCR = false
        }
        return result
    }

    func recognizePages() async {
        guard !isImporting else { return }
        let pending = pages.filter(\.needsOCR)
        guard !pending.isEmpty else { return }
        recognizing = true
        error = nil
        defer {
            progress = nil
            recognizing = false
        }
        for (index, page) in pending.enumerated() {
            guard !Task.isCancelled else { return }
            progress = (index + 1, pending.count)
            var result = page
            let blocks = (try? await TextRecognizer.blocks(page.image)) ?? []
            guard !Task.isCancelled else { return }
            if blocks.isEmpty {
                result.text = (try? await TextRecognizer.recognize(page.image)) ?? ""
            } else {
                result.blocks = blocks
            }
            guard !Task.isCancelled else { return }
            result.needsOCR = false
            update(result)
        }
    }

    func update(_ page: ScannedPage) {
        guard let index = pages.firstIndex(where: { $0.id == page.id }) else { return }
        pages[index] = page
    }

    func move(_ index: Int, by offset: Int) {
        guard pages.indices.contains(index), pages.indices.contains(index + offset) else { return }
        pages.swapAt(index, index + offset)
        checkpoint()
    }

    func remove(_ page: ScannedPage) {
        completed[page.id] = nil
        error = nil
        pages.removeAll { $0.id == page.id }
        if pages.isEmpty { title = "" }
        checkpoint()
    }
}

struct FragmentReview {
    let source: [String]
    let alternatives: [String]
    private(set) var changes: [Int: String] = [:]

    init(text: String, proposal: String) {
        source = text.components(separatedBy: "\n")
        alternatives = proposal.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func formula(in line: String) -> String? {
        if let divider = line.firstIndex(of: "|"), !line.contains("[") {
            let tail = line[line.index(after: divider)...].trimmingCharacters(in: .whitespaces)
            guard !tail.contains("|"), !tail.isEmpty else { return nil }
            let expression = tail.components(separatedBy: ". ").first ?? tail
            guard expression.contains(where: { "≥≤=<>".contains($0) }),
                  !expression.hasSuffix("=") else { return nil }
            return expression
        }
        guard let start = line.firstIndex(of: "["), let end = line.lastIndex(of: "]"), start < end else { return nil }
        let expression = line[line.index(after: start)..<end].trimmingCharacters(in: .whitespaces)
        guard !expression.contains("["), !expression.contains("]"),
              expression.contains(where: { "≥≤=<>".contains($0) }) else { return nil }
        return expression
    }

    mutating func replace(_ index: Int, with text: String) {
        guard source.indices.contains(index) else { return }
        changes[index] = text == source[index] ? nil : text
    }

    var result: String {
        source.indices.compactMap { i in
            guard let change = changes[i] else { return source[i] }
            return change.isEmpty ? nil : change
        }.joined(separator: "\n")
    }
}
