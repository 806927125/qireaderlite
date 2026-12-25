import Foundation
import ChaiyueModels

// =============================================================================
// ⭐⭐⭐⭐⭐ **规则调试器（引擎侧）**（2026-12-25 用户：「手机端规则调试器也做」）⭐⭐⭐⭐⭐
//
// ⚠️⚠️ **与上游的 diff**：本文件是**新增**的 ⇒ 同步柴阅上游时保留即可（不冲突）⭐⭐⭐
//
//   · 用途：给「手机端规则调试器」用 —— 输入 URL + 规则，**用这个书源的 header / cookie / jsLib**
//     真发一次请求，再把规则跑在**这份响应**上，返回：命中条数 + 前若干条命中内容 + 报错
//   · 为什么放在引擎侧：`AnalyzeRule` / `AnalyzeUrl` / `RuleSession` 都是 internal ⇒
//     宿主（App）拿不到 ⇒ 必须在这里开一个 public 出口（与 `ChaiyueDiagnostics` 同套路）⭐⭐⭐
//   · 命中内容的取法：`getElements`（默认模式 ⇒ 元素；JSONPath ⇒ 值；XPath ⇒ 节点）⭐⭐⭐
// =============================================================================

/// 一次规则调试的结果
public struct ChaiyueRuleDebugResult: Sendable {
    /// 用户输入的 URL
    public let requestedURL: String
    /// 真正请求到的 URL（可能有跳转）
    public let finalURL: String
    /// HTTP 状态码（0 = 没拿到）
    public let statusCode: Int
    /// 响应字节数
    public let bytes: Int
    /// 规则命中条数
    public let count: Int
    /// 命中样本（最多 12 条，每条截断 300 字）
    public let samples: [String]
    /// 规则求值报错（nil = 没报错）
    public let error: String?
}

/// 一次「抓页面」的结果（AI 书源生成器用：把页面 HTML 喂给 AI）
public struct ChaiyueFetchResult: Sendable {
    public let requestedURL: String
    public let finalURL: String
    public let statusCode: Int
    public let bytes: Int
    /// 页面正文（截断到 maxChars，防超长）
    public let body: String
}

public enum ChaiyueRuleDebug {
    /// ⭐⭐⭐⭐⭐ **只抓页面**（不跑规则）——「AI 书源生成器」要把页面喂给 AI ⇒ 得先拿到 HTML
    public static func fetch(url: String,
                            source: BookSource,
                            environment: SourceEnvironment,
                            maxChars: Int = 40_000) async throws -> ChaiyueFetchResult {
        let descriptor = SourceDescriptor(source)
        return try await RuleSession.run(descriptor, env: environment) { session in
            let au = try AnalyzeUrl(url, session: session)
            let res = try au.getStrResponse()
            let body = res.body()
            let clipped = body.count > maxChars ? String(body.prefix(maxChars)) : body
            return ChaiyueFetchResult(requestedURL: url,
                                     finalURL: res.url(),
                                     statusCode: res.statusCode(),
                                     bytes: body.utf8.count,
                                     body: clipped)
        }
    }

    /// ⭐⭐⭐⭐⭐ **跑一次规则调试**
    /// - Parameters:
    ///   - url: 要请求的地址（可以是 `{{key}}` 之类模板，会先按站方规则展开）
    ///   - rule: 要调试的规则（`class.book@tag.a@href` / `$.data.list` / `@js:…` 都行）
    ///   - source: 用哪个书源发请求（决定 header / cookie / jsLib / 登录态）
    public static func debug(url: String,
                            rule: String,
                            source: BookSource,
                            environment: SourceEnvironment) async throws -> ChaiyueRuleDebugResult {
        let descriptor = SourceDescriptor(source)
        return try await RuleSession.run(descriptor, env: environment) { session in
            let au = try AnalyzeUrl(url, session: session)
            let res = try au.getStrResponse()
            let body = res.body()
            let analyzer = AnalyzeRule(session: session, ruleData: RuleData())
            _ = try analyzer.setContent(body).setBaseUrl(res.url())
            do {
                let elements = try analyzer.getElements(rule)
                let samples = elements.prefix(12).map { element -> String in
                    let text = RuleValue.text(of: element).trimmedControl
                    return text.count > 300 ? String(text.prefix(300)) + "…" : text
                }
                return ChaiyueRuleDebugResult(requestedURL: url,
                                             finalURL: res.url(),
                                             statusCode: res.statusCode(),
                                             bytes: body.utf8.count,
                                             count: elements.count,
                                             samples: samples,
                                             error: nil)
            } catch {
                return ChaiyueRuleDebugResult(requestedURL: url,
                                             finalURL: res.url(),
                                             statusCode: res.statusCode(),
                                             bytes: body.utf8.count,
                                             count: 0,
                                             samples: [],
                                             error: String(describing: error))
            }
        }
    }
}

/// 一次 JS Console 的结果（内置 JS 控制台用）
public struct ChaiyueJSConsoleResult: Sendable {
    public let ok: Bool
    public let output: String
    public let error: String
    public let ms: Int
}

public extension ChaiyueRuleDebug {
    /// ⭐⭐⭐⭐⭐ **内置 JS Console**（2026-12-25 用户：「内置 jsconsole」）⭐⭐⭐⭐⭐
    ///   · 用这个书源的上下文（java / source / cookie / cache / jsLib）直接跑一段 JS
    ///   · 返回：结果字符串（对象/数组转 JSON 文本、字符串原样）+ 报错 + 耗时
    static func evalJS(script: String,
                       source: BookSource,
                       environment: SourceEnvironment) async throws -> ChaiyueJSConsoleResult {
        let descriptor = SourceDescriptor(source)
        return try await RuleSession.run(descriptor, env: environment) { session in
            let t0 = Date()
            do {
                let value = try session.evalJS(script, bindings: JSBindings(host: nil))
                let out = ChaiyueRuleDebug.stringify(value)
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                return ChaiyueJSConsoleResult(ok: true, output: out, error: "", ms: ms)
            } catch {
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                return ChaiyueJSConsoleResult(ok: false, output: "", error: String(describing: error), ms: ms)
            }
        }
    }

    /// 把 JS 返回值转成可读文本（字符串原样；数字/布尔 toString；对象/数组尽量 JSON；nil ⇒ "nil"）
    static func stringify(_ value: Any?) -> String {
        guard let value else { return "nil" }
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        if let d = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
           let s = String(data: d, encoding: .utf8) { return s }
        return String(describing: value)
    }
}
