import Foundation

/// Downloads the AI model once and keeps it on the phone.
final class ModelStore: NSObject, ObservableObject, URLSessionDownloadDelegate {
    enum State: Equatable { case missing, downloading(Double), ready, failed(String) }

    @Published private(set) var state: State = .missing
    static let megabytes = 491
    private static let source = URL(string:
        "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf")!

    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    private var task: URLSessionDownloadTask?

    var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("pika-model.gguf")
    }

    override init() {
        super.init()
        if FileManager.default.fileExists(atPath: file.path) { state = .ready }
    }

    func download() {
        guard task == nil else { return }
        state = .downloading(0)
        task = session.downloadTask(with: Self.source)
        task?.resume()
    }

    func cancel() { task?.cancel() }

    func delete() {
        try? FileManager.default.removeItem(at: file)
        state = .missing
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytes: Int64,
                    totalBytesWritten done: Int64, totalBytesExpectedToWrite total: Int64) {
        if total > 0 { state = .downloading(Double(done) / Double(total)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo place: URL) {
        do {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let handle = try FileHandle(forReadingFrom: place)
            defer { try? handle.close() }
            guard try handle.read(upToCount: 4) == Data("GGUF".utf8) else { throw URLError(.cannotParseResponse) }
            var target = file
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: place, to: target)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
            state = .ready
        } catch {
            state = .failed("The download didn't work. Check your internet and free space.")
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        self.task = nil
        guard let error else { return }
        state = (error as? URLError)?.code == .cancelled ? .missing : .failed(error.localizedDescription)
    }
}
