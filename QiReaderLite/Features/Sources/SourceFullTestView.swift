import SwiftUI
import UIKit

// =============================================================================
// ⭐⭐⭐⭐⭐ Leaflow「测试模块」原样移植（SourceFullTestView.swift · build 1071 · 2026-12-30）
//
//   用户：「我说的是一模一样的搬过来，测试模块包括它的 ui」
//   Leaflow 开源仓库（xekleey/Leaflow / EZJasonBoy/Leaflow 同款）里只有 SourceDebugView，没有这个文件
//   ⇒ 按 Leaflow IPA 里的 Swift 元数据（类型名 + 字段名）+ 字面量 1:1 还原：
//     · 主视图状态（同 Leaflow 字段名）：testInput / detectedMode / testResults / isRunningTest /
//       testTask / searchResults / selectedBook / chapters / chapterContent / rawChapterContent /
//       exploreResults / logItems / startTime / showQuickActions / showingSourceView / searchSrc /
//       exploreSrc / bookInfoSrc / tocSrc / contentSrc / loginSource / showExploreCategoryPicker /
//       exploreCategories / jsConsoleLogs / showJsConsole / systemLogs / showSystemLog /
//       diagnosticItems / showDiagnostics / showChapterList
//     · 组件（同 Leaflow 类型名）：DebugPanelCard / QuickActionChip / TestResultRow /
//       DebugBookPreviewRow / DebugInfoRow / DebugLogRow / FilterChip / SystemLogFilterBar /
//       SystemLogSheetContent / SystemLogSheet / SystemLogBody / SystemLogTextView /
//       SystemLogToolbarModifier / JsConsoleSheet / JsConsoleTextView / DiagnosticsSheet /
//       SourceCodeViewerSheet / SourceCodeTextView / ExploreCategoryPickerSheet /
//       ContentTab / SourceViewType / DebugMode / TestStatus / TestResultItem / DebugLogItem /
//       LogLevel / SystemLogItem / JsConsoleLogItem / SystemLogFilterOption
//     · 文案：IPA 字面量逐字照搬（「开始搜索关键字: 」「搜索完成，找到 」「搜索结果为空」
//       「开始解析详情页」「详情页解析完成」「  最新章节: 」「目录页解析完成，共 」「正文页解析完成，」
//       「配置测试报告」「功能测试结果:」「调试日志:」「⚠️ 不支持」「内容过长，仅显示前 」
//       「系统内部日志将显示在此处」「配置 JS 代码中的 console.log 输出将显示在此处」…）
//   ⚠️ 适配点（其余同源）：
//       ① 引擎：Leaflow 的 JVM 解析 ⇒ 我们的 SourceService（searchWithDiag / exploreWithDiag / bookInfo / toc / content）
//       ② 登录面板：SourceLoginView ⇒ SourceLoginSheet
//       ③ AI 修源：Leaflow 没有，轻阅保留（工具栏「AI 修源」）
//       ④ 章节列表：Leaflow 内联（没有单独类型）⇒ 这里也内联在 body 里
// =============================================================================

// MARK: - 数据类型（Leaflow SourceFullTestView.swift 同名）

/// 输入决定链路：关键字 / 详情 URL / 标题::发现 URL / ++目录 / --正文
enum DebugMode: String, CaseIterable, Sendable {
    case search, bookUrl, explore, toc, content

    var title: String {
        switch self {
        case .search: return "搜索"
        case .bookUrl: return "详情"
        case .explore: return "发现"
        case .toc: return "目录"
        case .content: return "正文"
        }
    }

    var chain: String {
        switch self {
        case .search: return "搜索 → 详情 → 目录 → 正文"
        case .explore: return "发现 → 详情 → 目录 → 正文"
        case .bookUrl: return "详情 → 目录 → 正文"
        case .toc: return "目录 → 正文"
        case .content: return "正文"
        }
    }

    static func detect(_ raw: String) -> DebugMode {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("++") { return .toc }
        if t.hasPrefix("--") { return .content }
        if t.contains("::") { return .explore }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return .bookUrl }
        return .search
    }
}

enum TestStatus: Sendable {
    case failed, notTested, testing, success, notSupported

    var title: String {
        switch self {
        case .failed: return "失败"
        case .notTested: return "未测试"
        case .testing: return "测试中"
        case .success: return "通过"
        case .notSupported: return "⚠️ 不支持"
        }
    }
}

struct TestResultItem: Identifiable, Sendable {
    let id = UUID()
    let name: String
    var status: TestStatus
    var details: String
    var duration: TimeInterval
}

enum LogLevel: Sendable {
    case info, step, success, error, data

    var emoji: String {
        switch self {
        case .info: return "ℹ️"
        case .step: return "▸"
        case .success: return "✅"
        case .error: return "❌"
        case .data: return "🔍"
        }
    }
}

struct DebugLogItem: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let message: String
    let level: LogLevel
}

enum SourceViewType: String, CaseIterable, Identifiable, Sendable {
    case search, explore, bookInfo, toc, content

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: return "搜索"
        case .explore: return "发现"
        case .bookInfo: return "书籍详情"
        case .toc: return "目录"
        case .content: return "正文"
        }
    }

    var menuTitle: String {
        switch self {
        case .search: return "搜索页源码"
        case .explore: return "发现页源码"
        case .bookInfo: return "详情页源码"
        case .toc: return "目录页源码"
        case .content: return "正文页源码"
        }
    }

    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .explore: return "safari"
        case .bookInfo: return "doc.text"
        case .toc: return "list.bullet"
        case .content: return "doc.plaintext"
        }
    }
}

enum ContentTab: String, CaseIterable, Hashable, Sendable {
    case rawResponse, rawContent, parsed

    var title: String {
        switch self {
        case .rawResponse: return "原始响应"
        case .rawContent: return "原始内容"
        case .parsed: return "解析结果"
        }
    }
}

struct SystemLogItem: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let level: LogLevel
    let module: String
    let message: String
}

struct JsConsoleLogItem: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let message: String
}

struct SystemLogFilterOption: Identifiable, Sendable {
    let level: LogLevel?
    let count: Int
    var id: String { level?.emoji ?? "all" }
}

/// 时间格式（Leaflow 的「[%02d:%02d.%03d]」）
enum TestTimeFormat {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

// MARK: - 主视图（Leaflow SourceFullTestView）

struct SourceFullTestView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    let source: BookSource

    // ── 与 Leaflow 同名的状态
    @State private var testInput = "我的"
    @State private var detectedMode: DebugMode = .search
    @State private var testResults: [TestResultItem] = []
    @State private var isRunningTest = false
    @State private var testTask: Task<Void, Never>? = nil
    @State private var searchResults: [Book] = []
    @State private var selectedBook: Book? = nil
    @State private var chapters: [Chapter] = []
    @State private var chapterContent: String? = nil
    @State private var rawChapterContent: String? = nil
    @State private var exploreResults: [Book] = []
    @State private var logItems: [DebugLogItem] = []
    @State private var startTime: Date? = nil
    @State private var showQuickActions = true
    @State private var showingSourceView = false
    @State private var searchSrc: String? = nil
    @State private var exploreSrc: String? = nil
    @State private var bookInfoSrc: String? = nil
    @State private var tocSrc: String? = nil
    @State private var contentSrc: String? = nil
    @State private var loginSource: BookSource? = nil
    @State private var showExploreCategoryPicker = false
    @State private var exploreCategories: [SourceService.KindDTO] = []
    @State private var jsConsoleLogs: [JsConsoleLogItem] = []
    @State private var showJsConsole = false
    @State private var systemLogs: [SystemLogItem] = []
    @State private var showSystemLog = false
    @State private var diagnosticItems: [String] = []
    @State private var showDiagnostics = false
    @State private var showChapterList = false

    // ── 轻阅适配（Leaflow 没有）
    @State private var aiFix = false
    @State private var sourceViewType: SourceViewType = .search
    @State private var clearVarsConfirm = false
    @State private var copiedReport = false
    @State private var activeRunId = UUID()

    init(source: BookSource) {
        self.source = source
    }

    private var current: BookSource { store.source(id: source.bookSourceUrl) ?? source }

    private var trimmedInput: String {
        testInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var modeLine: String {
        "当前模式: \(detectedMode.title) · \(detectedMode.chain)"
    }

    private var headLine: String {
        let okCount = testResults.filter { $0.status == .success }.count
        let failedCount = testResults.filter { $0.status == .failed }.count
        let total = testResults.reduce(0.0) { $0 + ($1.status == .notSupported ? 0 : $1.duration) }
        return "通过 \(okCount) · 失败 \(failedCount) · 耗时 \(Self.fmtDuration(total))"
    }

    private var hasExploreUrl: Bool {
        !((source.exploreUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var hasLoginConfig: Bool {
        let hasUrl = !((source.loginUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let hasUi = !((source.loginUi ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        return hasUrl || hasUi
    }

    private var chapterTitle: String {
        chapters.first(where: { !$0.isVolume })?.title ?? "正文"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    headerCard
                    if !testResults.isEmpty || isRunningTest { resultCard }
                    if !searchResults.isEmpty { searchCard }
                    if !exploreResults.isEmpty { exploreCard }
                    if let book = selectedBook { bookDetailCard(book) }
                    if let text = chapterContent, !text.isEmpty { contentCard(text) }
                    if !logItems.isEmpty { logCard }
                }
                .padding(14)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(source.bookSourceName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        cancelTest()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        aiFix = true
                    } label: {
                        Label("AI 修源", systemImage: "wand.and.stars")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(SourceViewType.allCases) { t in
                            Button {
                                openSourceView(t)
                            } label: {
                                Label(t.menuTitle, systemImage: "doc.text.magnifyingglass")
                            }
                            .disabled(sourceCodeContent(for: t).isEmpty)
                        }
                        Divider()
                        Button {
                            showJsConsole = true
                        } label: {
                            Label("JS控制台 (\(jsConsoleLogs.count))", systemImage: "terminal")
                        }
                        Button {
                            showSystemLog = true
                        } label: {
                            Label("系统日志 (\(systemLogs.count))", systemImage: "list.bullet.rectangle")
                        }
                        Button {
                            showDiagnostics = true
                        } label: {
                            Label("诊断时间线 (\(diagnosticItems.count))", systemImage: "chart.bar.doc.horizontal")
                        }
                        Divider()
                        Button {
                            copyReport()
                        } label: {
                            Label(copiedReport ? "已复制" : "复制测试报告", systemImage: copiedReport ? "checkmark" : "doc.on.doc")
                        }
                        Button {
                            resetTest()
                        } label: {
                            Label("重置测试", systemImage: "arrow.counterclockwise")
                        }
                        Button(role: .destructive) {
                            clearVarsConfirm = true
                        } label: {
                            Label("清除配置变量", systemImage: "xmark.circle")
                        }
                    } label: {
                        Label("更多", systemImage: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showingSourceView) {
                sourceCodeSheet
            }
            .sheet(isPresented: $showSystemLog) {
                SystemLogSheet(logs: systemLogs)
            }
            .sheet(isPresented: $showJsConsole) {
                JsConsoleSheet(logs: jsConsoleLogs)
            }
            .sheet(isPresented: $showDiagnostics) {
                DiagnosticsSheet(items: diagnosticItems)
            }
            .sheet(isPresented: $showChapterList) {
                chapterListSheet
            }
            .sheet(isPresented: $showExploreCategoryPicker) {
                ExploreCategoryPickerSheet(categories: exploreCategories, onSelect: { kind in
                    testInput = "\(kind.title)::\(kind.url)"
                    detectedMode = .explore
                    startTest()
                })
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $loginSource) { src in
                SourceLoginSheet(source: src)
            }
            .sheet(isPresented: $aiFix) {
                AIFixSheet(source: current, report: nil, logs: aiFixLogs, onApplied: {
                    resetTest()
                })
                .environmentObject(store)
            }
            .alert("清除配置变量", isPresented: $clearVarsConfirm) {
                Button("清除", role: .destructive) {
                    SourceVariables.clear(for: source.bookSourceUrl)
                    EngineBackend.dropSession(for: source.bookSourceUrl)
                    resetTest()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("已清除配置变量 (原值会被清掉：书源变量 / 站方变量 / 登录信息)")
            }
            .onChange(of: testInput) { _, newValue in
                detectedMode = DebugMode.detect(newValue)
            }
            .onDisappear {
                cancelTest()
            }
        }
    }

    // MARK: - 顶部（开始测试 / 输入 / 当前模式 / 常见测试值）

    private var headerCard: some View {
        DebugPanelCard(
            title: source.bookSourceName,
            subtitle: "解析模式: 本地解析 · \(Self.typeTitle(source.bookSourceType))",
            systemImage: "testtube.2",
            tint: .accentColor,
            accessory: {
                Button {
                    startTest()
                } label: {
                    Label(isRunningTest ? "正在执行解析链路" : "开始测试", systemImage: "play.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunningTest)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.footnote)
                    TextField("关键词 / URL / ++目录 / --正文", text: $testInput)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { startTest() }
                    if !testInput.isEmpty {
                        Button {
                            testInput = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    if hasExploreUrl {
                        Button {
                            loadExploreCategories()
                            showExploreCategoryPicker = true
                        } label: {
                            Image(systemName: "safari")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("选择发现分类")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

                Text(modeLine)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)

                if testResults.isEmpty && !isRunningTest {
                    Text("填充常见测试值，再按开始执行")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if showQuickActions {
                        quickActionsBar
                    }
                    Text("输入示例: 我的 / https://book.url / 分类::url / ++https://toc.url / --https://content.url")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var quickActionsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                QuickActionChip(title: "我的", icon: "magnifyingglass", color: .blue) {
                    testInput = "我的"
                }
                QuickActionChip(title: "详情 URL", icon: "doc.text", color: .teal) {
                    testInput = "https://"
                }
                QuickActionChip(title: "发现分类", icon: "safari", color: .purple) {
                    loadExploreCategories()
                    showExploreCategoryPicker = true
                }
                QuickActionChip(title: "++目录", icon: "list.bullet", color: .orange) {
                    testInput = "++"
                }
                QuickActionChip(title: "--正文", icon: "doc.plaintext", color: .green) {
                    testInput = "--"
                }
                if hasLoginConfig {
                    QuickActionChip(title: "登录", icon: "person.badge.key", color: .pink) {
                        loginSource = current
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - 测试结果

    private var resultCard: some View {
        DebugPanelCard(
            title: "测试结果",
            subtitle: isRunningTest ? "正在执行解析链路" : headLine,
            systemImage: "checklist",
            tint: .green
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if isRunningTest && testResults.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("正在执行解析链路")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(testResults) { r in
                    TestResultRow(result: r)
                }
            }
        }
    }

    // MARK: - 搜索结果

    private var searchCard: some View {
        DebugPanelCard(
            title: "搜索结果",
            subtitle: "共 \(searchResults.count) 本，点击条目继续详情链路",
            systemImage: "magnifyingglass.circle.fill",
            tint: .blue
        ) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(searchResults) { b in
                    DebugBookPreviewRow(book: b, accent: .blue) {
                        testBook(b)
                    }
                }
            }
        }
    }

    private var exploreCard: some View {
        DebugPanelCard(
            title: "发现结果",
            subtitle: "共 \(exploreResults.count) 本，可继续详情链路",
            systemImage: "safari",
            tint: .purple
        ) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(exploreResults) { b in
                    DebugBookPreviewRow(book: b, accent: .purple) {
                        testBook(b)
                    }
                }
            }
        }
    }

    // MARK: - 书籍详情（DebugInfoRow）

    private func bookDetailCard(_ book: Book) -> some View {
        DebugPanelCard(
            title: "书籍详情",
            subtitle: book.name,
            systemImage: "info.circle",
            tint: .orange
        ) {
            VStack(alignment: .leading, spacing: 6) {
                DebugInfoRow(label: "作者", value: book.author.isEmpty ? "未知" : book.author)
                DebugInfoRow(label: "最新章节", value: book.lastChapter.isEmpty ? "—" : book.lastChapter)
                DebugInfoRow(label: "字数", value: book.wordCount.isEmpty ? "—" : book.wordCount)
                DebugInfoRow(label: "地址", value: book.bookUrl)
            }
        }
    }

    // MARK: - 当前正文片段

    private func contentCard(_ text: String) -> some View {
        DebugPanelCard(
            title: "当前正文片段 · \(chapterTitle)",
            subtitle: chapters.isEmpty ? nil : "\(chapters.count) 章，可继续下钻正文",
            systemImage: "doc.text.below.ecg",
            tint: .indigo,
            accessory: {
                if !chapters.isEmpty {
                    Button {
                        showChapterList = true
                    } label: {
                        Label("查看全部章节", systemImage: "list.bullet.rectangle.fill")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }
        ) {
            Text(Self.preview(text, limit: 800))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    // MARK: - 调试日志（DebugLogRow）

    private var logCard: some View {
        DebugPanelCard(
            title: "调试日志",
            subtitle: "\(logItems.count) 条",
            systemImage: "text.alignleft",
            tint: .gray
        ) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(logItems) { item in
                    DebugLogRow(item: item, timestamp: Self.timeString(item.timestamp, since: startTime))
                }
            }
        }
    }

    // MARK: - 章节列表 / 页源码 / 报告

    private var chapterListSheet: some View {
        NavigationStack {
            Group {
                if chapters.isEmpty {
                    Text("（还没有目录）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(chapters) { c in
                        Button {
                            showChapterList = false
                            runContentForChapter(c)
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(c.index + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, alignment: .trailing)
                                Text(c.title)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        .disabled(isRunningTest)
                    }
                }
            }
            .navigationTitle("全部章节 (\(chapters.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showChapterList = false }
                }
            }
        }
    }

    private var aiFixLogs: [String] {
        logItems.map { "[\(Self.timeString($0.timestamp, since: startTime))] \($0.message)" }
    }

    private var sourceCodeSheet: some View {
        SourceCodeViewerSheet(
            type: sourceViewType,
            content: sourceCodeContent(for: sourceViewType),
            rawContent: sourceViewType == .content ? rawChapterContent : nil,
            parsedContent: sourceCodeParsed(for: sourceViewType)
        )
    }

    private func openSourceView(_ type: SourceViewType) {
        sourceViewType = type
        showingSourceView = true
    }

    private func sourceCodeContent(for type: SourceViewType) -> String {
        switch type {
        case .search: return searchSrc ?? ""
        case .explore: return exploreSrc ?? ""
        case .bookInfo: return bookInfoSrc ?? ""
        case .toc: return tocSrc ?? ""
        case .content: return contentSrc ?? ""
        }
    }

    private func sourceCodeParsed(for type: SourceViewType) -> String {
        switch type {
        case .search:
            return searchResults.map { "\($0.name) · \($0.author) · \($0.bookUrl)" }.joined(separator: "\n")
        case .explore:
            return exploreResults.map { "\($0.name) · \($0.author) · \($0.bookUrl)" }.joined(separator: "\n")
        case .bookInfo:
            guard let b = selectedBook else { return "" }
            return "书名: \(b.name)\n作者: \(b.author)\n最新章节: \(b.lastChapter)\n简介: \(b.intro)"
        case .toc:
            return chapters.prefix(200).map { "\($0.index + 1). \($0.title)  \($0.url)" }.joined(separator: "\n")
        case .content:
            return chapterContent ?? ""
        }
    }

    private func copyReport() {
        UIPasteboard.general.string = reportText()
        copiedReport = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copiedReport = false
        }
    }

    private func reportText() -> String {
        var lines: [String] = []
        lines.append("配置测试报告\n====================\n配置名称: \(source.bookSourceName)")
        lines.append("配置地址: \(source.bookSourceUrl)")
        lines.append("输入: \(testInput)")
        lines.append("")
        lines.append("功能测试结果:")
        lines.append(headLine)
        for r in testResults {
            lines.append("\(r.status.title) \(r.name)  \(Self.fmtDuration(r.duration))  \(r.details)")
        }
        lines.append("")
        lines.append("调试日志:")
        for item in logItems {
            lines.append("[\(Self.timeString(item.timestamp, since: startTime))] \(item.message)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 测试动作（开始 / 取消 / 重置）

    private func startTest() {
        guard !isRunningTest else { return }
        testTask?.cancel()
        testResults = []
        searchResults = []
        exploreResults = []
        selectedBook = nil
        chapters = []
        chapterContent = nil
        rawChapterContent = nil
        searchSrc = nil
        exploreSrc = nil
        bookInfoSrc = nil
        tocSrc = nil
        contentSrc = nil
        logItems = []
        systemLogs = []
        jsConsoleLogs = []
        diagnosticItems = []
        startTime = Date()
        isRunningTest = true

        SourcePageCapture.clear()
        EngineLogPanel.shared.clearLogs()
        DiagLogger.setCaptureEnabled(true)
        DebugCapture.shared.setEnabled(true)

        let runId = UUID()
        activeRunId = runId
        testTask = Task { @MainActor in
            await runTestChain(runId: runId)
        }
    }

    private func cancelTest() {
        testTask?.cancel()
        testTask = nil
        activeRunId = UUID()
        isRunningTest = false
        DiagLogger.setCaptureEnabled(false)
        DebugCapture.shared.setEnabled(false)
    }

    private func resetTest() {
        testTask?.cancel()
        testTask = nil
        activeRunId = UUID()
        isRunningTest = false
        testResults = []
        searchResults = []
        exploreResults = []
        selectedBook = nil
        chapters = []
        chapterContent = nil
        rawChapterContent = nil
        logItems = []
        startTime = nil
        searchSrc = nil
        exploreSrc = nil
        bookInfoSrc = nil
        tocSrc = nil
        contentSrc = nil
        systemLogs = []
        jsConsoleLogs = []
        diagnosticItems = []
        SourcePageCapture.clear()
        DiagLogger.setCaptureEnabled(false)
        DebugCapture.shared.setEnabled(false)
    }

    private func testBook(_ book: Book) {
        guard !isRunningTest else { return }
        testResults.removeAll { $0.name != "搜索" && $0.name != "发现" }
        isRunningTest = true
        startTime = startTime ?? Date()
        let runId = UUID()
        activeRunId = runId
        testTask = Task { @MainActor in
            await runDetailTocContent(book: book)
            guard activeRunId == runId else { return }
            collectCapturedLogs()
            isRunningTest = false
            testTask = nil
        }
    }

    private func runContentForChapter(_ chapter: Chapter) {
        guard !isRunningTest else { return }
        let book = selectedBook
        testTask?.cancel()
        let runId = UUID()
        activeRunId = runId
        isRunningTest = true
        testResults.removeAll { $0.name == "正文内容" }
        testTask = Task { @MainActor in
            await runContentStage(book: book, chapter: chapter)
            guard activeRunId == runId else { return }
            collectCapturedLogs()
            isRunningTest = false
            testTask = nil
        }
    }

    // MARK: - 测试链路

    @MainActor
    private func runTestChain(runId: UUID) async {
        let key = trimmedInput
        switch detectedMode {
        case .search:
            await runSearchChain(keyword: key.isEmpty ? "我的" : key)
        case .explore:
            await runExploreChain(key: key)
        case .bookUrl:
            addLog("开始访问详情页: \(key)", level: .step)
            let book = Book(origin: source.bookSourceUrl, bookUrl: key, name: "")
            selectedBook = book
            await runDetailTocContent(book: book)
        case .toc:
            await runTocChain(url: String(key.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines))
        case .content:
            await runContentChain(url: String(key.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard activeRunId == runId else { return }
        collectCapturedLogs()
        DiagLogger.setCaptureEnabled(false)
        DebugCapture.shared.setEnabled(false)
        isRunningTest = false
        testTask = nil
    }

    @MainActor
    private func runSearchChain(keyword: String) async {
        addLog("开始搜索关键字: \(keyword)", level: .step)
        let searchUrl = (source.searchUrl ?? source.ruleSearch.searchUrl.raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if searchUrl.isEmpty {
            addLog("配置未配置搜索规则", level: .error)
            addLog("配置未配置 searchUrl", level: .error)
        }
        let index = beginStage("搜索")
        let t0 = Date()
        do {
            let result = try await SourceService.shared.searchWithDiag(source: source, keyword: keyword, page: 1)
            searchSrc = SourcePageCapture.page("search")?.body
            searchResults = result.books
            let dt = Date().timeIntervalSince(t0)
            if result.books.isEmpty {
                addLog("搜索结果为空", level: .error)
                addLog("搜索完成但结果为空", level: .error)
                finishStage(index, status: .failed, details: "搜索结果为空", duration: dt)
                markNotSupported(["书籍详情", "目录列表", "正文内容"])
            } else {
                addLog("搜索完成，找到 \(result.books.count) 本", level: .success)
                finishStage(index, status: .success, details: "找到 \(result.books.count) 本书", duration: dt)
                if let first = result.books.first {
                    addLog("继续测试第一本书的详情流程...", level: .info)
                    await runDetailTocContent(book: first)
                }
            }
        } catch {
            let msg = Self.shortError(error)
            addLog("搜索失败: \(msg)", level: .error)
            finishStage(index, status: .failed, details: msg, duration: Date().timeIntervalSince(t0))
            markNotSupported(["书籍详情", "目录列表", "正文内容"])
        }
    }

    @MainActor
    private func runExploreChain(key: String) async {
        let parts = key.components(separatedBy: "::")
        let url = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        addLog("开始解析发现页: \(url)", level: .step)
        let index = beginStage("发现")
        let t0 = Date()
        do {
            let result = try await SourceService.shared.exploreWithDiag(source: source, kindUrl: url, page: 1)
            exploreSrc = SourcePageCapture.page("discover")?.body
            exploreResults = result.books
            let dt = Date().timeIntervalSince(t0)
            if result.books.isEmpty {
                addLog("发现结果为空", level: .error)
                addLog("发现页解析完成但为空", level: .error)
                finishStage(index, status: .failed, details: "发现结果为空", duration: dt)
                markNotSupported(["书籍详情", "目录列表", "正文内容"])
            } else {
                addLog("发现页解析完成，\(result.books.count) 本", level: .success)
                finishStage(index, status: .success, details: "找到 \(result.books.count) 本书", duration: dt)
                if let first = result.books.first {
                    addLog("继续测试第一本书的详情流程...", level: .info)
                    await runDetailTocContent(book: first)
                }
            }
        } catch {
            let msg = Self.shortError(error)
            addLog("发现功能失败: \(msg)", level: .error)
            finishStage(index, status: .failed, details: msg, duration: Date().timeIntervalSince(t0))
            markNotSupported(["书籍详情", "目录列表", "正文内容"])
        }
    }

    @MainActor
    private func runDetailTocContent(book: Book) async {
        // ① 详情
        addLog("开始解析详情页", level: .step)
        addLog("[CHAIN-DIAG] chainBookInfo input: bid=\(book.bookUrl)", level: .data)
        let infoRule = [source.ruleBookInfo.name.raw, source.ruleBookInfo.author.raw, source.ruleBookInfo.tocUrl.raw]
            .compactMap { $0 }.joined()
        if infoRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addLog("未配置详情规则", level: .error)
            addLog("配置未配置 ruleBookInfo 和 ruleSearch", level: .error)
            addLog("ruleBookInfo 缺失，按空详情规则解析并保留已有字段", level: .step)
        }
        let detailIndex = beginStage("书籍详情")
        let t0 = Date()
        var detailBook = book
        do {
            let info = try await SourceService.shared.bookInfo(source: source, bookUrl: book.bookUrl, fallback: book)
            bookInfoSrc = SourcePageCapture.page("detail")?.body
            detailBook = info
            selectedBook = info
            addLog("[CHAIN-DIAG] chainBookInfo output: qdBookId=\(info.bookUrl)", level: .data)
            addLog("详情页解析完成", level: .success)
            addLog("  最新章节: \(info.lastChapter)", level: .info)
            let author = info.author.isEmpty ? "未知" : info.author
            let latest = info.lastChapter.isEmpty ? "" : "  最新章节: \(info.lastChapter)"
            finishStage(detailIndex, status: .success, details: "作者：\(author)\(latest)", duration: Date().timeIntervalSince(t0))
        } catch {
            let msg = Self.shortError(error)
            addLog("详情解析失败: \(msg)", level: .error)
            finishStage(detailIndex, status: .failed, details: msg, duration: Date().timeIntervalSince(t0))
            markNotSupported(["目录列表", "正文内容"])
            return
        }

        // ② 目录
        addLog("开始解析目录页", level: .step)
        addLog("[CHAIN-DIAG] chainChapterList input: qdBookId=\(detailBook.bookUrl)", level: .data)
        let tocRule = [source.ruleToc.chapterList.raw, source.ruleToc.chapterName.raw, source.ruleToc.chapterUrl.raw]
            .compactMap { $0 }.joined()
        if tocRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addLog("未配置目录规则", level: .error)
            addLog("配置未配置 ruleToc", level: .error)
        }
        let tocIndex = beginStage("目录列表")
        let t1 = Date()
        var got: [Chapter] = []
        do {
            let tocURL = detailBook.tocUrl.isEmpty ? detailBook.bookUrl : detailBook.tocUrl
            let list = try await SourceService.shared.toc(source: source, tocUrl: tocURL, bookUrl: detailBook.bookUrl, book: detailBook)
            tocSrc = SourcePageCapture.page("toc")?.body
            chapters = list
            got = list
            let dt = Date().timeIntervalSince(t1)
            if list.isEmpty {
                addLog("目录解析完成但为空", level: .error)
                finishStage(tocIndex, status: .failed, details: "目录解析完成但为空", duration: dt)
                markNotSupported(["正文内容"])
                return
            }
            addLog("目录页解析完成，共 \(list.count) 章", level: .success)
            finishStage(tocIndex, status: .success, details: "共 \(list.count) 章", duration: dt)
        } catch {
            let msg = Self.shortError(error)
            addLog("目录解析失败: \(msg)", level: .error)
            finishStage(tocIndex, status: .failed, details: msg, duration: Date().timeIntervalSince(t1))
            markNotSupported(["正文内容"])
            return
        }

        // ③ 正文（第一章）
        guard let chapter = got.first(where: { !$0.isVolume }) ?? got.first else {
            markNotSupported(["正文内容"])
            return
        }
        await runContentStage(book: detailBook, chapter: chapter)
    }

    @MainActor
    private func runTocChain(url: String) async {
        guard !url.isEmpty else {
            addLog("目录地址是空的", level: .error)
            return
        }
        addLog("开始访问目录页: \(url)", level: .step)
        let index = beginStage("目录列表")
        let t0 = Date()
        do {
            let list = try await SourceService.shared.toc(source: source, tocUrl: url, bookUrl: url, book: nil)
            tocSrc = SourcePageCapture.page("toc")?.body
            chapters = list
            let dt = Date().timeIntervalSince(t0)
            if list.isEmpty {
                addLog("目录解析完成但为空", level: .error)
                finishStage(index, status: .failed, details: "目录解析完成但为空", duration: dt)
                markNotSupported(["正文内容"])
                return
            }
            addLog("目录页解析完成，共 \(list.count) 章", level: .success)
            finishStage(index, status: .success, details: "共 \(list.count) 章", duration: dt)
            if let chapter = list.first(where: { !$0.isVolume }) ?? list.first {
                await runContentStage(book: nil, chapter: chapter)
            } else {
                markNotSupported(["正文内容"])
            }
        } catch {
            let msg = Self.shortError(error)
            addLog("目录解析失败: \(msg)", level: .error)
            finishStage(index, status: .failed, details: msg, duration: Date().timeIntervalSince(t0))
            markNotSupported(["正文内容"])
        }
    }

    @MainActor
    private func runContentChain(url: String) async {
        guard !url.isEmpty else {
            addLog("正文地址是空的", level: .error)
            return
        }
        addLog("开始访问正文页: \(url)", level: .step)
        await runContentStage(book: nil, chapter: Chapter(url: url, title: "正文", index: 0))
    }

    @MainActor
    private func runContentStage(book: Book?, chapter: Chapter) async {
        addLog("开始解析正文页: \(chapter.url)", level: .step)
        let contentRule = [source.ruleContent.content.raw, source.ruleContent.title.raw]
            .compactMap { $0 }.joined()
        if contentRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addLog("未配置正文规则", level: .error)
            addLog("配置未配置 ruleContent", level: .error)
        }
        let index = beginStage("正文内容")
        let t0 = Date()
        do {
            let content = try await SourceService.shared.content(source: source, chapter: chapter, book: book)
            contentSrc = SourcePageCapture.page("content")?.body
            rawChapterContent = DebugCapture.shared.consumeLastRawContent() ?? content.content
            addLog("content.payload.received", level: .data)
            chapterContent = content.content
            addLog("content.stateAssign", level: .data)
            let n = content.content.count
            let dt = Date().timeIntervalSince(t0)
            if n < 10 {
                addLog("正文内容过短: \(n)", level: .error)
                finishStage(index, status: .failed, details: "正文内容过短: \(n)", duration: dt)
            } else {
                addLog("正文页解析完成，\(n) 字", level: .success)
                finishStage(index, status: .success, details: "\(n) 字", duration: dt)
            }
        } catch {
            let msg = Self.shortError(error)
            addLog("正文解析失败: \(msg)", level: .error)
            finishStage(index, status: .failed, details: msg, duration: Date().timeIntervalSince(t0))
        }
    }

    // MARK: - 小工具

    private func addLog(_ message: String, level: LogLevel = .info) {
        logItems.append(DebugLogItem(timestamp: Date(), message: message, level: level))
    }

    private func beginStage(_ name: String) -> Int {
        testResults.append(TestResultItem(name: name, status: .testing, details: "", duration: 0))
        return testResults.count - 1
    }

    private func finishStage(_ index: Int, status: TestStatus, details: String, duration: TimeInterval) {
        guard testResults.indices.contains(index) else { return }
        testResults[index].status = status
        testResults[index].details = details
        testResults[index].duration = duration
    }

    private func markNotSupported(_ names: [String]) {
        for name in names {
            testResults.append(TestResultItem(name: name, status: .notSupported, details: "", duration: 0))
        }
    }

    private func collectCapturedLogs() {
        systemLogs = DiagLogger.consumeCapturedLogs().map { entry in
            SystemLogItem(
                timestamp: entry.timestamp,
                level: Self.logLevel(entry.level),
                module: entry.module.rawValue,
                message: entry.message
            )
        }
        jsConsoleLogs = DebugCapture.shared.consumeJsConsoleLogs().map { line in
            JsConsoleLogItem(timestamp: Date(), message: line)
        }
        diagnosticItems = EngineLogPanel.shared.recentLogs
    }

    private func loadExploreCategories() {
        Task { @MainActor in
            let dto = try? await SourceService.shared.exploreKinds(source: source, force: true)
            exploreCategories = (dto?.kinds ?? []).filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    static func logLevel(_ level: DiagLogger.Level) -> LogLevel {
        switch level {
        case .debug: return .data
        case .info: return .info
        case .warning: return .step
        case .error: return .error
        case .none: return .info
        }
    }

    static func shortError(_ error: Error) -> String {
        let s = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func timeString(_ date: Date, since start: Date?) -> String {
        let base = start ?? date
        let t = max(0, date.timeIntervalSince(base))
        let minutes = Int(t) / 60
        let seconds = Int(t) % 60
        let millis = Int((t - Double(Int(t))) * 1000)
        return String(format: "%02d:%02d.%03d", minutes, seconds, millis)
    }

    static func fmtDuration(_ seconds: TimeInterval) -> String {
        if seconds >= 1 { return String(format: "%.2fs", seconds) }
        return "\(Int((seconds * 1000).rounded()))ms"
    }

    static func preview(_ text: String, limit: Int) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count <= limit ? t : String(t.prefix(limit)) + "…"
    }

    static func typeTitle(_ t: Int) -> String {
        switch t {
        case 1: return "图片"
        case 2: return "音频"
        case 3: return "视频"
        default: return "文本"
        }
    }
}

// MARK: - 组件（Leaflow 同名）

/// 卡片容器（title / subtitle / systemImage / tint / accessory / content）
struct DebugPanelCard<Accessory: View, Content: View>: View {
    let title: String
    let subtitle: String?
    let systemImage: String?
    let tint: Color
    let accessory: Accessory
    let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        tint: Color = .accentColor,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.tint = tint
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let systemImage = systemImage {
                    Image(systemName: systemImage)
                        .font(.subheadline)
                        .foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                accessory
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

extension DebugPanelCard where Accessory == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        tint: Color = .accentColor,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage, tint: tint, accessory: { EmptyView() }, content: content)
    }
}

struct QuickActionChip: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(color.opacity(0.14), in: Capsule())
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}

struct TestResultRow: View {
    let result: TestResultItem

    private var statusColor: Color {
        switch result.status {
        case .success: return .green
        case .failed: return .red
        case .notSupported: return .orange
        case .testing: return .blue
        case .notTested: return .secondary
        }
    }

    private var statusIcon: String? {
        switch result.status {
        case .success: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .notSupported: return "bolt.circle.fill"
        case .testing: return nil
        case .notTested: return "circle"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if let icon = statusIcon {
                Image(systemName: icon)
                    .foregroundStyle(statusColor)
                    .font(.system(size: 15))
            } else {
                ProgressView().controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(result.name)
                        .font(.caption.weight(.semibold))
                    if !result.details.isEmpty {
                        Text(result.details)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Text(statusText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(statusColor)
                }
            }
        }
    }

    private var statusText: String {
        switch result.status {
        case .success: return "通过 \(SourceFullTestView.fmtDuration(result.duration))"
        case .failed: return "失败"
        case .notSupported: return "⚠️ 不支持"
        case .testing: return "测试中"
        case .notTested: return "未测试"
        }
    }
}

struct DebugBookPreviewRow: View {
    let book: Book
    let accent: Color
    let action: (() -> Void)?

    private var meta: String {
        [book.author, book.kind, book.lastChapter].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        Button {
            action?()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "book.closed.fill")
                    .foregroundStyle(accent)
                    .font(.footnote)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.name.isEmpty ? "（无书名）" : book.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Text(book.bookUrl)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

struct DebugInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.caption2)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}

struct DebugLogRow: View {
    let item: DebugLogItem
    let timestamp: String

    private var color: Color {
        switch item.level {
        case .error: return .red
        case .success: return .green
        case .step: return .blue
        case .data: return .secondary
        case .info: return .primary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text("[\(timestamp)]")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(item.message)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor.opacity(0.18) : Color(.secondarySystemBackground), in: Capsule())
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct SystemLogFilterBar: View {
    let totalCount: Int
    let options: [SystemLogFilterOption]
    @Binding var filterLevel: LogLevel?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "全部 (\(totalCount))", isSelected: filterLevel == nil) {
                    filterLevel = nil
                }
                ForEach(options) { option in
                    FilterChip(title: "\(option.level?.emoji ?? "") (\(option.count))", isSelected: filterLevel == option.level) {
                        filterLevel = option.level
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }
}

struct SystemLogBody: View {
    let logs: [SystemLogItem]
    @Binding var triggerFind: Bool

    var body: some View {
        SystemLogTextView(logs: logs, triggerFind: $triggerFind)
    }
}

struct SystemLogSheetContent: View {
    let totalCount: Int
    let filteredLogs: [SystemLogItem]
    let filterOptions: [SystemLogFilterOption]
    @Binding var filterLevel: LogLevel?
    @Binding var triggerFind: Bool

    var body: some View {
        VStack(spacing: 0) {
            SystemLogFilterBar(totalCount: totalCount, options: filterOptions, filterLevel: $filterLevel)
            Divider()
            if filteredLogs.isEmpty {
                Text("系统内部日志将显示在此处")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SystemLogBody(logs: filteredLogs, triggerFind: $triggerFind)
            }
        }
    }
}

struct SystemLogToolbarModifier: ViewModifier {
    let hasLogs: Bool
    @Binding var triggerFind: Bool
    let copyLogs: () -> Void
    let close: () -> Void

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    copyLogs()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(!hasLogs)
                .accessibilityLabel("复制")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    triggerFind = true
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .disabled(!hasLogs)
                .accessibilityLabel("查找")
                Button("关闭") {
                    close()
                }
            }
        }
    }
}

struct SystemLogTextView: UIViewRepresentable {
    let logs: [SystemLogItem]
    @Binding var triggerFind: Bool

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.alwaysBounceVertical = true
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.backgroundColor = .systemBackground
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 16, right: 10)
        tv.isFindInteractionEnabled = true
        tv.attributedText = attributedText()
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        let text = attributedText()
        if uiView.attributedText != text {
            uiView.attributedText = text
        }
        if triggerFind {
            uiView.findInteraction?.presentFindNavigator(showingReplace: false)
            DispatchQueue.main.async {
                triggerFind = false
            }
        }
    }

    private func attributedText() -> NSAttributedString {
        let out = NSMutableAttributedString()
        let font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        for item in logs {
            let line = "[\(TestTimeFormat.formatter.string(from: item.timestamp))] \(item.level.emoji) [\(item.module)] \(item.message)\n"
            out.append(NSAttributedString(string: line, attributes: [
                .font: font,
                .foregroundColor: Self.uiColor(item.level)
            ]))
        }
        return out
    }

    static func uiColor(_ level: LogLevel) -> UIColor {
        switch level {
        case .error: return .systemRed
        case .success: return .systemGreen
        case .step: return .systemOrange
        case .data: return .systemBlue
        case .info: return .label
        }
    }
}

struct SystemLogSheet: View {
    let logs: [SystemLogItem]
    @Environment(\.dismiss) private var dismiss
    @State private var filterLevel: LogLevel? = nil
    @State private var triggerFind = false

    private var filteredLogs: [SystemLogItem] {
        guard let filterLevel = filterLevel else { return logs }
        return logs.filter { $0.level == filterLevel }
    }

    private var filterOptions: [SystemLogFilterOption] {
        var counts: [LogLevel: Int] = [:]
        for log in logs { counts[log.level, default: 0] += 1 }
        let order: [LogLevel] = [.data, .info, .step, .success, .error]
        return order.compactMap { level in
            guard let count = counts[level], count > 0 else { return nil }
            return SystemLogFilterOption(level: level, count: count)
        }
    }

    var body: some View {
        NavigationStack {
            SystemLogSheetContent(
                totalCount: logs.count,
                filteredLogs: filteredLogs,
                filterOptions: filterOptions,
                filterLevel: $filterLevel,
                triggerFind: $triggerFind
            )
            .navigationTitle("系统日志 (\(logs.count))")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(SystemLogToolbarModifier(
                hasLogs: !logs.isEmpty,
                triggerFind: $triggerFind,
                copyLogs: {
                    let text = logs.map { "[\(TestTimeFormat.formatter.string(from: $0.timestamp))] \($0.level.emoji) [\($0.module)] \($0.message)" }.joined(separator: "\n")
                    UIPasteboard.general.string = text
                },
                close: { dismiss() }
            ))
        }
    }
}

struct JsConsoleTextView: UIViewRepresentable {
    let logs: [JsConsoleLogItem]
    @Binding var triggerFind: Bool

    private func renderedText() -> String {
        logs.map { "[\(TestTimeFormat.formatter.string(from: $0.timestamp))] \($0.message)" }.joined(separator: "\n")
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.alwaysBounceVertical = true
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.backgroundColor = .systemBackground
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 16, right: 10)
        tv.isFindInteractionEnabled = true
        tv.text = renderedText()
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        let text = renderedText()
        if uiView.text != text {
            uiView.text = text
        }
        if triggerFind {
            uiView.findInteraction?.presentFindNavigator(showingReplace: false)
            DispatchQueue.main.async {
                triggerFind = false
            }
        }
    }
}

struct JsConsoleSheet: View {
    let logs: [JsConsoleLogItem]
    @Environment(\.dismiss) private var dismiss
    @State private var triggerFind = false

    var body: some View {
        NavigationStack {
            Group {
                if logs.isEmpty {
                    Text("配置 JS 代码中的 console.log 输出将显示在此处")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    JsConsoleTextView(logs: logs, triggerFind: $triggerFind)
                }
            }
            .navigationTitle("JS控制台 (\(logs.count))")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(SystemLogToolbarModifier(
                hasLogs: !logs.isEmpty,
                triggerFind: $triggerFind,
                copyLogs: {
                    let text = logs.map { "[\(TestTimeFormat.formatter.string(from: $0.timestamp))] \($0.message)" }.joined(separator: "\n")
                    UIPasteboard.general.string = text
                },
                close: { dismiss() }
            ))
        }
    }
}

struct DiagnosticsSheet: View {
    let items: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    Text("条，按时间顺序记录关键步骤")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(items.indices, id: \.self) { i in
                                Text(items[i])
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(Self.isError(items[i]) ? .red : .primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle("诊断时间线 (\(items.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    static func isError(_ line: String) -> Bool {
        line.contains("失败") || line.contains("❌") || line.contains("错误") || line.contains("error")
    }
}

struct SourceCodeTextView: UIViewRepresentable {
    let text: String
    @Binding var triggerFind: Bool

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.alwaysBounceVertical = true
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.backgroundColor = .systemBackground
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 16, right: 10)
        tv.isFindInteractionEnabled = true
        tv.text = text
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
        if triggerFind {
            uiView.findInteraction?.presentFindNavigator(showingReplace: false)
            DispatchQueue.main.async {
                triggerFind = false
            }
        }
    }
}

struct SourceCodeViewerSheet: View {
    let type: SourceViewType
    let content: String
    let rawContent: String?
    let parsedContent: String?
    @Environment(\.dismiss) private var dismiss
    @State private var triggerFind = false
    @State private var selectedTab: ContentTab = .rawResponse

    private static let limit = 20000

    private var currentText: String {
        switch selectedTab {
        case .rawResponse: return content
        case .rawContent: return rawContent ?? "（未采集到原始内容）"
        case .parsed: return parsedContent ?? "（无解析结果）"
        }
    }

    private var shownText: String {
        let t = currentText
        return t.count > Self.limit ? String(t.prefix(Self.limit)) : t
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("内容", selection: $selectedTab) {
                    ForEach(ContentTab.allCases, id: \.self) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 6)

                if currentText.count > Self.limit {
                    Text("内容过长，仅显示前 \(Self.limit) 字符）。可点击「复制」获取完整内容。")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }

                Divider()
                SourceCodeTextView(text: shownText, triggerFind: $triggerFind)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("\(type.title) (\(currentText.count) 字)")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(SystemLogToolbarModifier(
                hasLogs: !currentText.isEmpty,
                triggerFind: $triggerFind,
                copyLogs: { UIPasteboard.general.string = currentText },
                close: { dismiss() }
            ))
        }
    }
}

struct ExploreCategoryPickerSheet: View {
    let categories: [SourceService.KindDTO]
    let onSelect: (SourceService.KindDTO) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var shown: [SourceService.KindDTO] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return categories }
        return categories.filter { $0.title.lowercased().contains(kw) || $0.url.lowercased().contains(kw) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if shown.isEmpty {
                    Text("没有匹配的分组")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(shown.indices, id: \.self) { i in
                        let kind = shown[i]
                        Button {
                            onSelect(kind)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title.isEmpty ? "发现" : kind.title)
                                    .font(.subheadline)
                                Text(kind.url)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择发现分类 (\(categories.count))")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索分类")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
