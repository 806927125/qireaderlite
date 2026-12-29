import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **诊断中心（build 1064 · 搬 Leaflow 的诊断）** ⭐⭐⭐⭐⭐
//
//   对齐 Leaflow「测配置」面板的 8 个诊断入口：
//     · 五份**页源码**（搜索 / 发现 / 详情 / 目录 / 正文 的**原始响应**）—— SourcePageCapture
//     · **JS 控制台**（console.* / java.log 输出）—— JSConsoleLog
//     · **系统日志**（时间 + 级别 + 模块 + 内容，可按级别筛选 / 搜索）—— DiagLogParser
//     · **诊断时间线**（复用 EngineLogTimeline）
//
//   ⚠️ 全部是**纯 Foundation**（沙盒 swiftc 能真编真跑）⇒ 解析 / 分级 / 筛选 / 捕获都能进 swift 探针门禁 ⭐⭐⭐
// =============================================================================

/// 日志级别（对齐 Leaflow Logger.Level：🔍 调试 / ℹ️ 信息 / ⚠️ 警告 / ❌ 错误）
enum DiagLevel: Int, CaseIterable, Sendable {
    case debug = 0
    case info = 1
    case warning = 2
    case error = 3

    var emoji: String {
        switch self {
        case .debug: return "🔍"
        case .info: return "ℹ️"
        case .warning: return "⚠️"
        case .error: return "❌"
        }
    }

    var title: String {
        switch self {
        case .debug: return "调试"
        case .info: return "信息"
        case .warning: return "警告"
        case .error: return "错误"
        }
    }
}

/// 系统日志里的一条（时间 + 级别 + 模块 + 内容）
struct DiagLogEntry: Equatable, Sendable {
    /// HH:mm:ss.SSS（解析不到 ⇒ 空串）
    let time: String
    let level: DiagLevel
    /// 步骤 / 模块（例：搜索 / 引擎 / 通用）
    let module: String
    let message: String

    /// 面板显示用：`[时间] 级别emoji [模块] 内容`（与 Leaflow 系统日志同款）
    var line: String {
        (time.isEmpty ? "" : "[\(time)] ") + "\(level.emoji) [\(module)] \(message)"
    }
}

/// 系统日志解析 / 分级 / 筛选（纯逻辑 ⇒ 能真跑）
enum DiagLogParser {
    /// 引擎日志行：`[HH:mm:ss.SSS] [步骤] 内容`（EngineLogPanel 的统一格式）
    static func parse(line: String) -> DiagLogEntry {
        var rest = line
        var time = ""
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            let inside = String(rest[rest.index(after: rest.startIndex)..<close])
            if isTime(inside) {
                time = inside
                rest = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        var module = "通用"
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            let inside = String(rest[rest.index(after: rest.startIndex)..<close])
            if !inside.isEmpty, inside.count <= 12, !inside.contains(" ") {
                module = inside
                rest = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return DiagLogEntry(time: time, level: level(of: rest), module: module, message: rest)
    }

    static func parse(lines: [String]) -> [DiagLogEntry] {
        lines.map { parse(line: $0) }
    }

    /// 级别判定：我们的日志是纯文本 ⇒ 按内容线索分级（❌错误 / ⚠️警告 / ℹ️✅引擎 信息 / 其余调试）
    static func level(of message: String) -> DiagLevel {
        if message.contains("❌") || message.contains("错误") || message.contains("失败")
            || message.contains("超时") || message.contains("异常") || message.contains("报错") {
            return .error
        }
        if message.contains("⚠️") || message.contains("⚠") || message.contains("警告")
            || message.contains("不可信") || message.contains("熔断") {
            return .warning
        }
        if message.contains("ℹ️") || message.contains("✅") || message.hasPrefix("[引擎]") {
            return .info
        }
        return .debug
    }

    /// 每个级别各多少条（要某一级 → 直接取；「全部」= 总条数）
    static func counts(_ entries: [DiagLogEntry]) -> [DiagLevel: Int] {
        var out: [DiagLevel: Int] = [:]
        for e in entries { out[e.level, default: 0] += 1 }
        return out
    }

    /// 筛选：level == nil 表示全部级别；keyword 为空表示不搜索（大小写不敏感，命中内容或模块）
    static func filter(_ entries: [DiagLogEntry], level: DiagLevel?, keyword: String = "") -> [DiagLogEntry] {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { e in
            if let level, e.level != level { return false }
            if kw.isEmpty { return true }
            return e.message.lowercased().contains(kw) || e.module.lowercased().contains(kw)
        }
    }

    /// HH:mm:ss.SSS 形式判定
    private static func isTime(_ s: String) -> Bool {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 2, parts[1].count == 2 else { return false }
        guard let sec = parts[2].split(separator: ".", omittingEmptySubsequences: false).first, sec.count == 2 else { return false }
        return s.allSatisfy { $0.isNumber || $0 == ":" || $0 == "." }
    }
}

// MARK: - JS 控制台（console.* / java.log 输出）

/// ⭐ build 1064：JS 控制台 —— 引擎的 `console.log` / `java.log` 输出（与引擎内部日志分开收）
///   ⚠️ 回调来自引擎的后台线程 ⇒ 这里用锁保护；上限 200 条（对齐「日志别撑爆」）
enum JSConsoleLog {
    static let limit = 200
    private static let lock = NSLock()
    private static var lines: [String] = []

    static func add(sourceKey: String, message: String) {
        lock.lock(); defer { lock.unlock() }
        lines.append(message)
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
    }

    static func all() -> [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }

    static func count() -> Int {
        lock.lock(); defer { lock.unlock() }
        return lines.count
    }

    static func clear() {
        lock.lock(); defer { lock.unlock() }
        lines.removeAll()
    }
}

// MARK: - 页源码捕获（五个阶段的原始响应）

/// ⭐ build 1064：**页源码** —— 测试跑过哪一阶段，就把那一阶段的**原始响应正文**留下来
///   ⇒ 诊断菜单「搜索页源码 / 发现页源码 / 详情页源码 / 目录页源码 / 正文页源码」直接看原文
///   ⚠️ 只留**最后一次**（每阶段一份）；正文只放内存，不写盘、不进日志
enum SourcePageCapture {
    struct Page: Equatable, Sendable {
        /// search / discover / detail / toc / content（与 SourceTestReport.Stage.Kind.rawValue 一致）
        let kind: String
        let url: String
        let finalURL: String
        let status: String
        let body: String
        var bytes: Int { body.utf8.count }
    }

    /// 五个阶段的 kind（顺序 = 菜单顺序）
    static let kinds = ["search", "discover", "detail", "toc", "content"]

    private static let lock = NSLock()
    private static var pages: [String: Page] = [:]

    static func store(kind: String, url: String, finalURL: String, status: String, body: String) {
        guard !kind.isEmpty, !body.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        pages[kind] = Page(kind: kind, url: url, finalURL: finalURL.isEmpty ? url : finalURL, status: status, body: body)
    }

    static func page(_ kind: String) -> Page? {
        lock.lock(); defer { lock.unlock() }
        return pages[kind]
    }

    static func clear() {
        lock.lock(); defer { lock.unlock() }
        pages.removeAll()
    }
}
