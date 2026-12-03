// ⭐⭐⭐⭐⭐ **门禁用：书源「有没有登录选项」的真值表**（2026-12-03）⭐⭐⭐⭐⭐
///
/// 为什么真跑：这条判据同时决定【发现页的人头图标】和【详情页的「登录」行】
/// ⇒ 两处共用一份 ⇒ 判据改错 ⇒ 两处一起错 ⇒ 必须逐格验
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

// 都没有 ⇒ 没有登录选项
check(!SourceLoginOptions.hasLogin(loginUi: nil, loginUrl: nil), "两个都空 ⇒ 没有登录选项")
check(!SourceLoginOptions.hasLogin(loginUi: "", loginUrl: ""), "两个都空串 ⇒ 没有登录选项")
check(!SourceLoginOptions.hasLogin(loginUi: "   ", loginUrl: "\n"), "只有空白 ⇒ 没有登录选项")

// 只有 loginUi（有些源只有表单没有地址）
check(SourceLoginOptions.hasLogin(loginUi: "[{\"a\":1}]", loginUrl: nil), "只有 loginUi ⇒ 有登录选项")

// 只有 loginUrl
check(SourceLoginOptions.hasLogin(loginUi: nil, loginUrl: "https://x/login"), "只有 loginUrl ⇒ 有登录选项")

// 两个都有
check(SourceLoginOptions.hasLogin(loginUi: "[]", loginUrl: "https://x/login"), "两个都有 ⇒ 有登录选项")

print(failures == 0 ? "LOGINOPT OK" : "LOGINOPT FAIL")
if failures > 0 { exit(1) }
