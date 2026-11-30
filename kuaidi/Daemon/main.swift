import Foundation
import UserNotifications
import WidgetKit

// 守护进程：launchd 每 8 秒拉起一次。
// 只有 sms.db / -wal 有变化时才真正扫描，所以常态开销接近 0。

let force = CommandLine.arguments.contains("--force")
let logPath = SharedStore.dirPath + "/daemon.log"
let statPath = SharedStore.dirPath + "/.laststat"

func log(_ s: String) {
    let df = DateFormatter()
    df.dateFormat = "MM-dd HH:mm:ss"
    let line = df.string(from: Date()) + " " + s + "\n"
    let fm = FileManager.default
    let data = line.data(using: .utf8)!

    if !fm.fileExists(atPath: logPath) {
        fm.createFile(atPath: logPath, contents: data,
                      attributes: [.posixPermissions: 0o666])
    } else {
        if let attrs = try? fm.attributesOfItem(atPath: logPath),
           let size = attrs[.size] as? NSNumber, size.intValue > 200_000 {
            try? "".write(toFile: logPath, atomically: true, encoding: .utf8)
        }
        if let h = FileHandle(forWritingAtPath: logPath) {
            h.seekToEndOfFile()
            h.write(data)
            h.closeFile()
        }
    }
    try? fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: logPath)
}

func signature() -> String {
    let fm = FileManager.default
    var parts: [String] = []
    for p in [SMSReader.sourcePath, SMSReader.sourcePath + "-wal"] {
        if let a = try? fm.attributesOfItem(atPath: p) {
            let size = (a[.size] as? NSNumber)?.int64Value ?? 0
            let date = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            parts.append("\(p):\(size):\(Int(date))")
        }
    }
    return parts.joined(separator: "|")
}

// 1. 无变化直接退出
let sig = signature()
if !force, let prev = try? String(contentsOfFile: statPath, encoding: .utf8), prev == sig {
    exit(0)
}
log("[scan] 开始 force=\(force)")

// 2. 扫描 + 解析
let res = SMSReader.read(days: 30)
if let e = res.error {
    log("[error] \(e)")
    exit(1)
}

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

// 3. 合并写回共享文件（App 与 Widget 都读它）
var items = SharedStore.read()
let r = mergePackages(into: &items, from: parsed)
SharedStore.write(items)
try? sig.write(toFile: statPath, atomically: true, encoding: .utf8)

if r.added > 0 || r.updated > 0 {
    log("[scan] 短信 \(res.messages.count) 条 → 新增 \(r.added)，更新 \(r.updated)，在库 \(items.count)")
}

// 4. 刷新小组件（纯守护进程没有 bundle id，WidgetCenter 可能不可用，需保护）
let hasBundle = Bundle.main.bundleIdentifier != nil
if hasBundle {
    WidgetCenter.shared.reloadAllTimelines()
    log("[widget] 请求刷新")
} else {
    log("[widget] 无 bundle id，跳过主动刷新（等系统 timeline 刷新或打开 App）")
}

// 5. 新件弹通知（没有新件不打扰）
if !r.newOnes.isEmpty && hasBundle {
    let center = UNUserNotificationCenter.current()
    for p in r.newOnes.prefix(3) {
        let c = UNMutableNotificationContent()
        c.title = "取件码 \(p.code)"
        c.body = "\(p.carrier) · \(p.site)"
        c.sound = .default
        if #available(iOS 15.0, *) { c.interruptionLevel = .timeSensitive }
        let req = UNNotificationRequest(identifier: "kd-" + p.id,
                                        content: c, trigger: nil)
        center.add(req) { err in
            if let err = err { log("[notify] 失败 \(err.localizedDescription)") }
        }
    }
    log("[notify] 推送 \(min(3, r.newOnes.count)) 条")
}

exit(0)