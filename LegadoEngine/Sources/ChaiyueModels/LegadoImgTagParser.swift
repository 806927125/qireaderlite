import Foundation

// ⭐⭐⭐⭐⭐ **【改造·完整移植 Leaflow 段评系统 · 1/3】LegadoImgTagParser**（2026-12-17 用户：「段评系统你给我完整移植，ui 不变就行」）⭐⭐⭐⭐⭐
//
// 来源：Leaflow `ReadMain/Core/LegadoImgTagParser.swift`（逐字移植其 HTML 实体解码 + `<img>` 状态机扫描 +
//   Legado `UrlOption` 宽松 JSON 解析；去掉 UIKit 依赖，纯 Foundation，ChaiyueModels 可编）。
//
// ⚠️⚠️⚠️ **为什么必须移植**（旧版两处真机病灶的根因）⭐⭐⭐：
//   ① **HTML 实体不解码**：书源（NovelHub/大灰狼 paraForiOS）把段评地址里的 `&` 写成 `&amp;`
//      （`encodedUrl = url.replace(/&/g,'&amp;')`）⇒ 旧版正则抽出来的 onPress 脚本里地址带 `&amp;`
//      ⇒ 浏览器打开 `…&amp;item_id=…` ⇒ 评论页读不到 item_id ⇒ **「能点开但是加载不了」** ⭐⭐⭐
//   ② **正则解析脆**：神评/本章说卡片 `<img src="data:…,{'click':'…'}">` 的地址里含引号/嵌套 JSON，
//      旧版 `[^'"]*` 正则会在 JSON 内的引号处截断 ⇒ 点按脚本/地址残缺 ⇒ **「点了没反应/卡片不显示」** ⭐⭐⭐
//   ⇒ Leaflow 用**逐字符状态机**跟踪引号/反斜杠/嵌套 `{…}` JSON，并对属性做**实体解码** ⇒ 这里照搬 ⭐⭐⭐
public enum LegadoImgTagParser {
    /// 行内图片占位（与 Leaflow paragraphCommentMarker 一致；本项目 InlineImage.inlineMark 用的是 \u{FFFC}，此处仅留常量备查）
    public static let paragraphCommentMarker = "\u{200B}"

    public struct InlineImageOption: Sendable, Equatable {
        public let url: String
        public let style: String?
        public let width: String?
        public let height: String?
        public let click: String?
        public let hasRequestOptions: Bool
    }

    public struct ParsedImgTag: Sendable, Equatable {
        public let rawTag: String
        public let range: NSRange
        public let rawSource: String
        public let url: String
        public let style: String?
        public let width: String?
        public let height: String?
        public let click: String?
        public let alt: String?
        public let hasRequestOptions: Bool

        /// 取图用的地址：带请求选项（headers 等）时用原始地址，否则用剥选项后的 url
        public var effectiveFetchSource: String { hasRequestOptions ? rawSource : url }
    }

    private static let layoutAndActionOptionKeys: Set<String> = ["style", "width", "height", "click"]

    // MARK: - HTML 实体解码（移植 Leaflow decodeHtmlEntities）

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "#39": "'",
    ]

    /// 解码标准命名实体（&amp; &lt; &gt; &quot; &apos; &nbsp;）+ 十进制（&#123;）/十六进制（&#x7B;）数字实体
    public static func decodeHtmlEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var result = String()
        result.reserveCapacity(input.count)
        var i = input.startIndex
        let end = input.endIndex
        while i < end {
            if input[i] == "&",
               let semi = input[i..<end].firstIndex(of: ";"),
               input.distance(from: i, to: semi) <= 12 {
                let entityStart = input.index(after: i)
                let body = String(input[entityStart..<semi])
                if let decoded = decodeSingleEntity(body) {
                    result.append(decoded)
                    i = input.index(after: semi)
                    continue
                }
            }
            result.append(input[i])
            i = input.index(after: i)
        }
        return result
    }

    private static func decodeSingleEntity(_ body: String) -> String? {
        guard !body.isEmpty else { return nil }
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let codePoint: UInt32?
            if digits.hasPrefix("x") || digits.hasPrefix("X") {
                codePoint = UInt32(digits.dropFirst(), radix: 16)
            } else {
                codePoint = UInt32(digits, radix: 10)
            }
            if let cp = codePoint, let scalar = UnicodeScalar(cp) { return String(scalar) }
            return nil
        }
        return namedEntities[body.lowercased()]
    }

    // MARK: - `<img …>` 状态机扫描（移植 Leaflow scanImgTags）

    /// 逐字符扫描所有 `<img …>`：正确跟踪引号、反斜杠转义、嵌套 Legado `UrlOption` JSON，
    /// JSON 值里未转义的引号或 `>` 不会提前截断标签边界
    public static func scanImgTags(in text: String) -> [ParsedImgTag] {
        guard text.localizedCaseInsensitiveContains("<img") else { return [] }
        let scalars = Array(text.unicodeScalars)
        let count = scalars.count
        var utf16Offsets = [Int](repeating: 0, count: count + 1)
        var acc = 0
        for idx in 0..<count {
            utf16Offsets[idx] = acc
            acc += scalars[idx].utf16.count
        }
        utf16Offsets[count] = acc

        var results: [ParsedImgTag] = []
        var i = 0
        while i < count {
            guard scalars[i] == "<", isImgTagStart(scalars, at: i) else {
                i += 1
                continue
            }
            let tagStart = i
            var cursor = i + 4
            var attributes: [(name: String, value: String)] = []
            var tagEnd = -1
            while cursor < count {
                while cursor < count && isAsciiWhitespace(scalars[cursor]) { cursor += 1 }
                guard cursor < count else { break }
                if scalars[cursor] == ">" { tagEnd = cursor + 1; break }
                if scalars[cursor] == "/" {
                    if cursor + 1 < count && scalars[cursor + 1] == ">" { tagEnd = cursor + 2; break }
                    cursor += 1
                    continue
                }
                let nameStart = cursor
                while cursor < count && !isAttrNameTerminator(scalars[cursor]) { cursor += 1 }
                if cursor == nameStart { cursor += 1; continue }
                let attrName = stringFromScalars(scalars, nameStart..<cursor).lowercased()
                while cursor < count && isAsciiWhitespace(scalars[cursor]) { cursor += 1 }
                var attrValue = ""
                if cursor < count && scalars[cursor] == "=" {
                    cursor += 1
                    while cursor < count && isAsciiWhitespace(scalars[cursor]) { cursor += 1 }
                    if cursor < count && (scalars[cursor] == "\"" || scalars[cursor] == "'") {
                        let quote = scalars[cursor]
                        cursor += 1
                        let (val, nextCursor) = readQuotedAttributeValue(scalars, from: cursor, quote: quote)
                        attrValue = val
                        cursor = nextCursor
                    } else {
                        let valStart = cursor
                        while cursor < count && !isAsciiWhitespace(scalars[cursor]) && scalars[cursor] != ">" { cursor += 1 }
                        attrValue = stringFromScalars(scalars, valStart..<cursor)
                    }
                }
                attributes.append((attrName, attrValue))
            }
            if tagEnd < 0 { i = tagStart + 4; continue }
            let rawTag = stringFromScalars(scalars, tagStart..<tagEnd)
            let nsRange = NSRange(location: utf16Offsets[tagStart], length: utf16Offsets[tagEnd] - utf16Offsets[tagStart])
            if let parsed = buildParsedImgTag(rawTag: rawTag, range: nsRange, attributes: attributes) {
                results.append(parsed)
            }
            i = tagEnd
        }
        return results
    }

    private static func isImgTagStart(_ scalars: [UnicodeScalar], at idx: Int) -> Bool {
        guard idx + 4 < scalars.count else { return false }
        let c1 = scalars[idx + 1].value, c2 = scalars[idx + 2].value, c3 = scalars[idx + 3].value
        let isImg = (c1 == 0x69 || c1 == 0x49) && (c2 == 0x6D || c2 == 0x4D) && (c3 == 0x67 || c3 == 0x47)
        guard isImg else { return false }
        let next = scalars[idx + 4]
        return isAsciiWhitespace(next) || next == "/" || next == ">"
    }

    private static func isAsciiWhitespace(_ scalar: UnicodeScalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{000C}"
    }

    private static func isAttrNameTerminator(_ scalar: UnicodeScalar) -> Bool {
        isAsciiWhitespace(scalar) || scalar == "=" || scalar == ">" || scalar == "/"
    }

    private static func stringFromScalars(_ scalars: [UnicodeScalar], _ range: Range<Int>) -> String {
        var view = String.UnicodeScalarView()
        view.reserveCapacity(range.count)
        for idx in range { view.append(scalars[idx]) }
        return String(view)
    }

    /// 读带引号的属性值：跟踪 Legado 内嵌 `,{"…":…}` JSON 选项块，JSON 串里未转义的引号或 `>` 不提前结束属性
    private static func readQuotedAttributeValue(
        _ scalars: [UnicodeScalar], from start: Int, quote: UnicodeScalar
    ) -> (value: String, nextCursor: Int) {
        let count = scalars.count
        var cursor = start
        var inOptionJson = false
        var braceDepth = 0
        var inJsonString = false
        var jsonStringQuote: UnicodeScalar = "\""
        var jsonEscaped = false
        while cursor < count {
            let ch = scalars[cursor]
            if !inOptionJson {
                if ch == "," {
                    var lookahead = cursor + 1
                    while lookahead < count && isAsciiWhitespace(scalars[lookahead]) { lookahead += 1 }
                    if lookahead < count && scalars[lookahead] == "{" {
                        inOptionJson = true
                        braceDepth = 1
                        inJsonString = false
                        jsonEscaped = false
                        cursor = lookahead + 1
                        continue
                    }
                } else if ch == quote {
                    return (stringFromScalars(scalars, start..<cursor), cursor + 1)
                }
                cursor += 1
            } else {
                if inJsonString {
                    if jsonEscaped { jsonEscaped = false }
                    else if ch == "\\" { jsonEscaped = true }
                    else if ch == jsonStringQuote { inJsonString = false }
                } else {
                    if ch == "\"" || ch == "'" { inJsonString = true; jsonStringQuote = ch; jsonEscaped = false }
                    else if ch == "{" { braceDepth += 1 }
                    else if ch == "}" {
                        braceDepth -= 1
                        if braceDepth <= 0 { inOptionJson = false; braceDepth = 0 }
                    }
                }
                cursor += 1
            }
        }
        var fallback = start
        while fallback < count && scalars[fallback] != quote && scalars[fallback] != ">" { fallback += 1 }
        let value = stringFromScalars(scalars, start..<fallback)
        let next = (fallback < count && scalars[fallback] == quote) ? fallback + 1 : fallback
        return (value, next)
    }

    private static func buildParsedImgTag(
        rawTag: String, range: NSRange, attributes: [(name: String, value: String)]
    ) -> ParsedImgTag? {
        func attr(_ names: [String]) -> String? {
            for target in names {
                if let match = attributes.first(where: { $0.name == target && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    return match.value
                }
            }
            return nil
        }
        guard let rawAttrSrc = attr(["src", "data-src", "data-original", "data-url"]) else { return nil }
        let decodedSource = decodeHtmlEntities(rawAttrSrc).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decodedSource.isEmpty else { return nil }
        let option = parseInlineOption(decodedSource)
        let attrOnclick = attr(["onclick", "onpress"]).map { decodeHtmlEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        let effectiveClick = (option.click?.isEmpty == false ? option.click : nil)
            ?? (attrOnclick?.isEmpty == false ? attrOnclick : nil)
        let style = option.style ?? attr(["style"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let width = option.width ?? attr(["width"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let height = option.height ?? attr(["height"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let alt = attr(["alt"]).map { decodeHtmlEntities($0) }
        return ParsedImgTag(
            rawTag: rawTag, range: range, rawSource: decodedSource, url: option.url,
            style: style?.isEmpty == false ? style : nil,
            width: width?.isEmpty == false ? width : nil,
            height: height?.isEmpty == false ? height : nil,
            click: effectiveClick, alt: alt, hasRequestOptions: option.hasRequestOptions
        )
    }

    // MARK: - 纯 Swift UrlOption 解析（移植 Leaflow parseInlineOption）

    /// 解析 `url,{"headers":…,"style":"text","click":"…"}`（零 JNI）
    public static func parseInlineOption(_ rawSource: String) -> InlineImageOption {
        let trimmed = rawSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let split = splitUrlAndOptionJson(trimmed),
              let dict = parseLenientJsonObject(split.optionJson) else {
            return InlineImageOption(url: trimmed, style: nil, width: nil, height: nil, click: nil, hasRequestOptions: false)
        }
        let style = stringValue(dict["style"])
        let width = stringValue(dict["width"])
        let height = stringValue(dict["height"])
        let click = stringValue(dict["click"])
        let hasRequestOptions = dict.keys.contains { key in
            !layoutAndActionOptionKeys.contains(key) && !(dict[key] is NSNull)
        }
        return InlineImageOption(url: split.url, style: style, width: width, height: height, click: click, hasRequestOptions: hasRequestOptions)
    }

    private static func splitUrlAndOptionJson(_ raw: String) -> (url: String, optionJson: String)? {
        let scalars = Array(raw.unicodeScalars)
        let count = scalars.count
        guard count >= 3, scalars.last == "}" else { return nil }
        var depth = 0
        var inString = false
        var stringQuote: UnicodeScalar = "\""
        var idx = count - 1
        var openBraceIdx = -1
        while idx >= 0 {
            let ch = scalars[idx]
            if inString {
                if ch == stringQuote && !isEscaped(scalars, at: idx) { inString = false }
            } else {
                if ch == "\"" || ch == "'" { inString = true; stringQuote = ch }
                else if ch == "}" { depth += 1 }
                else if ch == "{" {
                    depth -= 1
                    if depth == 0 { openBraceIdx = idx; break }
                }
            }
            idx -= 1
        }
        guard openBraceIdx > 0 else { return nil }
        var beforeBrace = openBraceIdx - 1
        while beforeBrace >= 0 && isAsciiWhitespace(scalars[beforeBrace]) { beforeBrace -= 1 }
        guard beforeBrace > 0, scalars[beforeBrace] == "," else { return nil }
        let urlPart = stringFromScalars(scalars, 0..<beforeBrace).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlPart.isEmpty else { return nil }
        let jsonPart = stringFromScalars(scalars, openBraceIdx..<count)
        return (urlPart, jsonPart)
    }

    private static func isEscaped(_ scalars: [UnicodeScalar], at idx: Int) -> Bool {
        var backslashes = 0
        var cursor = idx - 1
        while cursor >= 0 && scalars[cursor] == "\\" { backslashes += 1; cursor -= 1 }
        return (backslashes % 2) == 1
    }

    private static func parseLenientJsonObject(_ raw: String) -> [String: Any]? {
        if let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        let normalized = normalizeSingleQuotedJson(raw)
        if let data = normalized.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return nil
    }

    private static func normalizeSingleQuotedJson(_ input: String) -> String {
        var out = String()
        out.reserveCapacity(input.count + 8)
        let chars = Array(input)
        var i = 0
        var inDouble = false
        var inSingle = false
        var escaped = false
        while i < chars.count {
            let ch = chars[i]
            if inDouble {
                out.append(ch)
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
            } else if inSingle {
                if escaped {
                    out.append(ch == "'" ? "'" : "\\\(ch)")
                    escaped = false
                } else if ch == "\\" { escaped = true }
                else if ch == "'" { out.append("\""); inSingle = false }
                else if ch == "\"" { out.append("\\\"") }
                else { out.append(ch) }
            } else {
                if ch == "\"" { inDouble = true; out.append(ch) }
                else if ch == "'" { inSingle = true; out.append("\"") }
                else { out.append(ch) }
            }
            i += 1
        }
        return out
    }

    private static func stringValue(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let num = value as? NSNumber { return num.stringValue }
        return nil
    }
}