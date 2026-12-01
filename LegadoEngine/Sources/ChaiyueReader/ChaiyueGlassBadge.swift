#if os(iOS)
// ⭐⭐⭐⭐⭐ **玻璃状态徽章**（2026-12-01）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么必须在【柴阅模块】里**（CI 实锤过的错）⭐⭐⭐
//   ⇒ `onGlass` 是柴阅的 **internal EnvironmentKey** ⭐⭐⭐
//   ⇒ **跨模块读不到** ⇒ 把它放在宿主门面模块（`LegadoEngine`）里
//     ⇒ CI 报「'onGlass' is inaccessible due to 'internal' protection level」⭐⭐⭐
//   ⇒ 正解：**定义在柴阅模块里**（同模块 ⇒ internal 可用）⭐⭐⭐
//     ⇒ 宿主门面只做 `public typealias` 转发 ⭐⭐⭐
//
// ⚠️ **为什么要有这个徽章**：用户连着几次说「还是轻阅自己的 / 不是大玻璃」⇒ ⇒ 我一直在**猜**
//   「onGlass 到底开没开」⇒ ⇒ 猜错就白改一轮 ⇒ ⇒ 让 App 自己说 ⭐⭐⭐
import SwiftUI

/// 玻璃状态徽章（宿主可见）
public struct ChaiyueGlassBadge: View {
    @Environment(\.onGlass) private var onGlass
    public init() {}
    public var body: some View {
        Text(onGlass ? "玻璃：开（柴阅那套）" : "玻璃：关（★ 没生效 ⇒ 这不是柴阅的玻璃）")
            .font(.system(size: 11))
            .foregroundStyle(Color.secondary)
    }
}
#endif  // #if os(iOS)
