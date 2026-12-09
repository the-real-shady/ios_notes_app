import Foundation

struct ScannedPage: Identifiable {
    let id = UUID()
    let image: Data
    let text: String
}

@MainActor
final class ScanViewModel: ObservableObject {
    @Published private(set) var pages: [ScannedPage] = []
    @Published private(set) var isImporting = false
    @Published var error: String?

    func addPages(count: Int, loadImage: (Int) async throws -> Data) async {
        guard !isImporting else { return }
        isImporting = true
        error = nil
        defer { isImporting = false }

        var failures = 0
        for index in 0..<count {
            do {
                let image = try await loadImage(index)
                let text = try await TextRecognizer.recognize(image)
                pages.append(ScannedPage(image: image, text: text))
            } catch {
                failures += 1
            }
        }
        if failures > 0 {
            error = "Не удалось обработать фото: \(failures). Попробуйте выбрать их снова."
        }
    }

    func remove(_ page: ScannedPage) {
        pages.removeAll { $0.id == page.id }
    }
}
