// ⭐⭐⭐⭐⭐ **【改造·新增】正文净化规则仓**（2026-12-16 用户拍板：「正文净化」）⭐⭐⭐⭐⭐
//
//   · 柴阅的 `ContentProcessor(rules:)` 本来就吃替换规则，但宿主一直传空数组 ⇒ 净化能力被闲置 ⭐⭐⭐
//   · 这里补一个规则仓：内置 5 条保守的广告/推广净化规则（首次启动播种）+ 用户自定义规则 ⭐⭐⭐
//   · 持久化：UserDefaults `purify.rules`（JSON 数组，ReplaceRule 本身 Codable）⭐⭐⭐
//   · 纯 Foundation（无 UIKit）⇒ 不放守卫，Linux 也能编（与 ReaderSession 同层）⭐⭐⭐
import Foundation
import Observation
import ChaiyueModels

@MainActor
@Observable
public final class PurifyRuleStore {
    public static let shared = PurifyRuleStore()

    private static let key = "purify.rules"
    private static let seededKey = "purify.seeded"

    public private(set) var rules: [ReplaceRule]

    public init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([ReplaceRule].self, from: data) {
            rules = decoded
        } else if defaults.bool(forKey: Self.seededKey) {
            // 播种过但用户把规则全删了 ⇒ 尊重空仓，不再塞回内置规则
            rules = []
        } else {
            rules = Self.builtinRules
            defaults.set(true, forKey: Self.seededKey)
            if let data = try? JSONEncoder().encode(rules) {
                defaults.set(data, forKey: Self.key)
            }
        }
    }

    /// 生效规则：开着的，按 order 升序（ContentProcessor 按数组顺序逐条替换）
    public var enabledRules: [ReplaceRule] {
        rules.filter(\.isEnabled).sorted { $0.order < $1.order }
    }

    public func setEnabled(_ id: Int64, _ on: Bool) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].isEnabled = on
        persist()
    }

    /// 新增自定义规则：名字/匹配不能为空；正则规则必须真的编得过（坏正则不进仓）
    @discardableResult
    public func add(name: String, pattern: String, replacement: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !pattern.isEmpty else { return false }
        guard (try? NSRegularExpression(pattern: pattern)) != nil else { return false }
        var rule = ReplaceRule(name: name, pattern: pattern, replacement: replacement)
        rule.order = (rules.map(\.order).max() ?? 0) + 10
        rules.append(rule)
        persist()
        return true
    }

    public func remove(id: Int64) {
        rules.removeAll { $0.id == id }
        persist()
    }

    /// 恢复内置默认：内置 5 条重置回出厂状态，用户自定义规则保留
    public func resetDefaults() {
        let builtinIDs = Set(Self.builtinRules.map(\.id))
        rules.removeAll { builtinIDs.contains($0.id) }
        rules.append(contentsOf: Self.builtinRules)
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    /// 内置净化规则（保守口径：只清整行推广/杂线，不动正文叙事）
    public static let builtinRules: [ReplaceRule] = {
        func rule(_ id: Int64, _ order: Int, _ name: String, _ pattern: String) -> ReplaceRule {
            var r = ReplaceRule(id: id, name: name, pattern: pattern, replacement: "")
            r.order = order
            r.group = "内置净化"
            return r
        }
        return [
            rule(9001, 10, "网址广告",
                 #"(?i)(https?://|www\.)[^\s，。！？"'（）()]+"#),
            rule(9002, 20, "更新提示",
                 #"(?m)^[^\n]{0,12}(天才一秒记住|最快更新|无错章节|请收藏本站|记住本站|笔趣阁|无弹窗|一秒记住|最新章节[！!])[^\n]{0,30}$"#),
            rule(9003, 30, "求票尾巴",
                 #"(?m)^[\s（(]*(求月票|求推荐票|求订阅|求收藏|投推荐票|本章完|未完待续)[^\n]{0,20}[）)]?[\s。！!～~]*$"#),
            rule(9004, 40, "分隔杂线",
                 #"(?m)^\s*[=＝\-—–~～*＊·•]{4,}\s*$"#),
            rule(9005, 50, "推广短句",
                 #"(?m)^.*(手机版阅读网址|请记住本书首发域名|域名随时更换)[^\n]*$"#),
        ]
    }()
}