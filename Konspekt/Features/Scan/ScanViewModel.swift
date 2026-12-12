import Foundation
import ImageIO

struct ScannedPage: Identifiable {
    let id = UUID()
    let image: Data
    var blocks: [ScanBlock]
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
    @Published var title = ""
    @Published var error: String?

    var isImporting: Bool { progress != nil }
    var suggestedTitle: String {
        pages.lazy.compactMap { $0.text.split(whereSeparator: \.isNewline).first }
            .first.map { String($0.prefix(65)) } ?? "Новый конспект"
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
                let blocks = (try? await TextRecognizer.blocks(image)) ?? []
                try Task.checkCancellation()
                if blocks.isEmpty {
                    let text = (try? await TextRecognizer.recognize(image)) ?? ""
                    try Task.checkCancellation()
                    pages.append(ScannedPage(image: image, text: text))
                } else {
                    pages.append(ScannedPage(image: image, blocks: blocks))
                }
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
    }
}
