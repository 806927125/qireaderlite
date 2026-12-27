import Foundation

// ⭐⭐⭐ 网页调试器 · 纯逻辑（build 1044 · 2026-12-27「全做」清单 P3 第 6 项）⭐⭐⭐
//
// 记「内置网页里发生了什么」：控制台日志 / JS 报错 / fetch·XHR 请求（方法、状态码、耗时）
//   ⇒ 书源适配排查：接口地址、状态码、报错一眼看到，还能整份复制发出来
//
// 纯 Foundation ⇒ 沙盒能真编真测（WKWebView 那半在 Features/Sources/WebDebuggerView.swift）

struct WebDebugEntry: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case console, error, request }
    enum Level: String, Codable { case log, info, warn, error }

    var id: String
    var kind: Kind
    var level: Level
    /// console：日志文本 / error：报错信息 / request：请求地址
    var text: String
    /// request 的方法（GET / POST …）
    var method: String = ""
    /// request 的 HTTP 状态码（0 = 没回来 / 失败）
    var status: Int = 0
    /// request 的耗时（毫秒）
    var ms: Int = 0
    var at: Date = Date()
}

enum WebDebugLog {
    /// 最多留多少条（超了从老的开始丢）
    static let maxEntries = 400

    static func make(kind: WebDebugEntry.Kind, level: WebDebugEntry.Level = .log, text: String,
                     method: String = "", status: Int = 0, ms: Int = 0,
                     at: Date = Date(), id: String = UUID().uuidString) -> WebDebugEntry {
        WebDebugEntry(id: id, kind: kind, level: level, text: text, method: method,
                      status: status, ms: ms, at: at)
    }

    /// 新的一条放最前面；超过上限丢最老的
    static func append(_ entry: WebDebugEntry, to list: inout [WebDebugEntry]) {
        list.insert(entry, at: 0)
        if list.count > maxEntries { list.removeLast(list.count - maxEntries) }
    }

    static func counts(_ entries: [WebDebugEntry]) -> (console: Int, error: Int, request: Int) {
        var c = 0, e = 0, r = 0
        for x in entries {
            switch x.kind {
            case .console: c += 1
            case .error: e += 1
            case .request: r += 1
            }
        }
        return (c, e, r)
    }

    /// 一行摘要：「日志 3 · 报错 1 · 请求 5」
    static func summary(_ entries: [WebDebugEntry]) -> String {
        let n = counts(entries)
        return "日志 \(n.console) · 报错 \(n.error) · 请求 \(n.request)"
    }

    static func filter(_ entries: [WebDebugEntry], kind: WebDebugEntry.Kind?) -> [WebDebugEntry] {
        guard let kind else { return entries }
        return entries.filter { $0.kind == kind }
    }

    private static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: d)
    }

    /// 单条转文本
    static func format(_ e: WebDebugEntry) -> String {
        switch e.kind {
        case .console:
            return "[\(clock(e.at))] \(e.level.rawValue.uppercased()) \(e.text)"
        case .error:
            return "[\(clock(e.at))] 报错 \(e.text)"
        case .request:
            let code = e.status > 0 ? String(e.status) : "失败"
            return "[\(clock(e.at))] \(e.method.isEmpty ? "GET" : e.method) \(e.text) → \(code)（\(e.ms)ms）"
        }
    }

    /// 整份导出（老的在前）：带标题行 + 摘要 + 每条一行
    static func export(_ entries: [WebDebugEntry], url: String = "") -> String {
        var lines: [String] = []
        lines.append("# 网页调试器" + (url.isEmpty ? "" : " · " + url))
        lines.append(summary(entries))
        lines.append("")
        for e in entries.reversed() { lines.append(format(e)) }
        return lines.joined(separator: "\n")
    }
}
