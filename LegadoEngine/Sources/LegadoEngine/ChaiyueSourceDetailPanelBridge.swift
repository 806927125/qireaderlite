#if os(iOS)
// ⭐⭐⭐⭐⭐ **柴阅的【书源详情面板】宿主门面转发**（2026-12-01）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么要在门面模块里转发**（与 `ChaiyueLoginFormBridge` 同理）⭐⭐⭐：
//   宿主（App target）**不能** `import ChaiyueReader` —— 它 `@_exported import ChaiyueModels`
//   ⇒ 会把柴阅的 `Book`/`BookSource` 带进宿主命名空间 ⇒ 与宿主同名类型 **ambiguous** ⭐⭐⭐
//   ⇒ 而宿主需要柴阅的**书源详情面板组件** ⇒ ⇒ 在宿主门面模块（`LegadoEngine`）里转发一层 ⭐⭐⭐
//   ⇒ 宿主只 `import LegadoEngine` ⇒ **不撞名**（`LegadoEngine` 没有 `@_exported` 柴阅模型）⭐⭐⭐
import SwiftUI
import ChaiyueEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **宿主扩展行**（轻阅的「变量设置 / 登录与设置」）⭐⭐⭐⭐⭐
public typealias ChaiyueSourceDetailRow = ChaiyueReader.ChaiyueSourceDetailPanel.Row

/// 柴阅的书源详情面板（宿主可见）
public struct ChaiyueSourceDetailPanelBridge: View {
    public var name: String
    public var url: String
    public var enabled: Bool
    public var enabledExplore: Bool
    public var hasExplore: Bool
    public var hasLogin: Bool
    public var groupText: String
    public var checkNote: String?
    public var checkBusy: Bool
    public var comment: String?
    public var extraRows: [ChaiyueSourceDetailRow]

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
                extraRows: [ChaiyueSourceDetailRow] = [],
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

    // ⚠️⭐⭐⭐ **`body` 必须显式标 `@MainActor`**（2026-12-01）
    //   `ChaiyueReader` 是 **Swift 6 + `-default-isolation MainActor`** ⇒ 柴阅的
    //   `ChaiyueSourceDetailPanel` 连它的 `init` 都是 **@MainActor 隔离**的 ⭐⭐⭐
    //   ⇒ 本门面模块（`LegadoEngine`）是 **Swift 5、无隔离** ⇒ 从这里调它
    //   ⇒ 必须有 **@MainActor 上下文** ⇒ 显式标注最稳（与 `ChaiyueLoginFormBridge` 同款做法）⭐⭐⭐
    @MainActor
    public var body: some View {
        ChaiyueSourceDetailPanel(name: name,
                                 url: url,
                                 enabled: enabled,
                                 enabledExplore: enabledExplore,
                                 hasExplore: hasExplore,
                                 hasLogin: hasLogin,
                                 groupText: groupText,
                                 checkNote: checkNote,
                                 checkBusy: checkBusy,
                                 comment: comment,
                                 extraRows: extraRows,
                                 onToggleSearch: onToggleSearch,
                                 onToggleExplore: onToggleExplore,
                                 onGroup: onGroup,
                                 onLogin: onLogin,
                                 onCheck: onCheck,
                                 onShare: onShare,
                                 onDelete: onDelete)
    }
}
#endif  // #if os(iOS)
