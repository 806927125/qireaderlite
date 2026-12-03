// ⭐⭐⭐⭐⭐ **门禁用：阅读形态手动选择的真值表**（2026-12-03）⭐⭐⭐⭐⭐
///
/// 为什么是真跑而不是静态断言：手动选择**盖过**站方判定是这次功能的核心语义
/// ⇒ 六个格子（3 档 × 站方 2 种判定）必须**逐个**对上 ⇒ 改错一格就是错
///
/// ⚠️ 入口文件必须叫 `main.swift`（swiftc 顶层代码限制）⇒ 门禁会把它拷成 main.swift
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

// auto ⇒ 跟站方判定走（默认档 ⇒ 行为与改动前完全一致）
check(ReadModeChoice.auto.effective(detectedIsComic: true), "auto + 站方判漫画 ⇒ 走漫画")
check(!ReadModeChoice.auto.effective(detectedIsComic: false), "auto + 站方判文字 ⇒ 走小说")

// text ⇒ 强制小说（盖过站方）
check(!ReadModeChoice.text.effective(detectedIsComic: true), "text + 站方判漫画 ⇒ 仍走小说")
check(!ReadModeChoice.text.effective(detectedIsComic: false), "text + 站方判文字 ⇒ 走小说")

// comic ⇒ 强制漫画（盖过站方）
check(ReadModeChoice.comic.effective(detectedIsComic: true), "comic + 站方判漫画 ⇒ 走漫画")
check(ReadModeChoice.comic.effective(detectedIsComic: false), "comic + 站方判文字 ⇒ 仍走漫画")

// 三档与文案
check(ReadModeChoice.allCases.count == 3, "恰好三档（自动 / 小说 / 漫画）")
check(ReadModeChoice.auto.label == "自动", "自动档文案")
check(ReadModeChoice.text.label == "小说", "小说档文案")
check(ReadModeChoice.comic.label == "漫画", "漫画档文案")

print(failures == 0 ? "READMODE OK" : "READMODE FAIL")
if failures > 0 { exit(1) }
