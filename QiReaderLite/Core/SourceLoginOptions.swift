import Foundation

/// ⭐⭐⭐⭐⭐ **「这个书源有没有登录选项」**（2026-12-03 · 用户「有登录选项得书源，在发现页分类上加个这个人头图标」）⭐⭐⭐⭐⭐
///
/// ## 判据
/// - `loginUi`（登录界面）**或** `loginUrl`（登录地址）任一非空 ⇒ **有登录选项** ⭐⭐⭐
///   （★ 柴阅的 `BookSource.hasLogin` 只看 `loginUrl`；
///     轻阅多认一个 `loginUi` ⇒ 有些源只有表单没有地址 ⇒ 也得有入口）
///
/// ## 为什么抽成 Core 的纯函数
/// - **只依赖 Foundation** ⇒ Linux 沙盒 `swiftc` 能编能跑 ⇒ 门禁**真跑**真值表（3 秒反馈）⭐⭐⭐
/// - 两处共用（发现页「分类」胶囊的人头图标 / 书源详情面板的「登录」行）⇒ **同一份真相 ⇒ 不会漂** ⭐⭐⭐
enum SourceLoginOptions {
    /// ⭐⭐⭐ 这个书源有没有登录选项
    static func hasLogin(loginUi: String?, loginUrl: String?) -> Bool {
        if let ui = loginUi, !ui.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let u = loginUrl, !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return false
    }
}
