import Foundation

// =============================================================================
// ⭐⭐⭐⭐ **适配补丁（热更新）**（2026-12-25 用户：「有没有可能轻阅还没适配这个规则…这些没适配的规则，app 热更新一下」）
//
//  目的：某个书源的规则 轻阅 还没适配 / 站方改版时，**不用发新包** —— 往远端补丁表推一条：
//    { "version": 1, "updated": "2026-12-25",
//      "patches": [
//        { "id": "shuqi-403", "url": "https://www.shuqi.com/", "nameContains": "书旗",
//          "note": "补 Referer 头",
//          "changes": [ {"path": "header", "value": "{\"Referer\":\"https://www.shuqi.com/\"}"} ] }
//      ] }
//  ⇒ App 启动（24h 一次）/ 手动「检查更新」→ 拉 JSON → 匹配本机书源 → 按点路径写回规则
//    （复用 AI 修源的 AISourceFix.applyToRaw：路径守卫 + 全有或全无 ⇒ 不会写坏）
//  ⇒ 状态/结果存 UserDefaults；书源订阅页显示「适配补丁」卡片
// =============================================================================

struct SourcePatchChange {
    let path: String
    let value: Any
}

struct SourcePatch {
    let id: String
    /// 精确匹配 bookSourceUrl（空 = 不按 url 匹配）
    let url: String
    /// bookSourceName 包含（空 = 不按名字匹配）
    let nameContains: String
    let note: String
    let changes: [SourcePatchChange]
}

struct SourcePatchSet {
    let version: Int
    let updated: String
    let patches: [SourcePatch]
}

enum SourcePatchCodec {
    /// 解析远端补丁 JSON（patches[].changes[].path/value）；不是约定格式 ⇒ nil
    static func parse(_ data: Data) -> SourcePatchSet? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let version = (obj["version"] as? NSNumber)?.intValue ?? 1
        let updated = (obj["updated"] as? String) ?? ""
        let arr = (obj["patches"] as? [[String: Any]]) ?? []
        var patches: [SourcePatch] = []
        for p in arr {
            let id = (p["id"] as? String) ?? UUID().uuidString
            let url = ((p["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let nameContains = ((p["nameContains"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let note = (p["note"] as? String) ?? ""
            guard let chArr = p["changes"] as? [[String: Any]] else { continue }
            var chs: [SourcePatchChange] = []
            for c in chArr {
                guard let path = (c["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty,
                      let value = c["value"], !(value is NSNull) else { continue }
                chs.append(SourcePatchChange(path: path, value: value))
            }
            if chs.isEmpty { continue }
            patches.append(SourcePatch(id: id, url: url, nameContains: nameContains, note: note, changes: chs))
        }
        return SourcePatchSet(version: version, updated: updated, patches: patches)
    }

    /// 这条补丁适不适用于这个书源（url 精确匹配 / nameContains 包含；两者都空 ⇒ 不匹配）
    static func matches(_ patch: SourcePatch, source: BookSource) -> Bool {
        if !patch.url.isEmpty, patch.url == source.bookSourceUrl { return true }
        if !patch.nameContains.isEmpty, source.name.contains(patch.nameContains) { return true }
        return false
    }

    /// 把补丁的 changes 应用到书源（复用 AISourceFix.applyToRaw：路径守卫 + 全有或全无）
    /// - Returns: (改后的源, 解析出的 raw 存档)；失败 ⇒ nil
    static func apply(_ patch: SourcePatch, to source: BookSource) -> (source: BookSource, raws: [String: [String: Any]])? {
        let raw: [String: Any]
        if let archived = SourceRawArchive.raw(for: source.bookSourceUrl) {
            raw = archived
        } else if let d = try? JSONEncoder().encode(source),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            raw = o
        } else { return nil }
        let changes = patch.changes.map { AIFixChange(path: $0.path, value: $0.value) }
        let plan = AIFixPlan(reason: patch.note, changes: changes, note: patch.note)
        guard case .success(let patched) = AISourceFix.applyToRaw(plan, raw: raw),
              let data = try? JSONSerialization.data(withJSONObject: patched),
              let parsed = try? BookSourceParser.parse(data, archive: false),
              let updated = parsed.list.first else { return nil }
        return (updated, parsed.raws)
    }
}
