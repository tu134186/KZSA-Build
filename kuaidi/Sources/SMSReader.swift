import Foundation
import SQLite3

struct SMSMessage {
    let rowid: Int64
    let date: Date
    let sender: String
    let text: String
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
            workDir = NSTemporaryDirectory() + "/work"
            try? fm.removeItem(atPath: workDir)
            if (try? fm.createDirectory(atPath: workDir, withIntermediateDirectories: true)) == nil {
                return SMSReadResult(messages: [], dbFound: true,
                                     error: "创建临时目录失败：\(workDir)")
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
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let n = sqlite3_column_bytes(stmt, 3)
                if let p = sqlite3_column_blob(stmt, 3), n > 0 {
                    body = textFromBlob(Data(bytes: p, count: Int(n)))
                }
            }
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

            let secs = raw > 1_000_000_000_000 ? Double(raw) / 1_000_000_000 : Double(raw)
            let date = Date(timeIntervalSince1970: secs + appleEpoch)
            out.append(SMSMessage(rowid: rowid, date: date, sender: sender, text: body))
        }

        return SMSReadResult(messages: out, dbFound: true, error: nil)
    }

    /// 从 attributedBody（typedstream）里抠出可读文本
    static func textFromBlob(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var out: [UInt8] = []
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b >= 0x20 && b < 0x7F { out.append(b); i += 1; continue }
            let len = utf8Len(b)
            if len > 1 && i + len <= bytes.count {
                let sub = Array(bytes[i ..< i + len])
                if let s = String(bytes: sub, encoding: .utf8), s.unicodeScalars.allSatisfy({ $0.value >= 0x80 }) {
                    out.append(contentsOf: sub)
                    i += len
                    continue
                }
            }
            out.append(0x20)
            i += 1
        }
        var s = String(bytes: out, encoding: .utf8) ?? ""
        s = s.replacingOccurrences(of: "\u{FFFC}", with: "")
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func utf8Len(_ b: UInt8) -> Int {
        if b < 0x80 { return 1 }
        if b >= 0xF0 { return 4 }
        if b >= 0xE0 { return 3 }
        if b >= 0xC0 { return 2 }
        return 0
    }
}