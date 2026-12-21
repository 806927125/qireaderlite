import Foundation

/// **书源视频：章节正文 → 可播地址**（2026-12-21 · 视频源播放）
///
/// 站方 `ruleContent.content` 的形态有四种：
///   ① 裸 URL（`https://…/a.mp4` / `.m3u8`）
///   ② 站方 URL + `,{…}` 请求头后缀（Legado 语法）⇒ 交给 `AnalyzeUrl.request` 拆
///   ③ JSON（`{"url":…}` / `{"video":…}` / `{"data":{"url":…}}` …）
///   ④ 兜底：正文里混着 HTML ⇒ 扫出第一个 `.mp4` / `.m3u8` 链接
///
/// ⚠️ **纯逻辑（只 import Foundation）** ⇒ 沙盒 swiftc 真编真跑（门禁探针）。
enum VideoURLResolver {

    struct Parsed: Equatable {
        /// 可直接播的地址（**不含** `,{…}` 后缀）
        let urlString: String
        /// Legado 的请求头后缀原文（含花括号；没有就 nil）
        let headerJSON: String?
        /// JSON 里顺带给的标题（没有就空）
        let title: String
    }

    /// JSON 里取地址的候选键（站方各写各的）
    private static let urlKeys = ["url", "video", "videoUrl", "video_url",
                                  "playUrl", "play_url", "src", "mp4", "m3u8", "link", "path"]

    static func parse(_ raw: String) -> Parsed? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // ③ JSON
        if text.hasPrefix("{"),
           let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let title = (obj["title"] as? String) ?? ""
            if let s = pickURL(obj), let p = parsePlain(s) {
                return Parsed(urlString: p.urlString, headerJSON: p.headerJSON, title: title)
            }
            if let inner = obj["data"] as? [String: Any],
               let s = pickURL(inner), let p = parsePlain(s) {
                return Parsed(urlString: p.urlString, headerJSON: p.headerJSON, title: title)
            }
            return nil
        }

        // ①② 裸 URL / 带后缀
        if let p = parsePlain(text) { return p }

        // ④ 兜底：正文里扫第一个视频链接
        if let s = scanVideoLink(text) { return parsePlain(s) }
        return nil
    }

    /// 一行 `url[,{…}]` → 地址 + 头后缀
    private static func parsePlain(_ line: String) -> Parsed? {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        var urlPart = t
        var header: String? = nil
        if let comma = t.firstIndex(of: ",") {
            let tail = String(t[t.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            if tail.hasPrefix("{") {
                urlPart = String(t[..<comma]).trimmingCharacters(in: .whitespaces)
                header = tail
            }
        }
        guard isPlayable(urlPart) else { return nil }
        return Parsed(urlString: urlPart, headerJSON: header, title: "")
    }

    private static func pickURL(_ obj: [String: Any]) -> String? {
        for k in urlKeys {
            if let s = obj[k] as? String,
               !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        }
        return nil
    }

    private static func isPlayable(_ s: String) -> Bool {
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https" || scheme == "file"
    }

    /// 正文里扫第一个 `.mp4` / `.m3u8` 链接（纯字符串扫，不引正则 ⇒ 沙盒稳）
    private static func scanVideoLink(_ text: String) -> String? {
        let seps: Set<Character> = [" ", "\n", "\t", "\"", "'", "<", ">", "(", ")"]
        for token in text.split(whereSeparator: { seps.contains($0) }) {
            let s = String(token)
            guard s.hasPrefix("http") else { continue }
            let lower = s.lowercased()
            if lower.contains(".mp4") || lower.contains(".m3u8") { return s }
        }
        return nil
    }
}
