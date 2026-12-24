// ⭐⭐⭐⭐⭐ **探索页归因的行为级探针**（2026-11-30）⭐⭐⭐⭐⭐
//
// 跑法（由 test/source-host-token.test.js 编译并执行）：
//   swiftc -swift-version 5 ExploreDiagnostics.swift main.swift -o probe
//
// ⚠️⚠️⚠️ **为什么必须是【行为级】** ⭐⭐⭐⭐⭐
//   先前把 401 的判定写在 `SourceService` 里 ⇒ 门禁只能做**文本匹配**
//   ⇒ 变异「把分支禁掉（if false, …）」时，**文案还在** ⇒ 门禁**不红** ⇒ **假绿**⭐⭐⭐⭐⭐
//   ⇒ 抽到纯逻辑文件后 ⇒ 门禁**真跑** ⇒ 变异必红 ⭐⭐⭐⭐⭐
//
// ⚠️ `ExploreDiagnostics.swift` **只 import Foundation** ⇒ Linux 沙盒可直接编 ⭐⭐⭐
import Foundation

var failures = 0
var checks = 0

func check(_ name: String, _ cond: Bool, _ detail: String = "") {
    checks += 1
    if cond {
        print("OK   \(name)")
    } else {
        failures += 1
        print("BAD  \(name)\(detail.isEmpty ? "" : "  → \(detail)")")
    }
}

// ⭐ 直接用静态方法（取方法引用会丢参数标签 ⇒ 不能那样调）

// ── ① 401 = 要鉴权 ⇒ 必须带【可操作的下一步】──
let r401 = ExploreDiagnostics.reason(statusCode: 401, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?")
check("401 的归因说清在哪儿登录（回书源详情 →「登录」）", r401.contains("登录") && r401.contains("怎么改"), r401)
check("401 的归因带「token」", r401.contains("token"), r401)
check("401 的归因带「该源接口要鉴权」", r401.contains("该源接口要鉴权"), r401)
check("401 的归因提了 token 有效期（3 天）", r401.contains("3 天"), r401)

// ── ② 403 同样要鉴权（站方口径：token 过期 / 账号无权）──
let r403 = ExploreDiagnostics.reason(statusCode: 403, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?")
check("403 的归因也说清去登录 + token", r403.contains("登录") && r403.contains("token") && r403.contains("怎么改"), r403)

// ── ③ 其它 4xx/5xx **不能**误导成「去取 token」──
for code in [404, 429, 500, 502] {
    let r = ExploreDiagnostics.reason(statusCode: code, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?")
    check("HTTP \(code) 不给「取 token」的误导引导", !r.contains("该源接口要鉴权") && !r.contains("token"), r)
}

// ── ④ 拿不到状态码 ⇒ 不给鉴权引导 ──
let rNil = ExploreDiagnostics.reason(statusCode: nil, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?")
check("拿不到状态码时不给鉴权引导", !rNil.contains("该源接口要鉴权") && !rNil.contains("token"), rNil)

// ── ⑤ 其它诊断分支的归因不被破坏 ──
let rEmpty = ExploreDiagnostics.reason(statusCode: 200, verdict: "站方返回空", bytes: "123", stationMsg: "", stationCode: "?", ruleJS: "?")
check("200 + 「站方返回空」⇒ 归因是空内容", rEmpty.contains("站方返回空"), rEmpty)
let rMsg = ExploreDiagnostics.reason(statusCode: 200, verdict: "", bytes: "0", stationMsg: "服务异常", stationCode: "500", ruleJS: "?")
check("站方 JSON 信封报错 ⇒ 归因带 msg", rMsg.contains("服务异常") && rMsg.contains("500"), rMsg)
let rRule = ExploreDiagnostics.reason(statusCode: 200, verdict: "规则未匹配", bytes: "999", stationMsg: "", stationCode: "?", ruleJS: "是")
check("规则未匹配 ⇒ 归因是书源规则过时", rRule.contains("规则过时"), rRule)

// ── ⑥ 开头永远是「书单 0 本」⇒ 用户第一眼就知道症状 ──
check("所有归因都以「书单 0 本」开头", r401.hasPrefix("书单 0 本") && rEmpty.hasPrefix("书单 0 本"), r401)

// ── ⑥之二 ⭐⭐⭐ **token 存了多久 ⇒ 提示要点破「多半过期」**（2026-12-11 真机）⭐⭐⭐
//   症状：面板显示「Token:已就绪」却 403 ⇒ 用户只会反复重试 ⇒ 不知道是过期了
let rOld = ExploreDiagnostics.reason(statusCode: 403, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?", tokenAgeDays: 5)
check("403 + token 存了 5 天 ⇒ 提示说「多半过期了」", rOld.contains("5 天前存") && rOld.contains("多半过期"), rOld)
check("403 + token 存了 5 天 ⇒ 仍要说出「怎么改」", rOld.contains("怎么改") && rOld.contains("重新获取 token"), rOld)
let rFresh = ExploreDiagnostics.reason(statusCode: 403, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?", tokenAgeDays: 1)
check("token 只存了 1 天 ⇒ 不说「过期」（免得制造焦虑）", !rFresh.contains("多半过期"), rFresh)
let rNoAge = ExploreDiagnostics.reason(statusCode: 403, verdict: "", bytes: "0", stationMsg: "", stationCode: "?", ruleJS: "?")
check("不知道 token 年龄 ⇒ 退回老文案（带 3 天有效期说明）", rNoAge.contains("3 天") && !rNoAge.contains("多半过期"), rNoAge)

// ── ⑦ isAuthRequired 的判定边界 ──
check("isAuthRequired(401) = true", ExploreDiagnostics.isAuthRequired(statusCode: 401))
check("isAuthRequired(403) = true", ExploreDiagnostics.isAuthRequired(statusCode: 403))
check("isAuthRequired(500) = false", !ExploreDiagnostics.isAuthRequired(statusCode: 500))
check("isAuthRequired(nil) = false", !ExploreDiagnostics.isAuthRequired(statusCode: nil))

print("SUMMARY checks=\(checks) failures=\(failures)")
exit(failures == 0 ? 0 : 1)
