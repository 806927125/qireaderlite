import Foundation

// ⭐⭐⭐⭐⭐ 行为探针：正则生成器 + 多轮对话存储（2026-12-25）
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// 正则生成器
let sample = "欢迎来到 笔趣阁 www.biquge.com 请记住本站！正文开始。"
let pat = RegexTool.suggestPattern(from: sample, target: "请记住本站！")
check(pat == "请记住本站！", "★ 无空白片段 ⇒ 字面量正则")
let r = RegexTool.preview(sample: sample, pattern: pat ?? "", replacement: "")
check(r.count == 1 && !r.output.contains("请记住本站") && r.output.contains("正文开始"), "★ 替换预览：命中 1 次且删掉")
check(r.error == nil, "★ 合法正则 err=nil")
let rule = RegexTool.buildReplaceRule(pattern: pat ?? "", replacement: "")
check(rule == "##请记住本站！####", "★ Legado 规则格式 ##pat##rep##")
let bad = RegexTool.preview(sample: sample, pattern: "[", replacement: "")
check(bad.error != nil && bad.count == 0, "★ 非法正则报错")
let multi = RegexTool.suggestPattern(from: "abc foo   bar def", target: "foo bar")
check(multi == "foo\\s+bar", "★ 空白 → \\s+（多空格可匹配）")
check(RegexTool.preview(sample: "abc foo   bar def", pattern: multi ?? "", replacement: "X").count == 1, "★ \\s+ 能命中多个空格")
check(RegexTool.escapeLiteral("a.b*c") == "a\\.b\\*c", "★ 元字符转义")
check(RegexTool.suggestPattern(from: sample, target: "   ") == nil, "★ 空片段 ⇒ nil")

// 多轮对话存储
let url = "https://conv.test#1"
AIFixConversationStore.clear(for: url)
check(AIFixConversationStore.turnCount(for: url) == 0, "★ 初始 0 轮")
check(AIFixConversationStore.append(for: url, user: "第一轮诊断", assistant: "第一轮回答") == 1, "★ 追加 1 轮")
let loaded = AIFixConversationStore.load(for: url)
check(loaded.count == 2 && loaded[0]["role"] == "user" && loaded[1]["role"] == "assistant", "★ 读回 user/assistant 顺序正确")
_ = AIFixConversationStore.append(for: url, user: "第二轮诊断", assistant: "第二轮回答")
check(AIFixConversationStore.turnCount(for: url) == 2, "★ 两轮")
for i in 0..<10 { _ = AIFixConversationStore.append(for: url, user: "u\(i)", assistant: "a\(i)") }
check(AIFixConversationStore.load(for: url).count <= AIFixConversationStore.messageLimit, "★ 超上限截断（最多 \(AIFixConversationStore.messageLimit) 条）")
check(AIFixConversationStore.load(for: url).last?["content"] == "a9", "★ 保留最后一条")
AIFixConversationStore.clear(for: url)
check(AIFixConversationStore.turnCount(for: url) == 0, "★ clear 清空")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
