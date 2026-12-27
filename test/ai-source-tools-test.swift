import Foundation

// =============================================================================
// AI 修源工具调用（build 1051）纯逻辑门禁：Core/AISourceTools.swift
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("FAIL " + m) }
}

// ── ① 工具清单 ──
check(AISourceTools.all.count == 8, "★ 8 个工具")
let names = AISourceTools.all.map(\.name)
let want = ["rule_debug", "fetch_page", "js_eval", "regex_preview", "rule_compare", "source_state", "ad_clean_preview", "list_templates"]
for n in want { check(names.contains(n), "★ 清单含 " + n) }
check(Set(names).count == names.count, "★ 工具名不重复")
check(AISourceTools.spec("rule_debug")?.title == "规则调试器", "★ 名字 → 中文标题")
check(AISourceTools.title("nope") == "nope", "★ 不认识的工具名原样返回")

// ── ② openAITools JSON ──
let tools = AISourceTools.openAITools()
check(tools.count == 8, "★ tools 数组 8 项")
let first = tools[0]
check((first["type"] as? String) == "function", "★ 每项 type=function")
let fn = (first["function"] as? [String: Any]) ?? [:]
check((fn["name"] as? String) == "rule_debug" && !((fn["description"] as? String) ?? "").isEmpty, "★ function 带 name + description")
let params = (fn["parameters"] as? [String: Any]) ?? [:]
let props = (params["properties"] as? [String: Any]) ?? [:]
check(props["url"] != nil && props["rule"] != nil, "★ properties 含 url / rule")
check(((params["required"] as? [String]) ?? []) == ["url", "rule"], "★ required = url, rule")
let noParams = (tools[5]["function"] as? [String: Any])?["parameters"] as? [String: Any]
check(noParams?["required"] == nil, "★ 无参工具没有 required")
var okAll = true
for t in tools {
    guard let f = t["function"] as? [String: Any], let n = f["name"] as? String, !n.isEmpty,
          let d = f["description"] as? String, !d.isEmpty else { okAll = false; break }
}
check(okAll, "★ 每个工具都有 name + description")

// ── ③ 提示词追加 ──
let addon = AISourceTools.promptAddon
check(want.allSatisfy { addon.contains($0) }, "★ 提示词提到全部工具")
check(addon.contains("最多 5 轮"), "★ 提示词写明 5 轮上限")
check(addon.contains("最终结论仍然按上面的 JSON 格式输出"), "★ 提示词要求最终仍按 JSON 回")

// ── ④ parseToolCalls ──
let msg: [String: Any] = ["role": "assistant", "tool_calls": [
    ["id": "c1", "type": "function", "function": ["name": "rule_debug", "arguments": "{\"url\":\"https://a.com/s\",\"rule\":\".list a@href\"}"]],
    ["id": "c2", "type": "function", "function": ["name": "js_eval", "arguments": "{\"script\":\"1+1\",\"n\":3,\"flag\":true}"]],
]]
let calls = AISourceTools.parseToolCalls(from: msg)
check(calls.count == 2, "★ 解析 2 个调用")
check(calls[0].id == "c1" && calls[0].name == "rule_debug" && calls[0].arguments["url"] == "https://a.com/s" && calls[0].parseError == nil, "★ 参数 JSON 解出")
check(calls[1].arguments["n"] == "3" && calls[1].arguments["flag"] == "true", "★ 数字 / 布尔字符串化")
let badMsg: [String: Any] = ["tool_calls": [["id": "c9", "function": ["name": "rule_debug", "arguments": "not json"]]]]
let bad = AISourceTools.parseToolCalls(from: badMsg)
check(bad.count == 1 && bad[0].parseError != nil && bad[0].arguments.isEmpty, "★ 参数不是 JSON ⇒ 留 call 带 parseError")
let noName: [String: Any] = ["tool_calls": [["id": "x", "function": ["arguments": "{}"]]]]
check(AISourceTools.parseToolCalls(from: noName).isEmpty, "★ 没 name 的调用丢掉")
var many: [[String: Any]] = []
for i in 0..<9 { many.append(["id": "m" + String(i), "function": ["name": "js_eval", "arguments": "{}"]]) }
check(AISourceTools.parseToolCalls(from: ["tool_calls": many]).count == AISourceTools.maxCallsPerRound, "★ 一轮最多 5 个调用")
check(AISourceTools.parseToolCalls(from: ["content": "直接回话"]).isEmpty, "★ 没有 tool_calls ⇒ 空数组")
let fetchFn: [String: Any] = ["name": "fetch_page", "arguments": ["url": "https://x.com"]]
let objArgs: [String: Any] = ["tool_calls": [["id": "o1", "function": fetchFn]]]
check(AISourceTools.parseToolCalls(from: objArgs).first?.arguments["url"] == "https://x.com", "★ arguments 给对象也吃")

// ── ⑤ digest ──
check(AISourceTools.digest("  ") == "（工具没有返回内容）", "★ 空结果有提示")
let short = "命中 3 条"
check(AISourceTools.digest(short) == short, "★ 短文本原样")
let long = String(repeating: "a", count: 7000)
let dg = AISourceTools.digest(long)
check(dg.hasPrefix(String(repeating: "a", count: AISourceTools.digestLimit)) && dg.contains("截断：原文共 7000 字"), "★ 超长截到 6000 并注明原长度")
let dg2 = AISourceTools.digest("abc", limit: 2)
check(dg2.hasPrefix("ab") && dg2.contains("原文共 3 字"), "★ limit 可调")

// ── ⑥ argsPreview / traceSummary ──
let pv = AISourceTools.argsPreview(calls[0])
check(pv.hasPrefix("规则调试器：") && pv.contains("url=https://a.com/s"), "★ 参数摘要：中文标题 + k=v")
check(pv.count <= 60, "★ 摘要限长（默认 60）")
check(AISourceTools.argsPreview(AIToolCall(id: "i", name: "source_state", arguments: [:], rawArguments: "", parseError: nil)) == "书源体检档案", "★ 无参工具只显示标题")
check(AISourceTools.traceSummary(name: "rule_debug", result: "命中条数：3\n样例：a") == "命中条数：3 样例：a", "★ 结果摘要压成一行")
check(AISourceTools.traceSummary(name: "rule_debug", result: "").contains("没有返回内容"), "★ 空结果摘要也有话")
let tsLong = AISourceTools.traceSummary(name: "x", result: String(repeating: "z", count: 200), maxLength: 20)
check(tsLong.count == 21 && tsLong.hasSuffix("…"), "★ 摘要超长截断")
check(AISourceTools.maxRounds == 5 && AISourceTools.maxCallsPerRound == 5 && AISourceTools.digestLimit == 6000, "★ 常量：5 轮 / 5 个 / 6000 字")

print("")
print("通过 " + String(pass) + " / 失败 " + String(fail))
exit(fail == 0 ? 0 : 1)
