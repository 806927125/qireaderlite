import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **合并源（App 端虚拟聚合源）**（build 1087 · 用户：「有没有合并源的功能…参考 NovelHub 聚合源，在平台里切换」）⭐⭐⭐⭐⭐
//
//   把多个书源合成一个入口：发现页筛选栏出现「平台」下拉（= 各子源名字）；选了哪个 ⇒ 之后所有 op 都路由到那个子源。
//   · 合并源本身不是规则源：`bookSourceUrl = qireaderlite-merge://<id>`、`BookSource.mergeChildren` = 子源 URL 列表
//   · 「平台」选择记在 `SourceVariables.filterChoice(for: 合并源URL, title: "平台")`（筛选栏本来就这么存）
//   · 纯 Foundation（不依赖 SwiftUI / 引擎 / 存储）⇒ 沙盒 swiftc 真编真跑（门禁探针）⭐⭐⭐
// =============================================================================

enum AggregateSource {
    static let urlPrefix = "qireaderlite-merge://"
    static let platformTitle = "平台"
    static let defaultGroup = "合并源"

    static func isAggregate(_ url: String) -> Bool { url.hasPrefix(urlPrefix) }
    static func makeURL() -> String { urlPrefix + UUID().uuidString }

    /// ⭐ build 1088（用户：「发现里面没有合并的源啊」）：**发现页列表 / 发现页判空统一走这里**
    ///   ⚠️ 合并源自己没有 exploreUrl（规则都在子源上）⇒ 以前「exploreUrl 非空才算有发现页」
    ///      ⇒ 合并源被当成「没有发现页」⇒ 发现页书源列表里压根不出现 ⭐⭐⭐
    static func hasExplore(url: String, exploreUrl: String?) -> Bool {
        if isAggregate(url) { return true }
        let u = (exploreUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !u.isEmpty
    }

    /// 子源（URL + 去重后的显示名）
    struct Child: Equatable {
        let url: String
        let name: String
    }

    /// 把子源 URL 列表变成 Child 列表：显示名 = 子源名（取不到用 URL），**同名自动加序号**（平台下拉里要能区分）
    static func children(urls: [String], nameOf: (String) -> String) -> [Child] {
        var seen: [String: Int] = [:]
        var out: [Child] = []
        for u in urls {
            let raw = nameOf(u).trimmingCharacters(in: .whitespacesAndNewlines)
            let base = raw.isEmpty ? u : raw
            let n = (seen[base] ?? 0) + 1
            seen[base] = n
            out.append(Child(url: u, name: n == 1 ? base : "\(base) (\(n))"))
        }
        return out
    }

    /// 当前选中的子源 URL：selected 可以是显示名或 URL；空 / 对不上 ⇒ 第一个
    static func resolveURL(children: [Child], selected: String) -> String? {
        guard let first = children.first else { return nil }
        let s = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return first.url }
        if let hit = children.first(where: { $0.name == s }) { return hit.url }
        if let hit = children.first(where: { $0.url == s }) { return hit.url }
        return first.url
    }

    /// 当前选中的 Child（拿显示名用；列表空 ⇒ nil）
    static func selectedChild(children: [Child], selected: String) -> Child? {
        guard let url = resolveURL(children: children, selected: selected) else { return nil }
        return children.first { $0.url == url } ?? children.first
    }

    /// 合并源默认名字：「A + B + C（合并）」（超过 3 个写「等 N 个」）
    static func defaultName(_ names: [String]) -> String {
        let clean = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !clean.isEmpty else { return "合并源" }
        let head = clean.prefix(3).joined(separator: " + ")
        let tail = clean.count > 3 ? " 等 \(clean.count) 个" : ""
        return "\(head)\(tail)（合并）"
    }
}
