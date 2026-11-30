import Foundation

struct Parsed {
    let code: String
    let carrier: String
    let site: String
    let text: String
}

enum Parser {
    // MARK: 承运商（快递公司优先，平台/驿站次之）
    private static let carrierTable: [(String, String)] = [
        ("中通", "中通"), ("圆通", "圆通"), ("申通", "申通"), ("韵达", "韵达"),
        ("顺丰", "顺丰"), ("京东", "京东"), ("邮政", "邮政"), ("EMS", "EMS"),
        ("极兔", "极兔"), ("德邦", "德邦"),
        ("丰巢", "丰巢"), ("菜鸟", "菜鸟"), ("拼多多", "拼多多"),
        ("天猫", "天猫"), ("淘宝", "淘宝"), ("美团", "美团"),
        ("盒马", "盒马"), ("多多买菜", "多多买菜")
    ]

    private static let keywords = ["快递", "包裹", "快件", "取件", "取货", "驿站",
                                   "快递柜", "代收", "签收", "投递", "提货", "邮件"]

    // 取件码形态：1~2 位数字开头，后面 1~3 段 -数字
    private static let codeGroup = "[0-9]{1,2}(?:-[0-9]{1,4}){1,3}"

    private static let codeRes: [NSRegularExpression] = {
        let pats = [
            "(?:取件码|取货码|提货码|提取码|领取码|取件号|取货号|提货号)[^0-9A-Za-z]{0,8}(" + codeGroup + ")",
            "[凭用]\\s*(" + codeGroup + ")",
            "(" + codeGroup + ")"
        ]
        return pats.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    private static let siteRes: [NSRegularExpression] = {
        let pats = [
            "(?:请到|已到|送到|到)\\s*([^，。；,;\\s]{2,26}?店)",
            "(?:请到|已到|送到|到)\\s*([^，。；,;\\s]{2,22}?(?:驿站|快递柜|智能柜|服务点|代收点|便利店|超市|门卫|物业|服务站|服务中心|商店|小卖部|快递点))",
        ]
        return pats.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    private static let bracketRe = try! NSRegularExpression(pattern: "【([^】]{2,14})】", options: [])

    // MARK: 主入口

    static func parse(_ raw: String, sender: String) -> Parsed? {
        let text = normalize(raw)
        guard text.count >= 4 else { return nil }

        let joined = text + " " + sender
        guard keywords.contains(where: { joined.contains($0) }) else { return nil }

        guard let finalCode = extractCode(text) else { return nil }

        var carrier = ""
        for (k, v) in carrierTable where joined.lowercased().contains(k.lowercased()) {
            carrier = v
            break
        }

        var site = ""
        for re in siteRes {
            if let v = firstGroup(re, text) {
                let s = cleanSite(v)
                if s.count >= 2 { site = s; break }
            }
        }
        if site.isEmpty {
            if let b = firstGroup(bracketRe, text) {
                site = cleanSite(b)
            }
        }
        if site.isEmpty { site = carrier.isEmpty ? "快递" : carrier }

        return Parsed(code: finalCode, carrier: carrier.isEmpty ? "快递" : carrier,
                      site: site, text: text)
    }

    // MARK: 提取取件码

    private static func extractCode(_ text: String) -> String? {
        for re in codeRes {
            let ns = text as NSString
            let matches = re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches where m.numberOfRanges > 1 {
                let r = m.range(at: 1)
                if r.location == NSNotFound { continue }
                if let ok = sanitizeCode(ns.substring(with: r)) { return ok }
            }
        }
        return nil
    }

    private static func sanitizeCode(_ s: String) -> String? {
        var c = s.trimmingCharacters(in: .whitespacesAndNewlines)
        c = c.replacingOccurrences(of: " ", with: "")
        c = c.trimmingCharacters(in: CharacterSet(charactersIn: "-—"))
        guard c.count >= 3, c.count <= 12 else { return nil }
        guard c.rangeOfCharacter(from: .decimalDigits) != nil else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        guard c.rangeOfCharacter(from: allowed.inverted) == nil else { return nil }
        if c.count == 11 && c.allSatisfy({ $0.isNumber }) { return nil } // 手机号
        return c.uppercased()
    }

    // MARK: 工具

    private static func normalize(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            if u.value >= 0xFF01 && u.value <= 0xFF5E {
                out.unicodeScalars.append(UnicodeScalar(u.value - 0xFEE0)!)
            } else if u.value == 0x3000 {
                out.append(" ")
            } else if u.value == 0x200B || u.value == 0xFEFF {
                continue
            } else if u.value == 0x000A || u.value == 0x000D {
                out.append(" ")
            } else {
                out.unicodeScalars.append(u)
            }
        }
        while out.contains("  ") { out = out.replacingOccurrences(of: "  ", with: " ") }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstGroup(_ re: NSRegularExpression, _ s: String) -> String? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, options: [], range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        let r = m.range(at: 1)
        guard r.location != NSNotFound else { return nil }
        return ns.substring(with: r)
    }

    private static func cleanSite(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        v = v.replacingOccurrences(of: "：", with: "")
        v = v.replacingOccurrences(of: ":", with: "")
        let dropPrefix = ["您的包裹", "您的快件", "您的快递", "您的邮件", "包裹", "快件", "快递"]
        for p in dropPrefix where v.hasPrefix(p) {
            v = String(v.dropFirst(p.count))
        }
        let dropTail = ["请凭", "请于", "凭取件码", "取件码", "请联系", "取件", "领取"]
        for t in dropTail where v.hasSuffix(t) {
            v = String(v.dropLast(t.count))
        }
        return v.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}