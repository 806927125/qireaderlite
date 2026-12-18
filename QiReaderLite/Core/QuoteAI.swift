import Foundation
import FoundationModels

// =============================================================================
// ⭐⭐⭐⭐⭐ **每日金句 · AI 即兴**（2026-12-18 用户拍板：「那内置个小型 ai 随机生成呗」
//   ⇒ 方案 A：系统端侧模型 FoundationModels，零包体、离线、隐私不出设备）⭐⭐⭐⭐⭐
//
// 规则：
//   ① 设备支持（Apple Intelligence 机型 + 已开启）⇒ 每天首次亮卡现写一句，落盘当天不变
//   ② 点「换一句」⇒ 再生成一句；生成失败/不支持 ⇒ **无缝回落本地池**（卡片永不空）
//   ③ AI 写的**不署名真人**：出处恒为「轻阅 · AI 即兴」（本地池的红线：不编造名人名言）
//   ④ 输出净化：剥引号/去换行/限长/拒出处 ⇒ 不合格宁可回落，不上屏
//   ⑤ DailyQuote 纯逻辑与 45 条门禁**不动**；本层单独钉门禁 quote-ai
// =============================================================================

/// ⭐⭐⭐ 纯 Foundation 策略层（净化 + 当天缓存）⇒ 门禁能真跑真值表
enum QuoteAIPolicy {
    /// AI 句的出处（不许署名真人）
    static let from = "轻阅 · AI 即兴"
    /// 上屏长度上限（提示词要求 ≤40 字，60 是宽容线；超了说明模型跑偏 ⇒ 回落）
    static let maxChars = 60

    private static let dayKey = "shelf.quote.ai.day"
    private static let textKey = "shelf.quote.ai.text"

    /// ⭐⭐⭐ **输出净化**：模型偶尔带引号/换行/署名 ⇒ 不合格返回 nil（回落本地池）
    static func sanitize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 换行折成一句（格言不该分段）
        s = s.components(separatedBy: .newlines).joined(separator: " ")
        // 剥成对包裹引号（可能套两层）
        let pairs: [(Character, Character)] = [
            ("\"", "\""), ("“", "”"), ("「", "」"), ("『", "』"), ("'", "'"),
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
        // 带破折号署名/解释的一律不上屏（提示词已禁，这是第二道闸）
        guard !s.contains("——"), !s.contains("出处") else { return nil }
        return s
    }

    /// 当天已生成过 ⇒ 直接用缓存（「每日」语义：同一天打开都是同一句）
    static func cached(day: Int, defaults: UserDefaults = .standard) -> DailyQuote.Quote? {
        guard defaults.integer(forKey: dayKey) == day,
              let text = defaults.string(forKey: textKey), !text.isEmpty else { return nil }
        return DailyQuote.Quote(text: text, from: from)
    }

    static func store(_ text: String, day: Int, defaults: UserDefaults = .standard) {
        defaults.set(day, forKey: dayKey)
        defaults.set(text, forKey: textKey)
    }
}

/// ⭐⭐⭐ 端侧生成层（FoundationModels：系统 ~3B 模型，不打包任何模型文件）
@MainActor
enum QuoteAI {
    /// 设备不支持 / Apple Intelligence 没开 ⇒ false ⇒ 调用方走本地池
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// ⭐⭐⭐ **不可用要说人话**（2026-12-18 用户实证：「点了很多下没看到轻阅 ai」
    ///   ⇒ 静默回落让人以为功能没做 ⇒ 点按时把具体原因弹出来）
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "这台设备不支持 Apple Intelligence（需 iPhone 15 Pro / 16 及以后机型）"
            case .appleIntelligenceNotEnabled:
                return "还没开启 Apple Intelligence（设置 → Apple Intelligence 与 Siri）"
            case .modelNotReady:
                return "系统模型还没准备好（正在下载或刚开启，稍后再试）"
            @unknown default:
                return "系统模型暂不可用"
            }
        }
    }

    /// 今天那句：缓存命中直接用；没有才生成（失败返回 nil ⇒ 回落）
    static func today(now: Date = Date()) async -> DailyQuote.Quote? {
        let day = DailyQuote.dayNumber(now)
        if let q = QuoteAIPolicy.cached(day: day) { return q }
        return await fresh(now: now)
    }

    /// 「换一句」：现写一句新的并覆盖当天缓存；任何失败都返回 nil（不抛给 UI）
    static func fresh(now: Date = Date()) async -> DailyQuote.Quote? {
        guard isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let topic = topics.randomElement() ?? "读书"
            let response = try await session.respond(
                to: "请以「\(topic)」为主题，写一句全新的原创格言。")
            guard let text = QuoteAIPolicy.sanitize(response.content) else { return nil }
            QuoteAIPolicy.store(text, day: DailyQuote.dayNumber(now))
            return DailyQuote.Quote(text: text, from: QuoteAIPolicy.from)
        } catch {
            // 生成失败（模型未就绪/护栏拦截/超时）⇒ 回落本地池，不打扰用户
            return nil
        }
    }

    /// 提示词红线：原创、短句、**不署名/不冒用名人**（与本地池「出处可查」同一红线）
    static let instructions = """
    你是中文格言创作者。每次只输出一句原创格言：
    - 简体中文，不超过 40 字，一句话
    - 主题围绕读书、励志、哲思、时光
    - 只输出格言本身：不要引号、不要出处、不要署名、不要解释
    - 严禁照搬或冒用名人名言
    """

    /// 随机主题 ⇒ 每次生成的切入点不同（天天不重样）
    static let topics = ["读书", "励志", "哲思", "时光", "坚持", "心境"]
}