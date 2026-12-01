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

// ── ① ⭐⭐⭐⭐⭐ **并发旧快照吃不掉新登录态**（★ 用户报告的现象）⭐⭐⭐⭐⭐
let local: [String: String] = ["token": "V1-新", "uid": "42"]
let oldSnapshot = #"{"token":"V0-旧"}"#
if let m = SourceStateMerge.mergeLoginInfo(local: local, incomingJSON: oldSnapshot) {
    check(m["token"] == "V1-新", "★ 并发的旧快照吃不掉新登录态（token 仍是新值）")
    check(m["uid"] == "42", "★ 本地独有的键保留")
} else {
    check(false, "★ 并发的旧快照吃不掉新登录态（合并却返回 nil）")
}

// ── ② ⭐⭐⭐⭐⭐ **引擎那份整份空 ⇒ 【不动本地】**（2026-12-01 真机实证后改判）⭐⭐⭐⭐⭐
//   ⇒ 用户报：「UAA 的口令获取，App 一重启登录口令就没了」⭐⭐⭐
//   ⇒ 「整份空」分不清是【站方 logout】还是【引擎这次没读到】⇒ ⇒ 保守：不动本地 ⭐⭐⭐
//   ⇒ 站方**单键置空**（非空 map 里某键为空）仍会被采纳 ⇒ 那才是真 logout 的形状 ⭐⭐⭐
check(SourceStateMerge.mergeLoginInfo(local: local, incomingJSON: "") == nil,
      "★ 引擎那份整份空 ⇒ 判「不动本地」（★ 别把口令/令牌吃掉）")
check(SourceStateMerge.mergeLoginInfo(local: local, incomingJSON: "{}") == nil,
      "★ 引擎那份是 {} ⇒ 同样判「不动本地」")
// ⚠️⚠️⚠️ **单键置空也【保留本地】**（取舍写在这里，别再改反）⭐⭐⭐
//   ⇒ 「引擎那份某键是空」有两种可能：站方主动清（logout）**或** 并发旧快照里那格本来就空 ⭐⭐⭐
//   ⇒ **分不清** ⇒ ⇒ 既然用户报的是「口令/令牌被吃掉」⇒ ⇒ **一律保留本地**（宁可留旧的）⭐⭐⭐
//   ⇒ 代价：站方 logout（单键置空）不生效 ⇒ 彻底解决靠【引擎侧按键级增量】⭐⭐⭐
if let m = SourceStateMerge.mergeLoginInfo(local: ["token": "V1"], incomingJSON: #"{"token":""}"#) {
    check(m["token"] == "V1", "★ 单键置空 ⇒ 也保留本地（★ 宁可留旧的，也别吃掉用户刚写的）")
} else {
    check(false, "★ 单键置空 ⇒ 保留本地（合并却返回 nil）")
}

// ── ③ 站方**新增**的键要采纳 ──
if let m = SourceStateMerge.mergeLoginInfo(local: ["a": "1"], incomingJSON: #"{"a":"1","b":"2"}"#) {
    check(m["b"] == "2", "★ 站方新增的键被采纳")
    check(m["a"] == "1", "★ 同值的键原样")
} else {
    check(false, "★ 站方新增的键被采纳（合并却返回 nil）")
}

// ── ④ 同值不动 ──
if let m = SourceStateMerge.mergeLoginInfo(local: ["a": "1"], incomingJSON: #"{"a":"1"}"#) {
    check(m == ["a": "1"], "★ 同值不动")
} else {
    check(false, "★ 同值不动（合并却返回 nil）")
}

// ── ⑤ ⭐⭐⭐ 站方变量（map 形态）同款规则 ──
if let m = SourceStateMerge.mergeStationVariable(localJSON: #"{"server":"S1-新","nhAuthed":"1"}"#,
                                                 incomingJSON: #"{"server":"S0-旧"}"#) {
    check(m["server"] == "S1-新", "★ 站方变量：旧快照吃不掉新值")
    check(m["nhAuthed"] == "1", "★ 站方变量：本地独有的键保留")
} else {
    check(false, "★ 站方变量：旧快照吃不掉新值（合并却返回 nil）")
}

// ── ⑥ 凭据形态（非 JSON）⇒ 没法按键合 ⇒ 交回整份处理 ──
check(SourceStateMerge.mergeStationVariable(localJSON: "TOKEN-旧", incomingJSON: "TOKEN-新") == nil,
      "★ 凭据形态 ⇒ 交回整份处理（不硬合）")
check(SourceStateMerge.mergeStationVariable(localJSON: "", incomingJSON: #"{"a":"1"}"#) == nil,
      "★ 本地还是空 ⇒ 交回整份处理")

// ── ⑦ 解析规则 ──
check(SourceStateMerge.decodeStringMap("not json") == [:], "非 JSON ⇒ 空 map")
check(SourceStateMerge.decodeStringMap("") == [:], "空串 ⇒ 空 map")
check(SourceStateMerge.decodeStringMap(#"{"a":"b"}"#) == ["a": "b"], "JSON 对象 ⇒ map")
check(SourceStateMerge.decodeStringMap(#"{"a":null}"#) == ["a": ""], "null ⇒ 空串（站方主动清空的形状）")

// ── ⑧ ⭐⭐⭐⭐⭐ **超长拒收 ⇒ 原值保留（★ 绝不清空！）**（2026-12-01 真机实证）⭐⭐⭐⭐⭐
//   ⇒ 用户报：「UAA 的口令获取，**app 一重启登录口令就没了**」⭐⭐⭐
//   ⇒ 根因之一：超长时 `setVars` 以前直接 `set("", …)` ⇒ **整份清空** ⇒ 令牌/口令全没 ⭐⭐⭐
//   ⇒ 而站方「📦 一键诊断包」会写出超长 JSON ⇒ 一次就清光 ⭐⭐⭐
check(!SourceStateMerge.varsWriteAcceptable(incoming: String(repeating: "x", count: 100), limit: 50),
      "★ 超长 ⇒ 不接受这次写入（★ 于是原值保留 ⇒ 不会被清空）")
check(SourceStateMerge.varsWriteAcceptable(incoming: "abc", limit: 50),
      "★ 不超长 ⇒ 接受")

// ── ⑨ ⭐⭐⭐ **单项合并：其它项一律保留** ⭐⭐⭐ ──
let m2 = SourceStateMerge.mergeVarItem(map: ["nhUaaToken": "T1", "aid": "1"], name: "nhUaaToken", value: "T2")
check(m2["nhUaaToken"] == "T2", "★ 写单项 ⇒ 覆盖该项")
check(m2["aid"] == "1", "★ 写单项 ⇒ 其它项保留（★ 别把令牌/口令/账号一起弄没）")
let m3 = SourceStateMerge.mergeVarItem(map: ["nhUaaToken": "T1"], name: "nhUaaToken", value: "")
check(m3["nhUaaToken"] == nil, "★ 空值 ⇒ 删除该项")


// ── ⑩ ⭐⭐⭐⭐⭐⭐ **变量合并：超长时【先砍默认表】，用户变量一个都不丢**（2026-12-01 真机实证）⭐⭐⭐⭐⭐⭐
//   ⇒ 用户真机：「UAA 的口令获取，**app 一重启登录口令就没了**」「**还是一样，重启 app 还是会掉令牌**」⭐⭐⭐
//   ⇒ 旧实现：「用户变量 + 默认表」合并后 **按【字符串】截断前 8K** ⇒ **JSON 键顺序不稳定**
//     ⇒ ⇒ 每次重建 JSON 切掉的键不同 ⇒ ⇒ 令牌**时有时无** ⇒ ⇒ 「概率性」的真正来源 ⭐⭐⭐⭐⭐
let userJSON = #"{"nhUaaToken":"TOKEN123","aid":"42"}"#
var bigDefaults: [String: Any] = [:]
for i in 0..<200 { bigDefaults["d\(i)"] = String(repeating: "x", count: 100) }
let out1 = SourceStateMerge.mergeVarsPreservingUser(userJSON: userJSON, defaults: bigDefaults, limit: 8000)
check(out1.contains("TOKEN123"), "★ 用户变量里的令牌**没被截掉**（★ 旧实现按字符串截断 ⇒ 概率性丢）")
check(out1.contains("\"aid\""), "★ 用户变量的其它项也保住了")
check(!out1.contains("\"d0\"") || out1.count <= 8000, "★ 超长时砍的是【默认表】（★ 它可再生 ⇒ 零损失）")
let out2 = SourceStateMerge.mergeVarsPreservingUser(userJSON: userJSON, defaults: ["d1": "y"], limit: 8000)
check(out2.contains("TOKEN123") && out2.contains("\"d1\""), "★ 不超长时默认表与用户变量都在")
// ⭐⭐⭐ 同样的内容 ⇒ 同样的串（★ 键序稳定 ⇒ 不再「这次有、下次没」）⭐⭐⭐
let out3 = SourceStateMerge.mergeVarsPreservingUser(userJSON: userJSON, defaults: ["b": "2", "a": "1"], limit: 8000)
let out4 = SourceStateMerge.mergeVarsPreservingUser(userJSON: userJSON, defaults: ["a": "1", "b": "2"], limit: 8000)
check(out3 == out4, "★ 同样的内容 ⇒ 同样的串（★ 键序稳定 ⇒ 不再随机切键）")

print("通过 \(pass) / 失败 \(fail)")
exit(fail == 0 ? 0 : 1)
