import Foundation
import ImageIO

struct ScannedPage: Identifiable {
    let id = UUID()
    let image: Data
    var text: String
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
                let text = (try? await TextRecognizer.recognize(image)) ?? ""
                try Task.checkCancellation()
                pages.append(ScannedPage(image: image, text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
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
