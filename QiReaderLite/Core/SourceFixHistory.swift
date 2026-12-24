import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **AI 修源 · 修改记录**（2026-12-25 用户：「修源要把修改记录加上，不然修改好几次同样的规则在来回改」）⭐⭐⭐⭐⭐
//
//  每次「应用修改」写一条：时间 / 环节（全部/搜索/发现/详情/目录/正文）/ 原因 / 每条 path 的 **旧值 → 新值**
//  ⇒ 下次 AI 修源时把最近记录**一起发给 AI**（提示词：别无理由改回去；要回滚必须说明上次改错了什么）
//  ⇒ 面板上也能看到「修改记录」
//
//  ⚠️ 存 UserDefaults（每源最多 20 条，多了裁旧）；只存规则字段的值，**不含 API Key**
// =============================================================================

struct AIFixRecord: Codable, Equatable {
    /// 一条改动：path + 旧值 + 新值（都是显示形态的文本，超长已截断）
    struct Change: Codable, Equatable {
        var path: String
        var old: String
        var new: String
    }
    /// 时间（Date.timeIntervalSince1970）
    var time: Double
    /// 环节：「全部 / 搜索 / 发现 / 详情 / 目录 / 正文」
    var scope: String
    var reason: String
    var changes: [Change]
}

enum SourceFixHistory {
    /// 每个源最多留多少条（太多裁旧）
    static let maxRecords = 20
    private static let keyPrefix = "ai.fix.history."

    /// 这个源的全部修改记录（旧 → 新）
    static func records(for sourceURL: String) -> [AIFixRecord] {
        guard let data = UserDefaults.standard.data(forKey: keyPrefix + sourceURL),
              let list = try? JSONDecoder().decode([AIFixRecord].self, from: data) else { return [] }
        return list
    }

    /// 追加一条（只留最近 maxRecords 条）
    static func append(_ record: AIFixRecord, for sourceURL: String) {
        var list = records(for: sourceURL)
        list.append(record)
        if list.count > maxRecords { list = Array(list.suffix(maxRecords)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: keyPrefix + sourceURL)
        }
    }

    /// 清空（给「清空记录」/ 测试用）
    static func clear(for sourceURL: String) {
        UserDefaults.standard.removeObject(forKey: keyPrefix + sourceURL)
    }

    /// 给 AI 看的历史文本（最近 limit 条；没有 ⇒ 空串）
    static func promptText(for sourceURL: String, limit: Int = 8) -> String {
        let all = records(for: sourceURL)
        guard !all.isEmpty else { return "" }
        let list = Array(all.suffix(limit))
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        var lines: [String] = []
        lines.append("======== 这个书源之前的修改记录（最近 \(list.count) 条；**别再来回改同一处**）========")
        for r in list {
            let when = f.string(from: Date(timeIntervalSince1970: r.time))
            let why = r.reason.isEmpty ? "（无原因）" : r.reason
            lines.append("[\(when)] 环节：\(r.scope.isEmpty ? "全部" : r.scope)｜原因：\(why)")
            for c in r.changes {
                lines.append("  · \(c.path)：（旧）\(c.old) ⇒（新）\(c.new)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
