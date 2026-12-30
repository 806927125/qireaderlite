import Foundation
import Observation

// ⭐⭐⭐⭐⭐ 搬 Leaflow 的「配置测试」页（`SourceFullTestView.swift` · build 1066 · 2026-12-30）⭐⭐⭐⭐⭐
//   用户：「这个怎么没移植过来」（附 Leaflow 配置测试页截图）
//   页面文案全部对齐从 Leaflow IPA 里导出的原始字符串（开始测试 / 测试结果 / 搜索结果 / 当前模式 /
//   输入示例 / 阶段文案 / 当前正文片段 / 查看全部章节 / 配置测试报告 …）
//
//   输入语法同 Leaflow：
//     我的 / https://book.url / 分类::url / ++https://toc.url / --https://content.url
//   ⇒ 模式：搜索 → 详情 → 目录 → 正文；发现 → 详情 → 目录 → 正文；详情 → 目录 → 正文；目录 → 正文；正文

struct FullTestStage: Identifiable {
    enum Kind: String, CaseIterable, Sendable {
        case search, discover, detail, toc, content

        var title: String {
            switch self {
            case .search: return "搜索"
            case .discover: return "发现"
            case .detail: return "书籍详情"
            case .toc: return "目录列表"
            case .content: return "正文内容"
            }
        }

        var icon: String {
            switch self {
            case .search: return "magnifyingglass"
            case .discover: return "safari"
            case .detail: return "doc.text"
            case .toc: return "list.bullet"
            case .content: return "text.alignleft"
            }
        }
    }

    let kind: Kind
    var ok = false
    /// 没跑（跳过 / 不支持）—— 对齐 Leaflow「⚠️ 不支持」
    var skipped = false
    var ms = 0
    var summary = ""
    var error = ""
    var id: String { kind.rawValue }

    var statusText: String {
        if skipped { return "⚠️ 不支持" }
        return ok ? "通过" : "失败"
    }
}

@MainActor
@Observable
final class SourceFullTestModel {
    let source: BookSource
    var input: String = "我的"
    var running = false
    var stages: [FullTestStage] = []
    var books: [Book] = []
    var chapters: [Chapter] = []
    var contentTitle = ""
    var contentText = ""
    var totalMs = 0
    var systemLogs: [DiagLogger.CapturedLogEntry] = []
    var jsLogs: [String] = []
    var timelineLogs: [String] = []
    var exploreKinds: [SourceService.KindDTO] = []
    private var activeRunId = UUID()

    init(source: BookSource) {
        self.source = source
    }

    // MARK: - 模式（输入决定链路）

    enum Mode: String, Sendable {
        case search, discover, detail, toc, content

        var title: String {
            switch self {
            case .search: return "搜索"
            case .discover: return "发现"
            case .detail: return "详情"
            case .toc: return "目录"
            case .content: return "正文"
            }
        }

        /// 对齐 Leaflow 的链路文案
        var flow: String {
            switch self {
            case .search: return "搜索 → 详情 → 目录 → 正文"
            case .discover: return "发现 → 详情 → 目录 → 正文"
            case .detail: return "详情 → 目录 → 正文"
            case .toc: return "目录 → 正文"
            case .content: return "正文"
            }
        }
    }

    var mode: Mode {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("++") { return .toc }
        if t.hasPrefix("--") { return .content }
        if t.contains("::") { return .discover }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return .detail }
        return .search
    }

    var modeLine: String { "当前模式: \(mode.title) · \(mode.flow)" }
    var passed: Int { stages.filter { $0.ok }.count }
    var failed: Int { stages.filter { !$0.ok && !$0.skipped }.count }
    var headLine: String { "通过 \(passed) · 失败 \(failed) · 耗时 \(Self.fmtMS(totalMs))" }

    static func fmtMS(_ ms: Int) -> String {
        ms < 1000 ? "\(ms)ms" : String(format: "%.2fs", Double(ms) / 1000.0)
    }

    // MARK: - 跑

    func start() {
        guard !running else { return }
        running = true
        stages = []
        books = []
        chapters = []
        contentTitle = ""
        contentText = ""
        totalMs = 0
        systemLogs = []
        jsLogs = []
        timelineLogs = []
        SourcePageCapture.clear()
        EngineLogPanel.shared.clearLogs()
        DiagLogger.setCaptureEnabled(true)
        DebugCapture.shared.setEnabled(true)
        let myId = UUID()
        activeRunId = myId
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor [weak self] in
            await self?.runAll(key: key, runId: myId)
        }
    }

    func cancel() {
        activeRunId = UUID()
        running = false
        DiagLogger.setCaptureEnabled(false)
        DebugCapture.shared.setEnabled(false)
    }

    /// 「重置测试」：清空结果与行数据（保留输入）
    func reset() {
        cancel()
        stages = []
        books = []
        chapters = []
        contentTitle = ""
        contentText = ""
        totalMs = 0
        systemLogs = []
        jsLogs = []
        timelineLogs = []
        SourcePageCapture.clear()
        EngineLogPanel.shared.clearLogs()
    }

    private func runAll(key: String, runId: UUID) async {
        let svc = SourceService.shared
        let t0 = Date()
        func elapsed() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
        func short(_ e: Error) -> String {
            ((e as? LocalizedError)?.errorDescription ?? String(describing: e)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var out: [FullTestStage] = []
        do {
            switch mode {
            case .search:
                let kw = key.isEmpty ? "我的" : key
                let t = Date()
                do {
                    let sr = try await svc.searchWithDiag(source: source, keyword: kw, page: 1)
                    let m = elapsed() - Int(t.timeIntervalSince(t0) * 1000)
                    _ = m
                    var s = FullTestStage(kind: .search, ok: !sr.books.isEmpty, ms: Int(Date().timeIntervalSince(t) * 1000),
                                          summary: sr.books.isEmpty ? "" : "找到 \(sr.books.count) 本书",
                                          error: sr.books.isEmpty ? "搜索结果为空" : "")
                    if sr.books.isEmpty { s.ok = false }
                    out.append(s)
                    books = sr.books
                    if let first = sr.books.first {
                        out += await chainDetailTocContent(book: first)
                    } else {
                        out += skippedRest([.detail, .toc, .content])
                    }
                } catch {
                    out.append(FullTestStage(kind: .search, ok: false, ms: Int(Date().timeIntervalSince(t) * 1000), error: short(error)))
                    out += skippedRest([.detail, .toc, .content])
                }
            case .discover:
                let parts = key.components(separatedBy: "::")
                let url = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                let t = Date()
                do {
                    let er = try await svc.exploreWithDiag(source: source, kindUrl: url, page: 1)
                    out.append(FullTestStage(kind: .discover, ok: !er.books.isEmpty, ms: Int(Date().timeIntervalSince(t) * 1000),
                                             summary: er.books.isEmpty ? "" : "找到 \(er.books.count) 本书",
                                             error: er.books.isEmpty ? "发现结果为空" : ""))
                    books = er.books
                    if let first = er.books.first {
                        out += await chainDetailTocContent(book: first)
                    } else {
                        out += skippedRest([.detail, .toc, .content])
                    }
                } catch {
                    out.append(FullTestStage(kind: .discover, ok: false, ms: Int(Date().timeIntervalSince(t) * 1000), error: short(error)))
                    out += skippedRest([.detail, .toc, .content])
                }
            case .detail:
                var b = Book(origin: source.bookSourceUrl, bookUrl: key, name: "")
                if !key.hasPrefix("http") {
                    b = Book(origin: source.bookSourceUrl, bookUrl: key, name: "")
                }
                out += await chainDetailTocContent(book: b)
            case .toc:
                let url = String(key.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let t = Date()
                do {
                    let chapters = try await svc.toc(source: source, tocUrl: url, bookUrl: url, book: nil)
                    self.chapters = chapters
                    out.append(FullTestStage(kind: .toc, ok: !chapters.isEmpty, ms: Int(Date().timeIntervalSince(t) * 1000),
                                             summary: chapters.isEmpty ? "" : "共 \(chapters.count) 章",
                                             error: chapters.isEmpty ? "目录解析完成但为空" : ""))
                    if let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first {
                        out += await contentStage(book: Book(origin: source.bookSourceUrl, bookUrl: url, name: ""), chapter: ch)
                    }
                } catch {
                    out.append(FullTestStage(kind: .toc, ok: false, ms: Int(Date().timeIntervalSince(t) * 1000), error: short(error)))
                }
            case .content:
                let url = String(key.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                out += await contentStage(book: Book(origin: source.bookSourceUrl, bookUrl: url, name: ""),
                                          chapter: Chapter(url: url, title: "正文", index: 0))
            }
        }

        guard activeRunId == runId else { return }
        stages = out
        totalMs = elapsed()
        systemLogs = DiagLogger.consumeCapturedLogs()
        jsLogs = DebugCapture.shared.consumeJsConsoleLogs()
        timelineLogs = EngineLogPanel.shared.recentLogs
        DiagLogger.setCaptureEnabled(false)
        DebugCapture.shared.setEnabled(false)
        running = false
    }

    /// 点搜索结果条目：从这个书跑 详情 → 目录 → 正文（替换已跑的 detail/toc/content 结果）
    func test(book: Book) {
        guard !running else { return }
        running = true
        let myId = UUID()
        activeRunId = myId
        Task { @MainActor [weak self] in
            guard let self else { return }
            let rest = await self.chainDetailTocContent(book: book)
            guard self.activeRunId == myId else { return }
            let keep = self.stages.filter { $0.kind == .search || $0.kind == .discover }
            self.stages = keep + rest
            self.totalMs = self.stages.reduce(0) { $0 + $1.ms }
            self.running = false
        }
    }

    private func skippedRest(_ kinds: [FullTestStage.Kind]) -> [FullTestStage] {
        kinds.map { var s = FullTestStage(kind: $0); s.skipped = true; return s }
    }

    private func chainDetailTocContent(book: Book) async -> [FullTestStage] {
        let svc = SourceService.shared
        var out: [FullTestStage] = []
        func short(_ e: Error) -> String {
            ((e as? LocalizedError)?.errorDescription ?? String(describing: e)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // ① 详情
        let t1 = Date()
        var b = book
        do {
            let info = try await svc.bookInfo(source: source, bookUrl: book.bookUrl, fallback: book)
            var s = FullTestStage(kind: .detail, ok: true, ms: Int(Date().timeIntervalSince(t1) * 1000),
                                  summary: "作者：\(info.author.isEmpty ? "未知" : info.author)"
                                    + (info.lastChapter.isEmpty ? "" : "　最新：\(info.lastChapter)"))
            s.ok = true
            out.append(s)
            b = info
        } catch {
            out.append(FullTestStage(kind: .detail, ok: false, ms: Int(Date().timeIntervalSince(t1) * 1000), error: short(error)))
        }
        // ② 目录
        let t2 = Date()
        do {
            let tocURL = b.tocUrl.isEmpty ? b.bookUrl : b.tocUrl
            let chapters = try await svc.toc(source: source, tocUrl: tocURL, bookUrl: b.bookUrl, book: b)
            self.chapters = chapters
            out.append(FullTestStage(kind: .toc, ok: !chapters.isEmpty, ms: Int(Date().timeIntervalSince(t2) * 1000),
                                     summary: chapters.isEmpty ? "" : "共 \(chapters.count) 章",
                                     error: chapters.isEmpty ? "目录解析完成但为空" : ""))
            // ③ 正文
            if let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first {
                out += await contentStage(book: b, chapter: ch)
            }
        } catch {
            out.append(FullTestStage(kind: .toc, ok: false, ms: Int(Date().timeIntervalSince(t2) * 1000), error: short(error)))
        }
        return out
    }

    private func contentStage(book: Book, chapter: Chapter) async -> [FullTestStage] {
        let svc = SourceService.shared
        let t = Date()
        do {
            let c = try await svc.content(source: source, chapter: chapter, book: book)
            let n = c.content.count
            self.contentTitle = c.title.isEmpty ? chapter.title : c.title
            self.contentText = c.content
            return [FullTestStage(kind: .content, ok: n > 0, ms: Int(Date().timeIntervalSince(t) * 1000),
                                  summary: n > 0 ? "\(n) 字" : "", error: n > 0 ? "" : "正文内容过短")]
        } catch {
            let msg = ((error as? LocalizedError)?.errorDescription ?? String(describing: error))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return [FullTestStage(kind: .content, ok: false, ms: Int(Date().timeIntervalSince(t) * 1000), error: msg)]
        }
    }

    // MARK: - 行数据（页源码 / 系统日志 / JS 控制台 / 诊断时间线 / 报告）

    func loadExploreKinds() {
        guard !(source.exploreUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || true else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let out = try? await SourceService.shared.exploreKinds(source: self.source, force: true)
            self.exploreKinds = (out?.kinds ?? []).filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func systemLogLine(_ e: DiagLogger.CapturedLogEntry) -> String {
        "[\(Self.timeFormatter.string(from: e.timestamp))] \(e.level.emoji) [\(e.module.rawValue)] \(e.message)"
    }

    /// 「复制测试报告」——对齐 Leaflow 的报告骨架（配置测试报告 / 配置名称 / 功能测试结果 / 调试日志）
    func reportText() -> String {
        var lines: [String] = []
        lines.append("配置测试报告")
        lines.append("====================")
        lines.append("配置名称: \(source.bookSourceName)")
        lines.append("配置地址: \(source.bookSourceUrl)")
        lines.append("输入: \(input)")
        lines.append("")
        lines.append("功能测试结果:")
        lines.append(headLine)
        for s in stages {
            lines.append("\(s.statusText) \(s.kind.title)  \(Self.fmtMS(s.ms))  \(s.ok ? s.summary : s.error)")
        }
        lines.append("")
        lines.append("调试日志:")
        for e in systemLogs { lines.append(systemLogLine(e)) }
        return lines.joined(separator: "\n")
    }
}
