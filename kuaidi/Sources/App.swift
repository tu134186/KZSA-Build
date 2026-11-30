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
    @State private var status = "点右上角刷新，或下拉"
    @State private var selected: Package?
    @State private var showAdd = false
    @State private var showDiag = false

    var body: some View {
        NavigationView {
            List {
                header
                if store.active.isEmpty {
                    empty
                } else {
                    active
                }
                if !store.picked.isEmpty { picked }
            }
            .listStyle(.insetGrouped)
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
    }

    private var header: some View {
        Section {
            HStack(spacing: 16) {
                Text("\(store.active.count)")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundColor(store.active.isEmpty ? .secondary : .accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.active.isEmpty ? "没有待取" : "件待取")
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
                Image(systemName: "shippingbox")
                    .font(.system(size: 44)).foregroundColor(.secondary)
                Text("暂无待取件").font(.headline)
                Text("收到取件短信后，点右上角刷新就能看到")
                    .font(.footnote).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    private var active: some View {
        Section(header: HStack {
            Text("待取")
            Spacer()
            if store.active.contains(where: { $0.isStale }) {
                Text("有滞留").font(.caption).foregroundColor(.orange)
            }
        }) {
            ForEach(store.active) { p in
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