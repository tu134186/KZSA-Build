import Foundation
import Combine

struct Package: Codable, Identifiable, Equatable {
    var id: String
    var code: String
    var carrier: String
    var site: String
    var location: String
    var arrivedAt: Date
    var done: Bool
    var doneAt: Date?
    var ignored: Bool
    var source: String
    var raw: String

    init(code: String, carrier: String, site: String, location: String = "",
         arrivedAt: Date = Date(), source: String = "sms", raw: String = "") {
        self.code = code
        self.carrier = carrier
        self.site = site
        self.location = location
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

final class Store: ObservableObject {
    static let shared = Store()

    @Published var items: [Package] = []
    private let key = "kuaidi.items.v1"

    private init() { load() }

    var active: [Package] {
        items.filter { !$0.done && !$0.ignored }
             .sorted { $0.arrivedAt > $1.arrivedAt }
    }

    var picked: [Package] {
        items.filter { $0.done && !$0.ignored }
             .sorted { ($0.doneAt ?? $0.arrivedAt) > ($1.doneAt ?? $1.arrivedAt) }
    }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Package].self, from: data) else {
            items = []
            return
        }
        items = list
    }

    func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    @discardableResult
    func merge(_ incoming: [Package]) -> (added: Int, updated: Int) {
        var added = 0, updated = 0
        for p in incoming {
            if let idx = items.firstIndex(where: { $0.id == p.id }) {
                // 保留用户已经标记的已取/忽略状态，只刷新描述信息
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
                added += 1
            }
        }
        if added > 0 || updated > 0 { save() }
        return (added, updated)
    }

    func markDone(_ p: Package, _ value: Bool = true) {
        guard let idx = items.firstIndex(where: { $0.id == p.id }) else { return }
        items[idx].done = value
        items[idx].doneAt = value ? Date() : nil
        save()
    }

    func ignore(_ p: Package) {
        guard let idx = items.firstIndex(where: { $0.id == p.id }) else { return }
        items[idx].ignored = true
        save()
    }

    func restore(_ p: Package) {
        guard let idx = items.firstIndex(where: { $0.id == p.id }) else { return }
        items[idx].done = false
        items[idx].ignored = false
        items[idx].doneAt = nil
        save()
    }

    func addManual(code: String, site: String, carrier: String) -> Bool {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty else { return false }
        let s = site.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = Package(code: c, carrier: carrier.isEmpty ? "手动" : carrier,
                        site: s.isEmpty ? "手动添加" : s, source: "manual")
        if items.contains(where: { $0.id == p.id }) { return false }
        items.append(p)
        save()
        return true
    }

    /// 已取超过 7 天、且到达超过 30 天的记录清理掉
    func prune() {
        let now = Date()
        items.removeAll { p in
            if p.ignored { return now.timeIntervalSince(p.arrivedAt) > 7 * 86400 }
            guard p.done else { return false }
            let t = p.doneAt ?? p.arrivedAt
            return now.timeIntervalSince(t) > 7 * 86400
        }
        save()
    }
}