import Foundation

/// App 与 Widget 共用的数据模型与存储
struct Package: Codable, Identifiable, Equatable {
    var id: String
    var code: String
    var carrier: String
    var site: String
    var arrivedAt: Date
    var done: Bool
    var doneAt: Date?
    var ignored: Bool
    var source: String
    var raw: String

    init(code: String, carrier: String, site: String,
         arrivedAt: Date = Date(), source: String = "sms", raw: String = "") {
        self.code = code
        self.carrier = carrier
        self.site = site
        self.arrivedAt = arrivedAt
        self.done = false
        self.doneAt = nil
        self.ignored = false
        self.source = source
        self.raw = raw
        self.id = Package.makeID(code: code, site: site)
    }

    static func makeID(code: String, site: String) -> String {
        let a = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let b = site.trimmingCharacters(in: .whitespacesAndNewlines)
        return a + "|" + b
    }

    var ageHours: Double { Date().timeIntervalSince(arrivedAt) / 3600 }
    var isStale: Bool { !done && ageHours > 48 }
}

/// 共享文件存储：/var/mobile/Library/KuaiDi/packages.json
/// App、Widget 扩展、守护进程三方都读写这一个文件，靠 no-sandbox 权限跨沙盒。
enum SharedStore {
    static let dirPath = "/var/mobile/Library/KuaiDi"
    static var filePath: String { dirPath + "/packages.json" }

    /// 找不到主路径时的兜底（App 容器内）
    static var fallbackPath: String {
        let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first
            ?? NSTemporaryDirectory()
        return docs + "/packages.json"
    }

    static func read() -> [Package] {
        for path in [filePath, fallbackPath] {
            if let data = FileManager.default.contents(atPath: path),
               let list = try? JSONDecoder().decode([Package].self, from: data) {
                return list
            }
        }
        return []
    }

    static func usablePath() -> String {
        let fm = FileManager.default
        if fm.fileExists(atPath: dirPath) { return filePath }
        if (try? fm.createDirectory(atPath: dirPath, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o777])) != nil {
            return filePath
        }
        return fallbackPath
    }

    static func write(_ items: [Package]) {
        let path = usablePath()
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
        if path == filePath {
            try? FileManager.default.setAttributes([.posixPermissions: 0o666],
                                                   ofItemAtPath: path)
        }
    }

    static func debugInfo() -> String {
        let fm = FileManager.default
        var lines: [String] = []
        for p in [filePath, fallbackPath] {
            if let attrs = try? fm.attributesOfItem(atPath: p) {
                let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                let perm = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
                lines.append("\(p)\n  \(size) B  perm \(String(perm, radix: 8))")
            } else {
                lines.append("\(p)\n  不存在")
            }
        }
        return lines.joined(separator: "\n")
    }
}