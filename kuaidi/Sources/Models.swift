import Foundation
import Combine
import WidgetKit
import UIKit

final class Store: ObservableObject {
    static let shared = Store()

    @Published var items: [Package] = []
    private var lastArrival: Date?

    private init() { reload() }

    var active: [Package] {
        items.filter { !$0.done && !$0.ignored }
             .sorted { $0.arrivedAt > $1.arrivedAt }
    }

    var picked: [Package] {
        items.filter { $0.done && !$0.ignored }
             .sorted { ($0.doneAt ?? $0.arrivedAt) > ($1.doneAt ?? $1.arrivedAt) }
    }

    /// 从共享文件重新读取（守护进程可能刚写过）
    func reload() {
        items = SharedStore.read()
        lastArrival = active.first?.arrivedAt
    }

    func save() {
        SharedStore.write(items)
        WidgetCenter.shared.reloadAllTimelines()
        let n = items.filter { !$0.done && !$0.ignored }.count
        DispatchQueue.main.async {
            UIApplication.shared.applicationIconBadgeNumber = n
        }
    }

    @discardableResult
    func merge(_ incoming: [Package]) -> (added: Int, updated: Int) {
        let r = mergePackages(into: &items, from: incoming)
        if r.added > 0 || r.updated > 0 { save() }
        return (r.added, r.updated)
    }

    /// 计算并标记本轮应提醒的滞留档位
    func runReminders() -> [(Package, Int)] {
        let due = collectDueReminders(&items)
        if !due.isEmpty { save() }
        return due
    }

    func markDone(_ p: Package, _ value: Bool = true) {        guard let idx = items.firstIndex(where: { $0.id == p.id }) else { return }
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