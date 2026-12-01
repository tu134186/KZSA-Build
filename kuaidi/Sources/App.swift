import SwiftUI
import UIKit
import UserNotifications

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        crumb("1 didFinishLaunching 开始")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        let win = UIWindow(frame: UIScreen.main.bounds)
        crumb("2 UIWindow 已创建")
        win.rootViewController = UIHostingController(rootView: ContentView())
        win.makeKeyAndVisible()
        window = win
        crumb("3 窗口已显示，ContentView 已挂载")
        return true
    }
}

struct ContentView: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    @State private var refreshing = false
    @State private var status = "下拉刷新，或点左上角同步短信"
    @State private var selected: Package?
    @State private var showAdd = false
    @State private var showDiag = false
    @State private var showStats = false
    @State private var query = ""
    @State private var copiedAll = false

    var body: some View {
        NavigationView {
            List {
                header
                if filtered.isEmpty {
                    empty
                } else {
                    ForEach(groups, id: \.site) { group in
                        groupSection(group)
                    }
                }
                if !store.picked.isEmpty { picked }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索取件码 / 驿站 / 快递")
            .navigationTitle("待取快递")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { Task { await refresh() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(refreshing)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button { showAdd = true } label: { Label("手动添加", systemImage: "plus") }
                        Button { copyAll() } label: {
                            Label(copiedAll ? "已复制全部取件码" : "复制全部取件码", systemImage: "doc.on.doc")
                        }
                        Button { showStats = true } label: { Label("统计", systemImage: "chart.bar") }
                        Button { showDiag = true } label: { Label("诊断 / 原始短信", systemImage: "stethoscope") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .refreshable { await refresh() }
        }
        .task { crumb("4 ContentView 已显示"); await refresh() }
        .onChange(of: phase) { p in
            if p == .active { Task { await refresh() } }
        }
        .sheet(item: $selected) { PackageDetailView(package: $0) }
        .sheet(isPresented: $showAdd) { AddView() }
        .sheet(isPresented: $showDiag) { DiagnosticsView() }
        .sheet(isPresented: $showStats) { StatsView() }
    }

    // MARK: 数据

    private var filtered: [Package] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.active }
        return store.active.filter {
            $0.code.localizedCaseInsensitiveContains(q) ||
            $0.site.localizedCaseInsensitiveContains(q) ||
            $0.carrier.localizedCaseInsensitiveContains(q)
        }
    }

    private var groups: [(site: String, items: [Package])] {
        var order: [String] = []
        var map: [String: [Package]] = [:]
        for p in filtered {
            if map[p.site] == nil { order.append(p.site) }
            map[p.site, default: []].append(p)
        }
        return order.map { ($0, map[$0]!.sorted { $0.arrivedAt > $1.arrivedAt }) }
    }

    // MARK: 视图

    private var staleCount: Int { store.active.filter { $0.isStale }.count }

    private var header: some View {
        Section {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.24, green: 0.56, blue: 1.0),
                                 Color(red: 0.10, green: 0.38, blue: 0.92)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "shippingbox.fill")
                            .foregroundColor(.white.opacity(0.9))
                        Text("待取快递")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white.opacity(0.95))
                        Spacer()
                        if refreshing {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(store.active.count)")
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("件")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()
                    }

                    HStack(spacing: 18) {
                        miniStat("站点", "\(groups.count)")
                        miniStat("滞留", "\(staleCount)")
                        Spacer()
                    }

                    Text(status)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.72))
                        .lineLimit(1)
                }
                .padding(16)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
        }
    }

    private func miniStat(_ k: String, _ v: String) -> some View {
        HStack(spacing: 4) {
            Text(k).font(.system(size: 11)).foregroundColor(.white.opacity(0.7))
            Text(v).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
        }
    }

    private var empty: some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: query.isEmpty ? "shippingbox" : "magnifyingglass")
                    .font(.system(size: 44)).foregroundColor(.secondary)
                Text(query.isEmpty ? "暂无待取件" : "没有匹配的快递").font(.headline)
                Text(query.isEmpty ? "收到取件短信后，点左上角同步就能看到" : "换个关键词试试")
                    .font(.footnote).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    private func groupSection(_ group: (site: String, items: [Package])) -> some View {
        Section {
            ForEach(group.items) { p in
                Button { selected = p } label: { PackageRow(p: p) }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .leading) {
                        Button {
                            UIPasteboard.general.string = p.code
                        } label: { Label("复制", systemImage: "doc.on.doc") }
                        .tint(.blue)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation { store.ignore(p) }
                        } label: { Label("忽略", systemImage: "xmark.bin") }
                        Button {
                            withAnimation { store.markDone(p) }
                        } label: { Label("已取", systemImage: "checkmark.circle") }
                        .tint(.green)
                    }
            }
        } header: {
            HStack(spacing: 6) {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.blue)
                Text(group.site).font(.system(size: 13, weight: .semibold))
                Text("\(group.items.count)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.gray.opacity(0.55)))
                Spacer()
                if group.items.count > 1 {
                    Button {
                        withAnimation { group.items.forEach { store.markDone($0) } }
                    } label: {
                        Text("全部已取").font(.caption)
                    }
                    .textCase(nil)
                }
            }
        }
    }

    private var picked: some View {
        Section {
            NavigationLink(destination: PickedView()) {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    Text("已取 \(store.picked.count) 件")
                    Spacer()
                }
            }
        }
    }

    private func copyAll() {
        let codes = store.active.map { $0.code }.joined(separator: "\n")
        guard !codes.isEmpty else { return }
        UIPasteboard.general.string = codes
        copiedAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedAll = false }
    }

    func refresh() async {
        await MainActor.run { refreshing = true }
        let res = await Task.detached(priority: .userInitiated) { () -> SMSReadResult in
            SMSReader.read(days: 30)
        }.value

        var parsed: [Package] = []
        var seen = Set<String>()
        for m in res.messages {
            guard let p = Parser.parse(m.text, sender: m.sender) else { continue }
            let pkg = Package(code: p.code, carrier: p.carrier, site: p.site,
                              arrivedAt: m.date, raw: p.text)
            guard !seen.contains(pkg.id) else { continue }
            seen.insert(pkg.id)
            parsed.append(pkg)
        }
        let beforeIDs = Set(Store.shared.items.map { $0.id })
        let added = Store.shared.merge(parsed)
        Store.shared.prune()

        // 只有真正新到（15 分钟内）的才弹通知，避免首次导入历史短信刷屏
        let now = Date()
        for p in Store.shared.items where !beforeIDs.contains(p.id) && !p.done && !p.ignored {
            if now.timeIntervalSince(p.arrivedAt) < 900 {
                Notifier.newPackage(p)
            }
        }
        // 滞留递进提醒（24/36/48/72），只对 7 天内的件
        for (p, stage) in Store.shared.runReminders() where p.ageHours < 168 {
            Notifier.reminder(p, stage: stage)
        }

        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        let msg: String
        if let e = res.error {
            msg = e
        } else {
            msg = "\(df.string(from: Date())) · 短信 \(res.messages.count) 条 · 新增 \(added.added) 件"
        }
        await MainActor.run {
            status = msg
            refreshing = false
        }
    }
}