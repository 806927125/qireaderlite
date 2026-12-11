import Foundation

// ⭐⭐⭐⭐⭐ **验证码图片的地址解析**（2026-12-12 · 真机 bug：弹窗把 data URL 当文本显示）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **真机症状**（用户截图）⭐⭐⭐：
//   站方 `java.getVerificationCode(imageUrl)` 给的是 `data:image/png;base64,iVBORw0KGgo…`
//   ⇒ 旧实现 `alert.message = imageURL` ⇒ 用户看到**一长串 base64**，**图片根本没画出来**
//   ⇒ 「这个验证码是啥都不知道」⇒ 登录卡死 ⭐⭐⭐
//
// ⭐⭐⭐ **为什么抽成纯函数**：纯 Foundation ⇒ 沙盒 swiftc 能**真编真跑** ⇒ 门禁真验（不是文本匹配）⭐⭐⭐
//   ⚠️ 抽出来的理由与 `ExploreDiagnostics` 同款：写在 View 里 ⇒ 门禁只能做文本匹配 ⇒ 变异必假绿 ⭐⭐⭐
enum VerificationImage {

    /// ⭐⭐⭐ **data URL 的载荷**（字节）⭐⭐⭐
    ///
    /// - `data:image/png;base64,XXXX` ⇒ 解 base64（**第一个逗号**之后是载荷）
    /// - `data:image/svg+xml,<svg…>`  ⇒ 明文载荷按 UTF-8 取（**整个 data 都是载荷**）
    /// - 不是 `data:` ⇒ 返回 nil（交给调用方按 http(s) 处理）
    ///
    /// - Returns: 载荷字节；格式不对 / 解不出来 ⇒ nil（**绝不返回乱码**）
    static func dataURLPayload(_ raw: String) -> Data? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.lowercased().hasPrefix("data:") else { return nil }
        guard let comma = text.firstIndex(of: ",") else { return nil }
        let head = text[text.startIndex..<comma].lowercased()
        var payload = String(text[text.index(after: comma)...])
        // ⚠️ 有些站方会把载荷 percent-encode（`%2B` `=` 之类）⇒ 先试还原 ⭐⭐⭐
        if let decoded = payload.removingPercentEncoding { payload = decoded }
        if head.contains(";base64") {
            // ⚠️ `.ignoreUnknownCharacters` ⇒ 载荷里夹着换行/空格也能解 ⭐⭐⭐
            return Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
        }
        return payload.data(using: .utf8)
    }

    /// ⭐⭐⭐ **这个地址是不是 data URL**（调用方据此分流 http 异步加载）⭐⭐⭐
    static func isDataURL(_ raw: String) -> Bool {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("data:")
    }
}
