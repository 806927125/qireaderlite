// ⭐⭐⭐⭐⭐⭐⭐ **门禁用：书源变量【每项一键】+ 凭据键让位 + 自动迁移**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
//
// ★ 用户原话：「把轻阅自己的关于登录的设置比如源变量这些全部删掉，把柴阅的都搬过来」
//   ⇒ 这一版做的：书源变量从「一整份 JSON map」改成**柴阅那样「每项一个键」**⭐⭐⭐
//   ⇒ 外加：保守合并对**凭据键让位**（换了令牌能写进盘）⭐⭐⭐
//   ⇒ 外加：老键**自动迁移**（老用户不用重新登录）⭐⭐⭐
//
// ⚠️ 入口文件必须叫 main.swift（swiftc 顶层代码限制）⇒ 门禁会拷成 main.swift
import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { print("  ✓ \(msg)") } else { failures += 1; print("  ✗ \(msg)") }
}

// ── ① 每项一键：改一项**不再整份写回** ⇒ 别的项不会被盖掉 ────────
let url = "unify-test-\(UUID().uuidString)"
SourceVariables.setSourceVarItem("token", "T1", for: url)
SourceVariables.setSourceVarItem("other", "O1", for: url)
check(SourceVariables.varsMap(for: url)["token"] == "T1", "① 写了 token")
check(SourceVariables.varsMap(for: url)["other"] == "O1", "① 写了 other")
SourceVariables.setSourceVarItem("token", "T2", for: url)
check(SourceVariables.varsMap(for: url)["token"] == "T2", "① 改 token 生效")
check(SourceVariables.varsMap(for: url)["other"] == "O1",
      "★ 改 token ⇒ 另一项还在（★ 不再整份写回 ⇒ 并发写不会互相覆盖）")

// ── ② 键序稳定（同样内容 ⇒ 逐字同样的串）────────────────────
let j1 = SourceVariables.varsJSON(["b": "2", "a": "1"])
let j2 = SourceVariables.varsJSON(["a": "1", "b": "2"])
check(j1 == j2, "★ 键序稳定（★ 以前键序不稳 ⇒ 截断时切掉的键随机不同）")

// ── ③ 合并 = 【柴阅语义：站方新值整份写穿】─────────────────────
//   ⚠️ 2026-12-03 用户原话「我要的就是只剩门面」⇒ 删掉了按键级保守合并（本地赢）
//     ⇒ 代价（站方换令牌 / logout 不生效）没有了
//     ⇒ 并发「旧快照盖新值」已由 LoginOpQueue（登录 op 串行）从根上解决
let merged = SourceStateMerge.mergeMapPreservingLocal(local: ["token": "V1-新", "line": "L1"],
                                                       incoming: ["token": "V0-旧", "line": "L2"])
check(merged["token"] == "V0-旧",
      "★ 站方新值赢（柴阅语义：整份写穿 ⇒ 换令牌立刻生效）")
check(merged["line"] == "L2", "★ 站方新值赢（不再按键级保留本地）")
let merged2 = SourceStateMerge.mergeMapPreservingLocal(local: ["oldOnly": "X"], incoming: ["new": "Y"])
check(merged2["oldOnly"] == nil, "★ 本地独有的键不保留（整份写穿）")
check(merged2["new"] == "Y", "★ 站方新值写穿")
check(SourceStateMerge.mergeLoginInfo(local: ["token": "L"], incomingJSON: "") == nil,
      "★ 登录信息整份空 ⇒ 不动本地（★ 别把用户的口令/令牌吃掉）")
let li = SourceStateMerge.mergeLoginInfo(local: ["token": "L", "pwd": "P"],
                                         incomingJSON: "{\"token\":\"N\"}")
check(li?["token"] == "N" && li?["pwd"] == nil,
      "★ 登录信息非空 ⇒ 整份写穿（本地独有的键不保留 ⇒ logout 真正生效）")

// ── ④ 自动迁移：老的一整份 map ⇒ 每项一键 ────────────────────
let legacyUrl = "unify-legacy-\(UUID().uuidString)"
UserDefaults.standard.set(#"{"token":"T","nhUaaToken":"U","other":"O"}"#, forKey: "sourcevars." + legacyUrl)
let migrated = SourceVariables.varsMap(for: legacyUrl)
check(migrated["token"] == "T", "★ 迁移：老键里的 token 还在")
check(migrated["nhUaaToken"] == "U", "★ 迁移：老键里的 nhUaaToken 还在")
check(migrated["other"] == "O", "迁移：其它项也在")
check(UserDefaults.standard.string(forKey: "sourcevars." + legacyUrl) == nil, "★ 迁移：老键已清")

// ── ⑤ clear：项全清 ───────────────────────────────────────
SourceVariables.setSourceVarItem("x", "1", for: url)
SourceVariables.clear(for: url)
check(SourceVariables.varsMap(for: url).isEmpty, "clear ⇒ 项全清")

// ── ⑥ 单项超长 ⇒ 【拒收、原值保留】（★ build349 真机实证过的坑：清空 ⇒ 令牌/口令被清掉）──
let longUrl = "unify-long-\(UUID().uuidString)"
SourceVariables.setSourceVarItem("token", "OK", for: longUrl)
SourceVariables.setSourceVarItem("token", String(repeating: "x", count: 200000), for: longUrl)
check(SourceVariables.varsMap(for: longUrl)["token"] == "OK",
      "★ 单项超长 ⇒ 原值保留（★ 绝不清空 ⇒ 令牌/口令不会被清掉）")

// ── ⑦ ★ 从【老键空间】迁进【柴阅键空间】（用户无感）────────────────
let oldUrl = "unify-old-\(UUID().uuidString)"
UserDefaults.standard.set("OLDTOKEN", forKey: "sourcevars.item." + oldUrl + ".nhUaaToken")
UserDefaults.standard.set("OLD2", forKey: "sourcevars.item." + oldUrl + ".nhMyToken")
let migratedOld = SourceVariables.varsMap(for: oldUrl)
check(migratedOld["nhUaaToken"] == "OLDTOKEN", "★ 老键（build358 形态）⇒ 迁进柴阅键空间后还在")
check(migratedOld["nhMyToken"] == "OLD2", "★ 老键的其它项也都在")
check(UserDefaults.standard.string(forKey: "sourcevars.item." + oldUrl + ".nhUaaToken") == nil,
      "★ 老键已清（幂等 ⇒ 不会重复搬）")
check(UserDefaults.standard.string(forKey: "cache_v_" + oldUrl + "_nhUaaToken") == "OLDTOKEN",
      "★ 新键就是柴阅的键（cache_v_<url>_<name>）")

// ── ⑧ ★ 站方变量 / 登录头也搬进柴阅键空间 ────────────────────────
let slotUrl = "unify-slot-\(UUID().uuidString)"
UserDefaults.standard.set("{\"src\":\"书旗\"}", forKey: "sourcevariable." + slotUrl)
UserDefaults.standard.set("Bearer OLD", forKey: "sourceheader." + slotUrl)
check(SourceVariables.variable(for: slotUrl) == "{\"src\":\"书旗\"}", "★ 站方变量从老键迁进柴阅键空间")
check(SourceVariables.loginHeader(for: slotUrl) == "Bearer OLD", "★ 登录头从老键迁进柴阅键空间")
check(UserDefaults.standard.string(forKey: "cache_sourceVariable_" + slotUrl) != nil, "★ 新键 = 柴阅的 cache_sourceVariable_")
check(UserDefaults.standard.string(forKey: "cache_loginHeader_" + slotUrl) != nil, "★ 新键 = 柴阅的 cache_loginHeader_")
check(UserDefaults.standard.string(forKey: "sourcevariable." + slotUrl) == nil, "★ 站方变量老键已清")
check(UserDefaults.standard.string(forKey: "sourceheader." + slotUrl) == nil, "★ 登录头老键已清")

// ── ⑨ ★ 登录信息：物理键进柴阅键空间 + 门面读写往返一致 ──────────────
//   ⚠️ 沙盒没有 JSC ⇒ 注入的加解密是**透传**（明文）⇒ 这里验的是「键空间 + 迁移 + 往返」⭐⭐⭐
//   ⇒ 真机上物理层是**密文**、门面仍是明文（由 ChaiyueRuntime.bootstrap() 注入）⭐⭐⭐
let liUrl = "unify-li-\(UUID().uuidString)"
UserDefaults.standard.set("{\"token\":\"T\"}", forKey: "sourcelogin." + liUrl)
check(SourceVariables.loginInfoJSON(for: liUrl) == "{\"token\":\"T\"}",
      "★ 登录信息从老键（明文）迁过来后读得到")
check(UserDefaults.standard.string(forKey: "cache_userInfo_" + liUrl) != nil,
      "★ 新键 = 柴阅的 cache_userInfo_")
check(UserDefaults.standard.string(forKey: "sourcelogin." + liUrl) == nil, "★ 老键已清")
SourceVariables.setLoginInfoJSON("{\"token\":\"T2\"}", for: liUrl)
check(SourceVariables.loginInfoJSON(for: liUrl) == "{\"token\":\"T2\"}",
      "★ 门面写→读 往返一致")

print(failures == 0 ? "UNIFY OK" : "UNIFY FAIL")
if failures > 0 { exit(1) }