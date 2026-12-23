import Foundation
import os
import Security

enum ServiceState: Equatable {
    case stopped, starting, backingUp, running, stopping
    case failed(String)
}

@MainActor
final class ServerService: ObservableObject {
    static let shared = ServerService()

    @Published private(set) var state: ServiceState = .stopped
    @Published private(set) var backupFailed = false

    private let log = LogFile(name: "server")
    private let postgresLog = LogFile(name: "postgres")
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "state")
    private let tools = ToolRunner()
    private var child: ChildProcess?
    private var postgres: ChildProcess?
    private var postgresStopping = false
    private var stopRequested = false
    private var runTask: Task<Void, Never>?

    var port: Int {
        let stored = UserDefaults.standard.integer(forKey: SettingsKey.port)
        return stored > 0 ? stored : 8080
    }

    var webURL: URL { URL(string: "http://localhost:\(port)")! }
    var logURL: URL { log.url }

    var statusText: String {
        switch state {
        case .stopped: "Stopped"
        case .starting: "Starting\u{2026}"
        case .backingUp: "Backing up database before update\u{2026}"
        case .running: "\(Brand.name) is running"
        case .stopping: "Stopping\u{2026}"
        case .failed(let reason): "Failed: \(reason)"
        }
    }

    var canStart: Bool {
        switch state {
        case .stopped, .failed: true
        default: false
        }
    }

    func start(skipBackup: Bool = false) {
        guard canStart else { return }
        stopRequested = false
        backupFailed = false
        setState(.starting)
        runTask = Task { await run(skipBackup: skipBackup) }
    }

    func stop() async {
        guard !canStart, state != .stopping else { return }
        stopRequested = true
        setState(.stopping)
        tools.cancel()
        if let child {
            child.signal(SIGTERM)
            if !(await child.waitForExit(timeout: 30)) {
                child.signal(SIGKILL)
                _ = await child.waitForExit(timeout: 10)
            }
        }
        await runTask?.value
        await stopPostgres()
        setState(.stopped)
        stopRequested = false
    }

    func killNow() {
        child?.signal(SIGKILL)
        postgres?.signal(SIGKILL)
    }

    private func setState(_ new: ServiceState) {
        guard state != new else { return }
        state = new
        logger.info("state: \(self.statusText, privacy: .public)")
        log.note("state: \(statusText)")
    }

    private func fail(_ reason: String) {
        if case .failed = state { return }
        setState(.failed(reason))
    }

    private func childDidExit(_ status: Int32) {
        guard !stopRequested else { return }
        let last = log.lastLine.map { ": \($0)" } ?? ""
        fail("Server exited with code \(status)\(last)")
        Task { await stopPostgres() }
    }

    private func launch(_ executable: URL, environment: [String: String], directory: URL) throws -> ChildProcess {
        let process = ChildProcess(executable: executable, environment: environment, directory: directory, log: log)
        process.onExit = { [weak self, weak process] status in
            guard let self, let process, self.child === process else { return }
            self.child = nil
            self.childDidExit(status)
        }
        try process.start()
        child = process
        return process
    }

    private func waitForHealth(port: Int, process: ChildProcess) async -> Bool {
        while process.isRunning && !stopRequested {
            if await Self.healthy(port: port) { return true }
            try? await Task.sleep(for: .seconds(2))
        }
        return false
    }

    private static func healthy(port: Int) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/v1/health") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    private static func portAvailable(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return true }
        defer { close(fd) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(truncatingIfNeeded: port)).bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    private func run(skipBackup: Bool) async {
        do {
            try await bringUp(skipBackup: skipBackup)
        } catch {
            guard !stopRequested else { return }
            fail(error.localizedDescription)
            await stopPostgres()
        }
    }

    private func checkStop() throws {
        if stopRequested { throw CancellationError() }
    }

    private func backUp(from previous: ServerBuild?, to bundled: ServerBuild, pgBin: URL, env: [String: String]) async throws {
        let fm = FileManager.default
        let run = AppPaths.postgresRun
        let name = Backups.fileName(from: previous, to: bundled)
        let final = AppPaths.backups.appendingPathComponent(name)
        let partial = AppPaths.backups.appendingPathComponent(name + ".partial")
        func failed(_ reason: String) -> ServiceError {
            backupFailed = true
            return ServiceError("Backup before update failed: \(reason)")
        }
        do {
            try AppPaths.makeDirectory(AppPaths.backups, mode: 0o700)
        } catch {
            throw failed(error.localizedDescription)
        }
        let required = Backups.diskSize(of: AppPaths.postgresData)
        if let free = Backups.freeBytes(), free < required {
            let format = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            throw failed("not enough free disk space (\(format(free)) free, \(format(required)) needed)")
        }
        guard fm.createFile(atPath: partial.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw failed("could not create \(partial.path)")
        }
        let result = await tools.run(
            pgBin.appendingPathComponent("pg_dump"),
            ["-Fc", "-h", run.path, "-p", "5432", "-U", Brand.slug, "-d", Brand.slug, "-f", partial.path],
            environment: env, log: postgresLog)
        if stopRequested {
            try? fm.removeItem(at: partial)
            throw CancellationError()
        }
        guard result.status == 0 else {
            try? fm.removeItem(at: partial)
            let last = result.output.split(separator: "\n").last.map { ": \($0)" } ?? ""
            throw failed("pg_dump exited with code \(result.status)\(last)")
        }
        do {
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: partial.path)
            try fm.moveItem(at: partial, to: final)
        } catch {
            try? fm.removeItem(at: partial)
            throw failed(error.localizedDescription)
        }
        let size = (try? final.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        log.note("backup: \(final.path) (\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))")
        Backups.prune()
    }

    private func bringUp(skipBackup: Bool) async throws {
        guard let serverBinary = AppPaths.helper("\(Brand.slug)-server") else {
            throw ServiceError("Server binary not bundled")
        }
        guard let pgBin = AppPaths.postgresBin() else {
            throw ServiceError("PostgreSQL 18 not found. Install it with: brew install postgresql@18")
        }
        guard Self.portAvailable(port) else { throw ServiceError("Port \(port) is in use") }
        let bundled = ServerBuild.bundled()
        let previous = ServerBuild.recorded()
        if let previous, bundled != previous, bundled.isOlder(than: previous) {
            throw ServiceError("This data was last used by a newer \(Brand.name) (\(previous.label)). Install that version or a newer one.")
        }
        let fm = FileManager.default
        let data = AppPaths.postgresData
        let run = AppPaths.postgresRun
        let serverDir = AppPaths.serverDir
        try AppPaths.makeDirectory(AppPaths.root)
        try AppPaths.makeDirectory(AppPaths.postgres)
        try AppPaths.makeDirectory(run, mode: 0o700)
        for sub in ["", "tmp", "artwork", "transcode", "downloads", "plugins"] {
            try AppPaths.makeDirectory(serverDir.appendingPathComponent(sub))
        }

        var env = AppPaths.environment(prefixing: [pgBin], bundled: ["OPENSSL_CONF"])
        env["LC_ALL"] = "en_US.UTF-8"
        let pg = postgresLog

        let freshCluster = !fm.fileExists(atPath: data.appendingPathComponent("PG_VERSION").path)
        if freshCluster {
            let result = await tools.run(
                pgBin.appendingPathComponent("initdb"),
                ["-D", data.path, "-U", Brand.slug, "--encoding=UTF8", "--locale=en_US.UTF-8",
                 "--auth-local=trust", "--auth-host=scram-sha-256"],
                environment: env, log: pg)
            try checkStop()
            guard result.status == 0 else { throw ServiceError("initdb failed (exit \(result.status))") }
        }

        if fm.fileExists(atPath: data.appendingPathComponent("postmaster.pid").path) {
            _ = await tools.run(pgBin.appendingPathComponent("pg_ctl"), ["stop", "-D", data.path, "-m", "fast", "-w"], environment: env, log: pg)
            try checkStop()
        }

        let postgresProcess = ChildProcess(
            executable: pgBin.appendingPathComponent("postgres"),
            arguments: ["-D", data.path, "-c", "listen_addresses=", "-c", "unix_socket_directories=\(run.path)",
                        "-c", "unix_socket_permissions=0700", "-c", "port=5432"],
            environment: env, directory: nil, log: pg)
        postgresProcess.onExit = { [weak self, weak postgresProcess] status in
            guard let self, let postgresProcess, self.postgres === postgresProcess else { return }
            self.postgres = nil
            guard !self.postgresStopping, !self.stopRequested else { return }
            self.fail("PostgreSQL exited with code \(status)")
            self.child?.signal(SIGTERM)
        }
        try postgresProcess.start()
        postgres = postgresProcess

        let isReady = pgBin.appendingPathComponent("pg_isready")
        let deadline = Date().addingTimeInterval(60)
        var ready = false
        while Date() < deadline {
            try checkStop()
            guard postgresProcess.isRunning else { throw ServiceError("PostgreSQL exited during startup, see the PostgreSQL log") }
            let result = await tools.run(isReady, ["-h", run.path, "-p", "5432", "-U", Brand.slug], environment: env, log: pg)
            if result.status == 0 { ready = true; break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        try checkStop()
        guard ready else { throw ServiceError("PostgreSQL did not become ready within 60 seconds") }

        let created = await tools.run(pgBin.appendingPathComponent("createdb"), ["-h", run.path, "-U", Brand.slug, Brand.slug], environment: env, log: pg)
        try checkStop()
        guard created.status == 0 || created.output.contains("already exists") else {
            throw ServiceError("Could not create the \(Brand.slug) database")
        }

        var backedUp = false
        if previous != bundled {
            log.note("update: \(previous?.label ?? "none") -> \(bundled.label)")
            if !freshCluster {
                if skipBackup {
                    log.note("backup skipped by request")
                } else {
                    setState(.backingUp)
                    try await backUp(from: previous, to: bundled, pgBin: pgBin, env: env)
                    backedUp = true
                    setState(.starting)
                }
            }
            try ServerBuild.record(bundled)
        }

        let secret = try secretKey()
        let port = self.port
        var serverEnv = AppPaths.environment(
            prefixing: [pgBin, AppPaths.ffmpegBin()],
            bundled: ["FONTCONFIG_PATH", "LIBHEIF_PLUGIN_PATH", "GIO_MODULE_DIR", "OPENSSL_CONF"])
        serverEnv["DATABASE_URL"] = databaseURL(socketDirectory: run.path)
        serverEnv["SECRET_KEY"] = secret
        serverEnv["PORT"] = String(port)
        if backedUp { serverEnv["SILO_SKIP_BACKUP_BEFORE_MIGRATE"] = "true" }
        if let vips = AppPaths.bundledResource("vips") { serverEnv["VIPSHOME"] = vips.path }
        if let ffmpeg = AppPaths.bundledResource("ffmpeg/bin/ffmpeg") { serverEnv["SILO_FFMPEG_PATH"] = ffmpeg.path }
        serverEnv["TMPDIR"] = serverDir.appendingPathComponent("tmp").path + "/"
        serverEnv["SILO_ARTWORK_PATH"] = serverDir.appendingPathComponent("artwork").path
        serverEnv["SILO_TRANSCODE_DIR"] = serverDir.appendingPathComponent("transcode").path
        serverEnv["SILO_DOWNLOAD_ARTIFACT_DIR"] = serverDir.appendingPathComponent("downloads").path
        serverEnv["SILO_PLUGIN_CACHE_DIR"] = serverDir.appendingPathComponent("plugins").path

        try checkStop()
        let process = try launch(serverBinary, environment: serverEnv, directory: serverDir)
        if await waitForHealth(port: port, process: process), !stopRequested {
            setState(.running)
        }
    }

    private func databaseURL(socketDirectory: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let host = socketDirectory.addingPercentEncoding(withAllowedCharacters: allowed) ?? socketDirectory
        return "postgres://\(Brand.slug)@/\(Brand.slug)?host=\(host)&port=5432&sslmode=disable"
    }

    private func secretKey() throws -> String {
        if let existing = try? String(contentsOf: AppPaths.secretKey, encoding: .utf8) {
            let trimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 32 { return trimmed }
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw ServiceError("Could not generate the secret key")
        }
        let key = bytes.map { String(format: "%02x", $0) }.joined()
        try AppPaths.writePrivate(key, to: AppPaths.secretKey)
        return key
    }

    private func stopPostgres() async {
        guard let process = postgres else { return }
        postgresStopping = true
        process.signal(SIGINT)
        if !(await process.waitForExit(timeout: 30)) {
            process.signal(SIGQUIT)
            if !(await process.waitForExit(timeout: 10)) { process.signal(SIGKILL) }
        }
        postgres = nil
        postgresStopping = false
    }
}
