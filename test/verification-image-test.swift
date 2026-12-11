import Foundation

// ⭐⭐⭐⭐⭐ 门禁：**验证码图片地址解析**（2026-12-12 · 真机：弹窗把 data URL 当文本显示）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **真机症状**（用户截图）：站方给的是 `data:image/png;base64,iVBORw0KGgo…`
//   ⇒ 旧实现 `alert.message = imageURL` ⇒ 用户看到**一长串 base64**，**图片根本没画出来**
//   ⇒ 「这个验证码是啥都不知道」⇒ 登录卡死 ⭐⭐⭐
//
// ⭐⭐⭐ **真值自造**（不用手抄截图里的片段——那是截断的、不是合法 base64 ⇒ 会假红）⭐⭐⭐

var pass = 0
var fail = 0
func ok(_ cond: Bool, _ msg: String, _ detail: String = "") {
    if cond { pass += 1; print("  ✓ \(msg)") }
    else { fail += 1; print("  ✗ \(msg)  → \(detail)") }
}

// ── ① base64 的 data URL（真机那种形态）────────────────────────
let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 0x5A, count: 40)
let b64 = pngBytes.base64EncodedString()
let dataURL = "data:image/png;base64,\(b64)"
ok(VerificationImage.isDataURL(dataURL), "① 认得出 data URL")
ok(VerificationImage.dataURLPayload(dataURL) == pngBytes,
   "① base64 data URL ⇒ 载荷与原字节**逐字相同**",
   VerificationImage.dataURLPayload(dataURL)?.prefix(8).map { String(format: "%02x", $0) }.joined() ?? "nil")

// ── ② 载荷里夹换行/空格（站方把 base64 折行）也要能解 ──────────
let messy = "data:image/png;base64,\n  \(b64.prefix(20))\n  \(b64.dropFirst(20))"
ok(VerificationImage.dataURLPayload(messy) == pngBytes, "② 载荷夹换行/空格也能解出同一个图")

// ── ③ percent-encode 过的载荷 ────────────────────────────────
let encoded = "data:image/png;base64,\(b64.replacingOccurrences(of: "+", with: "%2B").replacingOccurrences(of: "/", with: "%2F"))"
ok(VerificationImage.dataURLPayload(encoded) == pngBytes, "③ 载荷被 percent-encode 也能解")

// ── ④ 明文 data URL（svg 那种）───────────────────────────────
let plain = "data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg'/>"
let plainText = String(data: VerificationImage.dataURLPayload(plain) ?? Data(), encoding: .utf8) ?? ""
ok(plainText.contains("<svg"), "④ 明文 data URL ⇒ 取到原文", plainText)

// ── ⑤ 不是 data URL ⇒ nil（交给 http 分支异步拉）───────────────
ok(VerificationImage.dataURLPayload("https://x.com/c.png") == nil, "⑤ http URL ⇒ nil")
ok(!VerificationImage.isDataURL("https://x.com/c.png"), "⑤ isDataURL 判 http 为 false")
ok(VerificationImage.isDataURL("  DATA:image/png;base64,AAAA "), "⑤ isDataURL 容忍大小写与首尾空白")

// ── ⑥ 坏数据 ⇒ nil（**绝不返回乱码**）──────────────────────────
ok(VerificationImage.dataURLPayload("data:image/png;base64,%%%不是base64%%%") == nil,
   "⑥ 坏 base64 ⇒ nil（不返回乱码 ⇒ UI 显示「加载失败」而不是一堆垃圾）")
ok(VerificationImage.dataURLPayload("data:没有逗号") == nil, "⑥ 没有逗号 ⇒ nil")

print("\n\(fail == 0 ? "✅" : "❌") 通过 \(pass) / 失败 \(fail)")
exit(fail == 0 ? 0 : 1)
