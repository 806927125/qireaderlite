import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **适配规则库（热更新）**（2026-12-25 用户：「为什么不能热更新 app 规则，建个临时规则库更新进去不行吗」）
//
//   · 引擎 JS 层的「兼容垫片」不只写在 App 二进制里：启动时从远端拉一份规则库，
//     在 JSPrelude 之后、书源 jsLib 之前（pre）/ 之后（post）执行 ⇒ 不用发新包
//   · 远端格式（sources/qireaderlite-compat.json）：
//       { "version": 1, "updated": "2026-12-25",
//         "global": { "pre": "…", "post": "…" },
//         "sources": [ { "id": "qq-read", "url": "https://…", "nameContains": "",
//                        "enabled": true, "percent": 100,
//                        "pre": "…", "post": "…",
//                        "signature": "sha256:…" } ] }
//   · 只能补 **JS/API 层**（Packages / java.* / okhttp 之类）；Swift 引擎行为仍要发版
//
// ⭐⭐⭐⭐⭐ **安全网（2026-12-25 用户：「热更新与规则的安全网 1-4」）**
//   ① **灰度发布**：条目可带 percent（0-100）⇒ 只有命中分桶的源才生效；出问题把比例调小/置 0 即可
//   ② **按源开关**：用户可对某个源单独关掉规则库（本地开关，不改远端）
//   ③ **单条禁用**：用户可单独禁用某条 compat 条目（按 entry id）
//   ④ **签名校验**：条目带 signature（HMAC-SHA256）⇒ 校验不过**直接不执行**，防篡改/防误改
//   ＋ **回滚**：本机保留最近若干版远端规则库 ⇒ 可一键回退
// =============================================================================

struct SourceCompatEntry: Equatable {
    /// 条目 id（远端给；本地缺省按 url 派生）——单条禁用/灰度/回滚都靠它
    let id: String
    let url: String
    let nameContains: String
    let pre: String
    let post: String
    /// 远端总开关（false ⇒ 这条一律不生效）
    let enabled: Bool
    /// 灰度比例（0-100）：按 (id+url) 哈希分桶，命中才生效
    let percent: Int
    /// 签名（"sha256:…"）；空 = 不校验（旧条目兼容）
    let signature: String
    let note: String

    init(id: String = "", url: String, nameContains: String = "", pre: String, post: String,
         enabled: Bool = true, percent: Int = 100, signature: String = "", note: String = "") {
        self.id = id.isEmpty ? SourceCompatEntry.deriveId(url: url, nameContains: nameContains) : id
        self.url = url
        self.nameContains = nameContains
        self.pre = pre
        self.post = post
        self.enabled = enabled
        self.percent = max(0, min(100, percent))
        self.signature = signature
        self.note = note
    }

    /// 没给 id 时的稳定派生 id（同一 url+name 永远同一个）
    static func deriveId(url: String, nameContains: String) -> String {
        "auto-" + String(fnv1aHex(url + "|" + nameContains).prefix(12))
    }

    /// 参与签名的规范串（与 CompatSignature.canonical 一致）
    var canonical: String {
        CompatSignature.canonical(id: id, url: url, nameContains: nameContains, pre: pre, post: post)
    }

    var isSigned: Bool { !signature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct SourceCompatSet: Equatable {
    let version: Int
    let updated: String
    let note: String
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
        let note = (obj["note"] as? String) ?? ""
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
            entries.append(SourceCompatEntry(
                id: (item["id"] as? String) ?? "",
                url: url,
                nameContains: name,
                pre: pre,
                post: post,
                enabled: ((item["enabled"] as? NSNumber)?.boolValue) ?? true,
                percent: (item["percent"] as? NSNumber)?.intValue ?? 100,
                signature: (item["signature"] as? String) ?? "",
                note: (item["note"] as? String) ?? ""
            ))
        }
        let hasGlobal = !globalPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !globalPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasGlobal || !entries.isEmpty else { return nil }
        return SourceCompatSet(version: version, updated: updated, note: note,
                               globalPre: globalPre, globalPost: globalPost, entries: entries)
    }
}

/// ⭐⭐⭐⭐⭐ **规则库安全网**：灰度 / 按源开关 / 单条禁用 / 签名校验 / 回滚（纯 Foundation ⇒ 沙盒能真编真跑）
enum SourceCompatSafety {
    /// 一条规则库条目最终要不要生效
    enum Decision: Equatable {
        case apply
        case disabledByUser      // 用户单独禁用了这条
        case sourceOff           // 用户对这个源关了规则库
        case grayMiss            // 灰度没命中
        case remoteDisabled      // 远端 enabled=false
        case badSignature        // 签名校验不过 ⇒ 不执行
    }

    /// 灰度分桶：同一个 (id+url) 永远落在同一个桶（可复现、可回退）
    static func grayBucket(id: String, url: String) -> Int {
        let h = fnv1aHex(id + "|" + url)
        let v = UInt64(h, radix: 16) ?? 0
        return Int(v % 100)
    }

    /// 灰度是否命中（percent=100 恒命中；0 恒不命中）
    static func grayHit(id: String, url: String, percent: Int) -> Bool {
        let p = max(0, min(100, percent))
        if p >= 100 { return true }
        if p <= 0 { return false }
        return grayBucket(id: id, url: url) < p
    }

    /// 签名校验（没签名 ⇒ 放过，兼容旧条目）
    static func signatureOK(_ entry: SourceCompatEntry) -> Bool {
        guard entry.isSigned else { return true }
        return CompatSignature.verify(entry.signature, entry.canonical)
    }

    /// 这条条目在这个源上是否要执行
    static func decision(_ entry: SourceCompatEntry,
                         sourceURL: String,
                         disabledEntryIDs: Set<String>,
                         disabledSourceURLs: Set<String>) -> Decision {
        if disabledEntryIDs.contains(entry.id) { return .disabledByUser }
        if disabledSourceURLs.contains(sourceURL) { return .sourceOff }
        if !entry.enabled { return .remoteDisabled }
        if !grayHit(id: entry.id, url: sourceURL, percent: entry.percent) { return .grayMiss }
        if !signatureOK(entry) { return .badSignature }
        return .apply
    }
}

/// ⭐ AI 修源写入的「本地引擎规则库条目」：叠加在远端兼容规则库上，远端刷新不会冲掉
enum SourceCompatLocalStore {
    static let key = "compat.library.local"
    /// 本地禁用的条目 id
    static let disabledEntriesKey = "compat.library.disabledEntries"
    /// 本地关掉规则库的源（bookSourceUrl）
    static let disabledSourcesKey = "compat.library.disabledSources"
    /// 历史版本（回滚用）：存最近 8 版远端原文
    static let historyKey = "compat.library.history"
    static let historyLimit = 8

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
            out.append(SourceCompatEntry(
                id: (item["id"] as? String) ?? "",
                url: url, nameContains: name, pre: pre, post: post,
                enabled: ((item["enabled"] as? NSNumber)?.boolValue) ?? true,
                percent: (item["percent"] as? NSNumber)?.intValue ?? 100,
                signature: (item["signature"] as? String) ?? "",
                note: (item["note"] as? String) ?? ""
            ))
        }
        return out
    }

    static func save(_ entries: [SourceCompatEntry]) {
        let arr: [[String: Any]] = entries.map {
            ["id": $0.id, "url": $0.url, "nameContains": $0.nameContains,
             "pre": $0.pre, "post": $0.post,
             "enabled": $0.enabled, "percent": $0.percent,
             "signature": $0.signature, "note": $0.note]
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

    // MARK: - 用户禁用（单条 / 按源）

    static func disabledEntryIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: disabledEntriesKey) ?? [])
    }

    static func setDisabledEntryIDs(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids).sorted(), forKey: disabledEntriesKey)
    }

    static func disabledSourceURLs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: disabledSourcesKey) ?? [])
    }

    static func setDisabledSourceURLs(_ urls: Set<String>) {
        UserDefaults.standard.set(Array(urls).sorted(), forKey: disabledSourcesKey)
    }

    // MARK: - 历史版本（回滚）

    struct HistoryItem: Equatable {
        let version: Int
        let updated: String
        let raw: String
        let time: Double
    }

    static func pushHistory(version: Int, updated: String, raw: String) {
        var list = history()
        list.removeAll { $0.raw == raw }
        list.insert(HistoryItem(version: version, updated: updated, raw: raw, time: Date().timeIntervalSince1970), at: 0)
        if list.count > historyLimit { list = Array(list.prefix(historyLimit)) }
        let arr = list.map { ["version": $0.version, "updated": $0.updated, "raw": $0.raw, "time": $0.time] }
        guard let data = try? JSONSerialization.data(withJSONObject: arr),
              let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: historyKey)
    }

    static func history() -> [HistoryItem] {
        guard let data = UserDefaults.standard.string(forKey: historyKey)?.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { it in
            guard let raw = it["raw"] as? String else { return nil }
            return HistoryItem(version: (it["version"] as? NSNumber)?.intValue ?? 0,
                               updated: (it["updated"] as? String) ?? "",
                               raw: raw,
                               time: (it["time"] as? NSNumber)?.doubleValue ?? 0)
        }
    }

    static func clearHistory() {
        UserDefaults.standard.removeObject(forKey: historyKey)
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
