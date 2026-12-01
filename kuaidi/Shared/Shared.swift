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
    /// 已经提醒过的滞留档位（24/36/48/72 小时），避免重复打扰
    var reminded: [Int]?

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
        self.reminded = nil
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

    /// 小件扩展（Widget）自己的容器：/var/mobile/Containers/Data/PluginKitPlugin/.../Documents/packages.json
    /// 插件的沙盒一定能读自己的容器，所以 App/守护进程主动往里写最可靠。
    static func widgetContainerPaths() -> [String] {
        let base = "/var/mobile/Containers/Data/PluginKitPlugin"
        guard let dirs = try? FileManager.default.contentsOfDirectory(atPath: base) else { return [] }
        var out: [String] = []
        for d in dirs {
            let root = base + "/" + d
            let meta = root + "/.com.apple.mobile_container_manager.metadata.plist"
            guard let data = FileManager.default.contents(atPath: meta),
                  let any = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                  let dict = any as? [String: Any] else { continue }
            let id = (dict["MCMMetadataIdentifier"] as? String) ?? ""
            if id == "com.minis.kuaidi.widget" {
                out.append(root + "/Documents/packages.json")
            }
        }
        return out
    }

    static func readPaths() -> [String] {
        // App Group 容器最优先（App 与 Widget 都能读），其次自容器、共享目录
        var p: [String] = []
        if let g = groupPath { p.append(g) }
        p.append(fallbackPath)
        p.append(filePath)
        p.append(contentsOf: widgetContainerPaths())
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

    /// 写入所有位置：主路径 + 自容器 + 小组件容器 + App Group，保证三方都能读到
    static func write(_ items: [Package]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        var targets: [String] = []
        if let g = groupPath { targets.append(g) }
        targets.append(usablePath())
        targets.append(fallbackPath)
        targets.append(contentsOf: widgetContainerPaths())

        for path in Set(targets) {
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
        var all = [filePath, fallbackPath] + widgetContainerPaths()
        if let g = groupPath { all.insert(g, at: 0) }
        for p in all {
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

// MARK: - 滞留提醒（App 与守护进程共用）

let reminderStages = [24, 36, 48, 72]

func reminderTitle(_ p: Package) -> String {
    return "取件码 \(p.code)"
}

func reminderBody(_ p: Package, _ stage: Int) -> String {
    switch stage {
    case 24: return "已存放 24 小时，记得去取 · \(p.site)"
    case 36: return "已存放 36 小时，还没取 · \(p.site)"
    case 48: return "已 48 小时！快去取，可能要退回了 · \(p.site)"
    default: return "已存放 \(stage) 小时，还没取 · \(p.site)"
    }
}

/// 计算本轮需要提醒的（包裹，档位）。每个档位只提醒一次；离线跨档时只补最高档。
@discardableResult
func collectDueReminders(_ items: inout [Package]) -> [(Package, Int)] {
    var out: [(Package, Int)] = []
    for idx in items.indices {
        var p = items[idx]
        guard !p.done, !p.ignored else { continue }
        let age = p.ageHours
        let sent = Set(p.reminded ?? [])
        let applicable = reminderStages.filter { age >= Double($0) }
        guard let top = applicable.max(), !sent.contains(top) else { continue }
        var newSent = sent
        for s in applicable where s <= top { newSent.insert(s) }
        p.reminded = Array(newSent).sorted()
        items[idx] = p
        out.append((p, top))
    }
    return out
}
