import SwiftUI

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **页面进出的放大转场（通则）**（2026-12-06 用户：「页面进出动画也要有」）⭐⭐⭐⭐⭐
//
//  做法：iOS 18+ 的 navigationTransition(.zoom(sourceID:in:)) + matchedTransitionSource(id:in:)
//    · 【来源】挂到被点的那个卡片 / 行上   ⇒ .pageZoomSource(id, in: ns)
//    · 【目的地】挂到被 push 出来的页面上  ⇒ .pageZoomDestination(id, in: ns)
//    · 两边必须用**同一个 id + 同一个 Namespace**；id 要**全局唯一**
//      （书架那两条用了 rail- / lib- 前缀 ⇒ 同一本书在两处也不会撞）⭐⭐⭐
//
//  ⚠️ **顶栏（ToolbarItem）里的按钮故意不挂来源**：导航栏内容跟页面不在同一层，
//     挂上去大概率不生效 ⇒ 那些页面保持系统默认推入（不冒风险）⭐⭐⭐
//
//  ⚠️ **发现页（DiscoverView）故意没走这里**：用户 2026-12-06 明确说
//     「发现页书源的进出动画别改就行」⇒ 它原来那套保持原样，一个字没动 ⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

extension View {
    /// 放大转场的【来源】：挂到被点的卡片 / 行上
    func pageZoomSource<ID: Hashable>(_ id: ID, in ns: Namespace.ID) -> some View {
        matchedTransitionSource(id: id, in: ns)
    }

    /// 放大转场的【目的地】：挂到被 push 出来的页面上
    func pageZoomDestination<ID: Hashable>(_ id: ID, in ns: Namespace.ID) -> some View {
        navigationTransition(.zoom(sourceID: id, in: ns))
    }
}
