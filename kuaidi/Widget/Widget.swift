import WidgetKit
import SwiftUI

struct Entry: TimelineEntry {
    let date: Date
    let items: [Package]
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), items: [
            Package(code: "5-2-3021", carrier: "菜鸟驿站", site: "菜鸟驿站(XX路店)",
                    arrivedAt: Date().addingTimeInterval(-3600)),
            Package(code: "JD4471", carrier: "京东", site: "京东快递柜",
                    arrivedAt: Date().addingTimeInterval(-7200))
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), items: load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let e = Entry(date: Date(), items: load())
        // 尽量勤刷新；守护进程写入时 App 也会 reloadAllTimelines()
        let next = Calendar.current.date(byAdding: .minute, value: 2, to: Date()) ?? Date().addingTimeInterval(120)
        completion(Timeline(entries: [e], policy: .after(next)))
    }

    private func load() -> [Package] {
        SharedStore.read()
            .filter { !$0.done && !$0.ignored }
            .sorted { $0.arrivedAt > $1.arrivedAt }
    }
}

struct KuaiDiWidget: Widget {
    let kind = "KuaiDiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WidgetView(entry: entry)
        }
        .configurationDisplayName("待取快递")
        .description("显示还没取的快递取件码")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
        default: large
        }
    }

    private var accent: Color { entry.items.isEmpty ? .secondary : .blue }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "shippingbox.fill").font(.system(size: 12))
                Text("待取").font(.system(size: 12, weight: .semibold))
                Spacer()
            }
            .foregroundColor(.secondary)

            if entry.items.isEmpty {
                Spacer()
                Image(systemName: "checkmark.circle").font(.system(size: 26)).foregroundColor(.green)
                Text("都取完了").font(.system(size: 13, weight: .medium)).foregroundColor(.secondary)
                Spacer()
            } else {
                Text("\(entry.items.count)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundColor(accent)
                if let first = entry.items.first {
                    Text(first.code)
                        .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(first.site)
                        .font(.system(size: 11)).foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(2)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("待取 \(entry.items.count) 件", stale: entry.items.filter { $0.isStale }.count)
            if entry.items.isEmpty { emptyBody }
            else {
                ForEach(entry.items.prefix(3)) { p in
                    row(p)
                    if p.id != entry.items.prefix(3).last?.id { Divider().opacity(0.4) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("待取 \(entry.items.count) 件", stale: entry.items.filter { $0.isStale }.count)
            if entry.items.isEmpty { emptyBody }
            else {
                ForEach(entry.items.prefix(6)) { p in
                    row(p)
                    if p.id != entry.items.prefix(6).last?.id { Divider().opacity(0.4) }
                }
                if entry.items.count > 6 {
                    Text("另有 \(entry.items.count - 6) 件")
                        .font(.system(size: 11)).foregroundColor(.secondary)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func header(_ title: String, stale: Int) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .semibold))
            if stale > 0 {
                Text("滞留 \(stale)").font(.system(size: 10, weight: .medium))
                    .foregroundColor(.orange)
            }
            Spacer()
            Text(nowText()).font(.system(size: 10)).foregroundColor(.secondary)
        }
        .padding(.bottom, 6)
    }

    private func nowText() -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: entry.date)
    }

    private var emptyBody: some View {
        VStack(spacing: 4) {
            Spacer()
            Image(systemName: "checkmark.circle").font(.system(size: 22)).foregroundColor(.green)
            Text("没有待取件").font(.system(size: 12)).foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ p: Package) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.code)
                    .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("\(p.carrier) · \(p.site)")
                    .font(.system(size: 10)).foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(age(p.arrivedAt))
                .font(.system(size: 10))
                .foregroundColor(p.isStale ? .orange : .secondary)
        }
        .padding(.vertical, 5)
    }

    private func age(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 3600 { return "\(max(1, Int(s / 60)))分" }
        if s < 86400 { return "\(Int(s / 3600))时" }
        return "\(Int(s / 86400))天"
    }
}

@main
struct WidgetBundleMain: WidgetBundle {
    var body: some Widget { KuaiDiWidget() }
}