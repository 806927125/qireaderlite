import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **调试引擎**（build 1065 · 搬 Leaflow 的 `source.debug` 事件流，用轻阅自己的 Swift 引擎跑）
//
//   Leaflow 的调试页（SourceDebugView + SourceDebugViewModel）靠 JVM 引擎发事件：
//     state 10/20/30/40 = 列表/详情/目录/正文 **源码**；1 = 日志；1000 = 成功；-1 = 失败
//   ⇒ 我们照着同一协议，在 Swift 侧用 SourceService 真跑一遍：
//     · `关键字`                   → 搜索 → 详情 → 目录 → 正文
//     · `标题::发现URL`            → 发现 → 详情 → 目录 → 正文
//     · `https://book.url`        → 详情 → 目录 → 正文
//     · `++https://toc.url`       → 目录 → 正文
//     · `--https://content.url`   → 正文
//
//   页源码从 `SourcePageCapture` 拿（引擎诊断出口的 `__源文` ⇒ 宿主 takeSource 存进来）
// =============================================================================

enum SourceDebugRunner {
    static func kind(of stage: DebugStageSource) -> String {
        switch stage {
        case .list: return "search"
        case .info: return "detail"
        case .toc: return "toc"
        case .content: return "content"
        }
    }

    @MainActor
    static func run(source: BookSource,
                    key: String,
                    onEvent: @escaping @Sendable (DebugSourceEvent) -> Void) async throws -> DebugRunSummary {
        let t0 = Date()
        func elapsed() -> Int64 { Int64(Date().timeIntervalSince(t0) * 1000) }
        func log(_ msg: String, showTime: Bool = true) {
            onEvent(DebugSourceEvent(state: 1, elapsedMs: elapsed(), showTime: showTime, msg: msg))
        }
        func emitStage(_ stage: DebugStageSource, kindOverride: String? = nil) {
            guard let page = SourcePageCapture.page(kindOverride ?? Self.kind(of: stage)) else { return }
            onEvent(DebugSourceEvent(state: stage.rawValue, elapsedMs: elapsed(), showTime: false, msg: page.body))
            log("├ HTTP \(page.status.isEmpty ? "?" : page.status) · \(page.bytes) 字节 · \(String(page.finalURL.prefix(120)))", showTime: false)
        }
        func fail(_ msg: String) -> DebugRunSummary {
            onEvent(DebugSourceEvent(state: -1, elapsedMs: elapsed(), showTime: true, msg: "︽\(msg)"))
            return DebugRunSummary(ok: false, elapsedMs: elapsed())
        }
        func succeed() -> DebugRunSummary {
            onEvent(DebugSourceEvent(state: 1000, elapsedMs: elapsed(), showTime: true, msg: "︽调试完成"))
            return DebugRunSummary(ok: true, elapsedMs: elapsed())
        }

        let svc = SourceService.shared
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        SourcePageCapture.clear()
        DebugCapture.shared.setEnabled(true)

        func short(_ e: Error) -> String {
            let s = (e as? LocalizedError)?.errorDescription ?? String(describing: e)
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func stepDetail(bookUrl: String, fallback: Book?, kindOverride: String? = nil) async throws -> Book {
            log("⇒ 访问详情页 \(bookUrl)")
            let b = try await svc.bookInfo(source: source, bookUrl: bookUrl, fallback: fallback)
            emitStage(.info, kindOverride: kindOverride)
            // ⭐ build 1069（搬 Leaflow 的解析结果字段）：详情页解析完成 / 作者 / 最新章节
            log("[配置调试] ✅ 详情页解析完成")
            log("[配置调试] 作者：\(b.author.isEmpty ? "未知" : b.author)")
            log("[配置调试] 最新章节：\(b.lastChapter.isEmpty ? "（无）" : b.lastChapter)")
            return b
        }

        func stepToc(book: Book) async throws -> [Chapter] {
            let tocURL = book.tocUrl.isEmpty ? book.bookUrl : book.tocUrl
            log("⇒ 访问目录页 \(tocURL)")
            let chapters = try await svc.toc(source: source, tocUrl: tocURL, bookUrl: book.bookUrl, book: book)
            emitStage(.toc)
            guard !chapters.isEmpty else { throw ServiceError.engineFailed("目录解析完成但为空") }
            log("目录页解析完成，共 \(chapters.count) 章")
            return chapters
        }

        func stepContent(book: Book, chapter: Chapter) async throws {
            log("⇒ 访问正文页 \(chapter.url)")
            let c = try await svc.content(source: source, chapter: chapter, book: book)
            emitStage(.content)
            guard !c.content.isEmpty else { throw ServiceError.engineFailed("正文内容过短") }
            log("正文页解析完成，\(c.content.count) 字《\(c.title.isEmpty ? chapter.title : c.title)》")
        }

        do {
            if trimmed.hasPrefix("++") {
                let url = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty else { return fail("目录地址是空的") }
                log("⇒ 目录 \(url)")
                let chapters = try await svc.toc(source: source, tocUrl: url, bookUrl: url, book: nil)
                emitStage(.toc)
                guard !chapters.isEmpty else { return fail("目录解析完成但为空") }
                log("目录页解析完成，共 \(chapters.count) 章")
                guard let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first else { return fail("没有正文章节") }
                let b = Book(origin: source.bookSourceUrl, bookUrl: url, name: "")
                try await stepContent(book: b, chapter: ch)
            } else if trimmed.hasPrefix("--") {
                let url = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty else { return fail("正文地址是空的") }
                log("⇒ 正文 \(url)")
                let ch = Chapter(url: url, title: "正文", index: 0)
                let c = try await svc.content(source: source, chapter: ch, book: nil)
                emitStage(.content)
                guard !c.content.isEmpty else { return fail("正文内容过短") }
                log("正文页解析完成，\(c.content.count) 字")
            } else if let r = trimmed.range(of: "::") {
                let title = String(trimmed[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let url = String(trimmed[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty else { return fail("发现地址是空的") }
                log("⇒ 发现「\(title.isEmpty ? "发现" : title)」 \(url)")
                let er = try await svc.exploreWithDiag(source: source, kindUrl: url, page: 1)
                emitStage(.list, kindOverride: "discover")
                log("发现页解析完成，\(er.books.count) 本")
                guard let first = er.books.first else { return fail("发现结果为空") }
                let book = try await stepDetail(bookUrl: first.bookUrl, fallback: first)
                let chapters = try await stepToc(book: book)
                if let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first {
                    try await stepContent(book: book, chapter: ch)
                }
            } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
                let book = try await stepDetail(bookUrl: trimmed, fallback: nil)
                let chapters = try await stepToc(book: book)
                if let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first {
                    try await stepContent(book: book, chapter: ch)
                }
            } else {
                let kw = trimmed.isEmpty ? "我的" : trimmed
                // ⭐ build 1069：[searchBook] 参数（Leaflow 系统日志同款字段）
                let sr0 = source.searchUrl ?? (source.ruleSearch.searchUrl.raw ?? "")
                log("[searchBook] source=\(source.name) keyword=\(kw) searchUrl=\(SourceService.fieldPreview(sr0))")
                log("⇒ 搜索「\(kw)」")
                let sr = try await svc.searchWithDiag(source: source, keyword: kw, page: 1)
                emitStage(.list)
                log("搜索解析出 \(sr.books.count) 本")
                guard let first = sr.books.first else { return fail("搜索没有拿到书") }
                let book = try await stepDetail(bookUrl: first.bookUrl, fallback: first)
                let chapters = try await stepToc(book: book)
                if let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first {
                    try await stepContent(book: book, chapter: ch)
                }
            }
            return succeed()
        } catch {
            return fail(short(error))
        }
    }
}
