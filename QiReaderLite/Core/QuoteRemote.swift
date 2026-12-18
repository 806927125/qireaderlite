import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **每日金句 · 在线一言**（2026-12-18 用户拍板：「那就做 1 吧」）
//   背景：用户是国行 16 Pro Max ⇒ Apple 智能国行走千问扩展，系统端侧模型 API 不开放
//   ⇒ 方案 A 在国行永远走兜底 ⇒ 改在线一言优先（几万条真实名句，带真实出处）
//
// 优先级（书架接线，门禁 quote-remote 钉住）：
//   ① 在线一言（国行可用，要联网）⇒ ② 端侧 AI（非国行设备）⇒ ③ 本地池（永不空）
//
// 规则：
//   · 每天首次亮卡拉一条落盘（「每日」语义：当天不变）；「换一句」再拉新的
//   · 只取文学/诗词/哲理三类（c=d/i/k 随机）⇒ 与书架气质一致，不出动漫梗
//   · 出处用接口给的真实作者/作品（谁 · 《作品》）；都没有 ⇒ 「一言 · 网络」
//   · 超时 6 秒 + 状态码/字段守卫 + 净化限长 ⇒ 任何失败返回 nil（回落，不打扰）
// =============================================================================

/// ⭐⭐⭐ 纯 Foundation 策略层（出处拼装 + 净化 + 当天缓存）⇒ 门禁真跑真值表
enum QuoteRemotePolicy {
    /// 上屏宽容线（诗词名句可能偏长）
    static let maxChars = 80

    private static let dayKey = "shelf.quote.remote.day"
    private static let textKey = "shelf.quote.remote.text"
    private static let fromKey = "shelf.quote.remote.from"

    /// ⭐⭐⭐ 真实出处拼装：谁 · 《作品》 / 《作品》 / 谁 / 兜底（空串视同没有）
    static func attribution(from: String?, who: String?) -> String {
        let f = (from ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let w = (who ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !w.isEmpty && !f.isEmpty { return "\(w) · 《\(f)》" }
        if !f.isEmpty { return "《\(f)》" }
        if !w.isEmpty { return w }
        return "一言 · 网络"
    }

    /// 净化：去首尾空白/折换行/剥包裹引号/限长 ⇒ 不合格 nil（回落）
    static func sanitize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.components(separatedBy: .newlines).joined(separator: " ")
        let pairs: [(Character, Character)] = [
            ("\"", "\""), ("“", "”"), ("「", "」"), ("『", "』"),
        ]
        var changed = true
        while changed {
            changed = false
            for (l, r) in pairs {
                if s.count >= 2, s.first == l, s.last == r {
                    s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                    changed = true
                }
            }
        }
        guard !s.isEmpty, s.count <= maxChars else { return nil }
        return s
    }

    /// 当天已拉过 ⇒ 直接用缓存（同一天打开都是同一句）
    static func cached(day: Int, defaults: UserDefaults = .standard) -> DailyQuote.Quote? {
        guard defaults.integer(forKey: dayKey) == day,
              let text = defaults.string(forKey: textKey), !text.isEmpty,
              let from = defaults.string(forKey: fromKey), !from.isEmpty else { return nil }
        return DailyQuote.Quote(text: text, from: from)
    }

    static func store(text: String, from: String, day: Int, defaults: UserDefaults = .standard) {
        defaults.set(day, forKey: dayKey)
        defaults.set(text, forKey: textKey)
        defaults.set(from, forKey: fromKey)
    }
}

/// ⭐⭐⭐ 在线层（一言 Hitokoto：免费公开接口，无需 key）
enum QuoteRemote {
    /// 只取文学(d)/诗词(i)/哲理(k) ⇒ 与书架气质一致；每次随机一类 ⇒ 不重样
    static let categories = ["d", "i", "k"]

    static func endpoint() -> URL? {
        let c = categories.randomElement() ?? "d"
        return URL(string: "https://v1.hitokoto.cn/?encode=json&c=\(c)")
    }

    /// 今天那句：缓存命中秒回；没有才拉（失败 nil ⇒ 调用方走下一级）
    static func today(now: Date = Date()) async -> DailyQuote.Quote? {
        let day = DailyQuote.dayNumber(now)
        if let q = QuoteRemotePolicy.cached(day: day) { return q }
        return await fresh(now: now)
    }

    /// 「换一句」：拉一条新的并覆盖当天缓存；任何失败返回 nil（不抛给 UI）
    static func fresh(now: Date = Date()) async -> DailyQuote.Quote? {
        guard let url = endpoint() else { return nil }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 6
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let raw = obj["hitokoto"] as? String,
                  let text = QuoteRemotePolicy.sanitize(raw) else { return nil }
            let from = QuoteRemotePolicy.attribution(from: obj["from"] as? String,
                                                     who: obj["from_who"] as? String)
            QuoteRemotePolicy.store(text: text, from: from, day: DailyQuote.dayNumber(now))
            return DailyQuote.Quote(text: text, from: from)
        } catch {
            // 无网/超时/接口改版 ⇒ 回落下一级，不打扰用户
            return nil
        }
    }
}