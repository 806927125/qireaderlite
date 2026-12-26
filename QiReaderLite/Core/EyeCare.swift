import Foundation

// ⭐⭐⭐ 用眼提醒（build 1037 · 2026-12-26「全做」清单 P2 余项）⭐⭐⭐
//
// 口径：从「上一次提醒 / 开书 / 回到前台」算起，连续看满 N 分钟（默认 20）弹一张卡片：
//   「看久了，歇一会儿」→ 知道了（再从头计）
//   · 切后台 / 锁屏 ⇒ 暂停计数（scenePhase 不是 active 时把锚点拨到 now）
//   · 关书重开 ⇒ 锚点重置为 now（不因为上次没满而一开书就弹）
//   · 开关与间隔都在 UserDefaults（键与宿主设置页同一个）
//
// ⚠️ 纯 Foundation（只算时间不弹 UI）⇒ Linux 沙盒能真编真测；弹卡片在 ChaiyueReaderScreen

enum EyeCare {
    /// 开关（默认开）
    static let enabledKey = "reader.eyeCare"
    /// 间隔分钟（默认 20）
    static let intervalKey = "reader.eyeCareMinutes"
    /// 锚点（上次提醒 / 开书 / 回前台的时刻，epoch 秒）
    static let anchorKey = "reader.eyeCareAnchor"

    static let defaultMinutes = 20.0
    /// 可选档位（设置页 / 默认值都要在这里面）
    static let choices: [Double] = [15, 20, 30, 45]

    /// 间隔分钟：认不出 / 不合理 ⇒ 回到 20（夹到 5…120）
    static func clampInterval(_ minutes: Double) -> Double {
        guard minutes.isFinite, minutes > 0 else { return defaultMinutes }
        return min(120, max(5, minutes))
    }

    /// 读设置里的间隔
    static func intervalMinutes(defaults: UserDefaults = .standard) -> Double {
        let raw = defaults.double(forKey: intervalKey)
        return raw > 0 ? clampInterval(raw) : defaultMinutes
    }

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) == nil ? true : defaults.bool(forKey: enabledKey)
    }

    static func anchor(defaults: UserDefaults = .standard) -> Double? {
        let value = defaults.double(forKey: anchorKey)
        return value > 0 ? value : nil
    }

    /// 把锚点拨到 now（开书 / 回前台 / 刚提醒完）
    static func mark(_ now: Double, defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: anchorKey)
    }

    /// 该不该提醒：开关开着 && 距锚点（没有锚点就当作刚开书）满 interval
    static func due(now: Double, anchor: Double?, intervalMinutes: Double, enabled: Bool) -> Bool {
        guard enabled else { return false }
        let minutes = clampInterval(intervalMinutes)
        guard let anchor, anchor > 0, anchor <= now else { return false }
        return now - anchor >= minutes * 60
    }

    /// 还差多少秒到下一次提醒（已经够点 ⇒ 0）
    static func remainingSeconds(now: Double, anchor: Double?, intervalMinutes: Double) -> Double {
        guard let anchor, anchor > 0, anchor <= now else { return clampInterval(intervalMinutes) * 60 }
        return max(0, clampInterval(intervalMinutes) * 60 - (now - anchor))
    }

    /// 卡片文案
    static func title() -> String { "看久了，歇一会儿" }

    static func detail(minutes: Double) -> String {
        let m = Int(clampInterval(minutes).rounded())
        return "已经连续看了 \(m) 分钟 · 抬头看远处 20 秒，眨眨眼"
    }
}
