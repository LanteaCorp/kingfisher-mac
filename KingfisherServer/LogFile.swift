import Foundation

@MainActor
final class LogFile {
    let url: URL
    private(set) var lastLine: String?
    private var handle: FileHandle?

    init(name: String) {
        url = AppPaths.logs.appendingPathComponent("\(name).log")
        try? FileManager.default.createDirectory(at: AppPaths.logs, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
    }

    func append(_ data: Data) {
        try? handle?.write(contentsOf: data)
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        if let last = lines.last { lastLine = String(last) }
    }

    func note(_ message: String) {
        try? handle?.write(contentsOf: Data("[\(Brand.slug)] \(message)\n".utf8))
    }
}
