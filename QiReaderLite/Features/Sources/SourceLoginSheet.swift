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
    /// ⭐⭐⭐⭐⭐ **登录服务层**（2026-12-11 · 照抄 Leaflow 的 `LoginServiceProtocol`）⭐⭐⭐⭐⭐
    ///   ⇒ 面板不再直接调 `SourceService.shared` ⇒ **可注入 ⇒ 可测** ⭐⭐⭐
    private let loginService: LoginServicing

    init(source: BookSource, loginService: LoginServicing = LoginService()) {
        self.source = source
        self.loginService = loginService
    }

    @Environment(\.dismiss) private var dismiss

    // ⭐⭐⭐⭐⭐ **书源事件总线**（引擎 → 宿主 UI）⭐⭐⭐⭐⭐
    //   ⇒ 站方脚本在登录页里能**切二级菜单**（`java.reLoginView()`）、
    //     也能**往登录界面写值**（`java.upUiData` / `java.upLoginData`）⭐⭐⭐
    //   ⇒ 以前**宿主从来没注册过引擎的事件回调** ⇒ 通知打到空气
    //     ⇒ 站方以为重画了 ⇒ 轻阅的登录页**不换行** ⇒ 用户看到「点了没反应」⭐⭐⭐
    //   ⇒ 现在：**接住事件** ⇒ 开着的登录页收到就换行 / 写值 ⭐⭐⭐
    @ObservedObject private var bus = LoginEventBus.shared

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
    /// ⭐⭐⭐⭐⭐ **这个源有没有「退出登录」按钮**（柴阅同款判据：行里 action 含 `logout`）⭐⭐⭐
    @State private var hasLogoutAction = false
    // ⭐⭐⭐⭐⭐ **站方「当前状态」行的键**（2026-12-01 · 照搬参考 App）⭐⭐⭐⭐⭐
    //   ⇒ 站方在 `loginUi` **第 0 行**放了一行「📌 当前状态（点击复制）」（type=text）⭐⭐⭐
    //   ⇒ 站方 `nhSay(msg)` 用 `java.upUiData({"📌 当前状态（点击复制）": msg})` **往这一行写状态**⭐⭐⭐
    //   ⇒ 参考 App 把这一行渲染成【一张卡】（标题「当前状态」+「点击复制」+ 站方文本）⭐⭐⭐
    //   ⇒ 轻阅以前自己造了一张「检测报告」卡顶替它 ⇒ **那是轻阅自己的，不是柴阅的**⭐⭐⭐
    //     （用户原话：「这个弹窗我让你照搬柴阅的啊，你这个还是轻阅自己的」）⭐⭐⭐
    //   ⇒ 现在：**这一行单独成卡**，内容就是**站方写来的** ⇒ 与参考 App 逐字同款 ⭐⭐⭐
    @State private var stationStatusKey: String = ""
    /// 番茄 sessionid（手动兜底）
    @State private var fqToken = ""
    /// ⭐⭐⭐⭐⭐ **登录头「查看原文」**（2026-12-11 · 照抄 Leaflow：登录头可看/可改/可删）⭐⭐⭐⭐⭐
    ///   ⚠️ 原文**只进 UI**，绝不进日志（日志走 `LogRedactor` 脱敏）⭐⭐⭐
    @State private var showLoginHeaderRaw = false
    /// ⭐⭐⭐⭐⭐ **浏览器里观察到的 Cookie 头**（Leaflow 的 `_latestObservedCookieHeader`）⭐⭐⭐⭐⭐
    ///   ⇒ 每加载完一页就更新 ⇒ 登录过程中就能看到「到底拿到了什么」⭐⭐⭐
    ///   ⚠️ **只观察 + 展示**，**不写登录头槽**（那个槽归站方管）⭐⭐⭐
    @State private var observedCookieHeader = ""
    /// ⭐⭐⭐⭐⭐ **登录头编辑器**（2026-12-12 · 补 Leaflow 的「登录头可改」）⭐⭐⭐⭐⭐
    @State private var showLoginHeaderEditor = false
    /// ⭐⭐⭐ 番茄 token 有没有保存过
    /// ⚠️ **站方变量 / 书源变量（线路 / token）已经搬去【书源详情面板 → 变量设置】**（2026-12-01）
    ///   ⇒ 登录页**不再**放书源级的东西（层级归位 ⇒ 与参考 App 一致）⭐⭐⭐
    @State private var fqTokenSaved = false

    /// ⭐ **栖阅登录页那种「浅色玻璃 + 蓝字」的按钮**（2026-10-22 用户截图对照）
    ///
    /// 栖阅那页：19 个站方按钮**全是玻璃块**，底下的插画直接透上来 ⇒ `.clear` 档
    /// ⚠️ 必须同时做两件事，少一个就露馅：
    ///   ① `buttonStyle(.plain)` —— `.bordered` 会画自己的边框+底色 ⇒ **玻璃套边框 = 一坨糊**
    ///   ② 文字显式 `foregroundStyle` —— `.plain` 下 `.tint()` 不生效 ⇒ 蓝字要自己给
    /// ⭐⭐⭐⭐⭐ **柴阅观感的按钮样式**（浅色底 + 柴阅字色；不用轻阅那套深色玻璃）⭐⭐⭐⭐⭐
    /// ⚠️ **颜色必须由外面传进来**（`palette` 是外层 View 的实例成员 ⇒ 嵌套类型访问不到）⭐⭐⭐
    /// ⚠️⭐⭐⭐ **2026-12-01：这个样式已提到【文件级】**（`ChaiyueActionButtonStyle.swift`）⭐⭐⭐
    ///   ⇒ 原来它是**本 struct 的嵌套类型** ⇒ 「变量设置」面板（另一个文件）**用不了**
    ///     ⇒ CI 实锤「cannot find 'ChaiyueActionButtonStyle' in scope」⭐⭐⭐
    ///   ⇒ 现在两个面板共用一份 ⇒ 观感统一、也不重复写 ⭐⭐⭐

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
                    await loginService.ensureFastLine(for: source)
                    // ⚠️⚠️ **别在这儿拉站方默认变量**（2026-10-24 真机「打开登录把 app 卡死」）
                    //   那个调用要**跑站方 jsLib + 发网络请求**（大灰狼的服务器经常 502）
                    //   ⇒ 卡在引擎队列里 ⇒ 面板一直转 ⇒ 用户以为 App 死了 ⭐⭐⭐
                    //   ⇒ 现在：**打开面板只读本地缓存**（同步、秒开）
                    //   ⇒ 想拉默认值/测速，去【书源详情面板 → 变量设置】⭐
                }
                // ⚠️⚠️⚠️ **不再强制浅色**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
                //   ⇒ 柴阅/栖阅的玻璃是**动态色**（`Tok` 随系统深浅）⇒ 深色 App 下就是深色玻璃 ⭐⭐⭐
                //   ⇒ 轻阅以前强制浅色 ⇒ **浅色玻璃压深色底** ⇒ 不通透 ⇒ 「不像一块大玻璃」⭐⭐⭐
                //   ⇒ 现在**跟随 App 主题**（深色 App ⇒ 深色玻璃 + 浅色字）⇒ 与柴阅的深色模式一致 ⭐⭐⭐
                // ── ⭐⭐⭐⭐⭐ **站方要【重画登录界面】**（`java.reLoginView()`）⭐⭐⭐⭐⭐
                //   ⇒ 站方的登录页是**二级菜单**（点「UAA」⇒ 换成 UAA 那个子菜单）⭐⭐⭐
                //   ⇒ 站方改菜单的方式就是**重新生成一遍登录界面** ⇒ 引擎发 `.reLoginView` ⭐⭐⭐
                //   ⇒ 以前**没人接这个事件** ⇒ 通知打到空气 ⇒ **点了没反应**⭐⭐⭐
                //   ⇒ 现在：**重新取一遍行** ⇒ 表单换行 ⇒ 子菜单就切过去了 ⭐⭐⭐
                .onChange(of: bus.reloadTick) { _, _ in
                    guard bus.reloadKey == source.bookSourceUrl else {
                        // ⚠️ 不是这个源的 ⇒ 不许动（别的源正在登录）⭐⭐⭐
                        EngineLogPanel.shared.appendLog(
                            "[login-bus] reLoginView 源不匹配：\(bus.reloadKey) ≠ \(source.bookSourceUrl)")
                        return
                    }
                    Task { @MainActor in await reloadRows() }
                }
                // ── ⭐⭐⭐⭐⭐ **站方往登录界面【写值】**（`java.upUiData` / `java.upLoginData`）⭐⭐⭐⭐⭐
                //   ⇒ 典型：NovelHub 的「📌 当前状态（点击复制）」那一行（站方 `nhSay` 写的）⭐⭐⭐
                //   ⇒ **只写内存、不落盘**（柴阅上游也是只写内存）⇒ 别把状态文本存成表单值⭐⭐⭐
                .onChange(of: bus.data) { _, incoming in
                    guard bus.dataKey == source.bookSourceUrl else {
                        EngineLogPanel.shared.appendLog(
                            "[login-bus] upLoginData 源不匹配：\(bus.dataKey) ≠ \(source.bookSourceUrl)")
                        return
                    }
                    guard !incoming.isEmpty else { return }
                    var merged = values
                    for (k, v) in incoming { merged[k] = v }
                    values = merged
                }
        }
        // ⭐⭐⭐⭐⭐ **柴阅的呈现方式：半屏 / 大卡 + 顶部拖拽条**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
        //   ⇒ 柴阅的 `qSheet([.medium, .large])` 就是这两件（`presentationDetents` +
        //     `presentationDragIndicator`）⭐⭐⭐
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // ⭐⭐⭐⭐⭐⭐ **外面这一层也要是玻璃**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐⭐
        //   ⚠️⚠️⚠️ **用户原话**：「现在是玻璃了，但是**外面这一层没有**」⭐⭐⭐
        //   ⇒ 里面的卡片玻璃生效了（`onGlass` ⇒ `Tok.gFill` 半透明）⇒ 透得出下面的彩色光斑 ⭐⭐⭐
        //   ⇒ 但**面板整体**（标题区 + 边缘）还是**SwiftUI sheet 的浅色不透明底** ⇒ 不通透 ⭐⭐⭐
        //   ⇒ 柴阅那块玻璃 = **整个 sheet 一块系统玻璃**（它是 UIKit `present` ⇒ iOS 26 默认玻璃）⭐⭐⭐
        //   ⇒ SwiftUI `.sheet` 的默认背景**不是**系统玻璃 ⇒ ⇒ 必须自己补 ⭐⭐⭐
        //
        //   ⇒ ⭐⭐⭐ **两步**：① sheet 背景透明（玻璃才采得到下面的书源列表页）
        //                  ② 面板整体套**宿主自己的系统玻璃**（`liquidGlass` = iOS 26 的 `.glassEffect`）⭐⭐⭐
        .presentationBackground(.clear)
        // ⭐⭐⭐⭐⭐ **玻璃要【贴合内容高度】**，不要铺满（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
        //   ⇒ 铺满 ⇒ 内容少时（没有「发现」「登录」行的源）⇒ **面板下半截是一块空玻璃**
        //     ⇒ 用户：「下面显示的有 bug」⭐⭐⭐
        //   ⇒ 柴阅那边玻璃是**贴内容**的（内容多 ⇒ 看着是满的）⇒ 两边观感一致 ⭐⭐⭐⭐⭐
        //   ⇒ 宽度仍铺满（横条排版需要）⭐⭐⭐
        .frame(maxWidth: .infinity)
        // ⭐⭐⭐⭐⭐⭐ **玻璃底边要【跟面板底对齐】，别停在安全区上沿**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐⭐
        //   ⇒ 症状：面板底边（那条高光）横切在内容行中间，下面还漏出【底部安全区】的深色带
        //     ⇒ 用户：「ui 下面那个显示 bug」⭐⭐⭐
        //   ⇒ 根因（像素实测）：轻阅玻璃底边停在屏幕 **95.68%**（= 底部安全区上沿），
        //     而**柴阅那边是一路铺到屏幕底**的（实测无此横线）⇒ 差的就是这 34pt ⭐⭐⭐⭐⭐
        //   ⇒ ⚠️ **build351 的教训：光给内容加 `.ignoresSafeArea` 没用**（实测亮线位置一模一样）
        //     ⇒ 它只改【布局】，玻璃形状仍按被修饰视图的 frame 画 ⇒ 底边原地不动 ⭐⭐⭐⭐⭐
        //   ⇒ 正解：**玻璃形状自己**改成「底角 0 + 往下延伸」⇒ `bleedBottom: true` ⭐⭐⭐⭐⭐
        .liquidGlass(cornerRadius: 38, variant: .clear, minVeil: 0, bleedBottom: true)
    }

    // MARK: - ⭐⭐⭐ 轻阅扩展：进柴阅布局的三块

    /// ⭐⭐⭐ **自有按钮**（进柴阅的按钮网格 ⇒ 与站方按钮同一套观感）⭐⭐⭐
    /// ⭐⭐⭐⭐⭐ **自有按钮**：轻阅的**诊断 / 账号动作**（进柴阅的按钮网格 ⇒ 与站方按钮同一套观感）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⭐⭐⭐ **2026-12-01 用户点破**：「这个弹窗我让你照搬柴阅的啊，你这个还是轻阅自己的」⭐⭐⭐
    ///   ⇒ 以前这三个按钮**塞在「当前状态」卡里** ⇒ 那张卡是**轻阅自己造的**（检测报告）⭐⭐⭐
    ///   ⇒ 参考 App 的登录页里**只有站方的状态卡**（站方自己那一行）⇒ 没有轻阅的检测报告 ⭐⭐⭐
    ///   ⇒ 正解：**状态卡还给站方**（显示站方写来的文本），
    ///     轻阅的三个动作**降级到按钮网格**（同一套玻璃按钮 ⇒ 观感统一）⭐⭐⭐
    ///   ⇒ ⚠️ **检测报告本身**（`report`）挪到下面的「检测结果」卡 ⇒ **只在检测过之后才出现**⭐⭐⭐
    ///     ⇒ 打开登录页时**主界面干干净净**（柴阅那套）⇒ 不再像「轻阅自己的一层」⭐⭐⭐
    /// ⚠️⭐⭐⭐ **空**（2026-12-01 用户：「照搬柴阅」⇒ 按钮网格里**只放站方按钮**）⭐⭐⭐
    ///   ⇒ 轻阅自己的三个诊断动作放回「当前状态」卡的底部（那一块两边都有）⭐⭐⭐
    ///   ⇒ 网格里混着轻阅的按钮 ⇒ **一眼就不是柴阅那套** ⇒ 用户一眼看出来 ⇒ 不行 ⭐⭐⭐
    private var loginActions: [ChaiyueLoginAction] { [] }

    /// ⭐⭐⭐⭐⭐ **登录头卡**（2026-12-11 · 照抄 Leaflow：登录头**可看 / 可删**）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **为什么要有这张卡**（真机症状）⭐⭐⭐：
    ///   面板显示「Token:已就绪 (245)」但站方回 **403** ⇒ 用户**完全不知道实际发出去的是什么**
    ///   ⇒ 这里把【形态 + 头名 + 长度 + 存了几天】摆出来 ⇒ 一眼看出「槽里是旧的 / 裸凭据 / 头表」⭐⭐⭐
    ///   ⇒ ⚠️ 原文**只进这个弹窗**，绝不进日志（日志走 `LogRedactor` 脱敏）⭐⭐⭐
    private var loginHeaderCard: some View {
        let snap = loginService.loginHeaderSnapshot(for: source)
        return chaiyueCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("登录头（每个请求都会带）")
                    .font(.caption)
                    .foregroundStyle(palette.field)
                Text(snap.summary)
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !snap.isEmpty {
                    Text(snap.verdict)
                        .font(.caption2)
                        .foregroundStyle((snap.ageDays ?? 0) >= 2 ? Color.orange : palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        chaiyueAction(title: "查看原文", icon: "eye") { showLoginHeaderRaw = true }
                        chaiyueAction(title: "编辑", icon: "square.and.pencil") { showLoginHeaderEditor = true }
                        chaiyueAction(title: "删除", icon: "trash") {
                            loginService.clearLoginHeader(for: source)
                            message = "已删除登录头（每个请求都不再带它）"
                            failed = false
                        }
                    }
                }
                if !observedCookieHeader.isEmpty {
                    Text("浏览器里观察到的 Cookie：\(observedCookieHeader.count) 字（已同步进引擎 cookie 罐）")
                        .font(.caption2)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .alert("登录头原文", isPresented: $showLoginHeaderRaw) {
            Button("好", role: .cancel) {}
        } message: {
            Text(loginService.loginHeaderRaw(for: source))
        }
        .sheet(isPresented: $showLoginHeaderEditor) {
            LoginHeaderEditorSheet(
                initial: loginService.loginHeaderRaw(for: source),
                onSave: { text in
                    loginService.setLoginHeader(text, for: source)
                    showLoginHeaderEditor = false
                    message = "登录头已保存（形态见卡片）"
                    failed = false
                },
                onCancel: { showLoginHeaderEditor = false })
        }
    }

/// ⭐⭐⭐⭐⭐ **登录头编辑器**（2026-12-12 · 补 Leaflow 的 `_loginHeaderText`）⭐⭐⭐⭐⭐
///
/// ⚠️⚠️ **粘进来什么就原样存什么**（站方 token / JSON 头表 / 头部行都行）⭐⭐⭐
///   ⚠️ 唯一要提醒的是 **「Cookie: …」= 宿主旧格式** ⇒ 每个 op 的自愈都会清掉它
///     ⇒ 要放 Cookie 请写成 **JSON 头表** `{"Cookie":"…"}`（这才是引擎认的形态）⭐⭐⭐
struct LoginHeaderEditorSheet: View {
    let initial: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var text = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("粘进来什么就原样存什么：站方 token / JSON 头表 / 头部行都行。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.quaternary))
                Text("当前形态：" + LoginHeaderShape.describe(text))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if text.hasPrefix("Cookie: ") {
                    Text("⚠️「Cookie: …」是宿主旧格式 ⇒ 每个操作都会被自愈清掉。"
                         + "要放 Cookie 请写成 JSON 头表：{\"Cookie\":\"…\"}")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
            .navigationTitle("编辑登录头")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { onCancel() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { onSave(text) } }
            }
            .onAppear { text = initial }
        }
    }
}

    /// ⭐⭐⭐⭐⭐ **自有卡片区**（结构 + **配色**都照搬柴阅）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **配色必须用柴阅的**（`ChaiyueLoginPalette.chaiyue`）⇒ 否则登录页就是「柴阅表单 + 轻阅深色卡片」
    ///   ⇒ **两套皮** ⇒ 观感割裂（2026-12-01 用户：「我说的是 ui」）⭐⭐⭐⭐⭐
    private var extraCards: some View {
        VStack(spacing: 12) {
            if fields.isEmpty {
                // ⭐⭐⭐ **说清「为什么空」+「怎么修」**（2026-10-24 真机）
                chaiyueCard {
                    VStack(alignment: .leading, spacing: 8) {
                        if hasWebLogin {
                            // ⭐⭐⭐⭐⭐ **没有表单但有 loginUrl ⇒ 这类源的登录就是「直接进网页」**
                            //   （2026-12-04 用户：「这种应该要弹出登录浏览器的呀」）⭐⭐⭐⭐⭐
                            Text("这个书源没有登录表单（loginUi 是空的），但它有登录地址")
                                .font(.caption)
                                .foregroundStyle(palette.field)
                            Text("当前源：\(source.name)\n"
                                 + "⇒ 这类源的登录就是**直接进网页** ⇒ 点下面的按钮去网页登录\n"
                                 + "⇒ 登录完关掉网页，cookie 会自动同步回引擎（再点「检测登录状态」确认）")
                                .font(.caption2)
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            chaiyueAction(title: "打开登录网页", icon: "safari",
                                          prominent: true, disabled: busy) {
                                self.openWebLogin()
                            }
                        } else {
                            Text("这个书源没有登录界面（loginUi 是空的）")
                                .font(.caption)
                                .foregroundStyle(palette.field)
                            Text("当前源：\(source.name)\n"
                                 + "① 多半是**导入时这个字段被丢掉了**（老版本存的源）⇒ **重新导入一次源文件**就能恢复\n"
                                 + "② 源文件里本来就没有 ⇒ 这个源确实没有站方登录界面（也没有 loginUrl）")
                                .font(.caption2)
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            // ── ① ⭐⭐⭐⭐⭐ **站方的「当前状态」卡**（照搬参考 App）⭐⭐⭐⭐⭐
            //   ⇒ **内容是站方自己写来的**（`java.upUiData` 写进 loginUi 第 0 行）⭐⭐⭐
            //   ⇒ 不是轻阅的检测报告（那是轻阅自己的 ⇒ 用户：「还是轻阅自己的」）⭐⭐⭐
            stationStatusCard

            // ⚠️ **检测结果已经并进上面那张「当前状态」卡**（照搬参考 App：一张卡说完）⭐⭐⭐
            // ⚠️ **站方原文也并进那张卡的「站方原文」节** ⇒ 不再另起一卡 ⭐⭐⭐

            if !message.isEmpty {
                chaiyueCard {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(failed ? Color.red : palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // ── ⭐⭐⭐⭐⭐ **登录头卡**（2026-12-11 · 照抄 Leaflow）⭐⭐⭐⭐⭐
            loginHeaderCard

            // ── ⭐⭐⭐⭐⭐ **诊断行**：build 号 + 玻璃状态（2026-12-01）⭐⭐⭐⭐⭐
            //   ⇒ 用户一眼就能确认「装的是哪一版」+「玻璃到底开没开」⭐⭐⭐
            //   ⇒ 不用再靠肉眼猜（这几轮就是因为猜错方向白改）⭐⭐⭐
            VStack(alignment: .leading, spacing: 3) {
                Text("App \(AppPaths.appVersionLine)")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                // ⭐ 玻璃徽章（读柴阅的 `onGlass` ⇒ 只有放在表单内部才读得到）⭐⭐⭐
                ChaiyueGlassBadge()
                // ⭐⭐⭐⭐⭐ **槽位诊断**（2026-12-01）⭐⭐⭐⭐⭐
                //   ⇒ 用户报：「UAA 的口令获取，App 一重启登录口令就没了」⭐⭐⭐
                //   ⇒ 口令/令牌可能落在**四个槽**里 ⇒ ⇒ 哪个槽被清了一眼就能看出来 ⭐⭐⭐
                //   ⇒ ① 登录信息槽（站方 `getLoginInfoMap()` 读它）
                //     ② 表单值槽（宿主回填输入框用它）
                //     ③ 书源变量槽（站方 `source.get/put` 写它）
                //     ④ 站方变量槽（站方 `source.setVariable` 写它）⭐⭐⭐
                Text("槽位：登录信息 \(SourceVariables.loginInfo(for: source.bookSourceUrl).count) 项"
                     + " · 表单值 \(SourceVariables.loginFormValues(for: source.bookSourceUrl).count) 项"
                     + " · 书源变量 \(SourceVariables.varsMap(for: source.bookSourceUrl).count) 项"
                     + " · 站方变量 \(SourceVariables.variable(for: source.bookSourceUrl).isEmpty ? "空" : "有（\(SourceVariables.variable(for: source.bookSourceUrl).count) 字）")")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // ⚠️⭐⭐⭐ **番茄 sessionid 兜底不在登录页了**（2026-12-01 层级归位）⭐⭐⭐
            //   ⇒ 它在【书源详情面板 → 变量设置】（`SourceVariablesSheet`）里 ⇒ 能力没丢 ⭐⭐⭐
            //   ⇒ 登录页**不再**挂书源级的东西 ⇒ 与参考 App 一致 ⭐⭐⭐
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

    /// ⭐⭐⭐⭐⭐ **「当前状态」卡（照搬参考 App 的 UI）** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **用户原话（2026-12-01）**：「这个弹窗我让你照搬柴阅的啊，你这个还是轻阅自己的」
    ///   +「**我说的是 ui**」⇒ **要的是【排版】，不是内容** ⭐⭐⭐
    ///   ⇒ 参考 App 的那张卡长这样（逐项照搬）⭐⭐⭐：
    ///     · 标题「当前状态」+ 右侧「点击复制」⭐⭐⭐
    ///     · 标题下**一条横贯的分隔线**⭐⭐⭐
    ///     · **一行结论**（左对齐，可截断）⭐⭐⭐
    ///     · **居中的分节标题**（`—— 标题 ——`，横线是文字的一部分）⭐⭐⭐
    ///     · 每节里是**左说明 / 右状态两列**（右列右对齐、长文单行截断）⭐⭐⭐
    ///   ⇒ 轻阅以前是**一整段等宽纯文本** ⇒ **观感完全不是那样** ⇒ 现在按上面逐项重排 ⭐⭐⭐
    ///   ⇒ 内容仍是轻阅自己的检测结果（结论 / 明细 / 站方原文）⭐⭐⭐
    private var stationStatusCard: some View {
        chaiyueCard {
            VStack(alignment: .leading, spacing: 10) {
                // ── 卡头：标题 + 「点击复制」──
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
                // ── 分隔线（横贯整卡）──
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                if let report {
                    // ── 结论行（参考 App：分节之前那一行）──
                    Text(report.verdict)
                        .font(.system(size: 15))
                        .foregroundStyle(palette.field)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // ── 分节：居中标题 + 左说明/右状态两列 ──
                    statusSection("检测结果", rows: report.lines.map(Self.statusRow))
                    // ⚠️⭐⭐⭐ **站方原文（登录成败的唯一依据）必须显示** ⭐⭐⭐
                    //   ⇒ 两处来源都进这一节：① 检测时的站方原文 ② 刚跑的登录动作返回的原文 ⭐⭐⭐
                    let stationRows = (report.stationMessages + stationMessages)
                        .reduce(into: [String]()) { acc, t in
                            let line = t.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !line.isEmpty && !acc.contains(line) { acc.append(line) }
                        }
                    if !stationRows.isEmpty {
                        statusSection("站方原文", rows: stationRows.map { Self.statusRow($0) })
                    }
                    // ── 站方自己写来的状态（`java.upUiData` 写进 loginUi 第 0 行）──
                    let stationText = stationStatusKey.isEmpty ? "" : (values[stationStatusKey] ?? "")
                    if !stationText.isEmpty {
                        statusSection("站方状态", rows: [Self.statusRow(stationText)])
                    }
                } else {
                    Text("未检测。点下面的「检测登录状态」问一次服务器：这个 cookie 认不认。")
                        .font(.caption)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // ── 轻阅自己的三个诊断/账号动作（**放在卡里**，不污染站方按钮网格）⭐⭐⭐
                //   ⇒ 站方自己也有「❓ 查当前解锁状态 / 🩺 换机自检」这类按钮，
                //     但轻阅这个是**独立硬验证**（直连服务器、不经站方 JS）⇒ 站方做不到 ⇒ 保留 ⭐⭐⭐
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

    /// ⭐⭐⭐⭐⭐ **一个分节**（居中标题 + 左说明/右状态两列）⭐⭐⭐⭐⭐
    private func statusSection(_ title: String, rows: [StatusRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // ⭐ 居中的分节标题（横线是文字的一部分 ⇒ 与参考 App 逐字同款）
            Text("—— \(title) ——")
                .font(.system(size: 13))
                .foregroundStyle(palette.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.left)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.field)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    if !row.right.isEmpty {
                        Text(row.right)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
    }

    /// ⭐⭐⭐⭐⭐ **一行 ⇒ 左说明 + 右状态**（参考 App 的两列排版）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 轻阅的检测行都是「标签：值」的形式 ⇒ 按**第一个「：」**拆 ⇒ 左列=标签、右列=值 ⭐⭐⭐
    ///   ⇒ 没有「：」的整条放左列（右列空）⭐⭐⭐
    static func statusRow(_ line: String) -> StatusRow {
        if let idx = line.firstIndex(of: "：") {
            let left = String(line[line.startIndex..<idx])
            let right = String(line[line.index(after: idx)...])
            return StatusRow(left: left, right: right)
        }
        return StatusRow(left: line, right: "")
    }

    /// 一行（左右两列）
    struct StatusRow: Identifiable {
        let id = UUID()
        let left: String
        let right: String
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
        // ⚠️⭐⭐⭐ **存量变量超长 ⇒ 自动清掉 + 告诉用户**（2026-10-24 真机崩溃日志）⭐⭐⭐
        //   变量是**回流**的（引擎回传 ⇒ 存成用户变量 ⇒ 下次再喂回去）
        //   ⇒ 手滑存过一次大文本（158KB 那种）⇒ **永久**撑大
        //   ⇒ 登录面板一弹出来就排版巨量文本 ⇒ **10 秒排不完 ⇒ watchdog 杀进程** ⭐⭐⭐
        //   ⇒ 现在：**自动清掉**（`effectiveVars` 也会截断到 8K ⇒ 双保险）
        // ⚠️⚠️⚠️ **超长只【提示】，绝不【清空】**（2026-12-01 真机实证后改判）⭐⭐⭐
        //   ⇒ 以前这里直接 `setVars("", …)` ⇒ **整份清空** ⇒ 令牌/口令/线路**全没** ⭐⭐⭐
        //     ⇒ 而站方那个「📦 一键诊断包」会写出超长 JSON ⇒ ⇒ 一次就清光 ⭐⭐⭐
        //     ⇒ ⇒ 用户看到的现象：「**app 一重启，登录口令就没了**」⭐⭐⭐⭐⭐
        //   ⇒ 现在：**只提示**（去变量面板看/清）⇒ 凭据原样保留 ⭐⭐⭐
        if SourceVariables.varsTooLong(for: source.bookSourceUrl) {
            message = "这份书源变量超长（站方写过一大坨）⇒ 已原样保留，**没有清空**（令牌/口令不会丢）。"
                + "要去清理请到【书源详情面板 → 变量设置】。"
            failed = false
        }
        // ── 取行（静态优先 ⇒ 站方求值兜底）────────────────────────────
        await loadRows(preferStation: false)
        // ⭐⭐⭐⭐⭐ **打开面板就自动检测一次**（2026-12-12）⭐⭐⭐⭐⭐
        //   ⇒ 以前面板永远停在「未检测。点下面的「检测登录状态」…」⇒ 用户以为坏了 ⭐⭐⭐
        //   ⚠️ 只在**有东西可验**时跑（槽里有登录头 / 有登录信息）⇒ 没登录过的源不白等网络 ⭐⭐⭐
        if !loginService.loginHeaderSnapshot(for: source).isEmpty
            || !SourceVariables.loginInfo(for: source.bookSourceUrl).isEmpty {
            probe()
        }
    }

    /// ⭐⭐⭐⭐⭐ **重画登录界面**（站方 `java.reLoginView()` ⇒ 换子菜单）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **站方的机制**（NovelHub `nhMenuGo`）：
    ///   `source.put("nhMenuTag", tag)` ⇒ **写进登录信息**（落盘）
    ///   ⇒ `java.reLoginView()` ⇒ **要求宿主重画登录界面**⭐⭐⭐
    ///   ⇒ 而 `loginUi` 是 `@js:` 脚本 ⇒ **重新求值**就会读到新的 `nhMenuTag` ⇒ 换成子菜单⭐⭐⭐
    /// ⇒ ⇒ 宿主只要**重新取一遍行**就对了 ⭐⭐⭐
    private func reloadRows() async {
        await loadRows(preferStation: true)
    }

    /// ⭐⭐⭐⭐⭐ **取登录表单的行**⭐⭐⭐⭐⭐
    ///
    /// ⭐⭐⭐⭐⭐ **两条路，先静态后柴阅**（2026-11-21 真机「登录界面没按钮」实证）⭐⭐⭐⭐⭐
    ///   · **静态 JSON** ⇒ 轻阅自己解析（快、秒开）⭐⭐⭐
    ///   · **`@js:` / `<js>` 薄壳** ⇒ 静态解析**必然失败** ⇒ 面板空白、**一个按钮都没有** ⭐⭐⭐
    ///     ⇒ 必须让**柴阅求值**（`resolveLoginRows`：先跑 `loginJs`、再求值 `loginUi`）⭐⭐⭐
    ///
    /// ⚠️⚠️ **`preferStation`**：站方要求重画时（`java.reLoginView()`）
    ///   **站方刚生成的行必须赢** ⭐⭐⭐
    ///   ⇒ 否则还是旧菜单 ⇒ 用户看到的还是「点了没反应」⭐⭐⭐
    private func loadRows(preferStation: Bool) async {
        let src = SourceRawArchive.patch(source)
        // ── ① 静态 JSON（快 ⇒ 秒开）────────────────────────────────────────
        //   ⭐⭐⭐⭐⭐ **保留 `viewName` 表达式**（2026-11-21 真机实证）⭐⭐⭐
        //   ⇒ 有些书源把「人话标题」放在 `viewName`（**表达式**，如 `jmModeLabel('漫画')`）
        //     而 `name` 是**技术名**（`jmModeN`）⇒ ⇒ 面板显示技术名 ⇒
        //     ⇒ **用户看到的是「没有小说 / 漫画 / 视频 这些按钮」**（其实有，只是认不出）⭐⭐⭐
        var viewExprs: [String] = []
        var staticFields: [Field] = []
        var staticHasLogout = false
        if let raw = src.loginUi, !raw.isEmpty,
           let data = raw.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            staticFields = arr.compactMap { item in
                guard let name = item["name"] as? String else { return nil }
                // ⚠️⭐⭐⭐ **`label` 行要丢掉**（2026-12-01 补）⭐⭐⭐
                //   ⇒ 站方的 loginUi 里有几十条 `type: "label"`（分节标题，如「━━━ 🦄 UAA ━━━」）⭐⭐⭐
                //   ⇒ 柴阅的解析器**只认 5 种 type**（text/password/button/toggle/select）⇒ label 被丢掉 ⭐⭐⭐
                //   ⇒ 轻阅的静态解析以前**保留了 label** ⇒ 一旦静态解析成功
                //     ⇒ 几十条 label 会变成**几十个输入框** ⇒ 登录页直接没法看 ⭐⭐⭐
                //   ⇒ 正解：**与柴阅一致**（丢 label）⇒ 两边观感统一 ⭐⭐⭐
                if ((item["type"] as? String) ?? "") == "label" { return nil }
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
            staticHasLogout = arr.contains { item in
                ((item["type"] as? String) ?? "") == "button"
                    && ((item["action"] as? String) ?? "").contains("logout")
            }
        }

        // ── ② ⭐⭐⭐ **柴阅求值**（`@js:` 的 loginUi ⇒ 静态解析拿不到行）⭐⭐⭐
        //   ⇒ 站方的登录表单常常是 `@js:` 薄壳（正文在 jsLib 里）⭐⭐⭐
        //   ⇒ 静态失败 ⇒ 面板空白 ⇒ **没有按钮** ⇒ 用户以为「这个源不支持登录」⭐⭐⭐
        //   ⇒ 柴阅的 `resolveLoginRows` 会**先跑 loginJs、再求值 loginUi** ⇒ 行拿得到 ⭐⭐⭐
        var stationFields: [Field] = []
        var stationHasLogout = false
        var stationError: String? = nil
        do {
            let rows = try await loginService.rows(for: source)
            stationFields = rows.compactMap { r in
                guard !r.name.isEmpty else { return nil }
                // ⭐⭐⭐ **技术名进 `name`（表单键）**、人话名进 `displayName`（显示）⭐⭐⭐
                //   ⇒ 与柴阅 `LoginRow` 的 `name`/`viewName` 语义一致 ⭐⭐⭐
                return Field(name: r.name,
                             displayName: r.displayName.isEmpty ? r.name : r.displayName,
                             type: r.type, action: r.action, chars: r.chars)
            }
            // ⭐⭐⭐ 柴阅路径也判一次（静态解析失败时用柴阅的行）⭐⭐⭐
            stationHasLogout = rows.contains { r in
                r.type == "button" && r.action.contains("logout")
            }
        } catch {
            // ⚠️ **如实说清**（不静默 ⇒ 用户知道「没按钮」是引擎没给还是源没有）⭐⭐⭐
            stationError = "登录表单取不到：\(String(describing: error))"
        }

        // ── 合并（⭐ **谁赢**取决于站方有没有要求重画）⭐ ──
        let usedStatic: Bool
        if preferStation {
            usedStatic = stationFields.isEmpty
            fields = stationFields.isEmpty ? staticFields : stationFields
        } else {
            // ⭐⭐⭐⭐⭐ **静态优先**（秒开且最准）⇒ 静态为空才用柴阅求值出来的 ⭐⭐⭐
            usedStatic = !staticFields.isEmpty
            fields = staticFields.isEmpty ? stationFields : staticFields
        }
        hasLogoutAction = staticHasLogout || stationHasLogout
        if fields.isEmpty, let stationError {
            message = stationError
            failed = true
        }

        // ── ③ ⭐⭐⭐⭐⭐ **统一求值 `viewName`**（静态 / 柴阅两条路都要）⭐⭐⭐
        //   ⇒ 静态 loginUi 的行由宿主自己解析 ⇒ 但 `viewName` 是表达式 ⇒ **仍需引擎求值** ⭐⭐⭐
        //   ⇒ **一次求值一批**（静态路径不经过柴阅的 loginRows ⇒ 这里单独调一次）⭐⭐⭐
        //   ⚠️⭐⭐⭐ **只改 `displayName`（显示），绝不改 `name`（表单键）**（2026-11-27 修正）⭐⭐⭐
        //   ⇒ 之前改的是 `name` ⇒ 对 `viewName` 型书源（技术名 `jmModeN`）
        //     ⇒ **表单值会用「人话」当键** ⇒ 站方脚本读 `result['jmModeN']` 读不到 ⇒ **登录参数全错** ⭐⭐⭐
        //   ⚠️ **只对静态行求值**（站方求值出来的行，`displayName` 引擎已经算好了）⭐⭐⭐
        if usedStatic, !viewExprs.isEmpty, viewExprs.contains(where: { !$0.isEmpty }) {
            if let names = try? await loginService.viewNames(for: source, expressions: viewExprs),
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
    /// ⭐⭐⭐⭐⭐ **这个源是不是「没有表单、只能网页登录」**（2026-12-04 用户：
    /// 「有些源的登录就是没有 ui 的，他们直接进网页登录的，这种应该要弹出登录浏览器的呀」）⭐⭐⭐⭐⭐
    ///   · `loginUi` 为空（没有行）**且** `loginUrl` 非空 ⇒ 是
    ///   · 两种形态：① **纯 URL** ⇒ 宿主直接弹内置浏览器（cookie 推进去 / 拉回来）
    ///               ② **JS**（`@js:` / `<js>`）⇒ 交给引擎跑（站方多半 `java.startBrowser(...)`）
    private var loginUrlRaw: String {
        (source.loginUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var webLoginURL: String? {
        guard fields.isEmpty else { return nil }
        let raw = loginUrlRaw
        let lower = raw.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return nil }
        return raw
    }
    private var loginUrlIsJS: Bool {
        guard fields.isEmpty else { return false }
        let lower = loginUrlRaw.lowercased()
        return lower.hasPrefix("@js:") || lower.hasPrefix("<js>")
    }
    private var hasWebLogin: Bool { webLoginURL != nil || loginUrlIsJS }

    /// ⭐⭐⭐⭐⭐ **网页登录**（没有 loginUi 的源）⭐⭐⭐⭐⭐
    private func openWebLogin() {
        let s = source
        // ① 纯 URL ⇒ 宿主直接弹内置浏览器（**cookie 推进去 / 拉回来** ⇒ 登录态回引擎）
        if let url = webLoginURL {
            Task { @MainActor in
                await ChaiyueBrowserOverlayBridge.prepareCookies(url: url, environment: ChaiyueRuntime.environment)
                BrowserPresenter.shared.present(
                    url: url,
                    title: "\(s.name) 登录",
                    onFinish: { _, finalURL, _ in
                        Task { @MainActor in
                            await ChaiyueBrowserOverlayBridge.collectCookies(
                                url: finalURL.isEmpty ? url : finalURL,
                                environment: ChaiyueRuntime.environment,
                                sourceKey: s.bookSourceUrl)
                            self.message = "已关闭登录网页 ⇒ cookie 已同步回引擎"
                            self.failed = false
                            // ⭐⭐⭐ **网页登录完自动检测一次**（2026-12-12）⭐⭐⭐
                            self.probe()
                        }
                    },
                    // ⭐⭐⭐⭐⭐ **观察到的 Cookie 头实时接回来**（Leaflow 的 onCookieObserved）⭐⭐⭐⭐⭐
                    onCookieObserved: { header in
                        self.observedCookieHeader = header
                    })

            }
            return
        }
        // ② JS 版 ⇒ 交给引擎跑站方登录脚本（它多半 `java.startBrowser(...)` 弹浏览器）
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                try await loginService.runLoginScript(for: s)
                self.message = "✅ 已执行站方登录脚本（登录网页可能已在内置浏览器打开）"
                self.failed = false
            } catch {
                self.message = "❌ 登录失败：\(error.localizedDescription)"
                self.failed = true
            }
        }
    }

    private func submitLogin() {
        // ⭐⭐⭐ **没有表单 + 有 loginUrl ⇒ 走网页登录**（2026-12-04）
        //   否则 `login(formData:)` 在空表单时**直接 return**（还清 loginInfo）⇒ 什么都不发生
        if fields.isEmpty, hasWebLogin {
            openWebLogin()
            return
        }
        let s = source
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                let values = self.values
                try await loginService.submit(formValues: values, for: s)
                self.message = "✅ 已执行站方登录流程（登录网站可能已在 App 内置浏览器打开）"
                SourceVariables.setLoginFormValues(values, for: s.bookSourceUrl)
                // ⭐⭐⭐ **登录完自动检测一次**（2026-12-12）⇒ 用户不用再手动点 ⭐⭐⭐
                self.probe()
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
                try await loginService.logout(for: s)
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
                    try await loginService.run(action: action, formValues: values, for: source)
                }
                stationMessages = r.messages
                if r.ok {
                    // ⚠️ 「执行完成」不代表登录成功 —— 站方说啥才算啥
                    message = r.messages.isEmpty
                        ? "执行完成（站方没回话）"
                        : ""
                    failed = false
                    // ⭐⭐⭐ **动作跑完自动检测一次**（2026-12-12）⭐⭐⭐
                    probe()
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
