import SwiftUI

struct StatsView: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.presentationMode) private var pm

    private var monthPicked: Int {
        let cal = Calendar.current
        let now = Date()
        return store.items.filter { p in
            guard p.done, let d = p.doneAt else { return false }
            return cal.isDate(d, equalTo: now, toGranularity: .month)
        }.count
    }

    private var byCarrier: [(String, Int)] {
        var m: [String: Int] = [:]
        for p in store.active { m[p.carrier, default: 0] += 1 }
        return m.sorted { $0.value > $1.value }
    }

    private var oldest: Package? {
        store.active.min { $0.arrivedAt < $1.arrivedAt }
    }

    private var avgWaitHours: Double {
        let picked = store.items.filter { $0.done && $0.doneAt != nil }
        guard !picked.isEmpty else { return 0 }
        let total = picked.reduce(0.0) { $0 + ($1.doneAt ?? $1.arrivedAt).timeIntervalSince($1.arrivedAt) }
        return total / Double(picked.count) / 3600
    }

    var body: some View {
        NavigationView {
            List {
                Section("待取") {
                    stat("待取件数", "\(store.active.count)")
                    stat("涉及站点", "\(Set(store.active.map { $0.site }).count)")
                    if let o = oldest {
                        stat("最早一件", "\(ageText(o.arrivedAt))（\(o.site)）")
                    }
                }
                Section("历史") {
                    stat("本月已取", "\(monthPicked) 件")
                    stat("累计已取", "\(store.picked.count) 件")
                    stat("平均存放", String(format: "%.1f 小时", avgWaitHours))
                }
                if !byCarrier.isEmpty {
                    Section("待取按承运商") {
                        ForEach(byCarrier, id: \.0) { row in
                            HStack {
                                Text(row.0)
                                Spacer()
                                Text("\(row.1) 件").foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("统计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { pm.wrappedValue.dismiss() }
                }
            }
        }
    }

    private func stat(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundColor(.secondary)
            Spacer()
            Text(v).fontWeight(.medium)
        }
    }
}