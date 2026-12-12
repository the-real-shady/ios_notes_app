import CryptoKit
import Foundation

/// Downloads immutable model snapshots from a static HTTPS server.
actor ModelStore {
    private let root: URL
    private let baseURL: URL

    init(root: URL? = nil, baseURL: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Models", isDirectory: true)
        let configured = Bundle.main.object(forInfoDictionaryKey: "ModelDownloadBaseURL") as? String
        self.baseURL = baseURL ?? configured.flatMap(URL.init(string:)) ?? URL(string: "https://huggingface.co")!
    }

    func installedDirectory(for model: LocalModel) async throws -> URL? {
        let directory = root.appendingPathComponent(model.id).appendingPathComponent(model.revision)
        guard model.files.allSatisfy({ FileManager.default.fileExists(atPath: directory.appendingPathComponent($0.name).path) })
        else { return nil }
        for file in model.files {
            try Task.checkCancellation()
            guard await Self.valid(directory.appendingPathComponent(file.name), file: file) else {
                throw ModelStoreError.integrity(file.name)
            }
        }
        return directory
    }

    func download(_ model: LocalModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard baseURL.scheme == "https", baseURL.host != nil, baseURL.user == nil, baseURL.password == nil else {
            throw ModelStoreError.invalidURL
        }
        let directory = root.appendingPathComponent(model.id, isDirectory: true)
            .appendingPathComponent(model.revision, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var excluded = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)

        let total = model.files.reduce(Int64(0)) { $0 + $1.size }
        var completed: Int64 = 0
        for file in model.files {
            try Task.checkCancellation()
            let destination = directory.appendingPathComponent(file.name)
            if await Self.valid(destination, file: file) {
                completed += file.size
                progress(Double(completed) / Double(total))
                continue
            }
            let source = baseURL.appendingPathComponent(model.id)
                .appendingPathComponent("resolve")
                .appendingPathComponent(model.revision)
                .appendingPathComponent(file.name)
            let base = completed
            let delegate = DownloadProgress { written in
                progress(min(1, Double(base + written) / Double(total)))
            }
            let (temporary, response) = try await delegate.download(from: source)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try Task.checkCancellation()
            guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
                throw ModelStoreError.download(file.name)
            }
            guard await Self.valid(temporary, file: file) else {
                throw ModelStoreError.integrity(file.name)
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: temporary, to: destination)
            completed += file.size
            progress(Double(completed) / Double(total))
        }
        return directory
    }

    func remove(_ model: LocalModel) throws {
        let directory = root.appendingPathComponent(model.id, isDirectory: true)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private static func valid(_ url: URL, file: ModelFile) async -> Bool {
        await Task.detached(priority: .utility) {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
                  Int64(values.fileSize ?? -1) == file.size,
                  let handle = try? FileHandle(forReadingFrom: url) else { return false }
            defer { try? handle.close() }
            var digest = SHA256()
            do {
                while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
                    try Task.checkCancellation()
                    digest.update(data: data)
                }
                let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
                return hash == file.sha256
            } catch { return false }
        }.value
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let update: @Sendable (Int64) -> Void
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var result: Result<(URL, URLResponse), Error>?
    private var session: URLSession?
    private var lastReportedBytes: Int64 = 0

    init(update: @escaping @Sendable (Int64) -> Void) { self.update = update }

    func download(from url: URL) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            self.session = session
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten - lastReportedBytes >= 1_048_576 else { return }
        lastReportedBytes = totalBytesWritten
        update(totalBytesWritten)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        do {
            guard let response = downloadTask.response else { throw URLError(.badServerResponse) }
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: location, to: copy)
            result = .success((copy, response))
        } catch { result = .failure(error) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let final = error.map { Result<(URL, URLResponse), Error>.failure($0) }
            ?? result ?? .failure(URLError(.unknown))
        continuation?.resume(with: final)
        continuation = nil
        session.finishTasksAndInvalidate()
        self.session = nil
    }
}

enum ModelStoreError: LocalizedError {
    case invalidURL
    case download(String)
    case integrity(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Адрес хранилища должен быть HTTPS-ссылкой."
        case .download(let file): "Не удалось скачать файл \(file)."
        case .integrity(let file): "Проверка файла \(file) не пройдена. Попробуйте ещё раз."
        }
    }
}
