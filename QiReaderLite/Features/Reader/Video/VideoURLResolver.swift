import Foundation

/// **书源视频：章节正文 → 可播地址**（2026-12-21 · 视频源播放）
///
/// 站方 `ruleContent.content` 的形态有五种：
///   ① 裸 URL（`https://…/a.mp4` / `.m3u8`）
///   ② 站方 URL + `,{…}` 请求头后缀（Legado 语法）⇒ 逗号分隔
///   ③ JSON（`{"url":…}` / `{"video":…}` / `{"data":{"url":…}}` …）
///   ④ 兜底：正文里混着 HTML ⇒ 扫出第一个 `.mp4` / `.m3u8` 链接
///   ⑤ **站方自定义分隔符**（黄果短剧用 😧 = U+1F9E7）⇒ 逗号拆不出来 ⭐⭐⭐
///
/// ⚠️ **纯逻辑（只 import Foundation）** ⇒ 沙盒 swiftc 真编真跑（门禁探针）。
enum VideoURLResolver {

    struct Parsed: Equatable {
        /// 可直接播的地址（**不含**分隔符与头）
        let urlString: String
        /// 站方附带的请求头（`,{…}` 或 `😧{…}` 里那份 JSON）
        let headers: [String: String]
        /// JSON 里顺带给的标题（没有就空）
        let title: String
    }

    /// URL 里允许出现的字符（用来判断「站方自定义分隔符」在哪）
    private static let urlChars: Set<Character> = Set(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~:/?#[]@!$&'()*+,;=%")

    /// JSON 里取地址的候选键（站方各写各的）
    private static let urlKeys = ["url", "video", "videoUrl", "video_url",
                                  "playUrl", "play_url", "src", "mp4", "m3u8", "link", "path"]

    /// ⭐⭐⭐ **拆 `url<分隔符>{请求头}`**（分隔符：Legado 逗号 / 站方自定义）⭐⭐⭐
    ///
    /// - Returns: 地址 + 头（没有头就是空表）；拆不出来就 nil
    static func split(_ raw: String) -> (url: String, headers: [String: String])? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // 没有 `{…}` ⇒ 就是裸地址
        guard let brace = text.firstIndex(of: "{"),
              let json = balancedJSON(text, from: brace) else {
            return isPlayable(text) ? (text, [:]) : nil
        }

        let head = String(text[..<brace]).trimmingCharacters(in: .whitespaces)

        // ① Legado 标准：逗号分隔 ⇒ 去掉结尾那个逗号
        var url = head
        if head.hasSuffix(",") {
            url = String(head.dropLast()).trimmingCharacters(in: .whitespaces)
        } else if let sep = head.lastIndex(where: { !urlChars.contains($0) }) {
            // ② 站方自定义分隔符（黄果的 😧）⇒ 砍掉最后一个非 URL 字符 ⭐⭐⭐
            url = String(head[..<sep]).trimmingCharacters(in: .whitespaces)
        }
        guard isPlayable(url) else { return nil }
        return (url, headers(fromJSON: json))
    }

    /// ⭐⭐⭐ **取配对的花括号块**（2026-12-21）⭐⭐⭐
    ///   ⚠️ 站方常用 `{"headers":{…}}` ⇒ **只找第一个 `}` 会把内层那个当结尾** ⇒ JSON 被截断 ⇒ 头全丢 ⭐⭐⭐
    ///   ⇒ 必须**按括号配对**扫到真正闭合的那个 `}` ⭐⭐⭐
    private static func balancedJSON(_ text: String, from start: String.Index) -> String? {
        var depth = 0
        var i = start
        while i < text.endIndex {
            let ch = text[i]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 { return String(text[start...i]) }
            }
            i = text.index(after: i)
        }
        return nil
    }

    /// 头 JSON：既认 `{"headers":{…}}`（站方常用）也认 `{"Referer":"…" }`（平铺）
    private static func headers(fromJSON json: String) -> [String: String] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        if let h = obj["headers"] as? [String: Any] {
            for (k, v) in h { if let s = v as? String { out[k] = s } }
        } else {
            for (k, v) in obj { if let s = v as? String { out[k] = s } }
        }
        return out
    }

    static func parse(_ raw: String) -> Parsed? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // ③ JSON
        if text.hasPrefix("{"),
           let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let title = (obj["title"] as? String) ?? ""
            if let s = pickURL(obj), let p = parse(s) {
                return Parsed(urlString: p.urlString, headers: p.headers, title: title)
            }
            if let inner = obj["data"] as? [String: Any],
               let s = pickURL(inner), let p = parse(s) {
                return Parsed(urlString: p.urlString, headers: p.headers, title: title)
            }
            return nil
        }

        // ①②⑤ 裸地址 / 逗号头 / 站方自定义分隔符
        if let s = split(text) {
            return Parsed(urlString: s.url, headers: s.headers, title: "")
        }

        // ④ 兜底：正文里扫第一个视频链接
        if let s = scanVideoLink(text), let p = split(s) {
            return Parsed(urlString: p.url, headers: p.headers, title: "")
        }
        return nil
    }

    private static func pickURL(_ obj: [String: Any]) -> String? {
        for k in urlKeys {
            if let s = obj[k] as? String,
               !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        }
        return nil
    }

    /// ⭐ build 1076：站方把「提示语」当正文返回（不是 URL / JSON）⇒ 抽出来给 UI 当错误文案
    ///   例（🍅大灰狼短剧）：
    ///     ·「获取内容失败: 获取短视频内容失败」（这次没拿到 —— 重试常能好）
    ///     ·「您今日免登录访问次数已达上限(3次)！继续阅读请登录后刷新页面。」
    ///     ·「当前来源 [svip_极速影视] 为SVIP专享内容，如需观看，请在用户中心打赏解锁！」
    ///   ⇒ 以前 UI 只说「站方给的不是 URL / JSON」⇒ 用户根本不知道要去登录 / 打赏 ⭐⭐⭐
    static func stationMessage(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if t.hasPrefix("{") || t.hasPrefix("[") { return nil }
        let lower = t.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("data:") { return nil }
        if lower.contains(".mp4") || lower.contains(".m3u8") { return nil }
        let one = t.replacingOccurrences(of: "\n", with: " ")
        return String(one.prefix(160))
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
