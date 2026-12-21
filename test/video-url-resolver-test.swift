import Foundation

/// **探针：书源视频地址解析的四种形态**（2026-12-21 · 视频源播放）
///
/// ⚠️ 站方 `ruleContent.content` 给视频地址有四种形态：
///   ① 裸 URL ② URL + `,{…}` 请求头后缀 ③ JSON ④ 正文里混着 HTML
///   ⇒ 解析错 ⇒ 播放页拿不到地址 ⇒ 「视频播不出来」⭐⭐⭐
/// ⇒ 解析器刻意做成**纯 Foundation**（不 import UIKit）⇒ 沙盒 swiftc 能真编真跑 ⭐⭐⭐
var __passes = 0
var __fails = 0

func check(_ cond: Bool, _ msg: String) {
    if cond {
        __passes += 1
        print("  ✅ " + msg)
    } else {
        __fails += 1
        print("  ❌ " + msg)
    }
}

print("── ① 裸 URL ──")
if let p = VideoURLResolver.parse("https://cdn.example.com/a.mp4") {
    check(p.urlString == "https://cdn.example.com/a.mp4", "裸 URL 原样")
    check(p.headers.isEmpty, "裸 URL 没有头")
} else {
    check(false, "裸 URL 解析失败")
}

print("── ② ,{…} 请求头后缀 ──")
if let p = VideoURLResolver.parse("https://cdn.example.com/a.m3u8,{\"Referer\":\"https://x/\"}") {
    check(p.urlString == "https://cdn.example.com/a.m3u8", "后缀被拆掉")
    check(p.headers["Referer"] == "https://x/", "头后缀里的头解析出来")
} else {
    check(false, "带后缀解析失败")
}

print("── ③ JSON ──")
if let p = VideoURLResolver.parse("{\"title\":\"第1集\",\"url\":\"https://cdn.example.com/1.mp4\"}") {
    check(p.urlString == "https://cdn.example.com/1.mp4", "JSON 里的 url 取到")
    check(p.title == "第1集", "JSON 里的 title 取到")
} else {
    check(false, "JSON 解析失败")
}
if let p = VideoURLResolver.parse("{\"data\":{\"video\":\"https://cdn.example.com/2.mp4\"}}") {
    check(p.urlString == "https://cdn.example.com/2.mp4", "JSON data.video 取到")
} else {
    check(false, "JSON data 解析失败")
}

print("── ④ HTML 兜底 ──")
if let p = VideoURLResolver.parse("<video src=\"https://cdn.example.com/3.mp4\"></video>") {
    check(p.urlString.contains("3.mp4"), "扫出 .mp4")
} else {
    check(false, "HTML 兜底失败")
}


print("── ⑥ 站方自定义分隔符（黄果短剧用 😧）──")
if let p = VideoURLResolver.parse("https://cdn.example.com/a.m3u8😧{\"Referer\":\"https://x/\"}") {
    check(p.urlString == "https://cdn.example.com/a.m3u8", "自定义分隔符被拆掉")
    check(p.headers["Referer"] == "https://x/", "站方自定义分隔符的头也解析出来")
} else {
    check(false, "自定义分隔符解析失败")
}

print("── ⑦ 头 JSON 的两种形态 ──")
if let p = VideoURLResolver.parse("https://cdn.example.com/a.mp4,{\"headers\":{\"User-Agent\":\"UA\"}}") {
    check(p.headers["User-Agent"] == "UA", "站方常用的 {\"headers\":{…}} 形态")
} else {
    check(false, "headers 形态解析失败")
}
if let p = VideoURLResolver.parse("https://cdn.example.com/a.mp4,{\"Referer\":\"https://y/\"}") {
    check(p.headers["Referer"] == "https://y/", "平铺形态")
} else {
    check(false, "平铺形态解析失败")
}

print("── ⑧ URL 里本来就带逗号 ⇒ 不能被当分隔符切错 ──")
if let p = VideoURLResolver.parse("https://cdn.example.com/a,b.mp4,{\"Referer\":\"https://z/\"}") {
    check(p.urlString == "https://cdn.example.com/a,b.mp4", "逗号没被当分隔符")
} else {
    check(false, "带逗号 URL 解析失败")
}

print("── ⑨ 该拒绝的 ──")
check(VideoURLResolver.parse("") == nil, "空串 → nil")
check(VideoURLResolver.parse("javascript:alert(1)") == nil, "javascript: → nil")
check(VideoURLResolver.parse("只是文字") == nil, "非 URL → nil")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
