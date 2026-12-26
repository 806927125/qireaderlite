import Foundation
#if canImport(JavaScriptCore) && !os(Linux)
import JavaScriptCore
#endif

// =============================================================================
// ⭐⭐⭐ **书源静态检测（不联网就能发现的问题）**
//   （2026-12-25 用户：「书源检测你不应该也要把 jsLib 里也要算进去吗」+「学学 Yuedu-reader 的书源检测」）
//
//  对照 Yuedu / Legado 的「書源校驗」：除了跑 5 段链路，还要能先**静态**揪出：
//    · 必填规则缺失（搜索 / 发现 / 详情 / 目录 / 正文 哪条没写 ⇒ 「規則缺失 / 目錄地址為空」）
//    · **jsLib 语法错误**（整段代码 / JSON 对象形态里内联的代码都做 JS 语法解析）
//    · 规则里的 `@js:` / `<js>` 脚本、header / loginUrl 里的 JS 语法错误
//  ⇒ 检测结果在测书源页「静态检测」卡片显示，也进 AI 修源的输入（免得 AI 瞎猜）
//
//  ⚠️ 语法检查用 JavaScriptCore **只 parse 不执行**（包一层 `(function(){ … })`）⇒ 不联网、不跑站方代码
//  ⚠️ Linux 沙盒没有 JavaScriptCore ⇒ 语法检查跳过（只做规则缺失检查）
// =============================================================================

struct SourceStaticIssue: Equatable {
    /// 位置（如 jsLib / ruleToc.chapterList / loginUrl）
    let whereKey: String
    let message: String
    /// 是不是 JS 语法错误
    let isSyntax: Bool
}

enum SourceStaticCheck {
    /// 静态体检：返回发现的问题（空数组 = 没问题）
    static func check(_ source: BookSource) -> [SourceStaticIssue] {
        var issues: [SourceStaticIssue] = []

        // ── 1. 规则缺失（Legado 口径：哪一段没写就点哪一段）──
        func ruleMissing(_ whereKey: String, _ value: RuleValue, _ msg: String) {
            if value.isEmpty { issues.append(SourceStaticIssue(whereKey: whereKey, message: msg, isSyntax: false)) }
        }
        let hasSearchUrl = !(source.searchUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !hasSearchUrl {
            issues.append(SourceStaticIssue(whereKey: "searchUrl", message: "没写 searchUrl（搜索会跳过）", isSyntax: false))
        } else {
            ruleMissing("ruleSearch.bookList", source.ruleSearch.bookList, "ruleSearch.bookList 为空（搜索搜不到书）")
        }
        let hasExploreUrl = !(source.exploreUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasExploreUrl {
            ruleMissing("ruleExplore.bookList", source.ruleExplore.bookList, "ruleExplore.bookList 为空（发现页拿不到书）")
        }
        ruleMissing("ruleBookInfo.name", source.ruleBookInfo.name, "ruleBookInfo.name 为空（详情页没书名）")
        ruleMissing("ruleToc.chapterList", source.ruleToc.chapterList, "ruleToc.chapterList 为空（目录 0 章）")
        ruleMissing("ruleToc.chapterUrl", source.ruleToc.chapterUrl, "ruleToc.chapterUrl 为空（目录 0 章）")
        ruleMissing("ruleContent.content", source.ruleContent.content, "ruleContent.content 为空（正文为空）")

        // ── 2. jsLib 语法（用户：「jsLib 里也要算进去」）──
        if let jsLib = source.jsLib, !jsLib.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = jsLib.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
               let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                // JSON 对象形态：{"名称": "url 或 代码"}（URL 外部库运行时会下载 ⇒ 静态不查语法）
                for key in map.keys.sorted() {
                    guard let v = map[key] as? String else { continue }
                    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                    if t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://") { continue }
                    if let err = syntaxError(t) {
                        issues.append(SourceStaticIssue(whereKey: "jsLib[\(key)]", message: "jsLib 语法错误：\(err)", isSyntax: true))
                    }
                }
            } else if let err = syntaxError(trimmed) {
                issues.append(SourceStaticIssue(whereKey: "jsLib", message: "jsLib 语法错误：\(err)", isSyntax: true))
            }
        }

        // ── 3. 脚本型字段的 JS 语法（@js: / <js>）──
        let scriptFields: [(String, String?)] = [
            ("header", source.header),
            ("loginUrl", source.loginUrl),
            ("searchUrl", source.searchUrl),
            ("exploreUrl", source.exploreUrl),
            ("ruleSearch.bookList", source.ruleSearch.bookList.raw),
            ("ruleExplore.bookList", source.ruleExplore.bookList.raw),
            ("ruleBookInfo.name", source.ruleBookInfo.name.raw),
            ("ruleToc.chapterList", source.ruleToc.chapterList.raw),
            ("ruleToc.chapterUrl", source.ruleToc.chapterUrl.raw),
            ("ruleContent.content", source.ruleContent.content.raw),
            ("ruleContent.nextContentUrl", source.ruleContent.nextContentUrl.raw),
        ]
        for (whereKey, rule) in scriptFields {
            guard let rule, let js = jsCode(in: rule) else { continue }
            if let err = syntaxError(js) {
                issues.append(SourceStaticIssue(whereKey: whereKey, message: "JS 语法错误：\(err)", isSyntax: true))
            }
        }

        // ── 4. 语义体检（Lint 2.0 · 2026-12-26「全做」P0 第 3 件）──
        //   · {{ }} 模板没闭合 / @js: 空脚本 / ## 替换正则不合法 / 规则里 @ 空段 / header 不是合法 JSON
        let lintFields: [(String, String)] = [
            ("searchUrl", source.searchUrl ?? ""),
            ("exploreUrl", source.exploreUrl ?? ""),
            ("ruleSearch.bookList", source.ruleSearch.bookList.raw ?? ""),
            ("ruleSearch.name", source.ruleSearch.name.raw ?? ""),
            ("ruleSearch.bookUrl", source.ruleSearch.bookUrl.raw ?? ""),
            ("ruleExplore.bookList", source.ruleExplore.bookList.raw ?? ""),
            ("ruleBookInfo.name", source.ruleBookInfo.name.raw ?? ""),
            ("ruleBookInfo.tocUrl", source.ruleBookInfo.tocUrl.raw ?? ""),
            ("ruleToc.chapterList", source.ruleToc.chapterList.raw ?? ""),
            ("ruleToc.chapterName", source.ruleToc.chapterName.raw ?? ""),
            ("ruleToc.chapterUrl", source.ruleToc.chapterUrl.raw ?? ""),
            ("ruleContent.content", source.ruleContent.content.raw ?? ""),
            ("ruleContent.nextContentUrl", source.ruleContent.nextContentUrl.raw ?? ""),
        ]
        for (key, raw) in lintFields where !raw.isEmpty {
            issues.append(contentsOf: lint(key, rule: raw))
        }
        if let h = source.header, !h.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           h.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
            let d = Data(h.utf8)
            if (try? JSONSerialization.jsonObject(with: d)) == nil {
                issues.append(SourceStaticIssue(whereKey: "header", message: "header 不是合法 JSON", isSyntax: false))
            }
        }
        return issues
    }

    /// 语义体检（Lint 2.0）：返回发现的问题（空 = 没问题）
    static func lint(_ whereKey: String, rule: String) -> [SourceStaticIssue] {
        var out: [SourceStaticIssue] = []
        let t = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return out }
        // ① {{ }} 模板没闭合
        let open = t.components(separatedBy: "{{").count - 1
        let close = t.components(separatedBy: "}}").count - 1
        if open != close {
            out.append(SourceStaticIssue(whereKey: whereKey, message: "{{ }} 模板没闭合（{{ \(open) 个 / }} \(close) 个）", isSyntax: false))
        }
        // ② @js: 空脚本
        if t.hasPrefix("@js:") || t.hasPrefix("<js>") {
            let code = (jsCode(in: t) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if code.isEmpty {
                out.append(SourceStaticIssue(whereKey: whereKey, message: "@js: 脚本是空的", isSyntax: false))
            }
            return out
        }
        // ③ ## 替换正则（Legado：rule##regex##replacement##）
        if t.contains("##") {
            if let r = replaceRegex(in: t) {
                if (try? NSRegularExpression(pattern: r.pattern, options: [])) == nil {
                    out.append(SourceStaticIssue(whereKey: whereKey, message: "## 替换正则不合法：\(r.pattern.prefix(60))", isSyntax: false))
                }
            } else {
                out.append(SourceStaticIssue(whereKey: whereKey, message: "## 替换语法不完整（要写成 规则##正则##替换##）", isSyntax: false))
            }
            return out
        }
        // ④ 规则里 @ 空段（a@@b / 结尾 @）
        if !t.hasPrefix("@") {
            let segs = t.components(separatedBy: "@")
            if segs.count > 1 && segs.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                out.append(SourceStaticIssue(whereKey: whereKey, message: "规则里有空段（@ 后面没内容）", isSyntax: false))
            }
        }
        return out
    }

    /// 从规则里解出 ##正则##替换##（拆不开 ⇒ nil）
    static func replaceRegex(in rule: String) -> (pattern: String, replacement: String)? {
        let parts = rule.components(separatedBy: "##")
        guard parts.count >= 3 else { return nil }
        let pattern = parts[1]
        let replacement = parts[2]
        if pattern.isEmpty && replacement.isEmpty { return nil }
        return (pattern, replacement)
    }

    /// 从一条规则里抠出 JS 代码（`@js:` 前缀 / `<js>…</js>`）
    static func jsCode(in rule: String) -> String? {
        let t = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("@js:") { return String(t.dropFirst(4)) }
        if t.hasPrefix("<js>") {
            var body = String(t.dropFirst(4))
            if let r = body.range(of: "</js>", options: .backwards) { body = String(body[..<r.lowerBound]) }
            return body
        }
        return nil
    }

    /// 只做 JS **语法解析**（不执行）：包一层函数体 ⇒ 顶层 return / 语法错误都能被抓到
    static func syntaxError(_ code: String) -> String? {
    #if canImport(JavaScriptCore) && !os(Linux)
        let ctx = JSContext()
        var err: String?
        ctx?.exceptionHandler = { _, ex in if let e = ex { err = e.toString() } }
        _ = ctx?.evaluateScript("(function(){\n" + code + "\n})")
        if let err {
            let first = err.split(separator: "\n").first.map(String.init) ?? err
            return String(first.prefix(160))
        }
        return nil
    #else
        _ = code
        return nil
    #endif
    }
}
