import SwiftUI
import UIKit

struct PackageRow: View {
    let p: Package

    private var accent: Color {
        if p.ageHours >= 24 { return .orange }
        switch p.carrier {
        case "顺丰": return Color(red: 0.85, green: 0.15, blue: 0.15)
        case "京东": return Color(red: 0.90, green: 0.20, blue: 0.20)
        case "中通": return Color(red: 0.20, green: 0.45, blue: 0.90)
        case "圆通": return Color(red: 0.20, green: 0.60, blue: 0.95)
        case "申通": return Color(red: 0.30, green: 0.55, blue: 0.30)
        case "韵达": return Color(red: 0.95, green: 0.55, blue: 0.15)
        case "邮政", "EMS": return Color(red: 0.10, green: 0.55, blue: 0.40)
        default: return Color(red: 0.30, green: 0.60, blue: 1.0)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(accent)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(p.code)
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    if p.isStale {
                        Text("滞留")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange))
                    }
                }
                HStack(spacing: 6) {
                    Text(p.carrier)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.12)))
                    Text(p.site)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Text(ageText(p.arrivedAt))
                    .font(.caption2)
                    .foregroundColor(p.isStale ? .orange : .secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption).foregroundColor(Color.secondary.opacity(0.6))
        }
        .padding(.vertical, 4)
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

    private var accent: Color {
        if package.ageHours >= 24 { return .orange }
        switch package.carrier {
        case "顺丰": return Color(red: 0.85, green: 0.15, blue: 0.15)
        case "京东": return Color(red: 0.90, green: 0.20, blue: 0.20)
        case "中通": return Color(red: 0.20, green: 0.45, blue: 0.90)
        case "圆通": return Color(red: 0.20, green: 0.60, blue: 0.95)
        case "申通": return Color(red: 0.30, green: 0.55, blue: 0.30)
        case "韵达": return Color(red: 0.95, green: 0.55, blue: 0.15)
        case "邮政", "EMS": return Color(red: 0.10, green: 0.55, blue: 0.40)
        default: return Color(red: 0.30, green: 0.60, blue: 1.0)
        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    // 取件码卡片
                    VStack(spacing: 14) {
                        Text(package.carrier)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.9))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.2)))

                        Text(package.code)
                            .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundColor(.white)
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)

                        Button {
                            UIPasteboard.general.string = package.code
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                Text(copied ? "已复制" : "复制取件码")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .background(Capsule().fill(Color.white.opacity(0.22)))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(LinearGradient(colors: [accent, accent.opacity(0.75)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .padding(.horizontal, 16)

                    // 信息
                    VStack(spacing: 0) {
                        infoRow("mappin.circle.fill", "驿站", package.site)
                        Divider().padding(.leading, 44)
                        infoRow("shippingbox.fill", "承运商", package.carrier)
                        Divider().padding(.leading, 44)
                        infoRow("clock.fill", "到达", fullDate(package.arrivedAt))
                        Divider().padding(.leading, 44)
                        infoRow("tag.fill", "状态", package.done ? "已取" : (package.ignored ? "已忽略" : "待取"))
                    }
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                    .padding(.horizontal, 16)

                    if !package.raw.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("原始短信").font(.system(size: 12, weight: .semibold)).foregroundColor(.secondary)
                            Text(package.raw).font(.system(size: 13)).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                        .padding(.horizontal, 16)
                    }

                    VStack(spacing: 10) {
                        Button {
                            store.markDone(package, true)
                            pm.wrappedValue.dismiss()
                        } label: {
                            Label("标记已取", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Color.green))
                                .foregroundColor(.white)
                        }
                        Button(role: .destructive) {
                            store.ignore(package)
                            pm.wrappedValue.dismiss()
                        } label: {
                            Label("忽略这条", systemImage: "xmark.bin")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
                                .foregroundColor(.red)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("取件详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { pm.wrappedValue.dismiss() }
                }
            }
        }
    }

    private func infoRow(_ icon: String, _ k: String, _ v: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).foregroundColor(accent).frame(width: 24)
            Text(k).font(.system(size: 14)).foregroundColor(.secondary)
            Spacer()
            Text(v).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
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