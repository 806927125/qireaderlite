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
    /// 原规则指纹（点路径 → 期望值；空 = 不限）：全部相等才应用补丁，
    /// 避免同名/同 URL 的另一个书源被误伤（2026-12-25 用户：「更新完所有同名书源都变了」）
    let expect: [String: String]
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
            var expect: [String: String] = [:]
            if let ex = p["expect"] as? [String: Any] {
                for (k, v) in ex {
                    let path = k.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !path.isEmpty, !(v is NSNull) else { continue }
                    expect[path] = (v as? String) ?? AISourceFix.displayText(v)
                }
            }
            guard let chArr = p["changes"] as? [[String: Any]] else { continue }
            var chs: [SourcePatchChange] = []
            for c in chArr {
                guard let path = (c["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty,
                      let value = c["value"], !(value is NSNull) else { continue }
                chs.append(SourcePatchChange(path: path, value: value))
            }
            if chs.isEmpty { continue }
            patches.append(SourcePatch(id: id, url: url, nameContains: nameContains, note: note, expect: expect, changes: chs))
        }
        return SourcePatchSet(version: version, updated: updated, patches: patches)
    }

    /// 这条补丁适不适用于这个书源（url 精确匹配 / nameContains 包含；两者都空 ⇒ 不匹配）
    static func matches(_ patch: SourcePatch, source: BookSource) -> Bool {
        if !patch.url.isEmpty, patch.url == source.bookSourceUrl { return true }
        if !patch.nameContains.isEmpty, source.name.contains(patch.nameContains) { return true }
        return false
    }

    /// 取书源当前原始 JSON（优先导入存档 ⇒ 与引擎看到的一致；没有存档再从模型转）
    private static func rawSource(_ source: BookSource) -> [String: Any]? {
        if let archived = SourceRawArchive.raw(for: source.bookSourceUrl) { return archived }
        if let d = try? JSONEncoder().encode(source),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return o }
        return nil
    }

    /// 原规则指纹：patch.expect 里每个路径当前值都要完全等于期望值；expect 为空 ⇒ 不限
    static func fingerprintMatches(_ patch: SourcePatch, raw: [String: Any]) -> Bool {
        guard !patch.expect.isEmpty else { return true }
        for (path, expected) in patch.expect {
            guard let actual = AISourceFix.value(at: path, in: raw) else { return false }
            if AISourceFix.displayText(actual) != expected { return false }
        }
        return true
    }

    /// 给宿主先判指纹（不匹配就跳过，不算「应用失败」）
    static func fingerprintMatches(_ patch: SourcePatch, source: BookSource) -> Bool {
        guard !patch.expect.isEmpty else { return true }
        guard let raw = rawSource(source) else { return false }
        return fingerprintMatches(patch, raw: raw)
    }

    /// 当前书源是不是已经处于「补丁后的值」（已打过该补丁）⇒ 宿主显示「已是最新」而不是「跳过」
    static func isApplied(_ patch: SourcePatch, source: BookSource) -> Bool {
        guard let raw = rawSource(source) else { return false }
        for change in patch.changes {
            guard let actual = AISourceFix.value(at: change.path, in: raw) else { return false }
            if AISourceFix.displayText(actual) != AISourceFix.displayText(change.value) { return false }
        }
        return true
    }

    /// 把补丁的 changes 应用到书源（复用 AISourceFix.applyToRaw：路径守卫 + 全有或全无）
    /// - Returns: (改后的源, 解析出的 raw 存档)；失败（含指纹不符）⇒ nil
    static func apply(_ patch: SourcePatch, to source: BookSource) -> (source: BookSource, raws: [String: [String: Any]])? {
        guard let raw = rawSource(source), fingerprintMatches(patch, raw: raw) else { return nil }
        let changes = patch.changes.map { AIFixChange(path: $0.path, value: $0.value) }
        let plan = AIFixPlan(reason: patch.note, changes: changes, note: patch.note)
        guard case .success(let patched) = AISourceFix.applyToRaw(plan, raw: raw),
              let data = try? JSONSerialization.data(withJSONObject: patched),
              let parsed = try? BookSourceParser.parse(data, archive: false),
              let updated = parsed.list.first else { return nil }
        return (updated, parsed.raws)
    }
}
