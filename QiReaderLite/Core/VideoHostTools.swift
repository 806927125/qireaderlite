import Foundation

// ⭐⭐⭐ 影视模块的宿主小工具（纯 Foundation，Linux 沙盒可编可测）⭐⭐⭐
//
// 这三件是「JS 模块宿主协议」里**能在 Linux 跑的那一半**：
//   ① preserveIntegers  —— 大整数转字符串（JSON.parse 之前挡精度丢失）
//   ② parseUrl / resolveUrl —— 模块自己拼地址时调 host.parseUrl / host.resolveUrl
//   ③ htmlTree          —— host.parseHtml：HTML ⇒ {tag, attrs, children, text} 树（jsoup 同款形状）
//
// ⚠️ 形状必须跟模块里读的字段一致（照 hongguo-android-cast 的 SourceRuntimeSupport.java 抄）：
//    · 元素节点：{ tag: "div", attrs: { class: "x" }, children: [...] }
//    · 文本节点：{ text: "…" }
//    · attrs 为空 ⇒ **不写** attrs；children 为空 ⇒ **不写** children（模块用 node.attrs && 判空）
//    · 根节点 = document（没有 tag，只有 children）

// MARK: - ① preserveIntegers

enum VideoHostText {
    /// 把 JSON 文本里「超出 JS 安全整数」的整数加引号（照 Java 的 preserveIntegers 原样搬）
    ///
    /// ⚠️ 为什么要它：模块拿到的接口返回里常有 64 位 id（如 "vod_id":1234567890123456789）
    ///   ⇒ JSON.parse 会**静默改值** ⇒ 拿 id 去请求就是「影片不存在」⭐
    static func preserveIntegers(_ json: String) -> String {
        let chars = Array(json)
        let len = chars.count
        if len > 8 * 1024 * 1024 { return json }
        var out = String()
        out.reserveCapacity(len + 64)
        var i = 0
        while i < len {
            let c = chars[i]
            if c == "\"" {
                let start = i
                i += 1
                while i < len {
                    let ch = chars[i]
                    i += 1
                    if ch == "\\" && i < len { i += 1 }
                    else if ch == "\"" { break }
                }
                out.append(contentsOf: chars[start..<i])
                continue
            }
            let isDigit = c >= "0" && c <= "9"
            let startsNumber = isDigit || (c == "-" && i + 1 < len && chars[i + 1] >= "0" && chars[i + 1] <= "9")
            if startsNumber {
                let precededByIdent = i > 0 && isIdentChar(chars[i - 1])
                let start = i
                if c == "-" { i += 1 }
                while i < len && chars[i] >= "0" && chars[i] <= "9" { i += 1 }
                var hasFloat = false
                if i < len && chars[i] == "." && i + 1 < len && chars[i + 1] >= "0" && chars[i + 1] <= "9" {
                    hasFloat = true
                    i += 1
                    while i < len && chars[i] >= "0" && chars[i] <= "9" { i += 1 }
                }
                if i < len && (chars[i] == "e" || chars[i] == "E") {
                    var exp = i + 1
                    if exp < len && (chars[exp] == "+" || chars[exp] == "-") { exp += 1 }
                    if exp < len && chars[exp] >= "0" && chars[exp] <= "9" {
                        hasFloat = true
                        i = exp + 1
                        while i < len && chars[i] >= "0" && chars[i] <= "9" { i += 1 }
                    }
                }
                let tokenLen = i - start
                if !precededByIdent && !hasFloat && tokenLen >= 16 {
                    let num = String(chars[start..<i])
                    if tokenLen > 17 || abs((Double(num) ?? 0)) > 9007199254740991 {
                        out.append("\"")
                        out.append(num)
                        out.append("\"")
                        continue
                    }
                }
                out.append(contentsOf: chars[start..<i])
                continue
            }
            out.append(c)
            i += 1
        }
        return out
    }

    private static func isIdentChar(_ c: Character) -> Bool {
        (c >= "0" && c <= "9") || (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || c == "_" || c == "$"
    }
}

// MARK: - ② 地址解析

enum VideoURLTools {
    /// 同 Java 的 parseUrl：{scheme, hostname, host, port, path, query, fragment, userInfo, href}
    static func parse(_ raw: String) -> [String: Any] {
        var out: [String: Any] = [
            "scheme": "", "hostname": "", "host": "", "port": "",
            "path": "/", "query": "", "fragment": "", "userInfo": false, "href": raw,
        ]
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed) else { return out }
        let scheme = (comps.scheme ?? "").lowercased()
        let hostname = (comps.host ?? "").lowercased()
        let port = comps.port.map { String($0) } ?? ""
        out["scheme"] = scheme
        out["hostname"] = hostname
        out["host"] = hostname + (port.isEmpty ? "" : ":" + port)
        out["port"] = port
        let path = comps.percentEncodedPath
        out["path"] = path.isEmpty ? "/" : path
        out["query"] = comps.percentEncodedQuery ?? ""
        out["fragment"] = comps.percentEncodedFragment ?? ""
        out["userInfo"] = comps.user != nil
        return out
    }

    /// 同 Java 的 resolve(base, raw)：?x / #x 走「掐掉原 query/fragment 再拼」；其余走标准 resolve
    static func resolve(_ base: String, _ ref: String) -> String {
        let raw = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return base }
        if raw.hasPrefix("?") || raw.hasPrefix("#") {
            var original = base
            if let hash = original.firstIndex(of: "#") { original = String(original[..<hash]) }
            if raw.hasPrefix("?"), let q = original.firstIndex(of: "?") { original = String(original[..<q]) }
            return original + raw
        }
        if let abs = URL(string: raw), abs.scheme != nil, abs.host != nil { return raw }
        guard let baseURL = URL(string: base), let resolved = URL(string: raw, relativeTo: baseURL) else {
            return raw
        }
        return resolved.absoluteString
    }

    /// origin：https://host[:port]（去掉路径/查询）
    static func origin(_ raw: String) -> String {
        guard let comps = URLComponents(string: raw) else { return "" }
        let scheme = (comps.scheme ?? "https").lowercased()
        let host = (comps.host ?? "").lowercased()
        guard !host.isEmpty else { return "" }
        if let port = comps.port, port != 443 { return scheme + "://" + host + ":" + String(port) }
        return scheme + "://" + host
    }

    static func isPlayable(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        return lower.contains(".m3u8") || lower.contains(".mp4")
    }
}

// MARK: - ③ 媒体载荷（finishMedia / prepareWebMedia）

enum VideoMediaPayload {
    /// 同 Java 的 prepareMedia：只留播放器要用的字段 + 定 format（hls/mp4）
    static func normalize(_ input: [String: Any]) -> [String: Any] {
        let url = VideoJSON.string(input["url"]).trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [String: Any] = [:]
        for key in ["referer", "userAgent", "credentials", "variants", "playlist",
                    "durationMs", "quality", "width", "height", "mediaAuth", "hlsKey"] {
            if let value = input[key] { out[key] = value }
        }
        out["url"] = url
        var format = VideoJSON.string(input["format"]).lowercased()
        if format != "hls" && format != "mp4" {
            let path = URLComponents(string: url)?.path.lowercased() ?? url.lowercased()
            format = path.contains(".m3u8") ? "hls" : "mp4"
        }
        out["format"] = format
        return out
    }
}
