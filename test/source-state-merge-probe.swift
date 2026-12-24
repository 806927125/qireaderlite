import Foundation

// ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **行为探针：写穿时的【按键级保守合并】**（2026-12-01）⭐⭐⭐⭐⭐⭐⭐⭐⭐
//
// ⚠️ **为什么是真跑而不是文本匹配**：
//   ⇒ 这段逻辑决定「登录态会不会被并发 op 的旧快照吃掉」⭐⭐⭐
//   ⇒ 文本断言只能证明「代码在那儿」，**证不了它算得对** ⇒ ⇒ 必须真跑 ⭐⭐⭐
//   ⇒ 好在它是**纯逻辑**（不碰 UserDefaults / 引擎）⇒ 沙盒能 swiftc 单独编 + 跑 ⭐⭐⭐
//
// ⚠️ **用户真机现象**：「有些书源登录是有了，但是是概率性的，第二次点进去又变回原样了」⭐⭐⭐

var pass = 0
var fail = 0
func check(_ cond: Bool, _ msg: String) {
    if cond {
        pass += 1
        print("OK \(msg)")
    } else {
        fail += 1
        print("BAD \(msg)")
    }
}

// ── ① ⭐⭐⭐⭐⭐ **柴阅语义：站方新值【整份写穿】**（2026-12-03 · 用户「只剩门面」）⭐⭐⭐⭐⭐
let local: [String: String] = ["token": "V1-旧", "uid": "42"]
let incoming = #"{"token":"V2-新"}"#
if let m = SourceStateMerge.mergeLoginInfo(local: local, incomingJSON: incoming) {
    check(m["token"] == "V2-新", "★ 站方新值整份赢（★ 换了令牌立刻生效）")
    check(m["uid"] == nil, "★ 整份替换 ⇒ 本地独有的键不保留（= 柴阅行为）")
} else {
    check(false, "★ 站方新值整份赢（合并却返回 nil）")
}
// ── ② 站方变量同款 ──
if let m = SourceStateMerge.mergeStationVariable(localJSON: #"{"server":"S1"}"#, incomingJSON: #"{"server":"S2"}"#) {
    check((m["server"] as? String) == "S2", "★ 站方变量：站方新值整份赢")
} else {
    check(false, "★ 站方变量：站方新值整份赢（却返回 nil）")
}
// ── ③ 整份空 ⇒ nil（调用方按柴阅语义清空 ⇒ logout 生效）──
check(SourceStateMerge.mergeLoginInfo(local: local, incomingJSON: "") == nil,
      "★ 整份空 ⇒ 判 nil（调用方清空 ⇒ logout 生效）")

print(fail == 0 ? "OK" : "BAD")
print("通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
