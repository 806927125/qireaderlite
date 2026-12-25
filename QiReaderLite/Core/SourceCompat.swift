import Foundation

// =============================================================================
// ⭐⭐⭐⭐ **适配规则库（热更新）**（2026-12-25 用户：「为什么不能热更新 app 规则，建个临时规则库更新进去不行吗」）
//
//   · 引擎 JS 层的「兼容垫片」不只写在 App 二进制里：启动时从远端拉一份规则库，
//     在 JSPrelude 之后、书源 jsLib 之前（pre）/ 之后（post）执行 ⇒ 不用发新包
//   · 远端格式（sources/qireaderlite-compat.json）：
//       { "version": 1, "updated": "2026-12-25",
//         "global": { "pre": "…", "post": "…" },
//         "sources": [ { "url": "https://…", "nameContains": "", "pre": "…", "post": "…" } ] }
//   · 只能补 **JS/API 层**（Packages / java.* / okhttp 之类）；Swift 引擎行为仍要发版
// =============================================================================

struct SourceCompatEntry: Equatable {
    let url: String
    let nameContains: String
    let pre: String
    let post: String
}

struct SourceCompatSet: Equatable {
    let version: Int
    let updated: String
    let globalPre: String
    let globalPost: String
    let entries: [SourceCompatEntry]

    /// 给引擎的快照（宿主调 SourceEnvironment.setCompatLibrary）
    var engineRules: [(url: String, nameContains: String, pre: String, post: String)] {
        entries.map { (url: $0.url, nameContains: $0.nameContains, pre: $0.pre, post: $0.post) }
    }

    var summary: String {
        let global = (globalPre.isEmpty && globalPost.isEmpty) ? "" : "（含通用）"
        return "v\(version) · \(entries.count) 条规则\(global)"
    }
}

enum SourceCompatCodec {
    /// 规则库 JSON 上限（防止误传大文件把内存/UserDefaults 撑爆）
    static let maxBytes = 2_000_000

    static func parse(_ data: Data) -> SourceCompatSet? {
        guard data.count <= maxBytes,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let version = (obj["version"] as? NSNumber)?.intValue ?? 1
        let updated = (obj["updated"] as? String) ?? ""
        var globalPre = ""
        var globalPost = ""
        if let g = obj["global"] as? [String: Any] {
            globalPre = (g["pre"] as? String) ?? ""
            globalPost = (g["post"] as? String) ?? ""
        }
        var entries: [SourceCompatEntry] = []
        for item in (obj["sources"] as? [[String: Any]]) ?? [] {
            let url = ((item["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = ((item["nameContains"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pre = (item["pre"] as? String) ?? ""
            let post = (item["post"] as? String) ?? ""
            if url.isEmpty && name.isEmpty { continue }
            let preBlank = pre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let postBlank = post.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if preBlank && postBlank { continue }
            entries.append(SourceCompatEntry(url: url, nameContains: name, pre: pre, post: post))
        }
        let hasGlobal = !globalPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !globalPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasGlobal || !entries.isEmpty else { return nil }
        return SourceCompatSet(version: version, updated: updated,
                               globalPre: globalPre, globalPost: globalPost, entries: entries)
    }
}

/// ⭐ AI 修源写入的「本地引擎规则库条目」：叠加在远端兼容规则库上，远端刷新不会冲掉
enum SourceCompatLocalStore {
    static let key = "compat.library.local"

    static func load() -> [SourceCompatEntry] {
        guard let data = UserDefaults.standard.string(forKey: key)?.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var out: [SourceCompatEntry] = []
        for item in arr {
            let url = ((item["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = ((item["nameContains"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pre = (item["pre"] as? String) ?? ""
            let post = (item["post"] as? String) ?? ""
            if url.isEmpty && name.isEmpty { continue }
            let preBlank = pre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let postBlank = post.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if preBlank && postBlank { continue }
            out.append(SourceCompatEntry(url: url, nameContains: name, pre: pre, post: post))
        }
        return out
    }

    static func save(_ entries: [SourceCompatEntry]) {
        let arr: [[String: Any]] = entries.map {
            ["url": $0.url, "nameContains": $0.nameContains, "pre": $0.pre, "post": $0.post]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: arr),
              let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: key)
    }

    /// 写入/覆盖某个源的本地条目（AI 修源用）
    @discardableResult
    static func upsert(url: String, nameContains: String = "", pre: String, post: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = nameContains.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty || !n.isEmpty else { return false }
        let preBlank = pre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let postBlank = post.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !(preBlank && postBlank) else { return false }
        var entries = load().filter { !($0.url == u && $0.nameContains == n) }
        entries.append(SourceCompatEntry(url: u, nameContains: n, pre: pre, post: post))
        save(entries)
        return true
    }

    static func localEntry(forURL url: String) -> SourceCompatEntry? {
        load().last { !$0.url.isEmpty && $0.url == url }
    }

    /// 给 AI 修源 prompt 用：当前这个源在兼容规则库里的条目（远端 + 本地）；无 ⇒ 空串
    static func promptText(forURL url: String) -> String {
        var out: [String] = []
        if let raw = UserDefaults.standard.string(forKey: "compat.library.raw"),
           let data = raw.data(using: .utf8),
           let set = SourceCompatCodec.parse(data),
           let e = set.entries.last(where: { !$0.url.isEmpty && $0.url == url }) {
            out.append("远端规则库条目：")
            if !e.pre.isEmpty { out.append("pre:\n" + e.pre) }
            if !e.post.isEmpty { out.append("post:\n" + e.post) }
        }
        if let l = localEntry(forURL: url) {
            out.append("本机 AI 修源条目：")
            if !l.pre.isEmpty { out.append("pre:\n" + l.pre) }
            if !l.post.isEmpty { out.append("post:\n" + l.post) }
        }
        return out.joined(separator: "\n")
    }
}
