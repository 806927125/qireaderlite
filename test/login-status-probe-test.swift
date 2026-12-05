// ⭐⭐⭐⭐⭐ **登录态检测门禁的【真值表】**（2026-12-05）⭐⭐⭐⭐⭐
//
// ⚠️ 入口文件必须叫 main.swift（swiftc 顶层代码限制）⇒ 门禁会拷成 main.swift
//
// 覆盖：
//   ① ToastCollector：站方 toast 的收集（站方只用 java.toast 报登录结果）
//   ② 404 / 405 ⇒ notApplicable（不是「未登录」也不是「服务器异常」）
//   ③ loginHeader 解析（独立验证要带站方 token）
import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { print("  ✓ \(msg)") } else { failures += 1; print("  ✗ \(msg)") }
}

// ── ① ToastCollector：收 / 取 / 清空 / 空白不入 ──────────────────
_ = ToastCollector.drain()
ToastCollector.append("✅️登录成功")
ToastCollector.append("   ")                    // 纯空白 ⇒ 不收
ToastCollector.append("\n会员状态：VIP\n")
let got = ToastCollector.drain()
check(got.count == 2, "① 只收了非空白的 toast（拿到 \(got.count) 条）")
check(got.first == "✅️登录成功", "① 顺序保持（第一条 = 最先弹的）")
check(got.last?.contains("会员状态") == true, "① 站方原文原样保留（会员卡片那种）")
check(ToastCollector.drain().isEmpty, "① drain 之后是空的（只取这一轮）")

// ── ② 404 / 405 ⇒ 这个接口不适用（不是「未登录」也不是「服务器异常」）──
if case .notApplicable = LegadoCompat.classify(code: 404, data: Data("<html>404</html>".utf8)) {
    check(true, "② HTTP 404 ⇒ notApplicable（/user_api 不是这个站的）")
} else {
    check(false, "② HTTP 404 ⇒ notApplicable")
}
if case .notApplicable = LegadoCompat.classify(code: 405, data: Data("".utf8)) {
    check(true, "② HTTP 405 ⇒ notApplicable")
} else {
    check(false, "② HTTP 405 ⇒ notApplicable")
}
// ⚠️ 老行为不许被改坏
if case .loggedIn = LegadoCompat.classify(code: 200, data: Data("{\"id\":123}".utf8)) {
    check(true, "② 200 + 有 id ⇒ 仍是 loggedIn")
} else {
    check(false, "② 200 + 有 id ⇒ 仍是 loggedIn")
}
if case .serverError = LegadoCompat.classify(code: 502, data: Data("<html>".utf8)) {
    check(true, "② 502 ⇒ 仍是 serverError（不是用户的锅）")
} else {
    check(false, "② 502 ⇒ 仍是 serverError")
}

// ── ③ loginHeader 解析（独立验证要带站方 token）─────────────────
let headers = LegadoCompat.parseLoginHeader("Authorization: Bearer abc\nCookie: sessionid=xyz")
check(headers.count == 2, "③ loginHeader 解析出 2 条（拿到 \(headers.count)）")
check(headers.first?.0 == "Authorization" && headers.first?.1 == "Bearer abc", "③ 头名与头值分开")
check(headers.last?.0 == "Cookie" && headers.last?.1 == "sessionid=xyz", "③ Cookie 头也在（合并进独立验证）")

print("")
print(failures == 0 ? "LOGINPROBE OK" : "LOGINPROBE FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
