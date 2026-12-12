import Foundation
import ImageIO

struct ScannedPage: Identifiable {
    let id = UUID()
    let image: Data
    var blocks: [ScanBlock]
    var needsOCR = false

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

    init(photo: Data) {
        self.init(image: photo, text: "")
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
    @Published var error: String?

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
                guard CGImageSourceCreateWithData(image as CFData, nil) != nil else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try Task.checkCancellation()
                pages.append(ScannedPage(photo: image))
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
    }

    func remove(_ page: ScannedPage) {
        pages.removeAll { $0.id == page.id }
        if pages.isEmpty { title = ""; error = nil }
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
