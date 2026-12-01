import Foundation
import UserNotifications
import WidgetKit

// 守护进程：launchd 每 8 秒拉起一次。
// 短信库有变化时才扫描；但「滞留提醒」每轮都检查，保证 App 关着也能提醒。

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

let hasBundle = Bundle.main.bundleIdentifier != nil
let center = UNUserNotificationCenter.current()

func notify(id: String, title: String, body: String, timeSensitive: Bool) {
    guard hasBundle else { return }
    let c = UNMutableNotificationContent()
    c.title = title
    c.body = body
    c.sound = .default
    if #available(iOS 15.0, *), timeSensitive { c.interruptionLevel = .timeSensitive }
    let req = UNNotificationRequest(identifier: id, content: c, trigger: nil)
    center.add(req) { err in
        if let err = err { log("[notify] 失败 \(err.localizedDescription)") }
    }
}

// 1. 判断短信库是否变化
let sig = signature()
var changed = force
if !force, let prev = try? String(contentsOfFile: statPath, encoding: .utf8) {
    changed = (prev != sig)
}

var items = SharedStore.read()

// 2. 有变化才扫描短信
if changed {
    log("[scan] 开始 force=\(force)")
    let res = SMSReader.read(days: 30)
    if let e = res.error {
        log("[error] \(e)")
    } else {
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
        let r = mergePackages(into: &items, from: parsed)
        SharedStore.write(items)
        try? sig.write(toFile: statPath, atomically: true, encoding: .utf8)

        if r.added > 0 || r.updated > 0 {
            log("[scan] 短信 \(res.messages.count) 条 → 新增 \(r.added)，更新 \(r.updated)，在库 \(items.count)")
        }

        if hasBundle {
            WidgetCenter.shared.reloadAllTimelines()
        }

        // 新到件的通知：只推 15 分钟内新到的，避免首次导入刷屏
        let now = Date()
        var pushed = 0
        for p in r.newOnes where now.timeIntervalSince(p.arrivedAt) < 900 && pushed < 3 {
            notify(id: "new-" + p.id, title: "新快递 " + p.code,
                   body: "\(p.carrier) · \(p.site)", timeSensitive: true)
            pushed += 1
        }
        if pushed > 0 { log("[notify] 新件 \(pushed) 条") }
    }
}

// 3. 滞留递进提醒：每轮都检查（24/36/48/72 小时，每档只响一次）
if !changed {
    items = SharedStore.read()
}
let due = collectDueReminders(&items)
if !due.isEmpty {
    SharedStore.write(items)
    var n = 0
    for (p, stage) in due where p.ageHours < 168 {
        notify(id: "rem-\(stage)-" + p.id, title: reminderTitle(p),
               body: reminderBody(p, stage), timeSensitive: stage >= 48)
        n += 1
    }
    log("[remind] 滞留提醒 \(n) 条（最老 \(Int(items.filter { !$0.done && !$0.ignored }.map { $0.ageHours }.max() ?? 0)) 小时）")
}

exit(0)
