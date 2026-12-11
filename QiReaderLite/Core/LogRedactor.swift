import Foundation

// ⭐⭐⭐⭐⭐ **日志脱敏**（2026-12-11 · 照抄 Leaflow 的做法）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么要脱敏** ⭐⭐⭐
//   引擎日志会**落盘**（`Documents/engine-log.txt`）+ 进 NSLog ⇒ 凭据一旦进了日志，
//   用户把日志贴给别人 / 发到群里 ⇒ **token 直接泄露** ⭐⭐⭐
//   ⇒ 以前靠「写日志的人自觉」（`TokenFingerprint` 只打长度）⇒ **不可靠**：
//     站方 JS 的 `java.log(...)`、宿主自己的 trace 都会把原样 token 打出来 ⭐⭐⭐
//
// ⭐⭐⭐ **脱敏位置 = 唯一出口**（`EngineLogPanel.appendLog`）
//   ⇒ 引擎日志（`env.setLogger`）、宿主日志、`java.log` 全都走这一条 ⇒ 拦一处就够 ⭐⭐⭐
//
// ⚠️⚠️ **只抹「值」，不改「结构」** ⇒ 日志仍然可读（能看出「有个 token」「哪个头」）⭐⭐⭐
// ⚠️⚠️ **我们自己的诊断行不许被误伤** ⇒ 「token=有(245字)」「长度=155 base64=否」必须原样 ⭐⭐⭐
enum LogRedactor {

    /// ⭐⭐⭐ **凭据字段名**（JSON 形态里要抹掉值的键）⭐⭐⭐
    private static let secretKeys = [
        "cookie", "token", "refreshToken", "refresh_token", "accessToken", "access_token",
        "bearer", "authorization", "password", "passwd", "secret", "sessionid", "session_id",
    ]

    /// ⭐⭐⭐ **「看起来像凭据」的值**：字母数字 + `. _ ~ + / % = -`，且够长 ⭐⭐⭐
    ///   ⇒ 中文 / 括号（`有(245字)`、`长度=155`）不算 ⇒ 诊断行不会被误伤 ⭐⭐⭐
    private static let tokenish = "[A-Za-z0-9._~+/=%-]"

    private static let patterns: [(NSRegularExpression, String)] = {
        var out: [(NSRegularExpression, String)] = []
        func add(_ pattern: String, _ template: String) {
            // ⚠️ 正则写错 = 少抹一条（不能崩）⇒ try? + 兜底 ⭐⭐⭐
            if let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                out.append((re, template))
            }
        }
        // ① `token=xxx` / `refresh_token=xxx` / `accessToken=xxx`（query / cookie 串里）
        add("((?:access[_-]?|refresh[_-]?)?token=)\(tokenish){8,}", "$1***")
        // ② `sessionid=xxx` / `sessionid_ss=xxx`（短一点也抹 ⇒ 它就是登录态）
        add("(sessionid(?:_ss)?=)\(tokenish){4,}", "$1***")
        // ③ JSON 形态：`"token":"xxx"` / `{"cookie":"a=b"}`
        let keys = secretKeys.joined(separator: "|")
        add("(\"(?:\(keys))\"\\s*:\\s*\")[^\"]*", "$1***")
        // ④ `Authorization: Bearer xxx` / `authorization=Bearer xxx`
        add("(authorization\\s*[:=]\\s*bearer\\s+)\(tokenish){8,}", "$1***")
        // ⑤ `Cookie: a=b; c=d`（整行值）
        add("(cookie\\s*:\\s*)[^\\n\"']+", "$1***")
        return out
    }()

    /// ⭐⭐⭐ **把一行日志里的凭据值抹成 `***`** ⭐⭐⭐
    static func redact(_ line: String) -> String {
        var s = line
        for (re, template) in patterns {
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = re.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: template)
        }
        return s
    }

    /// ⭐⭐⭐ **这一行里有没有「被抹掉的东西」**（门禁用；App 侧不依赖它）⭐⭐⭐
    static func containsSecret(_ line: String) -> Bool {
        line != redact(line)
    }
}
