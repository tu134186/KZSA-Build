import SwiftUI
import UIKit

struct PackageRow: View {
    let p: Package

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(p.code)
                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                HStack(spacing: 6) {
                    Text(p.carrier)
                        .font(.caption2)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.gray.opacity(0.16))
                        .cornerRadius(4)
                    Text(p.site)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Text(ageText(p.arrivedAt))
                    .font(.caption2)
                    .foregroundColor(p.isStale ? .orange : .secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

func ageText(_ d: Date) -> String {
    let s = Date().timeIntervalSince(d)
    if s < 3600 { return "\(max(1, Int(s / 60))) 分钟前" }
    if s < 86400 { return "\(Int(s / 3600)) 小时前" }
    let df = DateFormatter()
    df.dateFormat = "MM-dd HH:mm"
    return df.string(from: d)
}

struct PackageDetailView: View {
    let package: Package
    @ObservedObject private var store = Store.shared
    @Environment(\.presentationMode) private var pm
    @State private var copied = false

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text(package.code)
                        .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 6)
                    Button {
                        UIPasteboard.general.string = package.code
                        copied = true
                    } label: {
                        HStack {
                            Image(systemName: "doc.on.doc")
                            Text(copied ? "已复制" : "复制取件码")
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                Section("信息") {
                    row("驿站", package.site)
                    row("承运商", package.carrier)
                    row("到达", fullDate(package.arrivedAt))
                    row("状态", package.done ? "已取" : (package.ignored ? "已忽略" : "待取"))
                }

                if !package.raw.isEmpty {
                    Section("原始短信") {
                        Text(package.raw)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    Button {
                        store.markDone(package, true)
                        pm.wrappedValue.dismiss()
                    } label: {
                        Label("标记已取", systemImage: "checkmark.circle.fill")
                    }
                    Button(role: .destructive) {
                        store.ignore(package)
                        pm.wrappedValue.dismiss()
                    } label: {
                        Label("忽略这条", systemImage: "xmark.bin")
                    }
                }
            }
            .navigationTitle("取件码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { pm.wrappedValue.dismiss() }
                }
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundColor(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing)
        }
    }

    private func fullDate(_ d: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: d)
    }
}

struct PickedView: View {
    @ObservedObject private var store = Store.shared

    var body: some View {
        List {
            ForEach(store.picked) { p in
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.code).font(.system(size: 20, weight: .semibold, design: .rounded))
                    Text("\(p.carrier) · \(p.site)")
                        .font(.caption).foregroundColor(.secondary)
                }
                .swipeActions(edge: .trailing) {
                    Button { store.restore(p) } label: {
                        Label("撤销", systemImage: "arrow.uturn.backward")
                    }.tint(.blue)
                }
            }
        }
        .navigationTitle("已取")
    }
}

struct AddView: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.presentationMode) private var pm
    @State private var code = ""
    @State private var site = ""
    @State private var carrier = ""

    var body: some View {
        NavigationView {
            Form {
                Section("取件码") {
                    TextField("例如 5-2-3021", text: $code)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)
                }
                Section("驿站 / 柜子") {
                    TextField("例如 菜鸟驿站(XX路店)", text: $site)
                }
                Section("承运商（可空）") {
                    TextField("例如 京东", text: $carrier)
                }
                Section {
                    Button("从剪贴板读取") {
                        if let s = UIPasteboard.general.string {
                            parseClipboard(s)
                        }
                    }
                }
            }
            .navigationTitle("手动添加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { pm.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        if store.addManual(code: code, site: site, carrier: carrier) {
                            pm.wrappedValue.dismiss()
                        }
                    }
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func parseClipboard(_ s: String) {
        if let p = Parser.parse(s, sender: "") {
            code = p.code
            site = p.site
            carrier = p.carrier
        } else {
            code = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}