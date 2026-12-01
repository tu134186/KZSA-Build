import SwiftUI
import UIKit

struct DiagItem: Identifiable {
    let id: Int64
    let sender: String
    let date: Date
    let text: String
    let fromBody: Bool
}

struct DiagnosticsView: View {
    @Environment(\.presentationMode) private var pm
    @State private var loading = false
    @State private var error: String? = nil
    @State private var total = 0
    @State private var parsedCount = 0
    @State private var fromBodyCount = 0
    @State private var items: [DiagItem] = []
    @State private var dbInfo = "未检测"
    @State private var copied = false

    var body: some View {
        NavigationView {
            List {
                Section("环境") {
                    kv("短信库", dbInfo)
                    kv("可执行文件", (Bundle.main.executablePath ?? "-"))
                }

                Section("共享文件（自查同步用）") {
                    Text(SharedStore.debugInfo())
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Section {
                    kv("读到短信", "\(total) 条（近 365 天）")
                    kv("其中来自 attributedBody", "\(fromBodyCount) 条")
                    kv("解析出取件码", "\(parsedCount) 条")
                    if let e = error {
                        Text(e).font(.footnote).foregroundColor(.red)
                    }
                } header: {
                    Text("扫描结果")
                } footer: {
                    Text("如果「解析出取件码」是 0，而下面原文里有快递短信，说明解析规则要按你的短信格式调整——请把这页原文发我。")
                }

                Section {
                    Button {
                        copyAll()
                    } label: {
                        HStack {
                            Image(systemName: "doc.on.doc")
                            Text(copied ? "已复制到剪贴板，粘贴发我即可" : "复制最近 30 条原文（含发送者）")
                        }
                    }
                }

                Section("最近短信原文（最新 \(items.count) 条）") {
                    if loading {
                        HStack { ProgressView(); Text("扫描中…").font(.footnote) }
                    } else if items.isEmpty {
                        Text("没有读到任何短信").font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(items) { it in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(it.sender.isEmpty ? "(未知)" : it.sender)
                                    .font(.caption).foregroundColor(.secondary)
                                if it.fromBody {
                                    Text("body").font(.caption2)
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.2)).cornerRadius(3)
                                }
                                Spacer()
                                Text(fmt(it.date)).font(.caption2).foregroundColor(.secondary)
                            }
                            Text(it.text).font(.footnote)
                        }
                        .padding(.vertical, 3)
                    }
                }

                Section {
                    Button { run() } label: {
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
        .onAppear { if items.isEmpty { run() } }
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

    private func copyAll() {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        let body = items.map { "[\(df.string(from: $0.date))] \($0.sender.isEmpty ? "?" : $0.sender): \($0.text)" }
            .joined(separator: "\n")
        UIPasteboard.general.string = body
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { copied = false }
    }

    private func run() {
        guard !loading else { return }
        loading = true
        error = nil
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var size = "-"
            if let attrs = try? fm.attributesOfItem(atPath: SMSReader.sourcePath),
               let n = attrs[.size] as? NSNumber {
                size = ByteCountFormatter.string(fromByteCount: n.int64Value, countStyle: .file)
            }
            let r = SMSReader.read(days: 365)
            var parsed = 0
            var fromBody = 0
            var list: [DiagItem] = []
            for m in r.messages {
                if m.fromBody { fromBody += 1 }
                if Parser.parse(m.text, sender: m.sender) != nil { parsed += 1 }
                if list.count < 30 {
                    list.append(DiagItem(id: m.rowid, sender: m.sender, date: m.date,
                                         text: m.text, fromBody: m.fromBody))
                }
            }
            let info = fm.fileExists(atPath: SMSReader.sourcePath)
                ? "可读 · sms.db \(size)" : "文件不存在"
            await MainActor.run {
                dbInfo = info
                total = r.messages.count
                parsedCount = parsed
                fromBodyCount = fromBody
                error = r.error
                items = list
                loading = false
            }
        }
    }
}