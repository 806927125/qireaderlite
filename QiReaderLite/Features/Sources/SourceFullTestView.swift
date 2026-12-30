import SwiftUI
import UIKit

// ⭐⭐⭐⭐⭐ 搬 Leaflow 的「配置测试」页（`SourceFullTestView.swift` · build 1066 · 2026-12-30）⭐⭐⭐⭐⭐
//   用户：「这个怎么没移植过来」（附 Leaflow 配置测试页截图）
//   页面结构 / 文案全部按 Leaflow 原版（从 IPA 导出的字面量）：
//     · 顶部：开始测试（play.circle.fill）+ 配置名 + 解析模式 + 输入框（关键词 / URL / ++目录 / --正文）+ 当前模式
//     · 测试结果：通过 N · 失败 M · 耗时 …；搜索 / 书籍详情 / 目录列表 / 正文内容 各带 ✅/❌ + 摘要 + 耗时
//     · 搜索结果：共 N 本，点击条目继续详情链路
//     · 当前正文片段 · 章节 + 查看全部章节
//     · 更多菜单：搜索页源码 / 发现页源码 / 详情页源码 / 目录页源码 / 正文页源码
//                 + JS控制台 (N) + 系统日志 (N) + 诊断时间线 (N)
//                 + 复制测试报告 / 重置测试 / 清除配置变量

struct SourceFullTestView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss
    @State private var model: SourceFullTestModel
    /// ⭐ 轻阅保留的「AI 修源」入口（build 1069）：带本源这一轮调试日志
    @State private var aiFix = false
    @State private var pageSheet: SourcePageCapture.Page?
    @State private var pageKind = ""
    @State private var pageTitle = ""
    @State private var showJSConsole = false
    @State private var showSystemLog = false
    @State private var showTimeline = false
    @State private var showChapters = false
    @State private var showExplorePicker = false
    @State private var clearVarsConfirm = false
    @State private var copied = false

    init(source: BookSource) {
        _model = State(initialValue: SourceFullTestModel(source: source))
    }

    private var current: BookSource { store.source(id: model.source.bookSourceUrl) ?? model.source }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    headCard
                    if !model.stages.isEmpty || model.running { resultCard }
                    if !model.books.isEmpty { searchCard }
                    if !model.contentText.isEmpty { contentCard }
                }
                .padding(14)
            }
            .navigationTitle(model.source.bookSourceName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        model.cancel()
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
                        // ── 五份页源码（原始响应）
                        ForEach(Self.pageItems, id: \.kind) { item in
                            Button { openPage(item.kind, item.title) } label: {
                                Label(item.title, systemImage: "doc.text.magnifyingglass")
                            }
                            .disabled(SourcePageCapture.page(item.kind) == nil)
                        }
                        Divider()
                        Button { showJSConsole = true } label: {
                            Label("JS控制台 (\(model.jsLogs.count))", systemImage: "terminal")
                        }
                        Button { showSystemLog = true } label: {
                            Label("系统日志 (\(model.systemLogs.count))", systemImage: "list.bullet.rectangle")
                        }
                        Button { showTimeline = true } label: {
                            Label("诊断时间线 (\(model.timelineLogs.count))", systemImage: "chart.bar.doc.horizontal")
                        }
                        Divider()
                        Button { copyReport() } label: {
                            Label(copied ? "已复制" : "复制测试报告", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        Button { model.reset() } label: {
                            Label("重置测试", systemImage: "arrow.counterclockwise")
                        }
                        Button(role: .destructive) { clearVarsConfirm = true } label: {
                            Label("清除配置变量", systemImage: "xmark.circle")
                        }
                    } label: {
                        Label("更多", systemImage: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $pageSheet) { page in
                FullTestSourceSheet(title: pageTitle, text: page.body, status: page.status,
                                    bytes: page.bytes, url: page.finalURL)
            }
            .sheet(isPresented: $showSystemLog) {
                FullTestSystemLogSheet(model: model)
            }
            .sheet(isPresented: $showJSConsole) {
                FullTestJSConsoleSheet(lines: model.jsLogs)
            }
            .sheet(isPresented: $showTimeline) {
                FullTestTimelineSheet(logs: model.timelineLogs)
            }
            .sheet(isPresented: $showChapters) {
                FullTestChapterSheet(chapters: model.chapters)
            }
            .sheet(isPresented: $showExplorePicker) {
                explorePicker
            }
            .alert("清除配置变量", isPresented: $clearVarsConfirm) {
                Button("清除", role: .destructive) {
                    SourceVariables.clear(for: model.source.bookSourceUrl)
                    EngineBackend.dropSession(for: model.source.bookSourceUrl)
                    model.reset()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("已清除配置变量 (原值会被清掉：书源变量 / 站方变量 / 登录信息)")
            }
            // ⭐ 轻阅保留：AI 修源（Leaflow 没有）—— 输入 = 书源 + 本轮系统日志
            .sheet(isPresented: $aiFix) {
                AIFixSheet(source: current, report: nil, logs: model.timelineLogs, onApplied: {
                    model.reset()
                })
                .environmentObject(store)
            }
            .onDisappear { model.cancel() }
        }
    }

    // MARK: - 顶部

    private var headCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                model.start()
            } label: {
                Label(model.running ? "正在执行解析链路" : "开始测试", systemImage: "play.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(model.running)

            Text(model.source.bookSourceName)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("解析模式: 本地解析 · \(Self.typeTitle(model.source.bookSourceType))")
                .font(.caption2)
                .foregroundStyle(Theme.sub)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.sub)
                    .font(.footnote)
                TextField("关键词 / URL / ++目录 / --正文", text: $model.input)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { model.start() }
                if !model.input.isEmpty {
                    Button { model.input = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.sub)
                    }
                    .buttonStyle(.plain)
                }
                if let ex = model.source.exploreUrl, !ex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        model.loadExploreKinds()
                        showExplorePicker = true
                    } label: {
                        Image(systemName: "safari")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选择发现分类")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Terminal.glass2, in: RoundedRectangle(cornerRadius: 10))

            Text(model.modeLine)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.accent)

            if model.stages.isEmpty && !model.running {
                Text("填充常见测试值，再按开始执行")
                    .font(.caption2)
                    .foregroundStyle(Theme.sub)
                Text("输入示例: 我的 / https://book.url / 分类::url / ++https://toc.url / --https://content.url")
                    .font(.caption2.monospaced())
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: - 测试结果

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("测试结果")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(model.headLine)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(model.failed == 0 ? .green : .orange)
            }
            if model.running && model.stages.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在执行解析链路")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                }
            }
            ForEach(model.stages) { s in
                stageRow(s)
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    private func stageRow(_ s: FullTestStage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: s.ok ? "checkmark.circle.fill" : (s.skipped ? "bolt.circle.fill" : "xmark.octagon.fill"))
                .foregroundStyle(s.ok ? .green : (s.skipped ? .orange : .red))
                .font(.system(size: 15))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s.kind.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    if s.ok, !s.summary.isEmpty {
                        Text(s.summary)
                            .font(.caption2)
                            .foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Text(s.skipped ? "⚠️ 不支持" : (s.ok ? "通过 \(SourceFullTestModel.fmtMS(s.ms))" : "失败"))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(s.ok ? .green : (s.skipped ? .orange : .red))
                }
                if !s.ok && !s.error.isEmpty {
                    Text(s.error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - 搜索结果

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass.circle.fill")
                    .foregroundStyle(Theme.accent)
                Text("搜索结果")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
            }
            Text("共 \(model.books.count) 本，点击条目继续详情链路")
                .font(.caption2)
                .foregroundStyle(Theme.sub)
            ForEach(model.books) { b in
                Button {
                    model.test(book: b)
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Text(bookMeta(b))
                                .font(.caption2)
                                .foregroundStyle(Theme.sub)
                                .lineLimit(2)
                            Text(b.bookUrl)
                                .font(.caption2.monospaced())
                                .foregroundStyle(Theme.sub)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .disabled(model.running)
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    private func bookMeta(_ b: Book) -> String {
        var parts: [String] = []
        if !b.author.isEmpty { parts.append(b.author) }
        if !b.sourceName.isEmpty { parts.append(b.sourceName) }
        if !b.kind.isEmpty { parts.append(b.kind) }
        if !b.lastChapter.isEmpty { parts.append(b.lastChapter) }
        return parts.joined(separator: " · ")
    }

    // MARK: - 当前正文片段

    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text.below.ecg")
                    .foregroundStyle(Theme.accent)
                Text("当前正文片段 · \(model.contentTitle)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer()
            }
            if !model.chapters.isEmpty {
                Button {
                    showChapters = true
                } label: {
                    Label("查看全部章节（\(model.chapters.count) 章，可继续下钻正文）", systemImage: "list.bullet.rectangle.fill")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            Text(Self.preview(model.contentText, limit: 800))
                .font(.caption)
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: - 发现分类选择

    private var explorePicker: some View {
        NavigationStack {
            Group {
                if model.exploreKinds.isEmpty {
                    Text("没有可用的发现分类")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(Array(model.exploreKinds.enumerated()), id: \.offset) { _, kind in
                        Button {
                            showExplorePicker = false
                            model.input = "\(kind.title)::\(kind.url)"
                            model.start()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title.isEmpty ? "发现" : kind.title)
                                    .font(.subheadline)
                                Text(kind.url)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(Theme.sub)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择发现分类 (\(model.exploreKinds.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { showExplorePicker = false } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.loadExploreKinds()
                    } label: { Image(systemName: "arrow.clockwise") }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 动作

    private static let pageItems: [(kind: String, title: String)] = [
        ("search", "搜索页源码"), ("discover", "发现页源码"), ("detail", "详情页源码"),
        ("toc", "目录页源码"), ("content", "正文页源码"),
    ]

    private func openPage(_ kind: String, _ title: String) {
        guard let p = SourcePageCapture.page(kind) else { return }
        pageKind = kind
        pageTitle = title
        pageSheet = p
    }

    private func copyReport() {
        UIPasteboard.general.string = model.reportText()
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private static func preview(_ text: String, limit: Int) -> String {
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

// MARK: - 页源码查看器（内容过长时截断 + 提示复制完整内容）

struct FullTestSourceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let text: String
    let status: String
    let bytes: Int
    let url: String
    @State private var copied = false

    private static let limit = 20000

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(status.isEmpty ? "状态 —" : "状态 \(status)")
                    Text("· \(bytes) 字节")
                    Spacer()
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.sub)
                .padding(.horizontal, 12).padding(.top, 6)
                if !url.isEmpty {
                    Text(url)
                        .font(.caption2.monospaced())
                        .foregroundStyle(Theme.sub)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 6)
                }
                Divider()
                if text.count > Self.limit {
                    Text("内容过长，仅显示前 \(Self.limit) 字符）。可点击「复制」获取完整内容。")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                }
                FullTestMonoText(text: text.count > Self.limit ? String(text.prefix(Self.limit)) : text)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("\(title) (\(text.count) 字)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
            }
        }
    }
}

struct FullTestMonoText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.alwaysBounceVertical = true
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.backgroundColor = .systemBackground
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 16, right: 10)
        tv.text = text
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text { uiView.text = text }
    }
}

// MARK: - 系统日志（级别筛选 + 搜索；对齐 Leaflow 截图）

struct FullTestSystemLogSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: SourceFullTestModel
    @State private var filter: DiagLogger.Level?
    @State private var keyword = ""
    @State private var showSearch = false
    @State private var copied = false

    private var entries: [DiagLogger.CapturedLogEntry] { model.systemLogs }
    private var counts: [DiagLogger.Level: Int] {
        var out: [DiagLogger.Level: Int] = [:]
        for e in entries { out[e.level, default: 0] += 1 }
        return out
    }
    private var shown: [DiagLogger.CapturedLogEntry] {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { e in
            if let filter, e.level != filter { return false }
            if kw.isEmpty { return true }
            return e.message.lowercased().contains(kw) || e.module.rawValue.lowercased().contains(kw)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showSearch {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.footnote)
                        TextField("搜索日志", text: $keyword)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !keyword.isEmpty {
                            Button { keyword = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 12).padding(.top, 8)
                }

                // 级别胶囊（同 Leaflow 截图：全部 (N) / 放大镜 N / ℹ️ N / ⚠️ N / ❌ N）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("全部", entries.count, nil, tint: .blue)
                        ForEach([DiagLogger.Level.debug, .info, .warning, .error], id: \.self) { lv in
                            if (counts[lv] ?? 0) > 0 || filter == lv {
                                chip(lv.emoji, counts[lv] ?? 0, lv, tint: color(lv))
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                }
                Divider()
                if entries.isEmpty {
                    Text("系统内部日志将显示在此处")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(shown.indices, id: \.self) { i in
                                let e = shown[i]
                                Text(model.systemLogLine(e))
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(color(e.level))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle("系统日志 (\(entries.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        UIPasteboard.general.string = entries.map { model.systemLogLine($0) }.joined(separator: "\n")
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.copy")
                    }
                    .accessibilityLabel("复制系统日志")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSearch.toggle()
                        if !showSearch { keyword = "" }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索日志")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func chip(_ title: String, _ count: Int, _ lv: DiagLogger.Level?, tint: Color) -> some View {
        Button {
            filter = lv
        } label: {
            Text("\(title) (\(count))")
                .font(.caption.weight(filter == lv ? .semibold : .regular))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(filter == lv ? tint.opacity(0.16) : Color(.secondarySystemBackground), in: Capsule())
                .foregroundStyle(filter == lv ? tint : .primary)
        }
        .buttonStyle(.plain)
    }

    private func color(_ lv: DiagLogger.Level) -> Color {
        switch lv {
        case .error: return .red
        case .warning: return .orange
        case .info: return .green
        case .debug: return .primary
        case .none: return .primary
        }
    }
}

// MARK: - JS 控制台

struct FullTestJSConsoleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let lines: [String]

    var body: some View {
        NavigationStack {
            Group {
                if lines.isEmpty {
                    Text("配置 JS 代码中的 console.log 输出将显示在此处")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(lines.indices, id: \.self) { i in
                                Text(lines[i])
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle("JS 控制台 (\(lines.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

// MARK: - 诊断时间线

struct FullTestTimelineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let logs: [String]

    private var groups: [EngineLogTimeline.Group] { EngineLogTimeline.groups(logs) }
    private var timings: [(step: String, ms: Int)] { EngineLogTimeline.timings(logs) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !timings.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("分步耗时")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            let recent = Array(timings.reversed().prefix(12))
                            ForEach(recent.indices, id: \.self) { i in
                                HStack {
                                    Text(recent[i].step).font(.caption.weight(.medium)).foregroundStyle(Theme.ink)
                                        .frame(width: 52, alignment: .leading)
                                    Text(EngineLogTimeline.fmtMS(recent[i].ms))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(recent[i].ms >= 3000 ? .orange : Theme.sub)
                                    Spacer()
                                }
                            }
                        }
                        .padding(12)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
                    }
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(g.id).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                                Text("\(g.lines.count) 条").font(.caption2).foregroundStyle(Theme.sub)
                                Spacer()
                            }
                            ForEach(g.lines.indices, id: \.self) { i in
                                Text(g.lines[i])
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(EngineLogTimeline.isError(g.lines[i]) ? .red : Theme.sub)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
                    }
                    if groups.isEmpty && timings.isEmpty {
                        Text("条，按时间顺序记录关键步骤")
                            .font(.caption)
                            .foregroundStyle(Theme.sub)
                            .padding(.top, 40)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(12)
            }
            .navigationTitle("诊断时间线 (\(logs.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

// MARK: - 全部章节

struct FullTestChapterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let chapters: [Chapter]

    var body: some View {
        NavigationStack {
            List(Array(chapters.enumerated()), id: \.offset) { _, c in
                HStack(spacing: 8) {
                    Text("\(c.index + 1)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.sub)
                        .frame(width: 36, alignment: .trailing)
                    Text(c.title)
                        .font(.caption)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
            }
            .listStyle(.plain)
            .navigationTitle("全部章节 (\(chapters.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}
