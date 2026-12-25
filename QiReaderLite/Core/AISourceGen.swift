import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **AI 书源生成器**（2026-12-25 用户：「ai 书源生成器也做」）⭐⭐⭐⭐⭐
//
//   流程：给一个站点网址 ⇒ 抓页面 HTML ⇒ 让 AI 按**书源 JSON 规范**写一份书源 ⇒
//         解析（宽容：AI 常见的近似 JSON 也能解）⇒ 校验必填字段 ⇒ 交给宿主导入
//
//   · 纯 Foundation（沙盒 swiftc 能真编真跑 ⇒ 门禁能真验）
//   · 提示词在 `AIClient.genSourceMessages`（那里带轻阅 Lite 适配规则）
//   · 解析/校验在 `AISourceGen.parse`（宿主与门禁共用）
// =============================================================================

enum AISourceGen {
    /// 解析 AI 回答里的书源 JSON
    struct Generated {
        /// 书源 JSON（点路径可直接写回书源）
        let json: [String: Any]
        /// 校验发现的问题（人话；空 = 没问题）
        let problems: [String]
        /// 书源名（给 UI 显示）
        var name: String { (json["bookSourceName"] as? String) ?? "" }
        /// 书源地址（给 UI 显示）
        var url: String { (json["bookSourceUrl"] as? String) ?? "" }
    }

    /// 必填字段（缺一个就导进来也搜不出书 ⇒ 提前说清）
    static let requiredKeys = ["bookSourceUrl", "bookSourceName", "searchUrl",
                               "ruleSearch", "ruleBookInfo", "ruleToc", "ruleContent"]

    /// 规则对象里必填的字段（少一个就那一环是哑的）
    static let requiredRuleKeys: [String: [String]] = [
        "ruleSearch": ["bookList", "name", "bookUrl"],
        "ruleBookInfo": ["name", "tocUrl"],
        "ruleToc": ["chapterList", "chapterName", "chapterUrl"],
        "ruleContent": ["content"],
    ]

    /// 从 AI 回答里解出书源 JSON（宽容解析：先严格、失败再 repairJSON）
    static func parse(_ answer: String) -> Generated? {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.firstIndex(of: "{"), let last = trimmed.lastIndex(of: "}"), first <= last else { return nil }
        let raw = String(trimmed[first...last])
        var obj: [String: Any]?
        if let data = raw.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            obj = o
        } else {
            let fixed = AISourceFix.repairJSON(raw)
            if let data = fixed.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                obj = o
            }
        }
        guard let json = obj else { return nil }
        return Generated(json: json, problems: validate(json))
    }

    /// 校验：必填字段 + 规则对象里的必填字段（人话）
    static func validate(_ json: [String: Any]) -> [String] {
        var out: [String] = []
        for k in requiredKeys {
            let v = json[k]
            let empty: Bool
            switch v {
            case let s as String: empty = s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case let d as [String: Any]: empty = d.isEmpty
            default: empty = v == nil
            }
            if empty { out.append("缺 \(k)") }
        }
        for (ruleKey, keys) in requiredRuleKeys {
            guard let dict = json[ruleKey] as? [String: Any] else { continue }
            for k in keys {
                let s = (dict[k] as? String) ?? ""
                if s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    out.append("\(ruleKey).\(k) 是空的")
                }
            }
        }
        return out
    }
}
