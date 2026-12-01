import SwiftUI
import UIKit
// ⭐⭐⭐ **柴阅的登录表单走门面**（2026-11-27）⭐⭐⭐
//   ⚠️ **不能** `import ChaiyueReader`（`@_exported` 柴阅模型 ⇒ 与宿主 `Book`/`BookSource` 撞名）
//   ⇒ 走 `LegadoEngine` 的门面转发（`ChaiyueLoginFormBridge` + `LegadoEngineHost.LoginRow`）⭐⭐⭐
import LegadoEngine

/// 书源登录界面（Legado 的 `loginUi`）
///
/// `loginUi` 是一个 JSON 数组：
/// ```json
/// [{ "name": "邮箱", "type": "text" },
///  { "name": "密码", "type": "password" },
///  { "name": "♥登录书源", "type": "button", "action": "login(true)" }]
/// ```
///
/// 点按钮 → 把**表单值**（字段名 → 值）交给引擎跑 `action` 里的 JS。
/// 引擎把它挂在 `result` 上 —— Legado 就是这么给的，
/// 站方 `login()` 里读的就是 `result['邮箱']` / `result['密码']`。
///
/// ⚠️ 站方报结果**只**用 `java.toast`（"✅️登录成功" / "💔登录失败"），
///    以前这个 toast 弹一下就没了 → 用户只看得到我们自己编的
///    「执行完成（登录信息已存到本地）」，那跟服务器认不认你毫无关系。
///    现在引擎把原文收回来（`messages`），这里原样显示。
struct SourceLoginSheet: View {
    let source: BookSource
    @Environment(\.dismiss) private var dismiss

    @State private var fields: [Field] = []
    @State private var values: [String: String] = [:]
    @State private var busy = false
    /// 正在跑的动作（只有它在转圈，**其它按钮不禁用** —— 以前全禁 → 「登录都点不了了」）
    @State private var runningAction: String?
    @State private var message = ""
    @State private var failed = false
    /// 站方吐出来的原文（判断登录成没成的真话）
    @State private var stationMessages: [String] = []
    /// 登录状态检测报告
    @State private var report: LoginStatusReport?
    @State private var probing = false
    /// ⭐⭐⭐⭐⭐ **「变量设置」区是否展开**（柴阅同款：默认收着，点那一行才展开）⭐⭐⭐⭐⭐
    @State private var showVars = false
    /// ⭐⭐⭐⭐⭐ **这个源有没有「退出登录」按钮**（柴阅同款判据：行里 action 含 `logout`）⭐⭐⭐
    @State private var hasLogoutAction = false
    /// 番茄 sessionid（手动兜底）
    @State private var fqToken = ""
    /// 书源变量（JSON）—— 聚合源把「服务器地址 / 线路」存在这儿
    /// ⭐⭐⭐ **站方变量**（Legado `source.variable`）—— 与「书源变量」**分开** ⭐
    ///   ⇒ 站方把 token/凭据放这儿（`source.setVariable`）⇒ 聚合源的线路/设置也放这儿 ⭐
    @State private var variableText = ""
    @State private var variableSaved = false
    @State private var varsSaved = false
    @State private var probingHosts = false
    @State private var probeResult: String = ""
    @State private var bestHost: String = ""
    @State private var fqTokenSaved = false

    /// ⭐ **栖阅登录页那种「浅色玻璃 + 蓝字」的按钮**（2026-10-22 用户截图对照）
    ///
    /// 栖阅那页：19 个站方按钮**全是玻璃块**，底下的插画直接透上来 ⇒ `.clear` 档
    /// ⚠️ 必须同时做两件事，少一个就露馅：
    ///   ① `buttonStyle(.plain)` —— `.bordered` 会画自己的边框+底色 ⇒ **玻璃套边框 = 一坨糊**
    ///   ② 文字显式 `foregroundStyle` —— `.plain` 下 `.tint()` 不生效 ⇒ 蓝字要自己给
    /// ⭐⭐⭐⭐⭐ **柴阅观感的按钮样式**（浅色底 + 柴阅字色；不用轻阅那套深色玻璃）⭐⭐⭐⭐⭐
    /// ⚠️ **颜色必须由外面传进来**（`palette` 是外层 View 的实例成员 ⇒ 嵌套类型访问不到）⭐⭐⭐
    private struct ChaiyueActionButtonStyle: ButtonStyle {
        var tint: Color
        var background: Color
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(tint)
                .background(background, in: Capsule())
                // 按压反馈（`.plain` 没有系统反馈 ⇒ 自己给一个轻微透明）
                .opacity(configuration.isPressed ? 0.55 : 1.0)
        }
    }

    // ⭐⭐⭐⭐⭐ **旧的手写登录表单（`loginFields` + `actionButtonsGrid`）已删**（2026-11-27）⭐⭐⭐⭐⭐
    //   ⇒ 整页现在是**柴阅的登录表单**（`ChaiyueLoginFormBridge`）⇒ 这两段已成死代码 ⭐⭐⭐
    //   ⇒ 留着会让人误以为「两套表单都在」⇒ 而且它按 `f.name` 显示 ⇒ **会把技术名露给用户** ⭐⭐⭐

    struct Field: Identifiable {
        let id = UUID()
        /// ⭐⭐⭐ **技术名（= 表单键）**⭐⭐⭐
        ///   ⇒ 站方脚本读的 `result['xxx']` 就是这个 ⇒ **绝不能被显示名顶掉** ⭐⭐⭐
        let name: String
        /// ⭐⭐⭐ **人话显示名**（站方可能放在 `viewName`，是表达式 ⇒ 要引擎求值）⭐⭐⭐
        ///   ⇒ 面板上显示的是它；`name` 仍是技术名（柴阅 `LoginRow` 的 `name`/`viewName` 语义）⭐⭐⭐
        let displayName: String
        let type: String
        let action: String
        /// ⭐⭐ **候选项**（`toggle`/`select` 行才有 ⇒ 柴阅表单要拿它渲染下拉）⭐⭐
        let chars: [String]
    }

    // MARK: - 柴阅的登录表单（数据侧）

    /// ⭐⭐⭐⭐⭐ **行 → 柴阅的 `LoginRow`**（2026-11-27）⭐⭐⭐⭐⭐
    ///   ⇒ **技术名进 `name`（表单键）**、**人话名进 `viewName`（显示）**⭐⭐⭐
    ///   ⇒ 这是柴阅自己的语义（`LoginRow.name` = 键 / `LoginRow.viewName` = 显示名）⭐⭐⭐
    ///   ⇒ ⚠️ **之前宿主把显示名当成了键** ⇒ 站方脚本收到的是「人话」而不是技术名
    ///     ⇒ 对 `viewName` 型书源（技术名如 `jmModeN`）**登录参数全是错的** ⭐⭐⭐
    private var loginRows: [LegadoEngineHost.LoginRow] {
        fields.map { f in
            LegadoEngineHost.LoginRow(name: f.name,
                                       type: Self.loginRowKind(f.type),
                                       action: f.action.isEmpty ? nil : f.action,
                                       chars: f.chars.isEmpty ? nil : f.chars,
                                       viewName: f.displayName)
        }
    }

    /// 站方的 type 字符串 → 柴阅的行类型
    private static func loginRowKind(_ type: String) -> LegadoEngineHost.LoginRow.Kind {
        switch type {
        case "password": return .password
        case "button": return .button
        case "toggle": return .toggle
        case "select": return .select
        default: return .text
        }
    }

    /// 表单值的绑定：**写值即落盘**（以前是 `binding(_:)` 逐项落盘 ⇒ 别丢这个真机修复）⭐⭐⭐
    private var formValuesBinding: Binding<[String: String]> {
        Binding(
            get: { values },
            set: { newValue in
                values = newValue
                SourceVariables.setLoginFormValues(newValue, for: source.bookSourceUrl)
            }
        )
    }

    var body: some View {
        // ⭐⭐⭐⭐⭐ **整页 = 柴阅的登录界面**（2026-12-01 用户「把登录界面的 UI 搬完」）⭐⭐⭐⭐⭐
        //
        // ⚠️⚠️⚠️ **轻阅原来那层壳全删了**（导航标题「登录」+ 右上角「好」+ 外层 `ScrollView`）⭐⭐⭐⭐⭐
        //   原因：柴阅表单**自带**大标题（衬线 24）+ 卡片分组 + 按钮网格 + **底部吸底主按钮条**
        //   ⇒ 套在轻阅的壳里 ⇒ **两个标题**、**底部条不吸底**、**嵌套滚动** ⇒ 观感根本不是柴阅那样⭐⭐⭐
        //   ⇒ ⇒ 现在：**柴阅表单是唯一的滚动容器**，轻阅的能力**走插槽**进去 ⭐⭐⭐⭐⭐
        //
        // ⭐⭐⭐ **轻阅的这些能力一个都没删**（只是换了位置、进了柴阅的布局）：
        //   按钮 → `extraActions`（进按钮网格）：退出登录 / 重置引擎 / 检测登录状态 ⭐⭐⭐
        //   卡片 → `extraCards`（进同一滚动流）：站方原文 / 变量 / 番茄兜底 / 检测结果 ⭐⭐⭐
        //   关闭 → `bottomLeading`（进底部条左侧）⭐⭐⭐
        ZStack {
            // ⭐⭐⭐⭐⭐ **不铺不透明底** ⇒ 露出【系统玻璃】⭐⭐⭐⭐⭐
            //   ⇒ 柴阅的做法：`presentSheet` **直接呈现、不加背景**（`SourcePresenter.swift`）
            //     ⇒ iOS 26 上系统 sheet 就是 Liquid Glass ⇒ **整页一块大玻璃**
            //     ⇒ 玻璃透出**下面的书源列表页** ⇒ 那才是柴阅登录页的样子 ⭐⭐⭐⭐⭐
            //   ⚠️ 我上一版铺了不透明的 `palette.bg` ⇒ **把玻璃盖死了** ⇒ 用户：「你搬过来的不是玻璃啊」⭐⭐⭐
            //   ⇒ ⇒ 现在：**什么底都不铺** ⇒ 系统玻璃自己会处理 ⭐⭐⭐⭐⭐
            ChaiyueLoginFormBridge(rows: loginRows,
                                   title: source.name,
                                   values: formValuesBinding,
                                   busy: busy,
                                   runningAction: runningAction,
                                   submitTitle: "登录",
                                   extraActions: loginActions,
                                   extraCards: AnyView(extraCards),
                                   bottomLeading: AnyView(closeButton),
                                   onRun: { row, _ in self.run(row.action ?? "") },
                                   onSubmit: { self.submitLogin() })
                .task {
                    await load()
                    // ⭐⭐⭐ **先挑一条最快的线路**（2026-10-24 真机「唯独大灰狼卡死」）
                    //   大灰狼的站方 jsLib 里有 **8 条线路** ⇒ 站方 catch 循环会挨个试
                    //   ⇒ 死线路每条等超时 ⇒ **每个 op 十几秒** ⇒ 面板一开就卡 ⭐⭐⭐
                    //   ⇒ 挑一条通的写进 `server` ⇒ 之后所有 op 只打那一条 ⇒ 秒回
                    await SourceService.shared.ensureFastLine(source: source)
                    // ⚠️⚠️ **别在这儿拉站方默认变量**（2026-10-24 真机「打开登录把 app 卡死」）
                    //   那个调用要**跑站方 jsLib + 发网络请求**（大灰狼的服务器经常 502）
                    //   ⇒ 卡在引擎队列里 ⇒ 面板一直转 ⇒ 用户以为 App 死了 ⭐⭐⭐
                    //   ⇒ 现在：**打开面板只读本地缓存**（同步、秒开）
                    //   ⇒ 想拉默认值/测速，点下面的「测速并选最快线路」⭐
                    variableText = SourceVariables.variable(for: source.bookSourceUrl)
                }
                // ⭐⭐⭐⭐⭐ **强制浅色**（柴阅登录页就是浅色玻璃 + 明黄）⭐⭐⭐⭐⭐
                .preferredColorScheme(.light)
        }
    }

    // MARK: - ⭐⭐⭐ 轻阅扩展：进柴阅布局的三块

    /// ⭐⭐⭐ **自有按钮**（进柴阅的按钮网格 ⇒ 与站方按钮同一套观感）⭐⭐⭐
    /// ⭐⭐⭐⭐⭐ **自有按钮**：**空**（柴阅截图里没有这些按钮）⭐⭐⭐⭐⭐
    ///   退出登录 / 检测登录状态 / 重置引擎 ⇒ 收进「**当前状态**」卡里（诊断与账号动作）⭐⭐⭐
    ///   ⇒ 登录页的主界面只剩柴阅那套：大标题 + 入口行 + 当前状态 + 底部大按钮 ⭐⭐⭐⭐⭐
    private var loginActions: [ChaiyueLoginAction] { [] }

    /// ⭐⭐⭐⭐⭐ **自有卡片区**（结构 + **配色**都照搬柴阅）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **配色必须用柴阅的**（`ChaiyueLoginPalette.chaiyue`）⇒ 否则登录页就是「柴阅表单 + 轻阅深色卡片」
    ///   ⇒ **两套皮** ⇒ 观感割裂（2026-12-01 用户：「我说的是 ui」）⭐⭐⭐⭐⭐
    private var extraCards: some View {
        VStack(spacing: 12) {
            if fields.isEmpty {
                // ⭐⭐⭐ **说清「为什么空」+「怎么修」**（2026-10-24 真机）
                chaiyueCard {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("这个书源没有登录界面（loginUi 是空的）")
                            .font(.caption)
                            .foregroundStyle(palette.field)
                        Text("当前源：\(source.name)\n"
                             + "① 多半是**导入时这个字段被丢掉了**（老版本存的源）⇒ **重新导入一次源文件**就能恢复\n"
                             + "② 源文件里本来就没有 ⇒ 这个源确实没有站方登录界面")
                            .font(.caption2)
                            .foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // ── ① 柴阅同款：入口行「变量设置」（图标 + 文字 + 右侧 `>`）──────────
            entryRow(icon: "slider.horizontal.3",
                      title: "变量设置",
                      subtitle: "站方变量（线路 / 服务器 / token）· 聚合源靠它选线路",
                      expanded: showVars) {
                withAnimation(.snappy) { showVars.toggle() }
            }
            if showVars {
                varsBox
            }

            // ── ② 柴阅同款：「当前状态」卡（标题 + 点击复制 + 分隔线排版）──────────
            statusCard

            // ── 站方原文（登录成败的唯一依据）───────────
            if !stationMessages.isEmpty {
                outputBox(title: "站方返回", text: stationMessages.joined(separator: "\n"))
            }

            if !message.isEmpty {
                chaiyueCard {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(failed ? Color.red : palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // ── 番茄 sessionid（手动兜底）──────────
            fqTokenBox
        }
    }

    /// ⭐⭐⭐⭐⭐ **柴阅的登录页配色**（`ChaiyueLoginPalette.chaiyue` = 柴阅原版 8+2 色）⭐⭐⭐⭐⭐
    private var palette: ChaiyueLoginPalette { .chaiyue }

    /// ⭐⭐⭐⭐⭐ **柴阅观感的卡片**（card 底 + separator 描边 + 圆角 14）⭐⭐⭐⭐⭐
    private func chaiyueCard<C: View>(@ViewBuilder content: () -> C) -> some View {
        content()
            .padding(12)
            .background(palette.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(palette.separator, lineWidth: 0.5)
            )
    }

    /// ⭐⭐⭐⭐⭐ **柴阅观感的动作按钮**（主按钮 = 明黄 accent；次级 = buttonFill）⭐⭐⭐⭐⭐
    private func chaiyueAction(title: String, icon: String, prominent: Bool = false,
                               busy: Bool = false, disabled: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: icon)
                }
                Text(title).font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(prominent ? palette.onAccent : palette.field)
            .padding(.vertical, 9)
            .padding(.horizontal, 12)
            .background(prominent ? palette.accent : palette.buttonFill,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busy || disabled)
    }

    /// ⭐⭐⭐⭐⭐ **入口行**（柴阅同款：图标 + 文字 + 右侧 `>`）⭐⭐⭐⭐⭐
    private func entryRow(icon: String, title: String, subtitle: String?,
                          expanded: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .frame(width: 28, height: 28)
                    .background(palette.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.title)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(palette.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(palette.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(palette.separator, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    /// ⭐⭐⭐⭐⭐ **「当前状态」卡**（柴阅同款）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **内容不用新造**：轻阅的检测**本来就有截图那种信息**
    ///   （`report.lines` + 站方原文里带 `──────` 的分隔线排版）⭐⭐⭐⭐⭐
    /// ⇒ ⇒ 只是把它**摆成柴阅的样子**：标题 + 右侧「点击复制」+ 等宽多行 ⭐⭐⭐
    private var statusCard: some View {
        chaiyueCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("当前状态")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.title)
                    Spacer()
                    if let report {
                        Button {
                            UIPasteboard.general.string = report.text
                        } label: {
                            Text("点击复制")
                                .font(.caption)
                                .foregroundStyle(palette.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let report {
                    Text(report.text)
                        .font(.caption.monospaced())
                        .foregroundStyle(palette.field)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("未检测。点下面的「检测登录状态」问一次服务器：这个 cookie 认不认。")
                        .font(.caption)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // ── 三个诊断/账号动作（柴阅没有 ⇒ 收在这一张卡里，别占主界面）──────────
                HStack(spacing: 8) {
                    chaiyueAction(title: probing ? "检测中…" : "检测登录状态",
                                  icon: "checkmark.shield", prominent: true,
                                  busy: probing, disabled: busy) {
                        self.probe()
                    }
                    chaiyueAction(title: "重置引擎", icon: "arrow.clockwise", disabled: busy) {
                        self.resetEngine()
                    }
                    if hasLogoutAction {
                        chaiyueAction(title: "退出登录", icon: "rectangle.portrait.and.arrow.right") {
                            self.logoutLogin()
                        }
                    }
                }
            }
        }
    }

    /// ⭐⭐⭐ **底部条左侧的「关闭」**（替代原来右上角那个「好」）⭐⭐⭐
    private var closeButton: some View {
        Button {
            self.dismiss()
        } label: {
            Label("关闭", systemImage: "xmark")
                .font(.system(size: 14, weight: .medium))
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
        }
        .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
            .tint(palette.secondary)
        .disabled(busy)
    }

    // MARK: - 登录状态检测

    private func outputBox(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.field)
                Spacer()
                Button {
                    UIPasteboard.general.string = text
                } label: {
                    Label("复制", systemImage: "doc.on.clipboard")
                        .font(.caption)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                }
            }
            Text(text)
                .font(.caption.monospaced())
                .foregroundStyle(palette.field)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(palette.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.separator, lineWidth: 0.5))
    }

    // MARK: - 书源变量（线路/服务器）

    /// **书源变量**编辑（JSON）
    ///
    /// ⚠️ 为什么需要：🍅大灰狼把**服务器地址（线路）**存在书源变量里
    ///    （`source.getVariable()` → `getArguments(..., "server")`）。
    ///    它的 jsLib 里列了 **8 条线路**，不通就**逐条兜底**（每条等满请求超时）
    ///    ⇒ 设备上如果默认那条不通，详情页会**一直转圈一两分钟** ❗
    /// ⇒ 轻阅以前**没有变量编辑入口** ⇒ 用户没法手动换一条通的路。
    ///    现在给了：把 JSON 里的 `"server"` 改成线路地址即可 ✅
    /// 「本地 / 云端」开关 —— 写进站方变量的 `proxy` 键
    private var proxyBinding: Binding<String> {
        Binding(
            get: {
                // ⭐ 站方的 `proxy` 在**站方变量**里（`getArguments(source.getVariable(), 'proxy')`）⭐
                if let m = try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any],
                   let v = m["proxy"] as? String, !v.isEmpty { return v }
                return "云端"
            },
            set: { newValue in
                var m = (try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any]) ?? [:]
                m["proxy"] = newValue
                if let d = try? JSONSerialization.data(withJSONObject: m),
                   let t = String(data: d, encoding: .utf8) {
                    variableText = t
                }
                // ⭐⭐ 站方变量（站方 getVariable() 读它）+ 书源变量各留一份 ⭐
                //   ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map**（✿UAA：那一格放的是 token）⭐⭐⭐
                let merged = SourceVariables.mergeVars(
                    userJSON: variableText,
                    defaults: SourceVariables.defaultVars(for: source.bookSourceUrl))
                SourceVariables.setHostMap(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
                varsSaved = true
            })
    }

    private var proxyHint: String {
        let hasSid = fqToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            || CookieJar.cookieString(for: "https://fanqienovel.com").contains("sessionid")
        if proxyBinding.wrappedValue == "本地" {
            return hasSid
                ? "✅ 已填番茄 sessionid → 本地模式能自己抓番茄详情页，目录最稳"
                : "⚠️ 本地模式要我们自己抓番茄详情页 → **需要番茄 sessionid**（上面填一个）"
        }
        return "云端 = 交给大灰狼服务器抓（它有缓存 ⇒ 缓存里没有的书会 0 章）"
    }

    private var varsBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("站方变量（线路 / 服务器 / token）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.field)
            Text("⭐ Legado 的「源变量」：**一整串**。聚合源把服务器地址存这儿（默认线路不通时详情页会逐条试 8 条，很慢 ⇒ 把 server 改成一条通的线路）；token / 凭据也放这儿。")
                .font(.caption2).foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // ⭐⭐⭐ **用 LimitedTextEditor**（不是 TextEditor）
            //   真机崩溃日志：TextEditor 粘贴/赋值巨量文本 ⇒ CoreText 排版 10 秒 ⇒ watchdog 杀进程
            //   ⇒ 这里给 8K 上限（站方默认表正常只有 170 字符 ⇒ 够用）⭐
            LimitedTextEditor(text: $variableText, limit: 8_000) { projected in
                message = "站方变量 \(projected) 字符，太大了（上限 8000）⇒ 请只改 server 一项"
                failed = true
            }
                .frame(minHeight: 90)
                .scrollContentBackground(.hidden)
                .padding(8)
                // ⚠️ 这里用 `.regular` 磨砂档（等宽小字要看得清）；
                //    站方的邮箱/密码框用 `.clear` 通透档（栖阅同款）
                .background(palette.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.separator, lineWidth: 0.5))
            // ⚠️ 空的时候**说清为什么空**（2026-10-24 真机：空框让人以为是 App 坏了）
            if variableText.isEmpty {
                Text("现在是空的 ⇒ 站方走它自己的默认表（Legado 语义）。点下面的「**测速并选最快线路**」会跑一次站方 jsLib，把默认变量和线路一起拉回来。")
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button {
                    let raw = variableText.trimmingCharacters(in: .whitespacesAndNewlines)
                    // ⚠️ 空 = 恢复默认（让站方用自己的兜底）
                    //    非空 = **合并站方默认变量**再存（只存一项会把
                    //    server/tab/sources/proxy 全丢掉 ⇒ 源被改坏）
                    if raw.isEmpty {
                        // ⚠️⭐ **清空不是「站方写的」** ⇒ 不许拿它当形态证据 ⭐⭐⭐
                        //   （否则清一次就把 map 形态的源误判成凭据形态 ⇒ 线路写不进去）⭐
                        SourceVariables.setVariable("", for: source.bookSourceUrl, origin: .app)
                    } else {
                        // ⚠️⭐ **不是 JSON 对象**（eg token 串）⇒ **原样存**
                        //   （合并会把 token 弄丢 ⇒ 站方拿不到凭据）⭐
                        let isJSONObject = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) is [String: Any]
                        let merged = isJSONObject
                            ? SourceVariables.mergeVars(
                                userJSON: raw,
                                defaults: SourceVariables.defaultVars(for: source.bookSourceUrl))
                            : raw
                        if isJSONObject {
                            // ⭐⭐ 站方变量（Legado：getVariable() 读它）⭐
                            //   ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map** ⭐⭐⭐
                            SourceVariables.setHostMap(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
                        } else {
                            // ⭐⭐⭐ **用户自己填的凭据**（token 串）⇒ 原样进站方变量 ⭐
                            //   ⇒ 而且它**就是证据**：这一格放的是凭据 ⇒ 凭据形态 ⭐
                            SourceVariables.setVariable(merged, for: source.bookSourceUrl, origin: .station)
                            // ⭐⭐⭐⭐⭐ **凭据双写**（2026-10-29 真机 401「目录 0 章」根因）
                            //   ⇒ **新版**站方源从**书源变量**的 `token` 项读凭据（`source.get('token')`）
                            //   ⇒ 只写站方变量 ⇒ 新版源读不到 ⇒ 请求头 `Bearer ` 空 ⇒ 401 ⭐⭐⭐
                            //   ⇒ 两套都写 ⇒ 新旧版站方源都能读到 ⭐
                            //   ⚠️ 必须在 setVariable **之后**（形态证据要先落盘 ⇒ 双写才知道该不该做）⭐
                            SourceVariables.mirrorCredentialToVars(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
                        }
                    }
                    variableText = SourceVariables.variable(for: source.bookSourceUrl)
                variableText = SourceVariables.variable(for: source.bookSourceUrl)
                    varsSaved = true
                } label: {
                    Label(varsSaved ? "已保存" : "保存", systemImage: varsSaved ? "checkmark" : "square.and.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
                if !variableText.isEmpty {
                    Button {
                        variableText = ""
                        // ⚠️⭐ **清空不是「站方写的」** ⇒ 不许拿它当形态证据 ⭐⭐⭐
                        SourceVariables.setVariable("", for: source.bookSourceUrl, origin: .app)
                        varsSaved = true
                    } label: {
                        Text("清空（用默认线路）")
                            .font(.system(size: 13))
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                    }
                    .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
                }
            }
            // ── 本地 / 云端（站方的 proxy 变量）────────────────
            //  ⭐ 站方 JS 里 `if (url != "" && proxy == "本地")` 才会**自己去抓番茄详情页**，
            //    把 html 交给大灰狼服务器解析章节；
            //    「云端」= 让服务器自己抓（它有缓存 ⇒ 缓存没有的书就 0 章）。
            //  ⇒ 填了番茄 sessionid 就选「本地」，目录最稳 ✅
            HStack(spacing: 10) {
                Text("抓取方式").font(.system(size: 13))
                Picker("", selection: proxyBinding) {
                    Text("本地（我们自己抓番茄）").tag("本地")
                    Text("云端（服务器抓，有缓存）").tag("云端")
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
            }
            Text(proxyHint)
                .font(.caption2).foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // ── 线路测速：并发试所有站方线路，挑最快的一条写进变量 ──
            Button {
                probingHosts = true
                probeResult = ""
                Task { await probeLines() }
            } label: {
                Label(probingHosts ? "测速中…" : "测速并选最快线路", systemImage: "speedometer")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
            .disabled(probingHosts)
            if !probeResult.isEmpty {
                Text(probeResult)
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 并发测速站方的所有线路 → 把最快的一条写进书源变量的 `server`
    ///
    /// ⚠️ 为什么需要（2026-10-21 真机）：`v5.langge.uk` 在用户网络里**直接超时**
    ///    ⇒ 站方详情页会**逐条试 8 条线路** ⇒ 详情页转圈一两分钟 ❗
    ///    ⇒ 一次并发测速（6 秒超时）→ 挑通的写进去 ⇒ 立刻恢复 ✅
    private func probeLines() async {
        defer { probingHosts = false }
        // ⭐ 顺便把站方默认变量拉回来（jsLib 的 getArguments 兜底表）
        //   ⇒ 「打开面板不再发网络请求」之后，这里是唯一的拉取入口
        //   ⇒ 拉不到就提示（引擎卡住 / 站方服务器不通）⇒ 用户一眼知道是哪边的问题 ⭐
        let defaults = await SourceService.shared.sourceDefaultVars(source: source)
        if !defaults.isEmpty {
            // ⭐⭐ 站方变量（Legado：getVariable() 读它）⇒ 线路/设置都在这儿 ⭐
            variableText = SourceVariables.variable(for: source.bookSourceUrl)
        }
        var hosts: [String] = (try? await SourceService.shared.sourceHosts(source: source)) ?? []
        // 兜底：当前变量里的 server 也一起测
        if let m = try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any],
           let sv = m["server"] as? String, !sv.isEmpty, !hosts.contains(sv) {
            hosts.insert(sv, at: 0)
        }
        guard !hosts.isEmpty else {
            probeResult = "没拿到站方的线路列表（jsLib 里没有 host 数组？）"
            return
        }
        let results = await LegadoCompat.pingHosts(hosts, timeout: 6)
        let ok = results.filter { ($0["ok"] as? Bool) == true }
        guard let best = ok.first, let host = best["host"] as? String else {
            // ⚠️ 不用嵌套引号的字符串插值（Swift 里 `\(r["host"])` 这种写法很容易被转义搞坏）
            let detail = results.map { r -> String in
                let h = r["host"] as? String ?? ""
                let good = (r["ok"] as? Bool) == true
                return h + (good ? " 通" : " 不通")
            }.joined(separator: "、")
            probeResult = "全部线路都不通：\(detail)"
            return
        }
        let ms = (best["ms"] as? Int) ?? -1
        // ⭐⭐ 写进**站方变量**的 server（站方 `getArguments(source.getVariable(),'server')` 读它）⭐
        var m = (try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any]) ?? [:]
        m["server"] = host
        if let d = try? JSONSerialization.data(withJSONObject: m),
           let t = String(data: d, encoding: .utf8) {
            variableText = t
        }
        let merged = SourceVariables.mergeVars(
            userJSON: variableText,
            defaults: SourceVariables.defaultVars(for: source.bookSourceUrl))
        // ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map**（✿UAA：那一格放的是 token）⭐⭐⭐
        SourceVariables.setHostMap(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
        variableText = SourceVariables.variable(for: source.bookSourceUrl)
        varsSaved = true
        bestHost = host
        // ⚠️ 文案照抄栖阅的「检测当前服务器」卡片（用户点名喜欢这个 UX ✅）
        //   栖阅原文：【网络环境优良】<服务器> 解析时间：0s / 延迟低，推荐使用此接口
        let grade = ms <= 1500 ? "网络环境优良" : (ms <= 4000 ? "网络环境一般" : "网络环境较差")
        let tip = ms <= 1500 ? "延迟低，推荐使用此接口" : "延迟偏高，可点「测速」换一条"
        probeResult = "💗【\(grade)】\n\(host)\n解析时间：\(max(ms, 0))ms\n\(tip)"
        Toast.show("✅ 正在检测：\(host) 请稍等~")
    }

    // MARK: - 番茄 sessionid（手动兜底）

    /// 番茄 sessionid 手动输入框
    ///
    /// ⚠️ 为什么需要：发现页那句「您还未登陆番茄账号」是**大灰狼服务器**说的，
    ///    它靠请求头里的 `sessionid` 认人。那个 sessionid 来自**我们 App 自己的 cookie 罐**。
    ///    ⇒ **在 Safari 里登录番茄没用**（cookie 在 Safari 的罐里，App 读不到）
    ///    ⇒ 只有在 App 内置浏览器里登录才会进我们的罐
    ///    ⇒ 万一内置浏览器那条路不通，站方**本来就支持手动填**：
    ///       `source.getLoginInfoMap()['手动填写番茄token(可不填)']` → 这里给它入口 ✅
    private var fqTokenBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("番茄 sessionid（可选）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.field)
            TextField("从 fanqienovel.com 复制 sessionid", text: $fqToken)
                .glassField()
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            // App 自己 cookie 罐里有没有番茄 sessionid
            let jarCookie = CookieJar.cookieString(for: "https://fanqienovel.com")
            let hasJar = jarCookie.contains("sessionid")
            Text(hasJar
                 ? "✅ App 的 cookie 罐里已有番茄 sessionid（内置浏览器登录成功）"
                 : "⚠️ App 的 cookie 罐里**没有**番茄 sessionid（在 Safari 登录的读不到）")
                .font(.caption2)
                .foregroundStyle(hasJar ? palette.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    let raw = fqToken.trimmingCharacters(in: .whitespacesAndNewlines)
                    // ① ⭐⭐⭐⭐⭐ **绝不再往 `loginHeader` 槽里写「Cookie: …」**（2026-11-24 真机真凶）⭐⭐⭐⭐⭐
                    //   ⇒ **站方的 token 也存在这个槽**（`source.putLoginHeader(token)`）⭐⭐⭐
                    //   ⇒ ⇒ 番茄兜底一写 ⇒ **站方的 token 被冲掉** ⇒ ⇒ 站方回「**Token 格式错误**」⭐⭐⭐
                    //   ⇒ ⇒ 而且新引擎（柴阅）只认 **JSON 形态**的 loginHeader ⇒
                    //      `"Cookie: …"` 形态**本来就注入不了请求头** ⇒ **纯破坏、零收益** ⭐⭐⭐
                    //   ⇒ 现在：番茄 sessionid 走**站方真正读的两条路** ⭐⭐⭐
                    //      ① `source.getLoginInfoMap()['手动填写番茄token(可不填)']`（站方 jsLib 直接读 ✅）
                    //      ② **真 cookie**（站方主路径就是 `cookie.getCookie('fanqienovel.com')` ✅）
                    // ② 站方自己读这个键（双保险，两边都能用）
                    //    ⚠️ 站方取值用正则 `/sessionid=[^;]+/` ⇒ **必须带 `sessionid=` 前缀**
                    //    只填裸值的话正则匹配不上 ⇒ fqssionid 为空 ⇒ 白填 ❗
                    let stationSide = raw.isEmpty ? "" :
                        (raw.contains("sessionid=") ? raw : "sessionid=" + raw)
                    SourceVariables.setLoginInfoValue(
                        "手动填写番茄token(可不填)", stationSide,
                        for: source.bookSourceUrl)
                    // ③ **再写一份成真 cookie**（站方主路径就是 cookie.getCookie('fanqienovel.com')）
                    if !raw.isEmpty { Self.writeFanqieCookie(raw) }
                    fqTokenSaved = !raw.isEmpty
                } label: {
                    Label(fqTokenSaved ? "已保存" : "保存", systemImage: fqTokenSaved ? "checkmark" : "square.and.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
                .tint(palette.accent)
                Text("App 读不到 Safari 的 cookie；在 App 内置浏览器登录番茄最省事，这个是兜底")
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(palette.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.separator, lineWidth: 0.5))
    }

    // MARK: - 动作

    private func binding(_ key: String) -> Binding<String> {
        Binding(
            get: { values[key] ?? "" },
            set: { newValue in
                values[key] = newValue
                // ⚠️ 落盘（按源）—— 重进面板/重启 App 都还在 ✅
                SourceVariables.setLoginFormValues(values, for: source.bookSourceUrl)
            }
        )
    }

    /// **从 App 的 cookie 罐里自动抓番茄 sessionid** → 填进输入框 + 直接写进站方读的两个地方
    ///
    /// ⚠️ 为什么必须自动（2026-10-21 用户反馈「登录了的，那个输入框里啥也没有」）：
    ///    用户在**内置浏览器**里登录番茄后，sessionid 其实**已经在 App 的 cookie 罐里**了，
    ///    但那个输入框是「手动兜底」→ 不会自动填 → 用户以为没登录成功。
    /// ⇒ 现在：内置浏览器登录完（loginUi 的动作跑完）→ 自动抓 → 自动填 → **自动写进**
    ///   ① `source.getLoginInfoMap()['手动填写番茄token(可不填)']`（站方 jsLib 直接读这个键 ✅）
    ///   ② **真 cookie**（站方主路径就是 `cookie.getCookie('fanqienovel.com')` ✅）
    ///   ⚠️⚠️ **绝不再写 `loginHeader` 槽**（2026-11-24 真机「Token 格式错误」真凶）：
    ///      **站方的 token 也存在那个槽** ⇒ 番茄一写就把 token 冲掉 ⇒ 站方直接拒 ⭐⭐⭐
    ///      ⇒ 而且柴阅引擎只认 **JSON 形态**的 loginHeader ⇒ `"Cookie: …"` 形态**本来就注入不了** ⭐⭐⭐
    ///      ⇒ ⇒ 写它 = **纯破坏、零收益** ⭐⭐⭐
    private func autoFillFQSessionId() {
        let jar = CookieJar.cookieString(for: "https://fanqienovel.com")
        guard let sid = Self.extractSessionId(jar), !sid.isEmpty else { return }
        if fqToken != sid { fqToken = sid }
        SourceVariables.setLoginInfoValue("手动填写番茄token(可不填)", sid, for: source.bookSourceUrl)
        // ⭐⭐⭐⭐⭐ **绝不再往 `loginHeader` 槽里写「Cookie: sessionid=…」**（2026-11-24 真机真凶）⭐⭐⭐⭐⭐
        //   ⇒ **站方的 token 也在这个槽** ⇒ ⇒ 番茄这次写会把 token 冲掉 ⇒ ⇒ 「Token 格式错误」⭐⭐⭐
        //   ⇒ 番茄 sessionid 走**真 cookie**（站方主路径）+ loginInfo 键 ⇒ 两条路都通 ⭐⭐⭐
        Self.writeFanqieCookie(sid)
        fqTokenSaved = true
    }

    /// ⭐⭐⭐ **把番茄 sessionid 写成真 cookie**（站方主路径：`cookie.getCookie('fanqienovel.com')`）⭐⭐⭐
    ///
    /// ⚠️ 为什么要独立成一个函数：**两个入口**（手动保存 / 自动抓）都要写 ⇒ ⇒ 抽出来免得漏 ⭐⭐⭐
    private static func writeFanqieCookie(_ raw: String) {
        let sid = raw.contains("sessionid=")
            ? String(raw.dropFirst("sessionid=".count))
            : raw
        guard !sid.isEmpty else { return }
        if let c = HTTPCookie(properties: [
            .domain: "fanqienovel.com", .path: "/",
            .name: "sessionid", .value: sid,
            .expires: Date().addingTimeInterval(60 * 60 * 24 * 30)
        ]) {
            HTTPCookieStorage.shared.setCookie(c)
        }
    }

    /// 从 cookie 串里抠出 sessionid 的值
    private static func extractSessionId(_ cookieString: String) -> String? {
        for part in cookieString.split(separator: ";") {
            let kv = part.trimmingCharacters(in: .whitespaces)
            if kv.lowercased().hasPrefix("sessionid=") {
                let v = String(kv.dropFirst("sessionid=".count)).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { return v }
            }
        }
        return nil
    }

    /// 解析 loginUi（字段名 / 类型 / 按钮动作）
    ///
    /// ⭐⭐⭐⭐⭐ **两条路，先静态后柴阅**（2026-11-21 真机「登录界面没按钮」实证）⭐⭐⭐
    ///   · **静态 JSON** ⇒ 轻阅自己解析（快、秒开）⭐⭐⭐
    ///   · **`@js:` / `<js>` 薄壳** ⇒ 静态解析**必然失败** ⇒ 面板空白、**一个按钮都没有** ⭐⭐⭐
    ///     ⇒ 必须让**柴阅求值**（`resolveLoginRows`：先跑 `loginJs`、再求值 `loginUi`）⭐⭐⭐
    ///   ⇒ 顺序：**先出静态的（秒开）** ⇒ 再用柴阅的行**替换/补齐**（覆盖 @js: 的情况）⭐⭐⭐
    private func load() async {
        // ⭐⭐⭐ **先把模型缺的字段从「原始 JSON 存档」补上**（2026-10-24 真机）
        //   老版本存下来的源缺 `loginUi` ⇒ 登录界面整没了 ⇒ 这里补回来（不用重导）
        let src = SourceRawArchive.patch(source)
        // ⚠️ 已存的**表单值**回填（邮箱/密码等）—— 以前只在内存里，
        //    关掉面板就没了 ❗（2026-10-21 用户反馈）
        let saved = SourceVariables.loginFormValues(for: source.bookSourceUrl)
        if !saved.isEmpty {
            for (k, v) in saved { values[k] = v }
        }
        // 已存的番茄 token 回填
        fqToken = SourceVariables.loginInfo(for: source.bookSourceUrl)["手动填写番茄token(可不填)"] ?? ""
        fqTokenSaved = !fqToken.isEmpty
        // ⚠️ 存的没有 → 从 cookie 罐自动抓（内置浏览器登录过的就抓得到）
        if fqToken.isEmpty { autoFillFQSessionId() }
        // ⚠️ 显示**合并后**的变量（站方默认 + 你的改动）
        //    站方的 `getArguments` 只在变量串为空时才给默认表 ⇒ 只显示用户那几项
        //    会让人以为「只有 server 一项」，也不知道 proxy/tab 这些默认值去哪了。
        //
        // ⭐⭐⭐ **存量变量超长 ⇒ 自动清掉 + 告诉用户**（2026-10-24 真机崩溃日志）
        //   变量是**回流**的（引擎回传 ⇒ 存成用户变量 ⇒ 下次再喂回去）
        //   ⇒ 手滑存过一次大文本（158KB 那种）⇒ **永久**撑大
        //   ⇒ 登录面板一弹出来就排版巨量文本 ⇒ **10 秒排不完 ⇒ watchdog 杀进程** ⭐⭐⭐
        //   ⇒ 现在：**自动清掉**（`effectiveVars` 也会截断到 8K ⇒ 双保险）
        if SourceVariables.varsTooLong(for: source.bookSourceUrl) {
            SourceVariables.setVars("", for: source.bookSourceUrl)
            message = "你之前存了一份超大的书源变量（已被丢弃）⇒ 现在变量是干净的，可以重新填 server"
            failed = true
        }
        variableText = SourceVariables.variable(for: source.bookSourceUrl)
        // ── ① 静态 JSON（快 ⇒ 秒开）────────────────────────────────────────
        //   ⭐⭐⭐⭐⭐ **保留 `viewName` 表达式**（2026-11-21 真机实证）⭐⭐⭐
        //   ⇒ 有些书源把「人话标题」放在 `viewName`（**表达式**，如 `jmModeLabel('漫画')`）
        //     而 `name` 是**技术名**（`jmModeN`）⇒ ⇒ 面板显示技术名 ⇒
        //     ⇒ **用户看到的是「没有小说 / 漫画 / 视频 这些按钮」**（其实有，只是认不出）⭐⭐⭐
        var viewExprs: [String] = []
        if let raw = src.loginUi, !raw.isEmpty,
           let data = raw.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            fields = arr.compactMap { item in
                guard let name = item["name"] as? String else { return nil }
                viewExprs.append((item["viewName"] as? String) ?? "")
                // ⭐⭐⭐ **技术名进 `name`，显示名先等于技术名**（2026-11-27 修正）⭐⭐⭐
                //   ⇒ 下面 ③ 求值完 `viewName` 后**只改 `displayName`** ⇒ **`name`（表单键）保住** ⭐⭐⭐
                return Field(name: name,
                             displayName: name,
                             type: (item["type"] as? String) ?? "text",
                             action: (item["action"] as? String) ?? "",
                             chars: (item["chars"] as? [String]) ?? [])
            }
            // ⭐⭐⭐ **有没有「退出登录」按钮**（柴阅同款判据）⭐⭐⭐
            hasLogoutAction = arr.contains { item in
                ((item["type"] as? String) ?? "") == "button"
                    && ((item["action"] as? String) ?? "").contains("logout")
            }
        }

        // ── ② ⭐⭐⭐ **柴阅求值**（`@js:` 的 loginUi ⇒ 静态解析拿不到行）⭐⭐⭐
        //   ⇒ 站方的登录表单常常是 `@js:` 薄壳（正文在 jsLib 里）⭐⭐⭐
        //   ⇒ 静态失败 ⇒ 面板空白 ⇒ **没有按钮** ⇒ 用户以为「这个源不支持登录」⭐⭐⭐
        //   ⇒ 柴阅的 `resolveLoginRows` 会**先跑 loginJs、再求值 loginUi** ⇒ 行拿得到 ⭐⭐⭐
        do {
            let rows = try await SourceService.shared.loginRows(source: source)
            let mapped: [Field] = rows.compactMap { r in
                guard !r.name.isEmpty else { return nil }
                // ⭐⭐⭐ **技术名进 `name`（表单键）**、人话名进 `displayName`（显示）⭐⭐⭐
                //   ⇒ 与柴阅 `LoginRow` 的 `name`/`viewName` 语义一致 ⭐⭐⭐
                return Field(name: r.name,
                             displayName: r.displayName.isEmpty ? r.name : r.displayName,
                             type: r.type, action: r.action, chars: r.chars)
            }
            // ⭐⭐⭐⭐⭐ **只在【静态解析不出来】时才用柴阅的行**（2026-11-21 实证）⭐⭐⭐
            //   ⇒ 柴阅的 `resolveLoginRows` **只处理 `@js:`/`<js>`**；静态 JSON 走它的**预设行** ⭐⭐⭐
            //   ⇒ 若无条件用柴阅的行覆盖 ⇒ **静态源会被预设行顶掉**（可能不是站方真正的行）⭐⭐⭐
            //   ⇒ 规则：**静态优先**（秒开且最准）⇒ 静态为空才用柴阅求值出来的 ⭐⭐⭐
            if fields.isEmpty, !mapped.isEmpty { fields = mapped }
            // ⭐⭐⭐ 柴阅路径也判一次（静态解析失败时用柴阅的行）⭐⭐⭐
            if !hasLogoutAction {
                hasLogoutAction = rows.contains { r in
                    r.type == "button" && r.action.contains("logout")
                }
            }
        } catch {
            // ⚠️ **如实说清**（不静默 ⇒ 用户知道「没按钮」是引擎没给还是源没有）⭐⭐⭐
            if fields.isEmpty {
                message = "登录表单取不到：\(String(describing: error))"
                failed = true
            }
        }

        // ── ③ ⭐⭐⭐⭐⭐ **统一求值 `viewName`**（静态 / 柴阅两条路都要）⭐⭐⭐
        //   ⇒ 静态 loginUi 的行由宿主自己解析 ⇒ 但 `viewName` 是表达式 ⇒ **仍需引擎求值** ⭐⭐⭐
        //   ⇒ **一次求值一批**（静态路径不经过柴阅的 loginRows ⇒ 这里单独调一次）⭐⭐⭐
        //   ⚠️⭐⭐⭐ **只改 `displayName`（显示），绝不改 `name`（表单键）**（2026-11-27 修正）⭐⭐⭐
        //   ⇒ 之前改的是 `name` ⇒ 对 `viewName` 型书源（技术名 `jmModeN`）
        //     ⇒ **表单值会用「人话」当键** ⇒ 站方脚本读 `result['jmModeN']` 读不到 ⇒ **登录参数全错** ⭐⭐⭐
        if !viewExprs.isEmpty, viewExprs.contains(where: { !$0.isEmpty }) {
            if let names = try? await SourceService.shared.loginViewNames(source: source, expressions: viewExprs),
               names.count == fields.count {
                fields = fields.enumerated().map { idx, f in
                    let d = names[idx]
                    return d.isEmpty ? f : Field(name: f.name, displayName: d,
                                                 type: f.type, action: f.action, chars: f.chars)
                }
            }
        }
    }

    /// ⭐⭐⭐⭐⭐ **主「登录」**（跑站方 loginUrl + login()）⭐⭐⭐
    ///
    /// ⚠️ **与「行按钮」的区别**：行按钮跑的是 `loginJs + action`；
    ///   而这个跑的是站方**完整的登录流程**（`loginUrl` + `login()`）⭐⭐⭐
    ///   ⇒ **不少书源的登录就是「直接打开登录网站」** ⇒ 必须走这条 ⭐⭐⭐
    private func submitLogin() {
        let s = source
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                let values = self.values
                try await SourceService.shared.loginSubmit(source: s, formValues: values)
                self.message = "✅ 已执行站方登录流程（登录网站可能已在 App 内置浏览器打开）"
                SourceVariables.setLoginFormValues(values, for: s.bookSourceUrl)
            } catch {
                self.message = "❌ 登录失败：\(error.localizedDescription)"
                self.failed = true
            }
        }
    }

    /// ⭐⭐⭐⭐⭐ **「退出登录」**（跑站方带 `logout` 的 action）⭐⭐⭐
    private func logoutLogin() {
        let s = source
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                try await SourceService.shared.loginLogout(source: s)
                self.message = "✅ 已执行站方退出流程"
            } catch {
                self.message = "❌ 退出失败：\(error.localizedDescription)"
                self.failed = true
            }
        }
    }

    /// 跑一个 loginUi 按钮的动作
    ///
    /// ⚠️⚠️ **`busy` 一定要用 defer 放开**：
    ///    以前 `busy = false` 写在 do/catch 里 → **op 永不返回时两个分支都不走**
    ///    → `busy` 永远 true → 面板里**所有按钮全被禁用** → 「登录都点不了了」。
    ///    这是用户真机报的原话。
    private func run(_ action: String) {
        guard !action.isEmpty else { return }
        busy = true
        runningAction = action
        message = ""
        stationMessages = []
        Task { @MainActor in
            // ⚠️ 一定会放开（哪怕 op 卡死/抛错/超时）
            defer {
                busy = false
                runningAction = nil
                // ⚠️ 登录动作跑完 = 内置浏览器已经关了 → cookie 罐里该有 sessionid 了
                //    → 自动抓 + 自动写进站方读的那个键（用户不用手抄）
                autoFillFQSessionId()
            }
            do {
                let r = try await withTimeout(seconds: Self.actionTimeout) {
                    try await SourceService.shared.login(
                        source: source, action: action, formValues: values)
                }
                stationMessages = r.messages
                if r.ok {
                    // ⚠️ 「执行完成」不代表登录成功 —— 站方说啥才算啥
                    message = r.messages.isEmpty
                        ? "执行完成（站方没回话，自己点「检测登录状态」确认）"
                        : ""
                    failed = false
                } else {
                    message = r.message.isEmpty ? "执行失败" : r.message
                    failed = true
                }
            } catch {
                message = error.localizedDescription
                failed = true
            }
        }
    }

    /// 一个登录动作最多等多久（秒）
    /// ⚠️ 不能太短：🍅番茄登录要等用户在浏览器里登录完（可能几分钟）
    /// ⭐⭐⭐ **登录动作的 UI 级超时**：330 秒 → **90 秒**
    ///   原来 330 秒（5 分半）是为了「浏览器登录要用户手动操作」⇒
    ///   但**站方服务器不通**时也一起等 5 分半 ⇒ 用户看到的就是「**app 卡死了**」⭐⭐⭐
    ///   （用户原话：「打开登录还把 app 卡死了」）
    ///   ⇒ 现在：**90 秒**（浏览器那个 op 自己有 5 分钟看门狗，够用）
    ///   ⇒ 超时后按钮自动放开 + 提示，不会再把面板锁死 ⭐
    static let actionTimeout: Double = 90

    /// 给 SwiftUI 的超时包装（`Task.sleep` + 竞速）
    private func withTimeout<T>(seconds: Double,
                                _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw NSError(domain: "qrlite", code: -1, userInfo: [
                    NSLocalizedDescriptionKey:
                        "操作超时（\(Int(seconds)) 秒）—— 引擎可能卡住了，点「重置引擎」再试"
                ])
            }
            guard let first = try await group.next() else {
                throw NSError(domain: "qrlite", code: -2, userInfo: [
                    NSLocalizedDescriptionKey: "操作没有结果"
                ])
            }
            group.cancelAll()
            return first
        }
    }

    /// 跑一次登录状态检测
    private func probe() {
        probing = true
        report = nil
        Task { @MainActor in
            // ⚠️⚠️ **必须有 UI 级超时**（2026-10-24 真机「打开登录把 app 卡死」）
            //   `LoginStatus.probe` 里有多次引擎调用（loginProbe + 独立硬验证）
            //   ⇒ 引擎卡住时它**永远不返回** ⇒ `probing` 永远 true
            //   ⇒ 「检测登录状态」按钮**永远转圈** ⇒ 用户看到的又是「点不动 / 卡死」⭐⭐⭐
            //   ⇒ 现在：90 秒后自动收场（按钮放开 + 说清发生了什么）
            do {
                let r = try await withTimeout(seconds: 90) { await LoginStatus.probe(source) }
                report = r
            } catch {
                report = LoginStatusReport(
                    verdict: "不确定",
                    loggedIn: false,
                    lines: ["⏱ 检测超时（90 秒）⇒ 引擎/站方服务器没响应。",
                            "· 站方服务器不通时会这样（点上面的「测速并选最快线路」换一条线路）",
                            "· 引擎卡住的话点「重置引擎」换掉它"],
                    stationMessages: [],
                    baseUrl: "")
            }
            probing = false
        }
    }

    /// 引擎卡死时的急救：换掉那个卡死的 WKWebView
    private func resetEngine() {
        LegadoEngineBackend.shared.dropSession(for: "")
        message = "引擎已重置，可以再试一次了"
        failed = false
    }
}

// MARK: - 玻璃输入框

extension View {
    /// ⭐ **玻璃输入框**（栖阅登录页同款：通透，能看到底下的插画）
    ///
    /// ⚠️ 必须 `textFieldStyle(.plain)` —— `.roundedBorder` 会画自己的边框+底色
    ///    ⇒ 玻璃套边框 = 一坨糊（同「按钮那个 .bordered」的坑）
    ///
    /// ⚠️ 2026-10-22：原来把它定义在 `SourceLoginSheet` **struct 里面**
    ///    ⇒ 只有那个 struct 能用 ⇒ `TextField` 用不了（CI 报 no member 'glassField'）
    ///    ⇒ 必须是 **View 的扩展** ⭐
    func glassField() -> some View {
        // ⚠️⚠️ **这里是【文件级 extension】⇒ 拿不到 SourceLoginSheet 的实例成员 `palette`**（CI646 实锤：
        //   「cannot find 'palette' in scope」）⇒ ⇒ 用**静态的**柴阅配色 ⭐⭐⭐
        let p = ChaiyueLoginPalette.chaiyue
        return self
            .textFieldStyle(.plain)
            .foregroundStyle(p.field)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(p.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(p.separator, lineWidth: 0.5))
    }
}
