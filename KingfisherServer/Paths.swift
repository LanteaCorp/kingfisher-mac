import Foundation

enum Brand {
    static let name = value("BrandName")
    static let slug = value("BrandSlug")
    static let menuBarIcon = value("BrandMenuBarIcon")

    private static func value(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as! String
    }
}

enum AppPaths {
    private static let fm = FileManager.default
    private static let home = fm.homeDirectoryForCurrentUser

    static let root = home.appendingPathComponent("Library/Application Support/\(Brand.name)")
    static let logs = home.appendingPathComponent("Library/Logs/\(Brand.name)")
    static let postgres = root.appendingPathComponent("postgres")
    static let postgresData = postgres.appendingPathComponent("data")
    static let postgresRun = postgres.appendingPathComponent("run")
    static let serverDir = root.appendingPathComponent("server")
    static let secretKey = root.appendingPathComponent("secret-key")
    static let backups = root.appendingPathComponent("backups")
    static let lastRun = root.appendingPathComponent("last-run.json")

    static var contents: URL { Bundle.main.bundleURL.appendingPathComponent("Contents") }

    static func bundledResource(_ path: String) -> URL? {
        let url = contents.appendingPathComponent("Resources/\(path)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func helper(_ name: String) -> URL? {
        executable(Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name)"))
    }

    static func postgresBin() -> URL? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("postgres/bin"),
            URL(fileURLWithPath: "/opt/homebrew/opt/postgresql@18/bin"),
            URL(fileURLWithPath: "/usr/local/opt/postgresql@18/bin"),
        ]
        return candidates.compactMap { $0 }.first { executable($0.appendingPathComponent("postgres")) != nil }
    }

    static func ffmpegBin() -> URL? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("ffmpeg/bin"),
            URL(fileURLWithPath: "/opt/silo-ffmpeg/bin"),
            URL(fileURLWithPath: "/opt/homebrew/opt/ffmpeg-full/bin"),
            URL(fileURLWithPath: "/usr/local/opt/ffmpeg-full/bin"),
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ]
        return candidates.compactMap { $0 }.first { executable($0.appendingPathComponent("ffmpeg")) != nil }
    }

    static func executable(_ url: URL) -> URL? {
        fm.isExecutableFile(atPath: url.path) ? url : nil
    }

    static func makeDirectory(_ url: URL, mode: Int = 0o755) throws {
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    static func writePrivate(_ text: String, to url: URL) throws {
        try makeDirectory(url.deletingLastPathComponent(), mode: 0o700)
        try? fm.removeItem(at: url)
        guard fm.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw ServiceError("Could not write \(url.path)")
        }
    }

    private static let bundledVariables: [String: String] = [
        "FONTCONFIG_PATH": "etc/fonts",
        "LIBHEIF_PLUGIN_PATH": "etc/no-modules",
        "GIO_MODULE_DIR": "etc/no-modules",
        "OPENSSL_CONF": "etc/openssl.cnf",
    ]

    static func environment(prefixing dirs: [URL?], bundled: [String] = []) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existing = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (dirs.compactMap { $0?.path } + [existing]).joined(separator: ":")
        for name in bundled {
            if let path = bundledVariables[name], let url = bundledResource(path) { env[name] = url.path }
        }
        return env
    }
}

enum SettingsKey {
    static let autoStartServer = "autoStartServer"
    static let port = "port"
}

struct ServiceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
