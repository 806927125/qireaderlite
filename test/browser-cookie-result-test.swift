// ⭐⭐⭐⭐⭐ **cookie 结果窗口的真值表**（2026-12-05 用户：「加个 cookie 有没有获取成功的窗口」）⭐⭐⭐⭐⭐
//
// ⚠️ 入口文件必须叫 main.swift（swiftc 顶层代码限制）⇒ 门禁会拷成 main.swift
import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { print("  ✓ \(msg)") } else { failures += 1; print("  ✗ \(msg)") }
}

// ── ① 一条 cookie 都没有 ──────────────────────────────────────
let v0 = CookieVerdict.make(for: [])
check(v0.title.contains("没拿到 cookie"), "① 空 ⇒ 「没拿到 cookie」")
check(v0.detail.count >= 2, "① 空 ⇒ 给出可能的原因（还没登录完 / 用的是 token）")

// ── ② 有登录态 cookie（两种 sessionid 键名都要认）────────────────
let v1 = CookieVerdict.make(for: ["sessionid"])
check(v1.title.contains("已拿到登录态 cookie"), "② sessionid ⇒ 认成登录态")
let v2 = CookieVerdict.make(for: ["sessionid_ss"])
check(v2.title.contains("已拿到登录态 cookie"), "② sessionid_ss ⇒ 也认（★ 站方两种键名都用）")
let v3 = CookieVerdict.make(for: ["qttoken", "_ga"])
check(v3.title.contains("已拿到登录态 cookie") && v3.title.contains("1 条"),
      "② 只数登录态那几条（_ga 不算）")

// ── ③ 有 cookie，但都不像登录态 ───────────────────────────────
let v4 = CookieVerdict.make(for: ["_ga", "Hm_lvt_abc"])
check(v4.title.contains("没有一条像登录态"), "③ 只有统计类 cookie ⇒ 「没有一条像登录态」")
check(v4.detail.contains("· _ga"), "③ 明细里列出拿到的 cookie")

// ── ④ 大小写不敏感 ───────────────────────────────────────────
let v5 = CookieVerdict.make(for: ["SessionID"])
check(v5.title.contains("已拿到登录态 cookie"), "④ 大小写不敏感（SessionID 也认）")

print("")
print(failures == 0 ? "COOKIEVERDICT OK" : "COOKIEVERDICT FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
