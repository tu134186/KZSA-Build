import Foundation
import SQLite3

struct SMSMessage {
    let rowid: Int64
    let date: Date
    let sender: String
    let text: String
    let fromBody: Bool
}

struct SMSReadResult {
    let messages: [SMSMessage]
    let dbFound: Bool
    let error: String?
}

enum SMSReader {
    static let sourcePath = "/var/mobile/Library/SMS/sms.db"
    static let appleEpoch: TimeInterval = 978_307_200

    static func read(days: Int = 30) -> SMSReadResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourcePath) else {
            return SMSReadResult(messages: [], dbFound: false,
                                 error: "读不到 \(sourcePath)\n权限可能没生效（no-sandbox）")
        }

        // 不用 NSTemporaryDirectory（带 platform-application 后会指向系统 /tmp，无写权限）
        // 优先用 no-sandbox 可写的共享目录，失败再退回临时目录
        var workDir = SharedStore.dirPath + "/work"
        try? fm.removeItem(atPath: workDir)
        if (try? fm.createDirectory(atPath: workDir, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o777])) == nil {
            workDir = "/var/tmp/kuaidi_work"
            try? fm.removeItem(atPath: workDir)
            if (try? fm.createDirectory(atPath: workDir, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o777])) == nil {
                workDir = NSTemporaryDirectory() + "/work"
                try? fm.removeItem(atPath: workDir)
                if (try? fm.createDirectory(atPath: workDir, withIntermediateDirectories: true)) == nil {
                    return SMSReadResult(messages: [], dbFound: true,
                                         error: "创建临时目录失败：\(workDir)")
                }
            }
        }

        for suffix in ["", "-wal", "-shm"] {
            let src = sourcePath + suffix
            if fm.fileExists(atPath: src) {
                do { try fm.copyItem(atPath: src, toPath: workDir + "/sms.db" + suffix) }
                catch { return SMSReadResult(messages: [], dbFound: true,
                                             error: "复制 sms.db\(suffix) 失败：\(error.localizedDescription)") }
            }
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(workDir + "/sms.db", &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, db != nil else {
            let m = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(db)
            return SMSReadResult(messages: [], dbFound: true, error: "打开数据库失败：\(m)")
        }
        defer { sqlite3_close(db) }

        let cutoff = (Date().timeIntervalSince1970 - Double(days) * 86_400 - appleEpoch) * 1_000_000_000
        var out: [SMSMessage] = []

        let sqlFull = """
        SELECT m.ROWID, m.date, IFNULL(m.text,''), m.attributedBody, IFNULL(h.id,'')
        FROM message m LEFT JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.is_from_me = 0 AND m.date > ?
        ORDER BY m.date DESC LIMIT 3000
        """
        let sqlSimple = """
        SELECT m.ROWID, m.date, IFNULL(m.text,''), NULL, IFNULL(h.id,'')
        FROM message m LEFT JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.is_from_me = 0 AND m.date > ?
        ORDER BY m.date DESC LIMIT 3000
        """

        var stmt: OpaquePointer?
        var used = sqlFull
        if sqlite3_prepare_v2(db, sqlFull, -1, &stmt, nil) != SQLITE_OK {
            sqlite3_finalize(stmt)
            stmt = nil
            used = sqlSimple
            if sqlite3_prepare_v2(db, sqlSimple, -1, &stmt, nil) != SQLITE_OK {
                let m = String(cString: sqlite3_errmsg(db))
                sqlite3_finalize(stmt)
                return SMSReadResult(messages: [], dbFound: true, error: "查询失败：\(m)")
            }
        }
        defer { sqlite3_finalize(stmt) }
        _ = used

        sqlite3_bind_double(stmt, 1, cutoff)

        while sqlite3_step(stmt) == SQLITE_ROW {
            let rowid = sqlite3_column_int64(stmt, 0)
            let raw = sqlite3_column_int64(stmt, 1)
            let text = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let sender = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""

            var body = text
            var fromBody = false
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let n = sqlite3_column_bytes(stmt, 3)
                if let p = sqlite3_column_blob(stmt, 3), n > 0 {
                    body = textFromBlob(Data(bytes: p, count: Int(n)))
                    fromBody = true
                }
            }
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

            let secs = raw > 1_000_000_000_000 ? Double(raw) / 1_000_000_000 : Double(raw)
            let date = Date(timeIntervalSince1970: secs + appleEpoch)
            out.append(SMSMessage(rowid: rowid, date: date, sender: sender, text: body, fromBody: fromBody))
        }

        return SMSReadResult(messages: out, dbFound: true, error: nil)
    }

    /// 从 attributedBody（typedstream）里提取可读文本。
    /// iOS 16+ 短信正文多数存在这里。思路：扫出所有连续的“有效文本片段”，取最长的几段拼起来。
    static func textFromBlob(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var runs: [String] = []
        var current: [UInt8] = []

        func flush() {
            if current.isEmpty { return }
            if let s = String(bytes: current, encoding: .utf8) {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.count >= 2 { runs.append(t) }
            }
            current.removeAll()
        }

        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x0A || b == 0x0D {
                current.append(0x20); i += 1; continue
            }
            if b >= 0x20 && b < 0x7F {
                current.append(b); i += 1; continue
            }
            let len = utf8Len(b)
            if len > 1 && i + len <= bytes.count {
                let sub = Array(bytes[i ..< i + len])
                if let s = String(bytes: sub, encoding: .utf8),
                   s.unicodeScalars.allSatisfy({ $0.value >= 0x80 }) {
                    current.append(contentsOf: sub)
                    i += len
                    continue
                }
            }
            flush()
            i += 1
        }
        flush()

        // 过滤掉 typedstream 里的类名等噪音
        let noise = ["NSMutableAttributedString", "NSAttributedString", "NSString",
                     "NSDictionary", "NSNumber", "NSFont", "__kIMMessagePartAttributeName"]
        var cleaned = runs.filter { r in !noise.contains(where: { r == $0 || (r.hasSuffix($0) && r.count < $0.count + 4) }) }

        // 优先：包含快递/取件等关键词的片段（直接就是要找的）
        let kw = ["快递", "包裹", "取件", "快件", "代收", "驿站", "取货", "提货", "签收"]
        if let hit = cleaned.first(where: { r in kw.contains(where: { r.contains($0) }) }) {
            return hit
        }
        // 否则取最长的一段（最可能是正文）
        if let longest = cleaned.max(by: { $0.count < $1.count }) {
            return longest
        }
        return cleaned.joined(separator: " ")
    }

    private static func utf8Len(_ b: UInt8) -> Int {
        if b < 0x80 { return 1 }
        if b >= 0xF0 { return 4 }
        if b >= 0xE0 { return 3 }
        if b >= 0xC0 { return 2 }
        return 0
    }
}