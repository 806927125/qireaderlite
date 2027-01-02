import Foundation

/// **探针：合并源（虚拟聚合源）的纯逻辑**（build 1087）
///
/// ⚠️ 入口文件必须叫 `main.swift`（swiftc 顶层代码限制）⇒ 门禁会把它拷成 main.swift
var __passes = 0
var __fails = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { __passes += 1; print("  ✅ " + msg) }
    else { __fails += 1; print("  ❌ " + msg) }
}

print("── ① AggregateSource 基础 ──")
check(AggregateSource.isAggregate("qireaderlite-merge://abc"), "① 合并 URL 认得")
check(!AggregateSource.isAggregate("https://example.com"), "① 普通 URL 不是合并源")
check(AggregateSource.makeURL().hasPrefix("qireaderlite-merge://"), "① makeURL 前缀")
check(AggregateSource.makeURL() != AggregateSource.makeURL(), "① 每次 URL 都不同")
check(AggregateSource.platformTitle == "平台", "① 平台筛选标题 = 平台")

print("── ② children：显示名去重 ──")
let names: [String: String] = ["u1": "番茄", "u2": "番茄", "u3": "七猫"]
let kids = AggregateSource.children(urls: ["u1", "u2", "u3"], nameOf: { names[$0] ?? "" })
check(kids.map { $0.name } == ["番茄", "番茄 (2)", "七猫"], "② 同名加序号（\(kids.map { $0.name })）")
check(kids.map { $0.url } == ["u1", "u2", "u3"], "② 顺序不变")
let noName = AggregateSource.children(urls: ["https://a.com"], nameOf: { _ in "" })
check(noName.first?.name == "https://a.com", "② 取不到名字 ⇒ 用 URL")

print("── ③ resolveURL / selectedChild 选中 ──")
check(AggregateSource.resolveURL(children: kids, selected: "七猫") == "u3", "③ 按显示名选 ⇒ u3")
check(AggregateSource.resolveURL(children: kids, selected: "u2") == "u2", "③ 按 URL 选也行")
check(AggregateSource.resolveURL(children: kids, selected: "") == "u1", "③ 没选过 ⇒ 第一个")
check(AggregateSource.resolveURL(children: kids, selected: "不存在的名字") == "u1", "③ 对不上（旧值）⇒ 第一个")
check(AggregateSource.resolveURL(children: [], selected: "x") == nil, "③ 空列表 ⇒ nil")
check(AggregateSource.selectedChild(children: kids, selected: "番茄 (2)")?.url == "u2", "③ selectedChild 按显示名")
check(AggregateSource.selectedChild(children: kids, selected: "")?.name == "番茄", "③ 默认选中第一个的名字")

print("── ④ defaultName ──")
check(AggregateSource.defaultName(["番茄", "七猫"]) == "番茄 + 七猫（合并）", "④ 两个名字")
check(AggregateSource.defaultName(["A", "B", "C", "D"]) == "A + B + C 等 4 个（合并）", "④ 四个名字截断")
check(AggregateSource.defaultName([]) == "合并源", "④ 空 ⇒ 合并源")

print("── ⑤ hasExplore（build 1088：用户「发现里面没有合并的源啊」）──")
check(AggregateSource.hasExplore(url: "qireaderlite-merge://abc", exploreUrl: nil), "⑤ 合并源没 exploreUrl 也算有发现页")
check(AggregateSource.hasExplore(url: "qireaderlite-merge://abc", exploreUrl: ""), "⑤ 合并源 exploreUrl 空也算有发现页")
check(!AggregateSource.hasExplore(url: "https://a.com", exploreUrl: "   "), "⑤ 普通源 exploreUrl 全空白 ⇒ 没有发现页")
check(!AggregateSource.hasExplore(url: "https://a.com", exploreUrl: nil), "⑤ 普通源 nil ⇒ 没有发现页")
check(AggregateSource.hasExplore(url: "https://a.com", exploreUrl: "http://a.com/explore"), "⑤ 普通源有 exploreUrl ⇒ 有发现页")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
