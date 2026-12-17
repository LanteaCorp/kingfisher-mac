import Foundation

@MainActor
final class ChildProcess {
    private let process = Process()
    private let log: LogFile
    var onExit: ((Int32) -> Void)?

    init(executable: URL, arguments: [String] = [], environment: [String: String], directory: URL?, log: LogFile) {
        self.log = log
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
    }

    var pid: Int32 { process.processIdentifier }
    var isRunning: Bool { process.isRunning }

    func start() throws {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let log = log
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                Task { @MainActor in log.append(data) }
            }
        }
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            Task { @MainActor in self?.onExit?(status) }
        }
        try process.run()
    }

    func signal(_ signal: Int32) {
        if process.isRunning { kill(process.processIdentifier, signal) }
    }

    func waitForExit(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning {
            if Date() > deadline { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }
}

@MainActor
final class ToolRunner {
    private var current: Process?

    func run(_ executable: URL, _ arguments: [String], environment: [String: String], log: LogFile) async -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        current = process
        defer { current = nil }
        let result: (Int32, String) = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: (-1, error.localizedDescription))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
        let trimmed = result.1.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { log.append(Data((trimmed + "\n").utf8)) }
        return (result.0, trimmed)
    }

    func cancel() {
        current?.terminate()
    }
}
