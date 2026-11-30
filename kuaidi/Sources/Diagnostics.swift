import SwiftUI

struct DiagItem: Identifiable {
    let id: Int64
    let sender: String
    let date: Date
    let text: String
}

struct DiagnosticsView: View {
    @Environment(\.presentationMode) private var pm
    @State private var loading = false
    @State private var dbFound: Bool? = nil
    @State private var error: String? = nil
    @State private var total = 0
    @State private var parsedCount = 0
    @State private var items: [DiagItem] = []
    @State private var dbInfo = "未检测"

    var body: some View {
        NavigationView {
            List {
                Section("环境") {
                    kv("短信库", dbInfo)
                    kv("沙盒", NSHomeDirectory())
                    kv("可执行文件", (Bundle.main.executablePath ?? "-"))
                }

                Section("扫描结果") {
                    kv("读到短信", "\(total) 条（近 7 天）")
                    kv("解析出取件码", "\(parsedCount) 条")
                    if let e = error {
                        Text(e).font(.footnote).foregroundColor(.red)
                    }
                }

                Section("最近含快递关键词的短信") {
                    if loading {
                        HStack { ProgressView(); Text("扫描中…").font(.footnote) }
                    } else if items.isEmpty {
                        Text("没有匹配到快递短信").font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(items) { it in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(it.sender).font(.caption).foregroundColor(.secondary)
                                Spacer()
                                Text(fmt(it.date)).font(.caption2).foregroundColor(.secondary)
                            }
                            Text(it.text).font(.footnote)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    Button {
                        run()
                    } label: {
                        HStack { Image(systemName: "waveform.path.ecg"); Text("重新扫描") }
                    }
                    .disabled(loading)
                }
            }
            .navigationTitle("诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { pm.wrappedValue.dismiss() }
                }
            }
        }
        .onAppear { run() }
    }

    private func kv(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundColor(.secondary)
            Spacer()
            Text(v).font(.footnote).multilineTextAlignment(.trailing)
        }
    }

    private func fmt(_ d: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: d)
    }

    private func run() {
        guard !loading else { return }
        loading = true
        error = nil
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let exists = fm.fileExists(atPath: SMSReader.sourcePath)
            var size = "-"
            if let attrs = try? fm.attributesOfItem(atPath: SMSReader.sourcePath),
               let n = attrs[.size] as? NSNumber {
                size = ByteCountFormatter.string(fromByteCount: n.int64Value, countStyle: .file)
            }
            let r = SMSReader.read(days: 7)
            var parsed = 0
            var list: [DiagItem] = []
            for m in r.messages {
                if Parser.parse(m.text, sender: m.sender) != nil { parsed += 1 }
                if list.count < 12 {
                    let t = m.text
                    if t.contains("快递") || t.contains("包裹") || t.contains("取件") || t.contains("快件") {
                        list.append(DiagItem(id: m.rowid, sender: m.sender, date: m.date, text: t))
                    }
                }
            }
            let info = exists ? "可读 · sms.db \(size)" : "文件不存在"
            await MainActor.run {
                dbFound = exists
                dbInfo = info
                total = r.messages.count
                parsedCount = parsed
                error = r.error
                items = list
                loading = false
            }
        }
    }
}