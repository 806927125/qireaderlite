// ⭐⭐⭐⭐⭐⭐⭐ **门禁用：凭据落源变量通则的真值表 + 真实书源覆盖**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
///
/// 跑法：swiftc 编本文件 + App 的真文件 ⇒ 真跑
/// 用法：`credential-vault-test <sources目录>`
///
/// ⚠️ 入口文件必须叫 `main.swift`（swiftc 顶层代码限制）⇒ 门禁会拷成 main.swift
import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String) {
    if cond {
        print("  ✓ \(msg)")
    } else {
        failures += 1
        print("  ✗ \(msg)")
    }
}

// ── ① 什么名字算「凭据」────────────────────────────────
check(CredentialVault.looksLikeCredentialKey("nhUaaToken"), "token 键算凭据")
check(CredentialVault.looksLikeCredentialKey("nhCyjJwt"), "jwt 键算凭据")
check(CredentialVault.looksLikeCredentialKey("sessionId"), "session 键算凭据")
check(!CredentialVault.looksLikeCredentialKey("nhAuthed"), "★ nhAuthed（已登录标志）**不算**凭据")
check(!CredentialVault.looksLikeCredentialKey("nhMyPlat"), "平台名不算凭据")
check(!CredentialVault.looksLikeCredentialKey("nhMyDid"), "设备 id 不算凭据")

// ── ② 扫 jsLib ⇒ 站方当凭据读的键 ───────────────────────
let jsLib = """
function nhUaaToken() { var t = ""; try { t = String(source.get("nhUaaToken") || ""); } catch (e) {} return t; }
function authed() { return source.get("nhAuthed"); }
function plat() { return source.get("nhMyPlat"); }
function tk() { return source.get('token'); }
function jp() { return source.get("nhCyjJwt"); }
"""
let keys = CredentialVault.credentialKeys(inJsLib: jsLib)
check(keys.contains("nhUaaToken"), "扫到 nhUaaToken")
check(keys.contains("token"), "扫到 token")
check(keys.contains("nhCyjJwt"), "扫到 nhCyjJwt")
check(!keys.contains("nhAuthed"), "★ 不扫 nhAuthed（标志位）")
check(!keys.contains("nhMyPlat"), "不扫 nhMyPlat")

// ── ③ 站方变量里的凭据值（标量 / map）────────────────────
check(CredentialVault.credentials(inStationVariable: "abc123")[""] == "abc123",
      "标量站方变量 ⇒ 通用值")
let mapCreds = CredentialVault.credentials(inStationVariable: #"{"token":"T","src":"书旗","session":"S"}"#)
check(mapCreds["token"] == "T", "map 里的 token 被挑出来")
check(mapCreds["session"] == "S", "map 里的 session 被挑出来")
check(mapCreds["src"] == nil, "★ map 里的普通项（src）**不**被挑（不污染线路表）")

// ── ④ 登录信息里的凭据值 ────────────────────────────────
let li = CredentialVault.credentials(inLoginInfoJSON: #"{"token":"T","uid":"9"}"#)
check(li["token"] == "T", "loginInfo 里的 token 被挑出来")
check(li["uid"] == nil, "loginInfo 里的 uid 不算凭据")

// ── ⑤ 要落进源变量的项 ─────────────────────────────────
let e1 = CredentialVault.vaultEntries(values: ["": "T"], targetKeys: ["nhUaaToken", "token"], existing: [:])
check(e1["nhUaaToken"] == "T" && e1["token"] == "T",
      "★ 通用值 ⇒ 落到站方读的【每一个】凭据键")
let e2 = CredentialVault.vaultEntries(values: ["": "T"], targetKeys: ["nhUaaToken"], existing: ["nhUaaToken": "OLD"])
check(e2.isEmpty, "★ 站方自己写过的值不覆盖（通用值这条）")
let e2b = CredentialVault.vaultEntries(values: ["nhUaaToken": "T"], targetKeys: ["nhUaaToken"], existing: ["nhUaaToken": "OLD"])
check(e2b.isEmpty, "★ 站方自己写过的值不覆盖（有专属键这条）")
let e3 = CredentialVault.vaultEntries(values: ["nhUaaToken": "T"], targetKeys: ["nhUaaToken"], existing: [:])
check(e3["nhUaaToken"] == "T", "有专属键 ⇒ 落同名键")

// ── ⑥ 目标键（扫不到 ⇒ 兜底 token）──────────────────────
check(CredentialVault.targetKeys(inJsLib: nil) == ["token"], "扫不到 ⇒ 兜底 token")
check(CredentialVault.targetKeys(inJsLib: jsLib).contains("nhUaaToken"), "扫得到 ⇒ 用扫到的键")

// ── ⑦ ★ 真实书源：站方读的凭据键，宿主都要能覆盖 ★ ────────
//   ⇒ 这一段直接读仓库里的真实书源 JSON ⇒ 证明**不是只对某一个源生效**
if CommandLine.arguments.count > 1 {
    let dir = CommandLine.arguments[1]
    let fm = FileManager.default
    let files = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
    for f in files.sorted() where f.hasSuffix(".json") {
        guard let data = fm.contents(atPath: dir + "/" + f),
              let obj = try? JSONSerialization.jsonObject(with: data) else { continue }
        let arr = (obj as? [Any]) ?? [obj]
        for s in arr {
            guard let src = s as? [String: Any] else { continue }
            var lib = ""
            if let l = src["jsLib"] as? String { lib = l }
            else if let d = src["jsLib"] as? [String: Any] {
                lib = d.values.compactMap { $0 as? String }.joined(separator: "\n")
            }
            guard !lib.isEmpty else { continue }
            let name = (src["bookSourceName"] as? String) ?? (src["name"] as? String) ?? f
            let hasLogin = !((src["loginUi"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                || !((src["loginUrl"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            let ck = CredentialVault.credentialKeys(inJsLib: lib)
            let tk = CredentialVault.targetKeys(inJsLib: lib)
            let covered = ck.allSatisfy { tk.contains($0) }
            print("SOURCE|\(name)|\(hasLogin)|\(ck.joined(separator: ","))|\(tk.joined(separator: ","))|\(covered)")
        }
    }
}

print(failures == 0 ? "VAULT OK" : "VAULT FAIL")
if failures > 0 { exit(1) }
