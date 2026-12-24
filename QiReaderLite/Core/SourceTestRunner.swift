import Foundation

/// **「测书源」** —— 单独挑一个书源，跑完整链路，看它到底能不能用、断在哪一步。
///
/// ⭐ 对齐栖阅的 `SourceFullTestView`（用户给的截图）：
///   栖阅那个测试器是 **分阶段 + 分步计时** 的：
///     发现功能 20 本书 → 书籍详情（作者/最新章节）
///     → 目录列表 共 53 章（通过 2.32s）→ 正文内容 3582 字（通过 1.38s）
///     顶部还显示「测试结果：通过 4 · 失败 0 · 耗时…」
///   面板入口有 8 个：搜索/发现/详情/目录/正文**五份源码** + JS控制台 +
///   系统日志 + **诊断时间线** + 复制测试报告 + 重置测试 + 清除配置变量
///
/// ⇒ 轻阅原来只有「引擎日志」一坨流水 ⇒ **没法回答「这个源在我这能不能用」**。
/// ⇒ 这里补上编排层（**纯 Foundation，沙盒 swiftc 能真编真跑** ✅）
///
/// ⚠️ **阶段失败不中断后面的阶段**（跟栖阅一样）：
///   目录挂了也照样把正文试一遍 ⇒ 一次测完就知道「哪些能用哪些不能用」。
struct SourceTestReport {
    /// 一个阶段的结果
    struct Stage: Identifiable {
        enum Kind: String, CaseIterable {
            // ⭐ 2026-12-25 用户：「书源测试功能好好完善一下」⇒ 补上「搜索」阶段（原来只有发现/详情/目录/正文）
            case search, discover, detail, toc, content
            var title: String {
                switch self {
                case .search: return "搜索功能"
                case .discover: return "发现功能"
                case .detail: return "书籍详情"
                case .toc: return "目录列表"
                case .content: return "正文内容"
                }
            }
            var icon: String {
                switch self {
                case .search: return "magnifyingglass"
                case .discover: return "square.grid.2x2"
                case .detail: return "doc.text"
                case .toc: return "list.bullet"
                case .content: return "text.alignleft"
                }
            }
        }
        let id = UUID()
        var kind: Kind
        var ok: Bool = false
        var ms: Int = 0
        /// 一句话摘要（栖阅那种「共 53 章」「3582 字」）
        var summary: String = ""
        /// 失败原因
        var error: String = ""
        /// 这一阶段用到的书（详情之后才有）
        var book: Book?
        /// 这一阶段用到的章节
        var chapter: Chapter?
        /// 失败归类（ok 时 nil）—— 2026-12-25 用户：「引擎返回的失败原因准确点」
        var failureKind: SourceFailureKind? {
            ok ? nil : SourceFailureKind.classify(error)
        }
    }

    var stages: [Stage] = []
    var sourceName: String = ""
    var sourceURL: String = ""
    var startedAt: Date = Date()

    var passed: Int { stages.filter { $0.ok }.count }
    var failed: Int { stages.filter { !$0.ok }.count }
    var totalMS: Int { stages.reduce(0) { $0 + $1.ms } }
    /// 「通过 4 · 失败 0」——栖阅那个顶部摘要
    var headLine: String { "通过 \(passed) · 失败 \(failed) · 耗时 \(SourceTestReport.fmtMS(totalMS))" }

    static func fmtMS(_ ms: Int) -> String {
        ms < 1000 ? "\(ms)ms" : String(format: "%.2fs", Double(ms) / 1000.0)
    }

    /// ⭐⭐ **只有测试环节的报告（不含引擎日志）**（2026-12-25 用户：「给 ai 的信息只给当前书源的诊断记录，不要给其他的」）
    ///   `reportText()` 末尾会拼 `EngineLogPanel.shared.fullLogText()`（内存 + 磁盘日志，含别的源 / 旧会话）
    ///   ⇒ AI 修源不能用它；AI 用这份 + 本源本轮日志（测书源前 clearLogs，跑完快照 recentLogs）
    func stageText() -> String {
        var lines: [String] = []
        lines.append("======== 轻阅 测书源报告 ========")
        lines.append("书源：\(sourceName)")
        lines.append("地址：\(sourceURL)")
        lines.append("时间：\(DateFormatter.localizedString(from: startedAt, dateStyle: .medium, timeStyle: .medium))")
        lines.append("结果：\(headLine)")
        lines.append("")
        for s in stages {
            lines.append("\(s.ok ? "✅" : "❌") \(s.kind.title)　\(SourceTestReport.fmtMS(s.ms))"
                + (s.ok ? "　\(s.summary)" : "　\(s.error)"))
        }
        return lines.joined(separator: "\n")
    }

    /// **复制测试报告**（栖阅面板的「复制测试报告」）
    ///
    /// ⚠️ 必须标 `@MainActor`：`RuleSandbox` 整个类是 @MainActor，
    ///    而 `fullLogText()` 是**同步**方法 ⇒ 在 nonisolated 的计算属性里调它
    ///    会编译报「call to main actor-isolated instance method in a
    ///    synchronous nonisolated context」❗（2026-10-21 CI 踩过）
    @MainActor
    func reportText() -> String {
        var lines: [String] = []
        lines.append("======== 轻阅 测书源报告 ========")
        lines.append("书源：\(sourceName)")
        lines.append("地址：\(sourceURL)")
        lines.append("时间：\(DateFormatter.localizedString(from: startedAt, dateStyle: .medium, timeStyle: .medium))")
        lines.append("结果：\(headLine)")
        lines.append("")
        for s in stages {
            lines.append("\(s.ok ? "✅" : "❌") \(s.kind.title)　\(SourceTestReport.fmtMS(s.ms))"
                + (s.ok ? "　\(s.summary)" : "　\(s.error)"))
        }
        lines.append("")
        lines.append("—— 引擎日志 ——")
        lines.append(EngineLogPanel.shared.fullLogText())
        return lines.joined(separator: "\n")
    }
}

/// ⭐⭐⭐ **失败原因归类**（测书源页给失败的阶段挂个「这是什么问题」的标签 + 一句能动手的提示）
///   2026-12-25 用户：「引擎返回的失败原因准确点，有些单源返回原因是什么聚合源什么鬼」
///   ⇒ 归类只看**错误文本**（纯逻辑 ⇒ 门禁能真跑真值表）；措辞里不再假设「聚合源」
enum SourceFailureKind: String, CaseIterable {
    case auth       // 要鉴权 / token 过期 / 登录态
    case blocked    // 门禁 / 验证码 / 人机
    case network    // 网络 / 超时 / 连不上
    case station    // 站方接口 / 站方返回 4xx/5xx / 站方报错
    case rule       // 规则不匹配 / 解析不到字段
    case empty      // 空结果（0 本 / 0 章 / 空正文）
    case unknown

    var title: String {
        switch self {
        case .auth: return "要鉴权（token）"
        case .blocked: return "门禁 / 验证"
        case .network: return "网络"
        case .station: return "站方接口"
        case .rule: return "规则不匹配"
        case .empty: return "空结果"
        case .unknown: return "未归类"
        }
    }

    var tip: String {
        switch self {
        case .auth: return "去该源的登录面板拿 / 刷新 token 后再试"
        case .blocked: return "站方要解锁 / 验证码 ⇒ 先去该源的登录面板解锁"
        case .network: return "检查网络或换线路再试"
        case .station: return "站方接口报错 / 返回异常 ⇒ 多为站方问题，过会儿再试"
        case .rule: return "站方页面结构变了 ⇒ 改这个环节的规则（可用「AI 修源」）"
        case .empty: return "站方给的数据是空的 ⇒ 换关键词 / 换分类，或规则没匹配上"
        case .unknown: return "看上面的原因原文 / 诊断日志"
        }
    }

    /// 按错误文本归类（顺序：鉴权 → 门禁 → 网络 → 站方 → 规则 → 空结果）
    static func classify(_ error: String) -> SourceFailureKind {
        let e = error.lowercased()
        if e.contains("401") || e.contains("403") || e.contains("token") || e.contains("鉴权")
            || e.contains("登录") || e.contains("unauthorized") || e.contains("forbidden") || e.contains("cookie") {
            return .auth
        }
        if e.contains("门禁") || e.contains("验证码") || e.contains("人机") || e.contains("解锁") {
            return .blocked
        }
        if e.contains("超时") || e.contains("网络") || e.contains("timed out") || e.contains("timeout")
            || e.contains("无法连接") || e.contains("连接失败") || e.contains("offline") || e.contains("nsurlerror") {
            return .network
        }
        if e.contains("站方") || e.contains("http 4") || e.contains("http 5") || e.contains("接口") {
            return .station
        }
        if e.contains("规则") || e.contains("选择器") || e.contains("解析") || e.contains("没解析出") || e.contains("未匹配") {
            return .rule
        }
        if e.contains("0 本") || e.contains("0 章") || e.contains("空的") || e.contains("没找到书") || e.contains("没有章节") || e.contains("空结果") {
            return .empty
        }
        return .unknown
    }
}

/// **测书源的编排器**
enum SourceTestRunner {
    /// 跑完整链路：**搜索 → 发现 → 详情 → 目录 → 正文**
    ///
    /// ⚠️ 每一步都**独立计时**、**失败不中断** ⇒ 一次跑完就知道哪个环节能用。
    /// ⭐ 2026-12-25 用户：「书源测试功能好好完善一下」⇒ 补上「搜索」阶段（原来只有发现/详情/目录/正文）；
    ///    发现失败不再「无书可测」—— ① 搜索拿到的书可以接着测详情/目录/正文；都没书时后面三步也照常列出来（写「跳过」）
    static func run(_ source: BookSource,
                    service: SourceService = .shared) async -> SourceTestReport {
        var report = SourceTestReport()
        report.sourceName = source.name
        report.sourceURL = source.bookSourceUrl
        let keyword = "都市"

        // ── ① 搜索 ────────────────────────────────────────────────────
        var searchBooks: [Book] = []
        var stSearch = SourceTestReport.Stage(kind: .search)
        let ts = Date()
        do {
            searchBooks = try await service.search(source: source, keyword: keyword, page: 1)
            stSearch.ms = Int(Date().timeIntervalSince(ts) * 1000)
            if searchBooks.isEmpty {
                stSearch.error = "搜索 0 本（关键词「\(keyword)」）"
            } else {
                stSearch.ok = true
                let head = searchBooks.first?.name ?? ""
                stSearch.summary = "共 \(searchBooks.count) 本" + (head.isEmpty ? "" : "　首本《\(head)》")
                stSearch.book = searchBooks.first
            }
        } catch {
            stSearch.ms = Int(Date().timeIntervalSince(ts) * 1000)
            stSearch.error = Self.short(error)
        }
        report.stages.append(stSearch)

        // ── ② 发现：先试发现页（explore），0 本回落 ① 的搜索结果 ──────
        var book: Book?
        var stage = SourceTestReport.Stage(kind: .discover)
        let t0 = Date()
        do {
            var books: [Book] = []
            var how = ""
            let kindsDto = try await service.exploreKinds(source: source)
            // ⚠️⚠️ **必须跳过「个人中心/登录/书架」这类动作项**（2026-10-21 真机实测）：
            //   🍅大灰狼的 kinds 前面几个是 infoData（站方塞的「个人中心」「登录番茄」
            //   「个性推荐」「历史阅读」「大灰狼个人中心」）⇒ 它们是**个人书架**，
            //   拿到的书 **`tab` 是「漫画」**（实测《斗罗大陆》tab=漫画）
            //   ⇒ 漫画本来就没正文 ⇒ **正文阶段必然是空的**（不是引擎的锅！）
            // ⇒ 优先选**真正的分类**（排行榜/分类/书库…）⇒ 拿到的书是小说 ⇒ 正文能测
            let actionWords = ["个人中心", "登录", "书架", "历史", "推荐", "番茄"]
            func isAction(_ t: String) -> Bool {
                let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
                if s.isEmpty { return true }
                return actionWords.contains { s.contains($0) }
            }
            let kinds = kindsDto.kinds
            let realKinds = kinds.filter { !$0.url.isEmpty && !isAction($0.title) }
            let pick = realKinds.first ?? kinds.first(where: { !$0.url.isEmpty })
            if let k = pick {
                books = try await service.explore(source: source, kindUrl: k.url, page: 1)
                how = "发现页「\(k.title.isEmpty ? k.url : k.title)」"
            }
            if books.isEmpty, !searchBooks.isEmpty {
                books = searchBooks      // ① 已经搜过 ⇒ 不再重复请求
                how = "搜索「\(keyword)」"
            }
            stage.ms = Int(Date().timeIntervalSince(t0) * 1000)
            if books.isEmpty {
                stage.error = "没找到书（\(how.isEmpty ? "发现页没有可用分类" : "\(how) 返回 0 本")）"
            } else {
                stage.ok = true
                stage.summary = "\(books.count) 本书　来源：\(how)"
                book = books.first
                stage.book = book
            }
        } catch {
            stage.ms = Int(Date().timeIntervalSince(t0) * 1000)
            stage.error = Self.short(error)
        }
        report.stages.append(stage)

        // 用哪本书往下测：发现拿到的优先，没有再退回 ① 搜索拿到的
        // ⚠️ `guard var b = book` 会让 b **保持 Optional** ⇒ 后面 `b.bookUrl` 编译不过
        //    ⇒ 必须先解包再声明成非 Optional 的 var（详情阶段会更新它）
        guard let firstBook = book ?? searchBooks.first else {
            // 没书可测：后面三步也照常列出来（明确写「跳过」），不是悄悄少三段
            for k in [SourceTestReport.Stage.Kind.detail, .toc, .content] {
                var st = SourceTestReport.Stage(kind: k)
                st.error = "跳过：搜索和发现都没拿到书（先把「搜索」或「发现」修好）"
                report.stages.append(st)
            }
            return report
        }
        var b = firstBook

        // ── ③ 详情 ────────────────────────────────────────────────────
        var st2 = SourceTestReport.Stage(kind: .detail)
        let t1 = Date()
        do {
            let info = try await service.bookInfo(source: source, bookUrl: b.bookUrl, fallback: b)
            st2.ms = Int(Date().timeIntervalSince(t1) * 1000)
            st2.ok = true
            let author = info.author.isEmpty ? "未知" : info.author
            st2.summary = "《\(info.name)》　作者：\(author)"
            if !info.lastChapter.isEmpty { st2.summary += "　最新：\(info.lastChapter)" }
            // ⚠️ 详情可能带来新的 tocUrl ⇒ 后面用详情的结果
            b = info
            st2.book = b
        } catch {
            st2.ms = Int(Date().timeIntervalSince(t1) * 1000)
            st2.error = Self.short(error)
        }
        report.stages.append(st2)

        // ── ④ 目录 ────────────────────────────────────────────────────
        var st3 = SourceTestReport.Stage(kind: .toc)
        let t2 = Date()
        var chapters: [Chapter] = []
        do {
            let tocURL = b.tocUrl.isEmpty ? b.bookUrl : b.tocUrl
            chapters = try await service.toc(source: source, tocUrl: tocURL,
                                              bookUrl: b.bookUrl, book: b)
            st3.ms = Int(Date().timeIntervalSince(t2) * 1000)
            if chapters.isEmpty {
                st3.error = "目录 0 章（URL：\(Self.shorten(tocURL, 80))）｜常见：ruleToc.chapterUrl 为空 / 列表规则不匹配"
            } else {
                st3.ok = true
                st3.summary = "共 \(chapters.count) 章"
                st3.book = b
            }
        } catch {
            st3.ms = Int(Date().timeIntervalSince(t2) * 1000)
            st3.error = Self.short(error)
        }
        report.stages.append(st3)

        // ── ⑤ 正文 ────────────────────────────────────────────────────
        var st4 = SourceTestReport.Stage(kind: .content)
        let t3 = Date()
        do {
            guard let ch = chapters.first(where: { !$0.isVolume }) ?? chapters.first else {
                st4.ms = Int(Date().timeIntervalSince(t3) * 1000)
                st4.error = "没有章节可取正文（上一步目录 0 章）"
                report.stages.append(st4)
                return report
            }
            let c = try await service.content(source: source, chapter: ch, book: b)
            st4.ms = Int(Date().timeIntervalSince(t3) * 1000)
            let n = c.content.count
            if n == 0 {
                st4.error = "正文是空的"
            } else {
                st4.ok = true
                st4.summary = "\(n) 字　《\(c.title.isEmpty ? ch.title : c.title)》"
                st4.chapter = ch
                st4.book = b
            }
        } catch {
            st4.ms = Int(Date().timeIntervalSince(t3) * 1000)
            st4.error = Self.short(error)
        }
        report.stages.append(st4)

        return report
    }

    /// 错误压成一行（栖阅的诊断也这样，否则面板全是长堆栈）
    /// ⚠️ 用 `LocalizedError.errorDescription`（中文人话）—— 以前用 `String(describing:)` 会把
    ///    `engineFailed("…")` 整个枚举形状吐给用户看（2026-12-25 用户：「失败原因准确点」）
    private static func short(_ e: Error) -> String {
        var s = (e as? LocalizedError)?.errorDescription ?? String(describing: e)
        if let t = s.range(of: "\n") { s = String(s[s.startIndex..<t.lowerBound]) }
        return shorten(s, 160)
    }

    private static func shorten(_ s: String, _ n: Int) -> String {
        s.count <= n ? s : String(s.prefix(n)) + "…"
    }
}
