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

    private var header: some View {
        Section {
            HStack(spacing: 16) {
                Text("\(store.active.count)")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundColor(store.active.isEmpty ? .secondary : .accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.active.isEmpty ? "没有待取" : "件待取 · \(groups.count) 个站点")
                        .font(.headline)
                    Text(status).font(.footnote).foregroundColor(.secondary).lineLimit(2)
                }
                Spacer()
                if refreshing { ProgressView() }
            }
            .padding(.vertical, 6)
        } .listRowBackground(Color.clear)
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
            HStack {
                Text(group.site)
                Text("\(group.items.count)").foregroundColor(.secondary)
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
        let added = Store.shared.merge(parsed)
        Store.shared.prune()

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