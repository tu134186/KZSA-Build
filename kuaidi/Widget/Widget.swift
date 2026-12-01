import WidgetKit
import SwiftUI

struct Entry: TimelineEntry {
    let date: Date
    let items: [Package]
    var hasDataFile: Bool = true
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), items: [
            Package(code: "5-2-3021", carrier: "中通", site: "菜鸟驿站(示例店)",
                    arrivedAt: Date().addingTimeInterval(-3600)),
            Package(code: "3-6-8800", carrier: "圆通", site: "菜鸟驿站(示例店)",
                    arrivedAt: Date().addingTimeInterval(-7200)),
            Package(code: "JD4471", carrier: "京东", site: "丰巢快递柜",
                    arrivedAt: Date().addingTimeInterval(-9000))
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), items: load(), hasDataFile: readable()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let e = Entry(date: Date(), items: load(), hasDataFile: readable())
        let next = Calendar.current.date(byAdding: .minute, value: 2, to: Date()) ?? Date().addingTimeInterval(120)
        completion(Timeline(entries: [e], policy: .after(next)))
    }

    private func readable() -> Bool {
        SharedStore.readPaths().contains { FileManager.default.isReadableFile(atPath: $0) }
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

// MARK: - 视图

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    let entry: Entry

    private var accent: Color { Color(red: 0.30, green: 0.60, blue: 1.0) }
    private var staleCount: Int { entry.items.filter { $0.isStale }.count }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            case .systemMedium: listWidget(maxRows: 3)
            default: listWidget(maxRows: 6)
            }
        }
        .padding(family == .systemSmall ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetBackground(bg)
    }

    private var bg: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(red: 0.10, green: 0.12, blue: 0.17), Color(red: 0.05, green: 0.06, blue: 0.09)]
                : [Color(red: 0.95, green: 0.97, blue: 1.0), Color(red: 0.86, green: 0.91, blue: 0.99)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: 小号

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 11)).foregroundColor(accent)
                Text("待取").font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
            }

            if entry.items.isEmpty {
                Spacer()
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 30)).foregroundColor(.green)
                    Text(entry.hasDataFile ? "全部取完" : "未同步")
                        .font(.system(size: 16, weight: .bold))
                    Text(entry.hasDataFile ? "暂无取件码" : "打开 App 同步一次")
                        .font(.system(size: 11)).foregroundColor(.secondary)
                }
                Spacer()
            } else {
                Text("\(entry.items.count)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundColor(accent)
                    .padding(.top, 2)
                Text("件待取").font(.system(size: 11)).foregroundColor(.secondary)
                Spacer(minLength: 0)
                if let first = entry.items.first {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first.code)
                            .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(first.site)
                            .font(.system(size: 10)).foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: 中 / 大号

    private func listWidget(maxRows: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("待取快递").font(.system(size: 13, weight: .semibold))
                Text("\(entry.items.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(accent))
                if staleCount > 0 {
                    Text("滞留 \(staleCount)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.orange)
                }
                if !entry.items.isEmpty {
                    Text("\(Set(entry.items.map { $0.site }).count)站")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(timeText()).font(.system(size: 10)).foregroundColor(.secondary)
            }
            .padding(.bottom, 8)

            if entry.items.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 30)).foregroundColor(.green.opacity(0.9))
                    Text(entry.hasDataFile ? "没有待取件" : "小组件未同步")
                        .font(.system(size: 13, weight: .medium))
                    Text(entry.hasDataFile ? "收到取件短信会自动出现" : "打开 App 刷新一次")
                        .font(.system(size: 10)).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(entry.items.prefix(maxRows).enumerated()), id: \.element.id) { _, p in
                        row(p)
                    }
                }
                if entry.items.count > maxRows {
                    Text("另有 \(entry.items.count - maxRows) 件")
                        .font(.system(size: 10)).foregroundColor(.secondary)
                        .padding(.top, 4)
                }
                if maxRows >= 6 {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer()
                        Text("打开 App 查看全部").font(.system(size: 9)).foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ p: Package) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(p.isStale ? Color.orange : accent)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.code)
                    .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text("\(p.carrier) · \(p.site)")
                    .font(.system(size: 9.5)).foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(age(p.arrivedAt))
                .font(.system(size: 9))
                .foregroundColor(p.isStale ? .orange : .secondary)
        }
        .padding(.vertical, 4).padding(.horizontal, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(scheme == .dark ? 0.07 : 0.05))
        )
    }

    private func timeText() -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return "更新 " + df.string(from: entry.date)
    }

    private func age(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 3600 { return "\(max(1, Int(s / 60)))分" }
        if s < 86400 { return "\(Int(s / 3600))时" }
        return "\(Int(s / 86400))天"
    }
}

extension View {
    @ViewBuilder
    func widgetBackground<V: View>(_ v: V) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { v }
        } else {
            background(v)
        }
    }
}

@main
struct WidgetBundleMain: WidgetBundle {
    var body: some Widget { KuaiDiWidget() }
}