#if os(iOS)
// ⭐⭐⭐⭐⭐ **柴阅的【登录表单】宿主门面转发**（2026-11-27 · 登录页适配柴阅）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么要在门面模块里转发**（与 `ChaiyueBrowserOverlayBridge` 同理）⭐⭐⭐：
//   宿主（App target）**不能** `import ChaiyueReader` —— 它 `@_exported import ChaiyueModels`
//   ⇒ 会把柴阅的 `Book`/`BookSource` 带进宿主命名空间 ⇒ 与宿主同名类型 **ambiguous** ⭐⭐⭐
//   ⇒ 而宿主需要柴阅的**登录表单组件** ⇒ ⇒ 在宿主门面模块（`LegadoEngine`）里转发一层 ⭐⭐⭐
//   ⇒ 宿主只 `import LegadoEngine` ⇒ **不撞名**（`LegadoEngine` 没有 `@_exported` 柴阅模型）⭐⭐⭐
import SwiftUI
import ChaiyueEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **轻阅扩展动作（宿主可见）**⭐⭐⭐⭐⭐
// ⚠️ 宿主**不能** `import ChaiyueReader`（模型撞名）⇒ ⇒ 在门面模块转出类型别名 ⭐⭐⭐
public typealias ChaiyueLoginAction = ChaiyueReader.ChaiyueLoginAction

// ⭐⭐⭐⭐⭐ **柴阅的登录页配色**（宿主可见）⭐⭐⭐⭐⭐
// ⚠️ 宿主要**整页**用柴阅那套 UI（浅色玻璃 + 明黄 accent）⇒ ⇒ 不能用轻阅自己的 `Theme`
//   ⇒ ⇒ 这里把柴阅的 palette 转出来（`ChaiyueLoginPalette.chaiyue` = 柴阅原版 8+2 个色）⭐⭐⭐⭐⭐
public typealias ChaiyueLoginPalette = ChaiyueReader.ChaiyueLoginPalette

// ⭐⭐⭐⭐⭐ **玻璃状态徽章**（宿主可见 · 2026-12-01）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **定义在柴阅模块里**（`ChaiyueReader/ChaiyueGlassBadge.swift`）⭐⭐⭐
//   ⇒ `onGlass` 是柴阅的 **internal EnvironmentKey** ⇒ **跨模块读不到** ⭐⭐⭐
//   ⇒ 曾经把它放在本门面模块里 ⇒ CI 实锤：「'onGlass' is inaccessible due to
//     'internal' protection level」⇒ ⇒ **这里只能做 typealias 转发** ⭐⭐⭐
//   ⇒ 徽章的作用：让用户一眼看出「柴阅的 onGlass 到底开没开」（别再猜）⭐⭐⭐
public typealias ChaiyueGlassBadge = ChaiyueReader.ChaiyueGlassBadge

/// 柴阅的登录表单（宿主可见）
public struct ChaiyueLoginFormBridge: View {
    public typealias Row = ChaiyueEngine.LoginRow

    public let rows: [Row]
    public var title: String
    @Binding public var values: [String: String]
    public var busy: Bool
    public var runningAction: String?
    public var submitTitle: String
    public var onRun: (Row, [String: String]) -> Void
    public var onSubmit: () -> Void
    // ⭐⭐⭐⭐⭐ **轻阅扩展插槽**（默认空 ⇒ 柴阅原版不变）⭐⭐⭐⭐⭐
    public var extraActions: [ChaiyueLoginAction]
    public var extraCards: AnyView?
    public var bottomLeading: AnyView?

    public init(rows: [Row],
                title: String,
                values: Binding<[String: String]>,
                busy: Bool = false,
                runningAction: String? = nil,
                submitTitle: String = "登录",
                extraActions: [ChaiyueLoginAction] = [],
                extraCards: AnyView? = nil,
                bottomLeading: AnyView? = nil,
                onRun: @escaping (Row, [String: String]) -> Void,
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

    // ⚠️⭐⭐⭐ **`body` 必须显式标 `@MainActor`**（2026-11-27）⭐⭐⭐
    //   `ChaiyueReader` 是 **Swift 6 + `-default-isolation MainActor`** ⇒ 柴阅的 `ChaiyueLoginForm`
    //   连它的 `init` 都是 **@MainActor 隔离**的 ⭐⭐⭐
    //   ⇒ 本门面模块（`LegadoEngine`）是 **Swift 5、无隔离** ⇒ 从这里调它
    //   ⇒ 必须有 **@MainActor 上下文** ⇒ 显式标注最稳（与 `ChaiyueBrowserOverlayBridge` 同款做法）⭐⭐⭐
    @MainActor
    public var body: some View {
        ChaiyueLoginForm(rows: rows,
                         title: title,
                         values: $values,
                         busy: busy,
                         runningAction: runningAction,
                         submitTitle: submitTitle,
                         extraActions: extraActions,
                         extraCards: extraCards,
                         bottomLeading: bottomLeading,
                         onRun: onRun,
                         onSubmit: onSubmit)
    }
}
#endif  // #if os(iOS)
