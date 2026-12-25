import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **多轮对话式 AI 修源**（2026-12-25 用户：「多轮对话式 ai 修源」）⭐⭐⭐⭐⭐
//
//   · 之前：每次点「开始分析」都是从零开始 ⇒ AI 不知道上一轮改了什么、重测结果如何
//   · 现在：按书源保存最近几轮（user 诊断材料 + assistant 原文）⇒ 下一次分析自动带上
//     ⇒ AI 能看到「上一轮我建议改 X，改完重测还是失败」⇒ 不会反复绕圈
//   · 存 UserDefaults（按 bookSourceUrl 哈希），最多保留 5 轮（10 条消息）
//   · 纯 Foundation ⇒ 门禁可沙盒真编真跑 ⭐⭐⭐
// =============================================================================
enum AIFixConversationStore {
    /// 最多保留多少条消息（user + assistant 各算一条）
    static let messageLimit = 10

    static func key(for url: String) -> String {
        "ai.fix.conv." + fnv1aHex(url)
    }

    static func load(for url: String) -> [[String: String]] {
        guard let raw = UserDefaults.standard.string(forKey: key(for: url)),
              let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var out: [[String: String]] = []
        for item in arr {
            guard let role = item["role"] as? String, let content = item["content"] as? String else { continue }
            guard role == "user" || role == "assistant" else { continue }
            out.append(["role": role, "content": content])
        }
        return out
    }

    static func save(_ messages: [[String: String]], for url: String) {
        var list = messages
        if list.count > messageLimit { list = Array(list.suffix(messageLimit)) }
        guard let data = try? JSONSerialization.data(withJSONObject: list),
              let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: key(for: url))
    }

    /// 追加一轮（用户诊断材料 + AI 原文）；返回新的轮数
    @discardableResult
    static func append(for url: String, user: String, assistant: String) -> Int {
        var list = load(for: url)
        list.append(["role": "user", "content": user])
        list.append(["role": "assistant", "content": assistant])
        save(list, for: url)
        return list.count / 2
    }

    static func clear(for url: String) {
        UserDefaults.standard.removeObject(forKey: key(for: url))
    }

    static func turnCount(for url: String) -> Int {
        load(for: url).count / 2
    }
}
