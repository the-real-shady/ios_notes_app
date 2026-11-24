import Foundation

@MainActor
final class ScanViewModel: ObservableObject {
    @Published private(set) var pageCount = 0
    @Published var flashEnabled = false

    func captureDemoPage() { pageCount += 1 }
}
