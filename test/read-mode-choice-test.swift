// ⭐⭐⭐⭐⭐ **门禁用：阅读形态手动选择的真值表**（2026-12-03；2026-12-31 加「视频」档）⭐⭐⭐⭐⭐
///
/// 为什么是真跑而不是静态断言：手动选择**盖过**站方判定是这次功能的核心语义
/// ⇒ 四档（自动 / 小说 / 漫画 / 视频）× 站方判定 3 种（视频 / 漫画 / 文字）必须**逐个**对上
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
check(ReadModeChoice.auto.effective(detectedVideo: true, detectedComic: false) == .video, "auto + 站方判视频 ⇒ 视频")
check(ReadModeChoice.auto.effective(detectedVideo: false, detectedComic: true) == .comic, "auto + 站方判漫画 ⇒ 漫画")
check(ReadModeChoice.auto.effective(detectedVideo: false, detectedComic: false) == .text, "auto + 站方判文字 ⇒ 小说")

// text ⇒ 强制小说（盖过站方）
check(ReadModeChoice.text.effective(detectedVideo: true, detectedComic: true) == .text, "text + 站方判视频/漫画 ⇒ 仍走小说")
check(ReadModeChoice.text.effective(detectedVideo: false, detectedComic: false) == .text, "text + 站方判文字 ⇒ 走小说")

// comic ⇒ 强制漫画（盖过站方）
check(ReadModeChoice.comic.effective(detectedVideo: true, detectedComic: false) == .comic, "comic + 站方判视频 ⇒ 仍走漫画")
check(ReadModeChoice.comic.effective(detectedVideo: false, detectedComic: false) == .comic, "comic + 站方判文字 ⇒ 仍走漫画")

// video ⇒ 强制视频（2026-12-31 用户：「详情页这里加个视频的选项」）
check(ReadModeChoice.video.effective(detectedVideo: false, detectedComic: false) == .video, "video + 站方判文字 ⇒ 走视频")
check(ReadModeChoice.video.effective(detectedVideo: false, detectedComic: true) == .video, "video + 站方判漫画 ⇒ 仍走视频")

// audio ⇒ 强制听书（build 1089 用户：「类型这里的听书呢」）
check(ReadModeChoice.auto.effective(detectedVideo: false, detectedComic: false, detectedAudio: true) == .audio, "auto + 站方判音频 ⇒ 听书")
check(ReadModeChoice.audio.effective(detectedVideo: false, detectedComic: false) == .audio, "audio + 站方判文字 ⇒ 走听书")
check(ReadModeChoice.audio.effective(detectedVideo: true, detectedComic: true) == .audio, "audio + 站方判视频/漫画 ⇒ 仍走听书")
check(ReadModeChoice.text.effective(detectedVideo: false, detectedComic: false, detectedAudio: true) == .text, "text + 站方判音频 ⇒ 仍走小说")
check(ReadModeChoice.comic.effective(detectedVideo: false, detectedComic: false, detectedAudio: true) == .comic, "comic + 站方判音频 ⇒ 仍走漫画")

// 五档与文案
check(ReadModeChoice.allCases.count == 5, "恰好五档（自动 / 小说 / 漫画 / 视频 / 听书）")
check(ReadModeChoice.auto.label == "自动", "自动档文案")
check(ReadModeChoice.text.label == "小说", "小说档文案")
check(ReadModeChoice.comic.label == "漫画", "漫画档文案")
check(ReadModeChoice.video.label == "视频", "视频档文案")
check(ReadModeChoice.audio.label == "听书", "听书档文案")

print(failures == 0 ? "READMODE OK" : "READMODE FAIL")
if failures > 0 { exit(1) }
