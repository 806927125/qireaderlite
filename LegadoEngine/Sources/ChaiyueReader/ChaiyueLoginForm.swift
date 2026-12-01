#if os(iOS)
// ⭐⭐⭐⭐⭐ **柴阅的【登录页】整包移植**（2026-11-27 · 用户「登录的 UI 也适配柴阅」）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **这是什么** ⭐⭐⭐：
//   搬运自柴阅 `App/Sources/Screens/Sources/SourceSheet.swift` 的登录三件套：
//     · `SourceLoginSheet`（整页入口：表单 **or** 网页登录）⭐⭐⭐
//     · `LoginForm`（表单本体：卡片化输入项 + 按钮网格 + 底部主按钮条）⭐⭐⭐
//     · `WebLoginView` + `LoginWebContainer`（网页登录：完成后把 Cookie 存给书源）⭐⭐⭐
//   ⇒ **执行也走柴阅的**：`LoginTarget` 协议 + `extension WebBook: LoginTarget`
//   ⇒ 柴阅的 `WebBook` 已是 public 且有 `init(source:environment:)` ⇒ **宿主能造** ⇒
//     宿主只需给 `source` + `environment` ⇒ **表单取行、跑 action、登录全部是柴阅的引擎** ⭐⭐⭐
//
// ⭐⭐⭐ **与上游的 diff（务必看）**⭐⭐⭐：
//   ① **剥掉「柴阅大灰狼账号体系」**（`WolfSheet`/`WolfAccount`/`signedIn`/`switching`/
//      `enteringKey`/`keyInput`/`loginWithKey`/`accountSection`/`wolfBase`/`signOutFirst`）
//      ⇒ 那套在柴阅 `Screens/Explore/WolfCenter.swift`（721 行）⇒ **轻阅不搬** ⭐⭐⭐
//      ⇒ 所以「已登录态卡片」「用密钥登录」这两块在轻阅里没有 ⇒ 登录态检测仍由宿主侧承担 ⭐⭐⭐
//   ② **不依赖 `AppModel`**（柴阅用 `app.island.show` 弹 toast、`app.loginSignal` 联动）
//      ⇒ 这里改成**回调**：`onToast(icon, message, danger)` ⇒ 宿主接到自己的 toast ⭐⭐⭐
//      ⇒ 「站方脚本要求刷新登录界面」这条联动轻阅本来就没接（登录面板是独立的）⇒ 不做 ⭐⭐⭐
//   ③ **配色**：柴阅原版（`Tok` 玻璃/浅色）—— 用户 2026-11-27 明确选「柴阅原版观感」⭐⭐⭐
//      ⇒ 保留 `Palette` 入口以便将来要「宿主深色」时一行切换 ⭐⭐⭐
//   ④ `BottomBar` 一并搬（iOS 26 用 `safeAreaBar`，更早用 `safeAreaInset`）⭐⭐⭐
import SwiftUI
import WebKit
import ChaiyueEngine
import ChaiyueModels   // ⭐⭐⭐ `BookSource` 在这里（网页登录要书源）⭐⭐⭐

// MARK: - 配色

/// 登录页配色（默认 = 柴阅原版；保留入口以便将来切「宿主深色」时一行改）
public struct ChaiyueLoginPalette {
    public var title: Color
    public var field: Color
    public var secondary: Color
    public var fill: Color
    public var separator: Color
    public var buttonFill: Color
    public var accent: Color
    public var onAccent: Color
    /// ⭐⭐⭐⭐⭐ **页面底色**（柴阅原版 `Tok.bg`）—— 登录页整页的背景 ⭐⭐⭐⭐⭐
    public var bg: Color
    /// ⭐⭐⭐⭐⭐ **卡片底色**（柴阅原版 `Tok.card`）—— 登录页里那些卡片 ⭐⭐⭐⭐⭐
    public var card: Color

    // ⚠️⚠️⚠️ **bg / card 不能给默认值**（CI645 实锤）⭐⭐⭐⭐⭐
    //   `public` 类型的**默认参数属于 API 面** ⇒ **不许引用 internal 的 `Tok`**
    //   ⇒ 报「enum 'Tok' is internal and cannot be referenced from a default argument value」⭐⭐⭐
    //   ⇒ 正解：**必填参数** + 在同模块的 `chaiyue` 静态量里显式传 `Tok.bg` / `Tok.card`
    //     （静态量的初始化表达式不是 API 面 ⇒ 可以引用 internal 类型 ✅ 已有 `Tok.gFg` 就是这么写的）⭐⭐⭐
    public init(title: Color, field: Color, secondary: Color, fill: Color, separator: Color,
                buttonFill: Color, accent: Color, onAccent: Color,
                bg: Color, card: Color) {
        self.title = title
        self.field = field
        self.secondary = secondary
        self.fill = fill
        self.separator = separator
        self.buttonFill = buttonFill
        self.accent = accent
        self.onAccent = onAccent
        self.bg = bg
        self.card = card
    }

    /// ⭐⭐⭐ **柴阅原版**（`Tok` 玻璃/浅色）⭐⭐⭐
    public static let chaiyue = ChaiyueLoginPalette(
        title: Tok.gFg,
        field: Tok.gFg,
        secondary: Tok.gFg3,
        fill: Tok.gFill,
        separator: Tok.gLine,
        buttonFill: Tok.gFill,
        accent: Tok.accent,
        onAccent: Tok.onAccent,
        // ⭐⭐⭐⭐⭐ **页面底色与卡片底色**（柴阅原版）⇒ 宿主整页用柴阅配色时要用 ⭐⭐⭐⭐⭐
        bg: Tok.bg,
        card: Tok.card
    )
}

// MARK: - ⭐⭐⭐⭐⭐ 轻阅扩展插槽（默认空 ⇒ **柴阅原版行为一字不变**）⭐⭐⭐⭐⭐
//
// ⚠️⚠️ **为什么要有这三个插槽**（2026-12-01 用户「把登录界面的 UI 搬完」）⭐⭐⭐⭐⭐
//   柴阅的 `LoginForm`（`App/Sources/Screens/Sources/SourceSheet.swift`）= **整页**：大标题 +
//   卡片分组 + 按钮网格 + **底部吸底主按钮条** + onGlass + 半屏/大卡 ⭐⭐⭐
//   ⇒ 轻阅原来只把**表单那一块**搬过来（`ChaiyueLoginForm`），**外面还套着轻阅自己的壳**
//     （`NavigationStack` + 导航标题「登录」+ 右上角「好」+ 外层 `ScrollView`）⭐⭐⭐
//   ⇒ 结果：**两个标题**（柴阅的大标题 + 轻阅的导航标题）、**底部主按钮条不吸底**（被塞进滚动流里）、
//     **嵌套滚动** ⇒ 观感根本不是柴阅那样 ⇒ 用户「怎么只有按钮搬了」⭐⭐⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **正解**：让柴阅表单成为**唯一的滚动容器**，轻阅的自有能力**走插槽进去** ⭐⭐⭐⭐⭐
//   ① `extraActions`  ⇒ 轻阅的自有按钮进**按钮网格**（同一套观感）⭐⭐⭐
//   ② `extraCards`   ⇒ 轻阅的自有卡片区进**表单下方**（同一滚动流）⭐⭐⭐
//   ③ `bottomLeading`⇒ 轻阅的「关闭」进**底部条左侧**（轻阅原本是右上角「好」）⭐⭐⭐
//   ⇒ ⇒ **界面完全柴阅化，而轻阅的功能一个不丢** ⭐⭐⭐⭐⭐

/// ⭐⭐⭐⭐⭐ **追加到按钮网格的动作**（轻阅的自有按钮：退出登录 / 重置引擎 / 检测登录状态 …）⭐⭐⭐⭐⭐
public struct ChaiyueLoginAction: Identifiable {
    public let id = UUID()
    /// 显示名（用站方那套语义：退出 / 检测 / 切换 … 会自动配图标）
    public var title: String
    /// 图标名（留空 ⇒ 按 `title` 的关键字自动选，和站方按钮同款）
    public var icon: String?
    /// 进行中（显示转圈）
    public var isBusy: Bool
    /// 禁用
    public var isDisabled: Bool
    /// 点击
    public var run: () -> Void

    public init(title: String,
                icon: String? = nil,
                isBusy: Bool = false,
                isDisabled: Bool = false,
                run: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isBusy = isBusy
        self.isDisabled = isDisabled
        self.run = run
    }
}

// MARK: - 表单

/// 登录表单（`loginUi`）：按书源给的顺序，连续的输入项合成一张卡片，连续的按钮排成网格（列数取自 flexBasisPercent）；
/// 底部「登录」先保存表单再执行 `login()`，表单为空时清除登录信息
public struct ChaiyueLoginForm: View {
    /// 站方给的行（宿主解析好传进来 ⇒ 保住「先静态后柴阅」的秒开策略）⭐⭐⭐
    public let rows: [LoginRow]
    public var title = "登录"
    /// 表单值（宿主持有 ⇒ 登录信息能落盘）
    @Binding public var values: [String: String]
    /// 有动作在跑（按钮禁用）
    public var busy = false
    /// 正在跑的动作名（按行名匹配 ⇒ 那个按钮转圈）
    public var runningAction: String?
    /// 底部主按钮文案
    public var submitTitle = "登录"
    /// 点某个动作按钮（宿主去跑站方 JS —— 宿主那套带**超时**、**番茄自动抓**、**站方原文收集**）⭐⭐⭐
    // MARK: - ⭐⭐⭐ 轻阅扩展插槽（默认空 ⇒ 柴阅原版不变）
    /// ⭐⭐⭐ 追加到**按钮网格**的动作（轻阅的自有按钮）
    public var extraActions: [ChaiyueLoginAction] = []
    /// ⭐⭐⭐ 追加到**表单下方**的额外卡片区（轻阅的自有功能：站方原文 / 变量 / 检测 …）
    public var extraCards: AnyView? = nil
    /// ⭐⭐⭐ 底部主按钮条**左侧**（轻阅的「关闭」）
    public var bottomLeading: AnyView? = nil

    public var onRun: (LoginRow, [String: String]) -> Void
    /// 底部「登录」主按钮（宿主去提交登录）
    public var onSubmit: () -> Void

    /// ⭐⭐⭐⭐⭐ **轻阅扩展插槽**（默认空 ⇒ 柴阅原版行为**一字不变**）⭐⭐⭐⭐⭐
    /// ⚠️ **必须显式写进 init**（这个类有自定义 init ⇒ **Swift 不再生成成员wise init**
    ///   ⇒ 少了这一步 ⇒ 编译器报「extra arguments at positions #7,#8,#9」⇒ CI640 实锤）⭐⭐⭐
    public init(rows: [LoginRow],
                title: String = "登录",
                values: Binding<[String: String]>,
                busy: Bool = false,
                runningAction: String? = nil,
                submitTitle: String = "登录",
                extraActions: [ChaiyueLoginAction] = [],
                extraCards: AnyView? = nil,
                bottomLeading: AnyView? = nil,
                onRun: @escaping (LoginRow, [String: String]) -> Void,
                onSubmit: @escaping () -> Void) {
        self.rows = rows
        self.title = title
        self._values = values
        self.busy = busy
        self.runningAction = runningAction
        self.submitTitle = submitTitle
        self.extraActions = extraActions
        self.extraCards = extraCards
        self.bottomLeading = bottomLeading
        self.onRun = onRun
        self.onSubmit = onSubmit
    }

    private struct Section: Identifiable {
        let id: Int
        let buttons: Bool
        var indices: [Int]
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.serif(24))
                    .foregroundStyle(ChaiyueLoginPalette.chaiyue.title)
                    .lineLimit(1)
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 4)
                ForEach(sections) { section in
                    if section.buttons {
                        LazyVGrid(columns: columns(section), spacing: 10) {
                            ForEach(section.indices, id: \.self) { index in
                                action(rows[index], index: index)
                            }
                        }
                        .padding(.horizontal, 16)
                    } else {
                        CardGroup(separatorInset: 18) {
                            ForEach(section.indices, id: \.self) { index in
                                field(rows[index])
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                // ⭐⭐⭐⭐⭐ **轻阅扩展：自有按钮进【按钮网格】**（同一套观感 ⇒ 观感统一）⭐⭐⭐⭐⭐
                if !extraActions.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                        ForEach(extraActions) { item in
                            extraAction(item)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                // ⭐⭐⭐⭐⭐ **轻阅扩展：自有卡片区**（在同一滚动流里 ⇒ 不再是「外挂的一堆旧卡片」）⭐⭐⭐⭐⭐
                if let extraCards {
                    extraCards
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .modifier(ChaiyueLoginBottomBar {
            HStack(spacing: 10) {
                // ⭐⭐⭐⭐⭐ **轻阅扩展：底部条左侧**（放「关闭」⇒ 不再需要右上角那个「好」）⭐⭐⭐⭐⭐
                if let bottomLeading {
                    bottomLeading
                }
                if rows.contains(where: { $0.type != .button }) {
                    AccentButton(title: busy ? "登录中" : submitTitle, icon: nil, wide: true) { onSubmit() }
                        .disabled(busy)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
        })
        // ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **【搬运补齐】柴阅的「一块大玻璃」两行**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐⭐⭐⭐⭐
        //   ⚠️⚠️⚠️ **柴阅上游的 `LoginForm` 结尾就是这两行**：
        //       `.environment(\.onGlass, true)` + `.qSheet([.medium, .large])`
        //     ⇒ **我们移植时把这两行剥掉了** ⇒ 轻阅的登录页：
        //       ① `CardGroup` 走 `cardSurface()`（**不透明卡**）⇒ 不是玻璃上的玻璃 ⭐⭐⭐
        //       ② sheet 是**满屏**（没有 detents）⇒ 柴阅那边能拖成**半屏**、透出下面的书源列表页 ⭐⭐⭐
        //     ⇒ 用户原话：「**你看柴阅的是一块大玻璃**」⇒ **差的正是这两行** ⭐⭐⭐
        //   ⇒ 正解：**照搬上游**（`onGlass` 是柴阅模块的 internal key ⇒ 只能在柴阅模块内设 ⇒
        //     宿主改不了 ⇒ 必须补在**这里**）⭐⭐⭐
        //   ⇒ `.qSheet` 在 iOS 26 上**不加任何背景** ⇒ 系统玻璃 ⇒ **整页一块大玻璃** ⭐⭐⭐
        //     （更早的系统加 `.ultraThinMaterial`）⭐⭐⭐
        .environment(\.onGlass, true)
        .qSheet([.medium, .large])
    }

    // MARK: - 分组（连续同类合并）

    private var sections: [Section] {
        var result: [Section] = []
        for (index, row) in rows.enumerated() {
            let buttons = row.type == .button
            if let last = result.last, last.buttons == buttons {
                result[result.count - 1].indices.append(index)
            } else {
                result.append(Section(id: result.count, buttons: buttons, indices: [index]))
            }
        }
        return result
    }

    /// 按钮网格的列数（站方给的 `flexBasisPercent` ⇒ 如 0.5 ⇒ 两列）
    private func columns(_ section: Section) -> [GridItem] {
        let basis = section.indices.lazy.compactMap { rows[$0].style?.layoutFlexBasisPercent }.first { $0 > 0 } ?? 0.5
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: min(3, max(1, Int((1 / basis).rounded(.down)))))
    }

    // MARK: - 输入项

    @ViewBuilder
    private func field(_ row: LoginRow) -> some View {
        let label = Self.label(Self.displayName(row))
        switch row.type {
        case .text, .password:
            let binding = Binding { values[row.name] ?? "" } set: { values[row.name] = $0 }
            HStack(spacing: 14) {
                Text(label.title)
                    .font(.ui(16))
                    .foregroundStyle(ChaiyueLoginPalette.chaiyue.field)
                    .lineLimit(1)
                    .layoutPriority(1)
                Group {
                    if row.type == .password {
                        SecureField(label.hint ?? "未填写", text: binding)
                    } else {
                        TextField(label.hint ?? "未填写", text: binding)
                    }
                }
                .font(.ui(16))
                .foregroundStyle(ChaiyueLoginPalette.chaiyue.field)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
        case .toggle, .select:
            let options = row.chars ?? []
            let value = values[row.name] ?? ""
            Menu {
                ForEach(options, id: \.self) { option in
                    Button {
                        values[row.name] = option
                    } label: {
                        if option == value { Label(option, icon: "checkmark") } else { Text(option) }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Text(label.title).font(.ui(16)).foregroundStyle(ChaiyueLoginPalette.chaiyue.field).lineLimit(1)
                    Spacer(minLength: 8)
                    RollingText(text: value).font(.ui(15)).foregroundStyle(ChaiyueLoginPalette.chaiyue.secondary)
                    Image(icon: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ChaiyueLoginPalette.chaiyue.secondary)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .menuOrder(.fixed)
        case .button:
            EmptyView()
        }
    }

    // MARK: - 动作按钮

    private func action(_ row: LoginRow, index: Int) -> some View {
        let name = Self.displayName(row).withoutEmoji
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            run(row)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if running == index {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(icon: Self.symbol(for: name)).font(.system(size: 15, weight: .medium))
                    }
                }
                .frame(width: 20)
                .foregroundStyle(ChaiyueLoginPalette.chaiyue.secondary)
                Text(name)
                    .font(.ui(15))
                    .foregroundStyle(ChaiyueLoginPalette.chaiyue.field)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(ChaiyueLoginPalette.chaiyue.buttonFill, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.press)
        .disabled(busy)
    }

    /// ⭐⭐⭐⭐⭐ **轻阅扩展按钮**（与站方按钮**同一套观感**：圆角 16 / 行高 50 / 图标 + 文字）⭐⭐⭐⭐⭐
    private func extraAction(_ item: ChaiyueLoginAction) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            item.run()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if item.isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(icon: item.icon ?? Self.symbol(for: item.title)).font(.system(size: 15, weight: .medium))
                    }
                }
                .frame(width: 20)
                .foregroundStyle(ChaiyueLoginPalette.chaiyue.secondary)
                Text(item.title)
                    .font(.ui(15))
                    .foregroundStyle(ChaiyueLoginPalette.chaiyue.field)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(ChaiyueLoginPalette.chaiyue.buttonFill, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.press)
        .disabled(busy || item.isDisabled)
    }

    // MARK: - 文案与图标

    /// 显示名：站方可能把人话标题放在 `viewName`（`name` 是技术名）⇒ 优先用 `viewName`
    static func displayName(_ row: LoginRow) -> String {
        let view = row.viewName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return view.isEmpty ? row.name : view
    }

    /// 「自定义服务器(可不填)」拆成标题与占位提示
    static func label(_ name: String) -> (title: String, hint: String?) {
        let text = name.withoutEmoji
        guard let range = text.range(of: #"[（(][^（()）]+[)）]\s*$"#, options: .regularExpression) else { return (text, nil) }
        let title = text[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let hint = text[range].trimmingCharacters(in: CharacterSet(charactersIn: "（()） "))
        return title.isEmpty ? (text, nil) : (title, hint)
    }

    /// 书源按钮原本靠 emoji 区分，这里按关键字换成 SF Symbols；顺序决定优先级（「退出登录」先命中「退出」）
    static let symbols: [(keys: [String], symbol: String)] = [
        (["退出", "注销"], "rectangle.portrait.and.arrow.right"),
        (["注册"], "person.badge.plus"),
        (["扫码"], "qrcode.viewfinder"),
        (["检测", "检查"], "checkmark.seal"),
        (["登录"], "person.crop.circle"),
        (["后台", "用户中心", "个人"], "person.text.rectangle"),
        (["清空", "清除", "删除"], "trash"),
        (["更新", "刷新"], "arrow.triangle.2.circlepath"),
        (["切换", "线路", "源站"], "arrow.left.arrow.right"),
        (["服务器"], "server.rack"),
        (["设置", "配置"], "gearshape"),
        (["打赏", "会员", "福利"], "gift"),
        (["教程", "帮助", "说明"], "book.closed"),
        (["发布页", "网址", "官网"], "link"),
        (["发现"], "safari"),
        (["气泡", "评论"], "bubble.left"),
        (["收藏", "分类"], "square.grid.2x2"),
    ]

    static func symbol(for name: String) -> String {
        symbols.first { entry in entry.keys.contains { name.contains($0) } }?.symbol ?? "ellipsis.circle"
    }

    // MARK: - 取行与执行

    private func formData() -> [String: String] {
        values.filter { !$0.value.isEmpty }
    }

    /// ⭐⭐⭐ **正在跑的动作对应哪一行**（那一行的按钮转圈）⭐⭐⭐
    ///
    /// ⚠️ **按 `action` 匹配，不是按行名**（2026-11-27 修正）⭐⭐⭐：
    ///   柴阅的表单要的是**动作标识**（站方 `loginUi` 里那行的 `action`）
    ///   ⇒ 宿主传进来的就是 action 串 ⇒ 这里反查行号 ⭐⭐⭐
    private var running: Int? {
        guard let runningAction else { return nil }
        return rows.firstIndex { $0.action == runningAction }
    }

    /// ⭐⭐⭐ **点某个动作按钮** ⇒ 交给宿主去跑站方 JS ⭐⭐⭐
    ///   ⇒ 宿主那套带**超时** / **番茄 sessionid 自动抓** / **站方原文收集** ⇒ 能力不丢 ⭐⭐⭐
    ///   ⇒ 这里只负责把**当前表单值**带过去（柴阅原版语义：先存表单再跑 action）⭐⭐⭐
    private func run(_ row: LoginRow) {
        onRun(row, formData())
    }
}

// MARK: - 网页登录

/// 登录网页：完成后把该站点的 Cookie 存给书源（与 Legado 的网页登录一致）
public struct ChaiyueLoginWebView: View {
    public let source: BookSource
    public let environment: SourceEnvironment
    public let url: URL
    /// ⭐⭐⭐ **Toast 回调（图标 / 文案 / 是否危险）**⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **这里必须是【函数类型】`(String, String, Bool) -> Void`**
    ///   而不是**元组类型** `(String, String, Bool)`（CI337 实锤）⭐⭐⭐
    ///   ⇒ 元组型 ⇒ 默认值 `{ _, _, _ in }` 会被当成「一个 3 参闭包」⇒ 类型不匹配
    ///   ⇒ 报错 5 条：`cannot convert value of type '(_, _, _) -> ()' to specified type '(String, String, Bool)'`
    ///   ⇒ 且 `onToast("key", "已保存登录状态", false)` 这种**调用**写法也会报
    ///     「cannot call value of non-function type」⭐⭐⭐
    public var onToast: (String, String, Bool) -> Void = { _, _, _ in }
    public var onClose: () -> Void

    @State private var webView = WKWebView(frame: .zero, configuration: {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        return configuration
    }())

    public init(source: BookSource,
                environment: SourceEnvironment,
                url: URL,
                onToast: @escaping (String, String, Bool) -> Void = { _, _, _ in },
                onClose: @escaping () -> Void) {
        self.source = source
        self.environment = environment
        self.url = url
        self.onToast = onToast
        self.onClose = onClose
    }

    public var body: some View {
        NavigationStack {
            ChaiyueLoginWebContainer(webView: webView)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(SourceName.display(source.bookSourceName))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", icon: "xmark") { onClose() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成", icon: "checkmark") {
                            Task {
                                await saveCookies()
                                onClose()
                            }
                        }
                    }
                }
        }
        .task {
            webView.scrollView.delaysContentTouches = false
            webView.customUserAgent = environment.webViewUserAgent
            webView.load(URLRequest(url: url))
        }
    }

    private func saveCookies() async {
        let store = environment.cookies
        let before = store.digest()
        let hosts = [url.host(), webView.url?.host(), URL(string: source.bookSourceUrl)?.host()].compactMap { $0 }
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let matched = cookies.filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return hosts.contains { $0 == domain || $0.hasSuffix("." + domain) }
        }
        let value = matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        if !value.isEmpty { store.replaceCookie(url: source.bookSourceUrl, cookie: value) }
        // 番茄这类登录页的 Cookie 在站点域名下，书源脚本按域名来取
        await CookieSync.pullAll(into: store)
        guard store.digest() != before else { return }
        environment.sourceLoginDidChange(source.bookSourceUrl)
        onToast("key", "已保存登录状态", false)
    }
}

struct ChaiyueLoginWebContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WebHostView { WebHostView(webView: webView) }
    func updateUIView(_ uiView: WebHostView, context: Context) {}
}

// MARK: - 底部条

/// 底部条（iOS 26 用 `safeAreaBar`，更早用 `safeAreaInset`）—— 照搬柴阅
struct ChaiyueLoginBottomBar<Bar: View>: ViewModifier {
    @ViewBuilder var bar: Bar

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.safeAreaBar(edge: .bottom) { bar }
        } else {
            content.safeAreaInset(edge: .bottom) { bar }
        }
    }
}
#endif  // #if os(iOS)
