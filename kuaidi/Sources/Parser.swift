import Foundation

struct Parsed {
    let code: String
    let carrier: String
    let site: String
    let text: String
}

enum Parser {
    // MARK: 关键词

    private static let carrierTable: [(String, String)] = [
        ("丰巢", "丰巢"), ("菜鸟", "菜鸟驿站"), ("京东", "京东"), ("顺丰", "顺丰"),
        ("邮政", "中国邮政"), ("EMS", "EMS"), ("中通", "中通"), ("圆通", "圆通"),
        ("申通", "申通"), ("韵达", "韵达"), ("极兔", "极兔"), ("德邦", "德邦"),
        ("拼多多", "拼多多"), ("美团", "美团"), ("盒马", "盒马"), ("天猫", "天猫"),
        ("淘宝", "淘宝"), ("多多买菜", "多多买菜")
    ]

    private static let keywords = ["快递", "包裹", "快件", "取件", "取货", "驿站",
                                   "快递柜", "代收", "签收", "投递", "提货", "邮件"]

    private static let codePatterns: [String] = [
        "(?:取件码|取货码|提货码|提取码|领取码|取件号|取货号|提货号)[^0-9A-Za-z]{0,8}([0-9A-Za-z][0-9A-Za-z\\-]{2,11})",
        "(?:凭|用)\\s*(?:取件码|取货码|提货码|提取码)?\\s*([0-9][0-9A-Za-z\\-]{2,11})\\s*(?:取|领)",
        "([0-9]{1,2}(?:-[0-9]{1,4}){1,3})\\s*(?:取件|取货|领取|密码)"
    ]

    private static let sitePatterns: [String] = [
        "(?:已到|已至|已送达|送至|存放于|投递至|放置于|到达)\\s*([^，,。;；\\s]{2,20}?(?:驿站|快递柜|智能柜|服务点|代收点|便利店|超市|门卫|物业|服务站|服务中心|商店|小卖部|快递点))",
        "(?:已到|已至|已送达|送至|存放于|投递至|放置于|到达)\\s*([^，,。;；\\s]{2,20})",
        "【([^】]{2,14})】"
    ]

    private static func regs(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }

    private static let codeRes = regs(codePatterns)
    private static let siteRes = regs(sitePatterns)

    // MARK: 主入口

    static func parse(_ raw: String, sender: String) -> Parsed? {
        let text = normalize(raw)
        guard text.count >= 4 else { return nil }

        let joined = text + " " + sender
        guard keywords.contains(where: { joined.contains($0) }) else { return nil }

        var code: String?
        for re in codeRes {
            if let v = firstGroup(re, text), let ok = sanitizeCode(v) {
                code = ok
                break
            }
        }
        guard let finalCode = code else { return nil }

        var carrier = ""
        for (k, v) in carrierTable where joined.lowercased().contains(k.lowercased()) {
            carrier = v
            break
        }

        var site = ""
        for re in siteRes {
            if let v = firstGroup(re, text) {
                let s = cleanSite(v)
                if s.count >= 2 {
                    site = s
                    break
                }
            }
        }
        if site.isEmpty { site = carrier.isEmpty ? "快递" : carrier }

        return Parsed(code: finalCode, carrier: carrier.isEmpty ? "快递" : carrier,
                      site: site, text: text)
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
            } else {
                out.unicodeScalars.append(u)
            }
        }
        out = out.replacingOccurrences(of: "\n", with: " ")
        out = out.replacingOccurrences(of: "\r", with: " ")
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

    private static func sanitizeCode(_ s: String) -> String? {
        var c = s.trimmingCharacters(in: .whitespacesAndNewlines)
        c = c.replacingOccurrences(of: " ", with: "")
        c = c.trimmingCharacters(in: CharacterSet(charactersIn: "-—"))
        guard c.count >= 3, c.count <= 12 else { return nil }
        guard c.rangeOfCharacter(from: .decimalDigits) != nil else { return nil }
        guard c.rangeOfCharacter(from: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted) == nil else { return nil }
        // 纯 11 位数字多半是手机号
        if c.count == 11 && c.allSatisfy({ $0.isNumber }) { return nil }
        return c.uppercased()
    }

    private static func cleanSite(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        v = v.replacingOccurrences(of: "：", with: "")
        v = v.replacingOccurrences(of: ":", with: "")
        let dropPrefix = ["您的包裹", "您的快件", "您的快递", "您的邮件", "包裹", "快件", "快递"]
        for p in dropPrefix where v.hasPrefix(p) {
            v = String(v.dropFirst(p.count))
        }
        let dropTail = ["请凭", "请于", "凭取件码", "取件码", "请联系"]
        for t in dropTail where v.hasSuffix(t) {
            v = String(v.dropLast(t.count))
        }
        return v.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}