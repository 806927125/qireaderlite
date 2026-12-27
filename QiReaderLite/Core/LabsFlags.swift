import Foundation

// ⭐⭐⭐ 实验室 / 灰度开关（build 1044 · 2026-12-27「全做」清单 P3 第 5 项）⭐⭐⭐
//
// 一句话：新功能先进「实验室」，每个一个开关；关掉 ⇒ 对应入口在界面里直接藏起来
//   （不是假开关：入口判断读的就是这一份 flags）
//
// 口径：
//   · 键 `labs.<id>`；没写过 ⇒ 用该 flag 的 defaultOn
//   · 默认全开（本轮 6 项都是用户点名要的）⇒ 关掉 = 用户自己选的
//   · 纯 Foundation（UserDefaults）⇒ 沙盒能真编真测

struct LabsFlag: Hashable, Identifiable {
    let id: String
    let title: String
    let detail: String
    let defaultOn: Bool
    let icon: String
}

enum LabsFlags {
    static let prefix = "labs."

    static let all: [LabsFlag] = [
        LabsFlag(id: "rateLimit", title: "限速与反爬",
                 detail: "统一请求间隔（写进书源并发率）+ 遇 403/429 自动冷却", defaultOn: true, icon: "speedometer"),
        LabsFlag(id: "sourcePatrol", title: "定时巡检",
                 detail: "隔一段时间自动跑一轮书源体检，结果进通知中心", defaultOn: true, icon: "stethoscope"),
        LabsFlag(id: "sourceTemplates", title: "书源模板库",
                 detail: "内置几套规则骨架，照着改就能写新书源", defaultOn: true, icon: "square.stack.3d.up"),
        LabsFlag(id: "adLearning", title: "广告模式学习",
                 detail: "从已缓存章节里学出重复的广告行，一键清掉", defaultOn: true, icon: "scissors"),
        LabsFlag(id: "webDebugger", title: "网页调试器",
                 detail: "内置网页 + 控制台日志 + 请求（状态码 / 耗时）", defaultOn: true, icon: "ladybug"),
        LabsFlag(id: "jsSandbox", title: "JS 沙盒权限",
                 detail: "按来源管 JS 能干什么：联网 / Cookie / 缓存", defaultOn: true, icon: "lock.shield"),
    ]

    static func key(_ id: String) -> String { prefix + id }

    static func flag(_ id: String) -> LabsFlag? { all.first { $0.id == id } }

    static func defaultOn(_ id: String) -> Bool { flag(id)?.defaultOn ?? false }

    static func isOn(_ id: String, defaults: UserDefaults = .standard) -> Bool {
        guard let f = flag(id) else { return false }
        let k = key(id)
        guard defaults.object(forKey: k) != nil else { return f.defaultOn }
        return defaults.bool(forKey: k)
    }

    static func set(_ id: String, on: Bool, defaults: UserDefaults = .standard) {
        guard flag(id) != nil else { return }
        defaults.set(on, forKey: key(id))
    }

    /// 恢复默认：把写过的覆盖都删掉
    static func resetAll(defaults: UserDefaults = .standard) {
        for f in all { defaults.removeObject(forKey: key(f.id)) }
    }

    /// 当前开着的个数
    static func activeCount(defaults: UserDefaults = .standard) -> Int {
        all.filter { isOn($0.id, defaults: defaults) }.count
    }

    /// 被用户关掉（和默认不一样）的个数
    static func overriddenCount(defaults: UserDefaults = .standard) -> Int {
        all.filter { f in
            guard defaults.object(forKey: key(f.id)) != nil else { return false }
            return defaults.bool(forKey: key(f.id)) != f.defaultOn
        }.count
    }
}
