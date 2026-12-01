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
    static let groupID = "group.com.minis.kuaidi"

    static var filePath: String { dirPath + "/packages.json" }

    /// App Group 共享容器（TrollStore/越狱下两端都能访问）
    static var groupPath: String? {
        guard let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: groupID) else { return nil }
        return url.appendingPathComponent("packages.json").path
    }

    /// 找不到主路径时的兜底（App 容器内）
    static var fallbackPath: String {
        let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first
            ?? NSTemporaryDirectory()
        return docs + "/packages.json"
    }

    static func readPaths() -> [String] {
        var p: [String] = []
        if let g = groupPath { p.append(g) }
        p.append(filePath)
        p.append(fallbackPath)
        return p
    }

    static func read() -> [Package] {
        for path in readPaths() {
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

    /// 写入所有可写位置：App Group + 主路径 + 兜底，确保 App/Widget/守护进程都能读到
    static func write(_ items: [Package]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        var targets: [String] = []
        if let g = groupPath { targets.append(g) }
        targets.append(usablePath())
        targets.append(fallbackPath)

        for path in targets {
            let dir = (path as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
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

/// App 与守护进程共用的合并逻辑。返回新增条数、更新条数与新增列表。
@discardableResult
func mergePackages(into items: inout [Package], from incoming: [Package])
    -> (added: Int, updated: Int, newOnes: [Package]) {
    var added = 0, updated = 0
    var fresh: [Package] = []
    for p in incoming {
        if let idx = items.firstIndex(where: { $0.id == p.id }) {
            let old = items[idx]
            if old.done || old.ignored {
                items[idx].site = p.site.isEmpty ? old.site : p.site
                if !p.raw.isEmpty { items[idx].raw = p.raw }
            } else {
                items[idx].code = p.code
                items[idx].carrier = p.carrier.isEmpty ? old.carrier : p.carrier
                items[idx].site = p.site.isEmpty ? old.site : p.site
                items[idx].arrivedAt = min(old.arrivedAt, p.arrivedAt)
                if !p.raw.isEmpty { items[idx].raw = p.raw }
            }
            updated += 1
        } else {
            items.append(p)
            fresh.append(p)
            added += 1
        }
    }
    return (added, updated, fresh)
}