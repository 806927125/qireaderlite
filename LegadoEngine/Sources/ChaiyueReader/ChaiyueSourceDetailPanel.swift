#if os(iOS)
// ⭐⭐⭐⭐⭐ **柴阅的【书源详情面板】整包移植**（2026-12-01 · 用户「你看看柴阅和你的差别」）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **这是什么** ⭐⭐⭐⭐⭐
//   搬运自柴阅 `App/Sources/Screens/Sources/SourceSheet.swift` 的 **UI 部分**：
//     · 玻璃 sheet（`onGlass` + `qSheet([.medium,.large])`）⭐⭐⭐
//     · 衬线 22 大标题 + 源地址（`.num(12)` + `.gFg3`）⭐⭐⭐
//     · 第一张 `CardGroup`：搜索开关 / 发现开关 / 分组 / 登录 / 校验 ⭐⭐⭐
//     · 第二张 `CardGroup`：编辑 / 分享 / 删除 ⭐⭐⭐
//     · 底部书源说明（HTML 标签清洗）⭐⭐⭐
//   ⇒ **样式一行不改**：卡片用 `Tok.gFill` + `Tok.gLine`（柴阅玻璃色）⭐⭐⭐
//   ⇒ **行为改成回调**（柴阅直接调 `repo`/`app.checker` ⇒ 那是柴阅的 App 层）⭐⭐⭐
//     ⇒ 宿主（轻阅）拿到的是「点了哪一行」⇒ 自己接 `SourceStore` / 登录 / 校验 ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **为什么必须有这一层**（2026-12-01 用户给的两张截图）⭐⭐⭐⭐⭐
//   轻阅原来点书源行 = **直接切换启用/停用** ⇒ 用户永远进不去「这个源怎么配」⭐⭐⭐
//   ⇒ 柴阅是：**点源行 ⇒ 弹书源详情面板** ⇒ 里面才有「变量设置 / 登录与设置 / 校验」⭐⭐⭐
//   ⇒ 这些是**书源级**的事（不是登录表单的事）⇒ 层级必须跟柴阅一样 ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **宿主扩展槽**（`extraRows`）⭐⭐⭐⭐⭐
//   柴阅的第一张卡是「搜索 / 发现 / 分组 / 登录 / 校验」；
//   轻阅多了「变量设置 / 登录与设置」两行（**书源级**）⇒ 走 `extraRows` 插在「分组」后面⭐⭐⭐
//   ⇒ 柴阅原版一行不改（`extraRows` 默认空 ⇒ 行为一致）⭐⭐⭐
import SwiftUI

/// 柴阅的「书源详情面板」（宿主可用的那一层）
public struct ChaiyueSourceDetailPanel: View {
    /// ⭐⭐⭐ **宿主扩展行**（插在「分组」与「登录」之间）⭐⭐⭐
    public struct Row: Identifiable {
        public let id = UUID()
        /// 图标名（柴阅 `SettingRow` 的那套图标）
        public var icon: String
        /// 标题
        public var title: String
        /// 右侧值（空 ⇒ 不显示）
        public var value: String?
        /// 右侧箭头（默认有）
        public var chevron: Bool
        /// 危险色（删除）
        public var destructive: Bool
        /// 点击
        public var run: () -> Void

        public init(icon: String,
                    title: String,
                    value: String? = nil,
                    chevron: Bool = true,
                    destructive: Bool = false,
                    run: @escaping () -> Void) {
            self.icon = icon
            self.title = title
            self.value = value
            self.chevron = chevron
            self.destructive = destructive
            self.run = run
        }
    }

    // MARK: - 数据（宿主给）

    /// 书源名（大标题）
    public var name: String
    /// 书源地址（副标题）
    public var url: String
    /// 搜索开关（= Legado 的 `enabled`）
    public var enabled: Bool
    /// 发现开关（= Legado 的 `enabledExplore`）
    public var enabledExplore: Bool
    /// 这个源有没有发现规则（没有 ⇒ 不显示「发现」行）
    public var hasExplore: Bool
    /// 这个源有没有登录（没有 ⇒ 不显示「登录」行）
    public var hasLogin: Bool
    /// 分组（右侧显示；空 ⇒ 「无」）
    public var groupText: String
    /// 校验结果（右侧显示；空 ⇒ 不显示）
    public var checkNote: String?
    /// 校验中（显示转圈）
    public var checkBusy: Bool
    /// 书源说明（底部；HTML 标签会清掉）
    public var comment: String?
    /// 宿主扩展行
    public var extraRows: [Row]

    // MARK: - 行为（宿主接）

    public var onToggleSearch: (Bool) -> Void
    public var onToggleExplore: (Bool) -> Void
    public var onGroup: () -> Void
    public var onLogin: () -> Void
    public var onCheck: () -> Void
    public var onShare: () -> Void
    public var onDelete: () -> Void

    public init(name: String,
                url: String,
                enabled: Bool,
                enabledExplore: Bool,
                hasExplore: Bool,
                hasLogin: Bool,
                groupText: String = "",
                checkNote: String? = nil,
                checkBusy: Bool = false,
                comment: String? = nil,
                extraRows: [Row] = [],
                onToggleSearch: @escaping (Bool) -> Void = { _ in },
                onToggleExplore: @escaping (Bool) -> Void = { _ in },
                onGroup: @escaping () -> Void = {},
                onLogin: @escaping () -> Void = {},
                onCheck: @escaping () -> Void = {},
                onShare: @escaping () -> Void = {},
                onDelete: @escaping () -> Void = {}) {
        self.name = name
        self.url = url
        self.enabled = enabled
        self.enabledExplore = enabledExplore
        self.hasExplore = hasExplore
        self.hasLogin = hasLogin
        self.groupText = groupText
        self.checkNote = checkNote
        self.checkBusy = checkBusy
        self.comment = comment
        self.extraRows = extraRows
        self.onToggleSearch = onToggleSearch
        self.onToggleExplore = onToggleExplore
        self.onGroup = onGroup
        self.onLogin = onLogin
        self.onCheck = onCheck
        self.onShare = onShare
        self.onDelete = onDelete
    }

    // MARK: - UI（照搬柴阅）

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                        .font(.serif(22))
                        .foregroundStyle(Tok.gFg)
                        .lineLimit(2)
                    Text(url)
                        .font(.num(12))
                        .foregroundStyle(Tok.gFg3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 16)

                CardGroup {
                    ToggleRow(icon: "magnifyingglass", title: "搜索", isOn: Binding {
                        enabled
                    } set: { on in
                        onToggleSearch(on)
                    })
                    if hasExplore {
                        ToggleRow(icon: "safari", title: "发现", isOn: Binding {
                            enabledExplore
                        } set: { on in
                            onToggleExplore(on)
                        })
                    }
                    Button {
                        onGroup()
                    } label: {
                        SettingRow(icon: "folder", title: "分组") {
                            Text(groupText.isEmpty ? "无" : groupText)
                        }
                    }
                    .buttonStyle(.glassRow)
                    // ⭐⭐⭐ **宿主扩展行**（轻阅的「变量设置 / 登录与设置」）⭐⭐⭐
                    ForEach(extraRows) { row in
                        Button {
                            row.run()
                        } label: {
                            // ⚠️ **这里可以带右侧值**（`SettingRow` 的 `value` 是 @ViewBuilder 属性 ⇒
                            //   闭包里写 `if let` 没问题 ⇒ 泛型 `Value` 推得出来）⭐⭐⭐
                            //   ⇒ 而**不传右侧值**的那些行（「登录 / 分享 / 删除」）靠的是
                            //     **上游那个 `where Value == EmptyView` 的扩展**
                            //     （我们 vendor 时漏了 ⇒ CI 实锤 ⇒ 已补齐）⭐⭐⭐
                            SettingRow(icon: row.icon,
                                       title: row.title,
                                       chevron: row.chevron,
                                       tint: row.destructive ? Tok.gAccent : nil) {
                                if let value = row.value, !value.isEmpty {
                                    Text(value)
                                }
                            }
                        }
                        .buttonStyle(.glassRow)
                    }
                    if hasLogin {
                        Button {
                            onLogin()
                        } label: {
                            SettingRow(icon: "key", title: "登录")
                        }
                        .buttonStyle(.glassRow)
                    }
                    Button {
                        onCheck()
                    } label: {
                        SettingRow(icon: "checkmark.seal", title: "校验", chevron: false) {
                            checkStatus
                        }
                    }
                    .buttonStyle(.glassRow)
                    .disabled(checkBusy)
                }
                .padding(.horizontal, 16)

                CardGroup {
                    Button {
                        onShare()
                    } label: {
                        SettingRow(icon: "square.and.arrow.up", title: "分享", chevron: false)
                    }
                    .buttonStyle(.glassRow)
                    Button {
                        onDelete()
                    } label: {
                        SettingRow(icon: "trash", title: "删除", chevron: false, tint: Tok.gAccent)
                    }
                    .buttonStyle(.glassRow)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                if let comment = Self.plain(comment) {
                    Text(comment)
                        .font(.ui(13))
                        .foregroundStyle(Tok.gFg3)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                }
            }
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        // ⭐⭐⭐⭐⭐ **玻璃**：柴阅的 sheet 不加任何背景 ⇒ iOS 26 系统玻璃 ⭐⭐⭐⭐⭐
        .environment(\.onGlass, true)
        .qSheet([.medium, .large])
    }

    /// 校验状态（柴阅同款：转圈 / 结论 / 耗时）
    @ViewBuilder
    private var checkStatus: some View {
        if checkBusy {
            ProgressView().controlSize(.small)
        } else if let note = checkNote, !note.isEmpty {
            Text(note).foregroundStyle(Tok.gFg3)
        }
    }

    /// 书源说明常夹带 HTML 标签（照搬柴阅）
    static func plain(_ text: String?) -> String? {
        guard var text, !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.count > 800 ? String(text.prefix(800)) + "…" : text
    }
}
#endif  // #if os(iOS)
