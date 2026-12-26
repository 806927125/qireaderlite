import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **青少年模式**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 4 位数字密码（只存「加盐 SHA256」⇒ 不落明文）；开启后：
//       ① 锁定 AI：AIClient.ask 直接抛 .teenBlocked（整本问答 / 小结 / 解释 / 修源全不可用）
//       ② 每日阅读时长上限（默认 40 分钟，夹 10...240）：到上限 ⇒ 开书被拦，提示明天再来
//   · 关闭 / 改密码要输密码；改时长上限不用（家长可以随手调小调大）
//   · 纯 Foundation（UserDefaults + CompatSignature.sha256）⇒ 沙盒 swiftc 真编真跑
// =============================================================================

enum TeenMode {
    static let enabledKey = "teen.enabled"
    static let pinHashKey = "teen.pinHash"
    static let limitKey = "teen.dailyLimitMinutes"
    static let defaultLimit = 40
    static let minLimit = 10
    static let maxLimit = 240

    private static let salt = "qr-teen-v1"

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var hasPin: Bool { !(UserDefaults.standard.string(forKey: pinHashKey) ?? "").isEmpty }
    static var rawLimit: Int { UserDefaults.standard.integer(forKey: limitKey) }

    /// 每日上限（10...240；没设 / 乱填 ⇒ 40）
    static var limitMinutes: Int { clampLimit(rawLimit) }

    static func clampLimit(_ raw: Int) -> Int {
        guard raw > 0 else { return defaultLimit }
        return max(minLimit, min(maxLimit, raw))
    }

    /// 合法密码 = 4 位阿拉伯数字
    static func validPin(_ pin: String) -> Bool {
        pin.count == 4 && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// 密码哈希（加盐 SHA256，十六进制）——只存这个，不存明文
    static func hashPin(_ pin: String) -> String {
        CompatSignature.hex(CompatSignature.sha256(Array((salt + pin).utf8)))
    }

    /// 开启青少年模式（首次开启同时设密码）；密码不合法 ⇒ false
    @discardableResult
    static func enable(pin: String, limitMinutes: Int = defaultLimit) -> Bool {
        guard validPin(pin) else { return false }
        UserDefaults.standard.set(hashPin(pin), forKey: pinHashKey)
        UserDefaults.standard.set(clampLimit(limitMinutes), forKey: limitKey)
        UserDefaults.standard.set(true, forKey: enabledKey)
        return true
    }

    /// 校验密码（常量时间比较）
    static func verify(_ pin: String) -> Bool {
        guard validPin(pin), hasPin else { return false }
        let stored = UserDefaults.standard.string(forKey: pinHashKey) ?? ""
        return CompatSignature.constantTimeEquals(stored, hashPin(pin))
    }

    /// 调时长上限（不用密码；夹 10...240）
    static func setLimit(_ minutes: Int) {
        UserDefaults.standard.set(clampLimit(minutes), forKey: limitKey)
    }

    /// 关闭（要密码；密码对才关，顺手清掉状态）
    @discardableResult
    static func disable(pin: String) -> Bool {
        guard verify(pin) else { return false }
        UserDefaults.standard.set(false, forKey: enabledKey)
        UserDefaults.standard.removeObject(forKey: pinHashKey)
        UserDefaults.standard.removeObject(forKey: limitKey)
        return true
    }

    /// 今日还能读多少分钟（-1 = 没开青少年模式）
    static func remainingMinutes(seconds: [String: Int], on date: Date) -> Int {
        guard isEnabled else { return -1 }
        let today = (seconds[dayKey(date)] ?? 0) / 60
        return max(0, limitMinutes - today)
    }

    /// 开书前检查：到上限就拦（返回给人看的原因；可以读 ⇒ nil）
    static func blockReason(seconds: [String: Int], on date: Date) -> String? {
        guard isEnabled else { return nil }
        let left = remainingMinutes(seconds: seconds, on: date)
        return left > 0 ? nil : "青少年模式：今天已读满 \(limitMinutes) 分钟，明天再来吧"
    }
}
