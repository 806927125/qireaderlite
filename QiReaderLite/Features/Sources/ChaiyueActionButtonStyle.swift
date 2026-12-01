import SwiftUI

// ⭐⭐⭐⭐⭐ **柴阅观感的动作按钮样式**（浅色底 + 柴阅字色）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么从 `SourceLoginSheet` 里搬出来**（2026-12-01 CI 实锤）⭐⭐⭐⭐⭐
//   ⇒ 它原来是 `SourceLoginSheet` 里的**嵌套类型** ⇒ **只有那个 struct 能用**⭐⭐⭐
//   ⇒ 而「变量设置」面板（`SourceVariablesSheet`）也要用同一个按钮样式
//     ⇒ 嵌套类型**跨文件看不见** ⇒ CI 报：
//     「cannot find 'ChaiyueActionButtonStyle' in scope」（4 处）⭐⭐⭐
//   ⇒ 正解：**提到文件级**（两个面板共用）⇒ 一份实现、观感统一 ⭐⭐⭐
//
// ⚠️ 为什么 **不用** `.bordered`：那是描边实心按钮 ⇒ 玻璃套边框 = 一坨糊 ⭐⭐⭐
//   ⇒ 这里自己画底 + 自己给字色 ⇒ 浅色玻璃上看得清 ⭐⭐⭐
struct ChaiyueActionButtonStyle: ButtonStyle {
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
