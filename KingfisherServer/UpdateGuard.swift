import Foundation

struct ServerBuild: Codable, Equatable {
    var appVersion: String
    var revision: String?
    var dirty: Bool?
    var latestMigration: String?
    var builtAt: String?

    static func bundled() -> ServerBuild {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        var build = ServerBuild(appVersion: version)
        if let url = AppPaths.bundledResource("server-build.json"),
           let data = try? Data(contentsOf: url),
           let stamp = try? JSONDecoder().decode(Stamp.self, from: data) {
            build.revision = stamp.revision
            build.dirty = stamp.dirty
            build.latestMigration = stamp.latestMigration
            build.builtAt = stamp.builtAt
        }
        return build
    }

    private struct Stamp: Decodable {
        var revision: String?
        var dirty: Bool?
        var latestMigration: String?
        var builtAt: String?
    }

    static func recorded() -> ServerBuild? {
        guard let data = try? Data(contentsOf: AppPaths.lastRun) else { return nil }
        return try? JSONDecoder().decode(ServerBuild.self, from: data)
    }

    static func record(_ build: ServerBuild) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(build).write(to: AppPaths.lastRun, options: .atomic)
    }

    var label: String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-")
        var text = appVersion
        if let revision, !revision.isEmpty { text += "-" + revision.prefix(8) }
        return String(text.filter { allowed.contains($0) })
    }

    func isOlder(than other: ServerBuild) -> Bool {
        if let a = latestMigration, let b = other.latestMigration, a != b {
            return Self.compareNumeric(a, b) < 0
        }
        let a = appVersion.split(separator: ".").map { Int($0) ?? 0 }
        let b = other.appVersion.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    private static func compareNumeric(_ a: String, _ b: String) -> Int {
        func trimmed(_ s: String) -> String {
            let t = s.drop { $0 == "0" }
            return t.isEmpty ? "0" : String(t)
        }
        let x = trimmed(a), y = trimmed(b)
        if x.count != y.count { return x.count < y.count ? -1 : 1 }
        return x == y ? 0 : (x < y ? -1 : 1)
    }
}

enum Backups {
    static let keep = 3
    private static let fm = FileManager.default

    static func fileName(from old: ServerBuild?, to new: ServerBuild) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "pre-update-\(formatter.string(from: Date()))-\(old?.label ?? "unknown")-to-\(new.label).dump"
    }

    static func existing() -> [URL] {
        let urls = (try? fm.contentsOfDirectory(at: AppPaths.backups, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix("pre-update-") && $0.pathExtension == "dump" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func prune(keeping count: Int = keep) {
        let all = existing()
        for url in all.dropLast(count) { try? fm.removeItem(at: url) }
        let urls = (try? fm.contentsOfDirectory(at: AppPaths.backups, includingPropertiesForKeys: nil)) ?? []
        for url in urls where url.pathExtension == "partial" { try? fm.removeItem(at: url) }
    }

    static func diskSize(of directory: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let walker = fm.enumerator(at: directory, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func freeBytes() -> Int64? {
        let values = try? AppPaths.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage { return important }
        return values?.volumeAvailableCapacity.map { Int64($0) }
    }
}
