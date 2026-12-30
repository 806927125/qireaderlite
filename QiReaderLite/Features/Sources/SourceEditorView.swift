import SwiftUI
import UIKit
import Combine

// =============================================================================
// ⭐⭐⭐⭐⭐ **书源编辑器**（2026-12-18 用户拍板：「1.书源编辑器」；
//   UI 对齐参考应用 Yuedu-reader 的 BookSourceEditView + RuleEditorSheet）⭐⭐⭐⭐⭐
//
// 形态（与参考应用一致）：
//   ① 六分页签：基本 / 搜索 / 发现 / 详情 / 目录 / 正文（segmented）
//   ② 基本页：类型菜单（文字/音频/图片/文件/视频）+ 启用/发现开关 + 字段行
//   ③ 字段行 = 小标签 + 等宽当前值（空则灰显占位符）+ chevron ⇒ 点开底部弹层
//   ④ 弹层规则编辑器：插入 chips 行（@css:/@js:/{{}}/##/&&/%%/||/$./@text…）
//     在【光标处】插入（UITextView 桥）+ 等宽编辑区 + 帮助文案 + 取消/清空/完成
//   ⑤ 工具栏：取消（有改动先问「尚未保存，是否继续编辑？」）/ 保存（名称+URL 必填）/
//     菜单：调试规则（保存并测试）/ 粘贴源 / 复制源 / JSON 模式
//
// 保存接线（门禁 source-editor 钉住，与导入同一条路）：
//   parse(archive:false) + importSources 三态判定；一次只存一个源；
//   编辑换了 bookSourceUrl ⇒ 删旧条目；「调试规则」⇒ 存完弹 SourceTestView
// =============================================================================

struct SourceEditorView: View {
    /// nil = 新建书源（给模板）
    let source: BookSource?
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    /// 结构化编辑的草稿（onAppear 只装一次）
    @State private var draft = BookSource()
    @State private var original = BookSource()
    @State private var didLoad = false
    /// JSON 模式（整份 JSON 直接改 ⇒ 与结构化草稿互转）
    @State private var jsonMode = false
    @State private var text = ""
    @State private var error: String?
    @State private var showDiscardConfirm = false
    /// 正在编辑的字段（弹底部规则编辑器）
    @State private var editingField: SourceFieldSpec?
    /// 保存成功后要接着测的源（弹测书源面板）
    @State private var testTarget: BookSource?

    /// ⚠️ 大文本警戒线：真机实证 UITextView 排 158KB 要 10 秒（watchdog 杀进程，
    ///   见 PasteImportView）⇒ 超过就提示「建议导出改完再导入」，但不禁止编辑
    private static let bigTextLimit = 50_000

    enum EditTab: String, CaseIterable, Identifiable {
        case base = "基本"
        case search = "搜索"
        case explore = "发现"
        case info = "详情"
        case toc = "目录"
        case content = "正文"
        var id: String { rawValue }
    }
    @State private var selectedTab: EditTab = .base

    // MARK: Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("编辑分页", selection: $selectedTab) {
                    ForEach(EditTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                if jsonMode {
                    jsonEditor
                } else {
                    tabContent
                }
            }
            .navigationTitle(source == nil ? "新建书源" : "编辑书源")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isDirty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { attemptCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save(andTest: false) }
                        .disabled(!canSave)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            save(andTest: true)
                        } label: { Label("调试规则", systemImage: "ladybug") }
                        .disabled(!canSave)
                        Button {
                            pasteFromClipboard()
                        } label: { Label("粘贴源", systemImage: "doc.on.clipboard") }
                        Button {
                            copySourceJSON()
                        } label: { Label("复制源", systemImage: "doc.on.doc") }
                        Divider()
                        Button {
                            toggleJSONMode()
                        } label: {
                            Label(jsonMode ? "回到分页编辑" : "JSON 模式",
                                  systemImage: "curlybraces")
                        }
                        if jsonMode {
                            Button {
                                validate()
                            } label: { Label("校验", systemImage: "checkmark.seal") }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .onAppear {
                // 只装一次初始草稿（onAppear 可能多次触发，别把用户改到一半的内容冲掉）
                if !didLoad {
                    didLoad = true
                    let initial = source ?? Self.templateSource()
                    draft = initial
                    original = initial
                }
            }
            .alert("书源有问题", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            // ⭐⭐⭐ 有改动下滑关闭要问（参考应用同款：是=继续编辑，否=丢弃）
            .alert("退出", isPresented: $showDiscardConfirm) {
                Button("是") { showDiscardConfirm = false }
                Button("否", role: .destructive) {
                    showDiscardConfirm = false
                    dismiss()
                }
            } message: {
                Text("尚未保存，是否继续编辑？")
            }
            // ⭐⭐⭐ 字段底部弹层：chips + 等宽编辑区（参考应用 RuleEditorSheet 同款）
            .sheet(item: $editingField) { spec in
                SourceRuleEditorSheet(
                    title: spec.label,
                    helpText: spec.helpText,
                    initialValue: spec.get(draft)
                ) { newValue in
                    spec.set(&draft, newValue)
                }
            }
            // ⭐⭐⭐ 规则调试闭环：存完直接测（复用测书源面板：分步计时 + 规则原文 + 诊断时间线）
            .sheet(item: $testTarget) { src in
                SourceFullTestView(source: src).environmentObject(store)
            }
        }
    }

    // MARK: - 分页内容

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .base:    baseTab
        case .search:  ruleTab(specs: SourceFieldCatalog.search)
        case .explore: ruleTab(specs: SourceFieldCatalog.explore)
        case .info:    ruleTab(specs: SourceFieldCatalog.info)
        case .toc:     ruleTab(specs: SourceFieldCatalog.toc)
        case .content: ruleTab(specs: SourceFieldCatalog.content)
        }
    }

    /// 基本页：类型 + 启用/发现 + 字段行（enabledCookieJar 不给开关——参考应用同款理由：
    /// 它在轻阅不拦任何东西，给开关像功能开关实际什么都不改）
    private var baseTab: some View {
        Form {
            Section {
                Picker("类型", selection: $draft.bookSourceType) {
                    Text("文字").tag(0)
                    Text("音频").tag(1)
                    Text("图片").tag(2)
                    Text("文件").tag(3)
                    Text("视频").tag(4)
                }
                .pickerStyle(.menu)
                Toggle("启用", isOn: $draft.enabled)
                Toggle("发现", isOn: $draft.enabledExplore)
            }
            Section {
                ForEach(SourceFieldCatalog.base) { spec in
                    fieldRow(spec)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    /// 搜索/发现/详情/目录/正文：字段行列表
    private func ruleTab(specs: [SourceFieldSpec]) -> some View {
        Form {
            Section {
                ForEach(specs) { spec in
                    fieldRow(spec)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    /// 字段行：小标签 + 等宽当前值（空 ⇒ 灰显占位符）+ chevron ⇒ 点开弹层
    private func fieldRow(_ spec: SourceFieldSpec) -> some View {
        let value = spec.get(draft)
        return Button {
            editingField = spec
        } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.label)
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                    Text(value.isEmpty ? spec.placeholder : value)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(value.isEmpty ? Theme.sub.opacity(0.6) : Theme.ink)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Theme.sub)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spec.label)
    }

    // MARK: - JSON 模式（整份 JSON 直接改）

    private var jsonEditor: some View {
        VStack(spacing: 0) {
            if text.count > Self.bigTextLimit {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("这个书源很大（\(text.count) 字符），编辑可能卡顿；建议导出后改完再导入。")
                        .font(.caption2)
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
            }
            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .scrollContentBackground(.hidden)
                .background(Theme.sub.opacity(0.06))
                .padding(.horizontal, 10)
            Text("整份 JSON 直接改；「回到分页编辑」会先解析回草稿。")
                .font(.caption2)
                .foregroundStyle(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
    }

    private func toggleJSONMode() {
        if jsonMode {
            // JSON ⇒ 草稿：解析失败留在 JSON 模式并报错（不丢用户输入）
            do {
                let parsed = try BookSourceParser.parse(Data(text.utf8), archive: false)
                guard let first = parsed.list.first else {
                    error = "没解析出书源，请确认是标准书源 JSON。"
                    return
                }
                draft = first
                jsonMode = false
            } catch {
                self.error = error.localizedDescription
            }
        } else {
            text = Self.prettyJSON(draft)
            jsonMode = true
        }
    }

    // MARK: - 保存 / 取消 / 校验

    private var canSave: Bool {
        !draft.bookSourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.bookSourceUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isDirty: Bool {
        jsonMode ? true : draft != original
    }

    private func attemptCancel() {
        if isDirty {
            showDiscardConfirm = true
        } else {
            dismiss()
        }
    }

    /// ⭐⭐⭐ 保存 = 与导入同一条路（archive:false 先比后存 + importSources 三态判定）
    private func save(andTest: Bool) {
        do {
            // JSON 模式用编辑中的全文；分页模式把草稿叠回原始存档（模型没收录的字段不丢）
            let data = jsonMode ? Data(text.utf8) : Data(Self.mergedJSON(draft, onto: source).utf8)
            let parsed = try BookSourceParser.parse(data, archive: false)
            guard parsed.list.count == 1, let s = parsed.list.first else {
                error = "编辑器一次只保存一个书源（当前解析出 \(parsed.list.count) 个）。"
                return
            }
            store.importSources(parsed.list, raws: parsed.raws)
            // ⭐⭐⭐ 编辑时换了 bookSourceUrl ⇒ 旧 URL 那条要删（不然一个源变两条）
            if let old = source, old.bookSourceUrl != s.bookSourceUrl {
                store.remove(ids: [old.bookSourceUrl])
            }
            Toast.show("已保存：\(s.name)")
            if andTest {
                testTarget = s
            } else {
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 只解析不落盘（JSON 模式改到一半想确认合不合法）
    private func validate() {
        do {
            let parsed = try BookSourceParser.parse(Data(text.utf8), archive: false)
            guard parsed.list.count == 1, let s = parsed.list.first else {
                error = "编辑器一次只保存一个书源（当前解析出 \(parsed.list.count) 个）。"
                return
            }
            Toast.show("JSON 合法：「\(s.name)」")
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - 粘贴源 / 复制源（参考应用同款菜单）

    private func pasteFromClipboard() {
        guard let raw = UIPasteboard.general.string,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            Toast.show("剪贴板为空")
            return
        }
        do {
            let parsed = try BookSourceParser.parse(Data(raw.utf8), archive: false)
            guard let first = parsed.list.first else {
                error = "剪贴板内容不是有效的书源 JSON。"
                return
            }
            draft = first
            if jsonMode { text = Self.prettyJSON(first) }
            Toast.show("已从剪贴板导入「\(first.name)」")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func copySourceJSON() {
        UIPasteboard.general.string = jsonMode ? text : Self.prettyJSON(draft)
        Toast.show("已复制书源 JSON")
    }

    // MARK: - 模板 / 编码

    static func prettyJSON(_ source: BookSource) -> String {
        guard let d = try? AppEncoder.encode(source),
              let s = String(data: d, encoding: .utf8) else { return template }
        return s
    }

    /// ⭐⭐⭐ **分页模式保存的保真合并**：原始 JSON 存档是权威（doctrine 同 patchMissingFields）
    ///   ⇒ 草稿编码叠在存档上：顶层键覆盖；五个规则组**逐键合并**
    ///   ⇒ 模型没收录的字段（站方私有键）原样保留，不会因结构化编辑被静默丢掉
    static func mergedJSON(_ draft: BookSource, onto old: BookSource?) -> String {
        guard let old,
              var base = SourceRawArchive.raw(for: old.bookSourceUrl),
              let d = try? AppEncoder.encode(draft),
              let over = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            return prettyJSON(draft)
        }
        let ruleGroups = ["ruleSearch", "ruleExplore", "ruleBookInfo", "ruleToc", "ruleContent"]
        for (k, v) in over {
            if ruleGroups.contains(k),
               var oldGroup = base[k] as? [String: Any],
               let newGroup = v as? [String: Any] {
                for (rk, rv) in newGroup { oldGroup[rk] = rv }
                base[k] = oldGroup
            } else {
                base[k] = v
            }
        }
        guard let d = try? JSONSerialization.data(withJSONObject: base,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: d, encoding: .utf8) else {
            return prettyJSON(draft)
        }
        return s
    }

    /// 新建：模板解析成草稿（模板坏了解析失败会给空源，保存时名称/URL 必填兜住）
    static func templateSource() -> BookSource {
        (try? BookSourceParser.parse(Data(template.utf8), archive: false).list.first) ?? BookSource()
    }

    /// 新建模板：最小可跑骨架（键名与 BookSource 模型一致；searchUrl 是顶层字段）
    static let template = """
    {
      "bookSourceUrl" : "https://example.com",
      "bookSourceName" : "新建书源",
      "bookSourceGroup" : "",
      "bookSourceType" : 0,
      "enabled" : true,
      "enabledExplore" : true,
      "searchUrl" : "https://example.com/search?key={{key}}",
      "ruleSearch" : {
        "bookList" : "",
        "name" : "",
        "author" : "",
        "bookUrl" : ""
      },
      "ruleBookInfo" : {
        "name" : "",
        "author" : "",
        "tocUrl" : ""
      },
      "ruleToc" : {
        "chapterList" : "",
        "chapterName" : "",
        "chapterUrl" : ""
      },
      "ruleContent" : {
        "content" : ""
      }
    }
    """
}

// MARK: - 字段规格（get/set 闭包 ⇒ 顶层 String? 与规则 RuleValue 两种形态统一）

struct SourceFieldSpec: Identifiable {
    let id: String
    let label: String
    let placeholder: String
    let helpText: String?
    let get: (BookSource) -> String
    let set: (inout BookSource, String) -> Void

    init(_ label: String, placeholder: String = "", helpText: String? = nil,
         get: @escaping (BookSource) -> String,
         set: @escaping (inout BookSource, String) -> Void) {
        self.id = label
        self.label = label
        self.placeholder = placeholder
        self.helpText = helpText
        self.get = get
        self.set = set
    }
}

/// 规则字段显示/回写：RuleValue 三态 ⇄ 文本
///   显示 = 所有候选行按换行拼；回写：空 ⇒ .none / 单行 ⇒ .text / 多行 ⇒ .list
enum RuleFieldText {
    static func display(_ v: RuleValue) -> String {
        v.lines.joined(separator: "\n")
    }
    static func value(_ text: String) -> RuleValue {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.isEmpty { return .none }
        if lines.count == 1 { return .text(lines[0]) }
        return .list(lines)
    }
}

/// 字段目录（对齐参考应用 FieldCatalog；只列轻阅模型真有的字段——
/// 白名单解码 ⇒ 列模型没有的字段 = 静默丢）
enum SourceFieldCatalog {
    private static func opt(_ label: String, placeholder: String = "", help: String? = nil,
                            keyPath: WritableKeyPath<BookSource, String?>) -> SourceFieldSpec {
        SourceFieldSpec(label, placeholder: placeholder, helpText: help,
                        get: { $0[keyPath: keyPath] ?? "" },
                        set: { s, v in
                            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                            s[keyPath: keyPath] = t.isEmpty ? nil : v
                        })
    }
    private static func rule(_ label: String, placeholder: String = "", help: String? = nil,
                             keyPath: WritableKeyPath<BookSource, RuleValue>) -> SourceFieldSpec {
        SourceFieldSpec(label, placeholder: placeholder, helpText: help,
                        get: { RuleFieldText.display($0[keyPath: keyPath]) },
                        set: { s, v in s[keyPath: keyPath] = RuleFieldText.value(v) })
    }

    // MARK: 基本
    static let base: [SourceFieldSpec] = [
        SourceFieldSpec("书源名称", placeholder: "如：某某小说网",
                        get: { $0.bookSourceName }, set: { $0.bookSourceName = $1 }),
        SourceFieldSpec("书源地址", placeholder: "https://example.com",
                        get: { $0.bookSourceUrl }, set: { $0.bookSourceUrl = $1 }),
        SourceFieldSpec("书源分组", placeholder: "如：玄幻、言情",
                        get: { $0.bookSourceGroup }, set: { $0.bookSourceGroup = $1 }),
        SourceFieldSpec("源注释", get: { $0.bookSourceComment }, set: { $0.bookSourceComment = $1 }),
        opt("登录页 URL", placeholder: "https://…", keyPath: \.loginUrl),
        opt("登录 UI", placeholder: "JSON", keyPath: \.loginUi),
        opt("书籍 URL 正则", keyPath: \.bookUrlPattern),
        opt("请求头", placeholder: #"{"User-Agent":"…"}"#,
            help: "JSON 格式，如：{\"Cookie\":\"…\"}", keyPath: \.header),
        opt("jsLib", help: "站方公共 JS（登录/解密都靠它）", keyPath: \.jsLib),
    ]

    // MARK: 搜索
    static let search: [SourceFieldSpec] = [
        opt("搜索 URL", placeholder: "https://example.com/search?q={{key}}",
            help: "{{key}} 为搜索关键字占位符", keyPath: \.searchUrl),
        rule("书籍列表规则", placeholder: "ul.book-list li", keyPath: \.ruleSearch.bookList),
        rule("书名规则", placeholder: "h3.title@text", keyPath: \.ruleSearch.name),
        rule("作者规则", placeholder: ".author@text", keyPath: \.ruleSearch.author),
        rule("分类规则", placeholder: ".kind@text", keyPath: \.ruleSearch.kind),
        rule("字数规则", placeholder: ".word-count@text", keyPath: \.ruleSearch.wordCount),
        rule("最新章节规则", placeholder: ".last-chapter@text", keyPath: \.ruleSearch.lastChapter),
        rule("简介规则", placeholder: ".intro@text", keyPath: \.ruleSearch.intro),
        rule("封面规则", placeholder: "img@src", keyPath: \.ruleSearch.coverUrl),
        rule("详情页 URL 规则", placeholder: "a@href", keyPath: \.ruleSearch.bookUrl),
    ]

    // MARK: 发现
    static let explore: [SourceFieldSpec] = [
        opt("发现地址规则", placeholder: "https://example.com/category", keyPath: \.exploreUrl),
        rule("书籍列表规则", placeholder: "ul.book-list li", keyPath: \.ruleExplore.bookList),
        rule("书名规则", placeholder: "h3.title@text", keyPath: \.ruleExplore.name),
        rule("作者规则", placeholder: ".author@text", keyPath: \.ruleExplore.author),
        rule("分类规则", placeholder: ".kind@text", keyPath: \.ruleExplore.kind),
        rule("字数规则", placeholder: ".word-count@text", keyPath: \.ruleExplore.wordCount),
        rule("最新章节规则", placeholder: ".last-chapter@text", keyPath: \.ruleExplore.lastChapter),
        rule("简介规则", placeholder: ".intro@text", keyPath: \.ruleExplore.intro),
        rule("封面规则", placeholder: "img@src", keyPath: \.ruleExplore.coverUrl),
        rule("详情页 URL 规则", placeholder: "a@href", keyPath: \.ruleExplore.bookUrl),
    ]

    // MARK: 详情
    static let info: [SourceFieldSpec] = [
        rule("预处理规则", help: "获取书籍详情页后先执行此规则再解析其余字段（JSON 源常用 $.data）。",
             keyPath: \.ruleBookInfo.initRule),
        rule("书名规则", placeholder: "h1@text", keyPath: \.ruleBookInfo.name),
        rule("作者规则", placeholder: ".author@text", keyPath: \.ruleBookInfo.author),
        rule("分类规则", placeholder: ".kind@text", keyPath: \.ruleBookInfo.kind),
        rule("字数规则", placeholder: ".word-count@text", keyPath: \.ruleBookInfo.wordCount),
        rule("最新章节规则", placeholder: ".last-chapter@text", keyPath: \.ruleBookInfo.lastChapter),
        rule("简介规则", placeholder: "#intro@text", keyPath: \.ruleBookInfo.intro),
        rule("封面规则", placeholder: ".cover img@src", keyPath: \.ruleBookInfo.coverUrl),
        rule("目录 URL 规则", placeholder: "留空使用书籍页 URL", keyPath: \.ruleBookInfo.tocUrl),
        rule("允许修改书名作者", placeholder: "true", keyPath: \.ruleBookInfo.canReName),
    ]

    // MARK: 目录
    static let toc: [SourceFieldSpec] = [
        rule("章节列表规则", placeholder: "#chapter-list a", keyPath: \.ruleToc.chapterList),
        rule("章节名称规则", placeholder: "@text", keyPath: \.ruleToc.chapterName),
        rule("章节 URL 规则", placeholder: "@href", keyPath: \.ruleToc.chapterUrl),
        rule("章节正文规则", keyPath: \.ruleToc.chapterContent),
        rule("格式化规则", keyPath: \.ruleToc.formatJs),
        rule("卷标识", keyPath: \.ruleToc.isVolume),
        rule("章节信息", keyPath: \.ruleToc.updateTime),
        rule("VIP 标识", keyPath: \.ruleToc.isVip),
        rule("购买标识", keyPath: \.ruleToc.isPay),
        rule("目录下一页规则", placeholder: ".next@href", keyPath: \.ruleToc.nextTocUrl),
        rule("目录预取规则", keyPath: \.ruleToc.prefetchTocUrl),
    ]

    // MARK: 正文
    static let content: [SourceFieldSpec] = [
        rule("正文规则", placeholder: "#chapter-content", keyPath: \.ruleContent.content),
        rule("章节名称规则", placeholder: "@text", keyPath: \.ruleContent.title),
        rule("正文下一页 URL 规则", placeholder: ".next-page@href", keyPath: \.ruleContent.nextContentUrl),
        rule("WebView JS", keyPath: \.ruleContent.webJs),
        rule("资源正则", keyPath: \.ruleContent.sourceRegex),
        rule("替换规则", help: "每行格式：regex@@@replacement（空 replacement 表示删除）",
             keyPath: \.ruleContent.replaceRegex),
        rule("图片样式", keyPath: \.ruleContent.imageStyle),
        rule("图片解密", keyPath: \.ruleContent.imageDecode),
    ]
}

// MARK: - 底部弹层规则编辑器（参考应用 RuleEditorSheet 同款：chips + 光标插入）

struct SourceRuleEditorSheet: View {
    let title: String
    let helpText: String?
    let initialValue: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @StateObject private var bridge = RuleTextViewBridge()

    /// 插入 chips（对齐 Legado keyboardAssists / 参考应用 insertChips）
    private static let insertChips: [String] = [
        "@css:", "@js:", "@XPath:", "@webjs:", "@Json:", "<js></js>",
        "{{}}", "##", "&&", "%%", "||", "//", "$.",
        "@text", "@href", "@src", "@alt", "@html",
        "textNodes", "ownText", "all", #",{"webView": true}"#
    ]

    init(title: String, helpText: String?, initialValue: String, onSave: @escaping (String) -> Void) {
        self.title = title
        self.helpText = helpText
        self.initialValue = initialValue
        self.onSave = onSave
        _text = State(initialValue: initialValue)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                chipBar
                Divider()
                RuleTextView(text: $text,
                             font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                             bridge: bridge)
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                if let help = helpText {
                    Text(help)
                        .font(.caption2)
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        text = ""
                    } label: {
                        Label("清空", systemImage: "trash")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onSave(text)
                        dismiss()
                    }
                }
            }
            .onAppear {
                bridge.textView?.becomeFirstResponder()
            }
        }
    }

    /// 横滚 chips 行：点一下在【光标处】插入
    private var chipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Self.insertChips, id: \.self) { chip in
                    Button {
                        insert(chip)
                    } label: {
                        Text(chip)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.accent.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chip)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Theme.sub.opacity(0.06))
    }

    private func insert(_ chip: String) {
        if let textView = bridge.textView {
            textView.insertText(chip)
        } else {
            text += chip
        }
    }
}

// MARK: - UITextView 桥（chips 在光标处插入；TextEditor 没有选区 API）

@MainActor
final class RuleTextViewBridge: @preconcurrency ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    weak var textView: UITextView?
}

/// 等宽 UITextView：双向同步 text；只在外部改值时重写（每键重写会重置光标）
private struct RuleTextView: UIViewRepresentable {
    @Binding var text: String
    let font: UIFont
    let bridge: RuleTextViewBridge

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.font = font
        textView.backgroundColor = .clear
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.text = text
        textView.delegate = context.coordinator
        bridge.textView = textView
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        bridge.textView = uiView
        if uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: RuleTextView

        init(_ parent: RuleTextView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }
    }
}