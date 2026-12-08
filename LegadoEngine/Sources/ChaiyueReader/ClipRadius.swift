#if os(iOS)
// ⭐⭐⭐⭐⭐ **只在半径真的大于 0 时才加遮罩**（2026-12-08 用户：「漫画阅读，滑动感觉有点不顺畅」）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么重要**（这是掉帧的元凶之一）：
//   clipShape 会在视图上建一个**遮罩层** ⇒ 里面的内容每变化一次，就要**离屏渲染一遍再遮罩**。
//   我们这里遮的是**整个全屏阅读视图** ⇒ 滑动时每帧都要做**两次全屏离屏渲染**
//   ⇒ 真机（3x，1320×2868）必掉帧 ⇒ 模拟器看不出来 ⭐⭐⭐
//
// ⇒ 半径为 0（正常阅读 / 滑动、动画播完）时**完全不加遮罩**
//   ⇒ **观感一模一样**（0 圆角的遮罩本来就没有效果），但成本归零 ⭐⭐⭐
//
// ⚠️ 只在真的需要圆角时（拖边退出、开书动画进行中）才付这个成本 ⭐⭐⭐
//
// ⚠️ **必须包在 #if os(iOS) 里**（2026-12-06 实锤）：SwiftUI 在 Linux/macOS 编不到
//   ⇒ 不包的话 linux-compile 门禁直接红 ⭐⭐⭐
//
// ⚠️⚠️ **必须有 import SwiftUI**（2026-12-08 CI 实锤过：漏了就是
//   「cannot find type 'ViewModifier' in scope」—— 沙盒 swiftc -parse 查不出来）⭐⭐⭐
import SwiftUI

struct ClipRadius: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        if radius > 0.5 {
            content.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
        }
    }
}
#endif  // #if os(iOS)
