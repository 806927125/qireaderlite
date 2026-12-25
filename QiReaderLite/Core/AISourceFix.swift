import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **AI 修源 · 结构化修改与应用**（2026-12-24 用户：「AI 修源你要自动把规则给改好啊」）⭐⭐⭐⭐⭐
//
//  AI 的回答约定是**一个 JSON**：
//    { "reason": "为什么错（≤80字）",
//      "changes": [ { "path": "ruleToc.chapterList", "value": "新的规则值" } ],
//      "note": "可选说明" }
//
//  本文件做两件纯 Foundation 的事（沙盒 swiftc 能真编真跑真值表 ⇒ 门禁能钉）：
//    ① `parsePlan`：从 AI 文本里抠出这个 JSON（容错：json 代码块围栏 / 前后废话）→ `AIFixPlan`
//    ② `applyToRaw`：把 changes 按**点路径**写进书源 JSON（`ruleToc.chapterList` ⇒ raw["ruleToc"]["chapterList"]）
//       · **任何字段都能改**（2026-12-24 用户：「只能改 5 个字段？？？不应该是全部吗」）
//         ⇒ 不再设字段白名单，只要求路径合法（非空、点分、没有空段）
//       · **全有或全无**：任何一条路径不合法 ⇒ 一条都不改（返回 .failure）
//
//  写回书源：宿主 `AIFixSheet` 拿改后的 raw → `BookSourceParser.parse` → `store.importSources` 落盘
// =============================================================================

/// ⭐⭐⭐ **AI 修源「按环节分开修」**（2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」）
///   · 每个环节对应一条规则字段（`ruleKey`）；`stageKind` = 测书源报告里的阶段 rawValue（搜索没有阶段）
enum AIFixScope: String, CaseIterable, Identifiable {
    case search, explore, detail, toc, content

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: return "搜索"
        case .explore: return "发现"
        case .detail: return "详情"
        case .toc: return "目录"
        case .content: return "正文"
        }
    }

    /// 该环节对应的规则字段名
    var ruleKey: String {
        switch self {
        case .search: return "ruleSearch"
        case .explore: return "ruleExplore"
        case .detail: return "ruleBookInfo"
        case .toc: return "ruleToc"
        case .content: return "ruleContent"
        }
    }

    var ruleTitle: String {
        switch self {
        case .search: return "搜索页规则"
        case .explore: return "发现页规则"
        case .detail: return "详情页规则"
        case .toc: return "目录页规则"
        case .content: return "正文页规则"
        }
    }

    /// 对应测书源报告的 Stage.Kind rawValue（2026-12-25 起测书源也测「搜索」⇒ search 有对应阶段）
    var stageKind: String? {
        switch self {
        case .search: return "search"
        case .explore: return "discover"
        case .detail: return "detail"
        case .toc: return "toc"
        case .content: return "content"
        }
    }
}

/// 一条改动：`path` 是书源 JSON 的点路径；`value` 是新值（JSON 值：字符串 / 数字 / 数组 / 对象）
struct AIFixChange {
    let path: String
    let value: Any
}

/// AI 给的修改方案
struct AIFixPlan {
    let reason: String
    let changes: [AIFixChange]
    let note: String
    /// ⭐ 引擎规则库（compat）脚本：AI 判定「引擎没模拟某个 JS/API」时给的 pre/post
    ///   · pre 在引擎 JSPrelude 之后、书源 jsLib 之前执行；post 在 jsLib 之后执行
    ///   · 只作用于本源（按 bookSourceUrl 匹配）；写进本机规则库，不改书源 jsLib
    let compatPre: String
    let compatPost: String

    var hasCompat: Bool {
        !compatPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !compatPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(reason: String, changes: [AIFixChange], note: String, compatPre: String = "", compatPost: String = "") {
        self.reason = reason
        self.changes = changes
        self.note = note
        self.compatPre = compatPre
        self.compatPost = compatPost
    }
}

/// 应用修改时的错误（都是中文人话）
enum AIFixError: Error, LocalizedError, Equatable {
    case emptyPath
    case badPath(String)
    case notAnObject(String)
    case invalidValue(String)

    var errorDescription: String? {
        switch self {
        case .emptyPath: return "AI 给了一条空路径"
        case let .badPath(p): return "路径不合法：\(p)（不能有空段）"
        case let .notAnObject(p): return "路径 \(p) 的上一层不是对象，改不了"
        case let .invalidValue(p): return "路径 \(p) 的新值不合法（null / 空路径）"
        }
    }
}

enum AISourceFix {
    /// 路径是否合法：**任何字段都能改**（不设白名单）；只要求点分路径没有空段
    ///   （2026-12-24 用户：「只能改 5 个字段？？？不应该是全部吗」）
    static func isAllowedPath(_ path: String) -> Bool {
        let parts = path.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let top = parts.first, !top.isEmpty else { return false }
        return !parts.contains(where: { $0.isEmpty })
    }

    /// 从 AI 回答里抠出 JSON → `AIFixPlan`（解不出 / 不是约定格式 ⇒ nil）
    static func parsePlan(_ answer: String) -> AIFixPlan? {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.firstIndex(of: "{"), let last = trimmed.lastIndex(of: "}"), first <= last else { return nil }
        let json = String(trimmed[first...last])
        // 先严格解析；失败再用 repairJSON 修「AI 常犯的近似 JSON」：
        //   · JS 正则原样塞进字符串 ⇒ \d / \s / \. 不是合法 JSON 转义
        //   · 多行 JS 字符串带裸换行 / 制表符
        //   · 乱写的 \uXXXX
        var obj: [String: Any]?
        if let data = json.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            obj = o
        } else {
            let fixed = repairJSON(json)
            if let data = fixed.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                obj = o
            }
        }
        guard let obj else { return nil }
        let reason = (obj["reason"] as? String) ?? (obj["diagnosis"] as? String) ?? ""
        let note = (obj["note"] as? String) ?? ""
        // ⭐ 引擎规则库（compat）：AI 判定引擎缺 JS/API 时给的 pre/post 脚本
        var compatPre = ""
        var compatPost = ""
        if let c = obj["compat"] as? [String: Any] {
            compatPre = (c["pre"] as? String) ?? ""
            compatPost = (c["post"] as? String) ?? ""
        }
        if compatPre.isEmpty { compatPre = (obj["compatPre"] as? String) ?? "" }
        if compatPost.isEmpty { compatPost = (obj["compatPost"] as? String) ?? "" }
        let arrOpt = obj["changes"] as? [[String: Any]]
        let hasCompat = !compatPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !compatPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // 既没有 changes 字段也没有 compat ⇒ 不是约定格式
        if arrOpt == nil && !hasCompat { return nil }
        var changes: [AIFixChange] = []
        for item in arrOpt ?? [] {
            guard let path = (item["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !path.isEmpty else { return nil }
            guard let value = item["value"], !(value is NSNull) else { return nil }
            changes.append(AIFixChange(path: path, value: value))
        }
        return AIFixPlan(reason: reason, changes: changes, note: note, compatPre: compatPre, compatPost: compatPost)
    }

    /// 修复 AI 回的「近似 JSON」：字符串里的裸换行 / 非法反斜杠转义（如 \d、\s、\.）
    ///   AI 常把 JS 正则原样写进 JSON 字符串 ⇒ JSONSerialization 严格解析直接失败
    ///   （2026-12-25 真机：AI 修源回了一段正确修改，但 \d / 裸换行导致「解析不出可自动应用的修改」）
    static func repairJSON(_ text: String) -> String {
        var out = ""
        var inString = false
        let scalars = Array(text.unicodeScalars)
        var i = 0
        func isHex(_ s: UnicodeScalar) -> Bool {
            (s.value >= 48 && s.value <= 57) || (s.value >= 65 && s.value <= 70) || (s.value >= 97 && s.value <= 102)
        }
        while i < scalars.count {
            let c = scalars[i]
            if !inString {
                out.unicodeScalars.append(c)
                if c == "\"" { inString = true }
                i += 1
                continue
            }
            if c == "\"" {
                out.append("\"")
                inString = false
                i += 1
                continue
            }
            if c == "\\" {
                guard i + 1 < scalars.count else { out += "\\\\"; i += 1; continue }
                let n = scalars[i + 1]
                if n == "u" {
                    if i + 5 < scalars.count, isHex(scalars[i + 2]), isHex(scalars[i + 3]),
                       isHex(scalars[i + 4]), isHex(scalars[i + 5]) {
                        out += "\\u"
                        for k in 2...5 { out.unicodeScalars.append(scalars[i + k]) }
                        i += 6
                        continue
                    }
                    out += "\\\\"
                    i += 1
                    continue
                }
                switch n {
                case "\"", "\\", "/", "b", "f", "n", "r", "t":
                    out.append("\\")
                    out.unicodeScalars.append(n)
                    i += 2
                    continue
                default:
                    out += "\\\\"
                    i += 1
                    continue
                }
            }
            if c == "\n" { out += "\\n"; i += 1; continue }
            if c == "\r" { out += "\\r"; i += 1; continue }
            if c == "\t" { out += "\\t"; i += 1; continue }
            if c.value < 0x20 {
                out += String(format: "\\u%04x", c.value)
                i += 1
                continue
            }
            out.unicodeScalars.append(c)
            i += 1
        }
        return out
    }

    /// 把 plan 的 changes 全部写进 raw；**全有或全无**（任何一条不合法 ⇒ 整批不生效）
    static func applyToRaw(_ plan: AIFixPlan, raw: [String: Any]) -> Result<[String: Any], AIFixError> {
        var copy = raw
        for change in plan.changes {
            let path = change.path.trimmingCharacters(in: .whitespacesAndNewlines)
            if path.isEmpty { return .failure(.emptyPath) }
            guard isAllowedPath(path) else { return .failure(.badPath(path)) }
            if change.value is NSNull { return .failure(.invalidValue(path)) }
            let parts = path.split(separator: ".").map(String.init)
            if case .failure(let e) = setValue(change.value, path: parts, into: &copy) {
                return .failure(e)
            }
        }
        return .success(copy)
    }

    /// 读一个点路径的当前值（给「修改记录」记旧值用；不存在 ⇒ nil）
    static func value(at path: String, in raw: [String: Any]) -> Any? {
        let parts = path.split(separator: ".").map(String.init)
        guard !parts.isEmpty else { return nil }
        var node: Any = raw
        for p in parts {
            guard let dict = node as? [String: Any], let v = dict[p] else { return nil }
            node = v
        }
        return node
    }

    /// 把任意 JSON 值转成一行文本（修改记录里存 / 显示用）
    static func displayText(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "（空）" }
        if let s = value as? String { return s }
        if JSONSerialization.isValidJSONObject(value),
           let d = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
           let t = String(data: d, encoding: .utf8) { return t }
        return String(describing: value)
    }

    /// 修改记录里每条值最多存 800 字（别把大段 JS 塞进 UserDefaults）
    static func clipRecord(_ s: String) -> String {
        s.count > 800 ? String(s.prefix(800)) + "…（截断）" : s
    }

    /// 递归写入：最后一段直接 set；中间段不存在就建对象，存在但不是对象 ⇒ 报错
    private static func setValue(_ value: Any, path: [String], into node: inout [String: Any]) -> Result<Void, AIFixError> {
        guard let head = path.first else { return .failure(.emptyPath) }
        let full = path.joined(separator: ".")
        if path.count == 1 {
            node[head] = value
            return .success(())
        }
        var child: [String: Any]
        if let existing = node[head] {
            guard let dict = existing as? [String: Any] else { return .failure(.notAnObject(full)) }
            child = dict
        } else {
            child = [:]
        }
        let r = setValue(value, path: Array(path.dropFirst()), into: &child)
        guard case .success = r else { return r }
        node[head] = child
        return .success(())
    }
}
