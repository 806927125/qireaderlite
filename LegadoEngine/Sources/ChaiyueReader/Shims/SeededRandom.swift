// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/Design/CoverArt.swift 搬运**（2026-11-25 · 柴阅阅读器整包 vendor · 子任务 A「编译闭环」）
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码 ⭐⭐⭐
// 原文件：App/Sources/Design/CoverArt.swift

import Foundation

// ⭐⭐⭐⭐⭐ **SwiftUI 的 import 必须在【平台守卫】里**（2026-11-29 Linux 编译门禁实证）⭐⭐⭐⭐⭐
//   本文件的类型体已经在 `#if os(iOS)` 里 ⇒ 但 import 留在守卫外面
//   ⇒ Linux 上 `no such module 'SwiftUI'` ⇒ **整个 ChaiyueReader target 编不过**
//   ⇒ ⇒ Linux 编译门禁**整条红掉**（本条与本文件原有的 UIKit 教训是同一个坑）⭐⭐⭐

#if os(iOS)
import SwiftUI
// ⭐⭐⭐⭐⭐ **【修】`import UIKit` 必须放进守卫里**（2026-11-26 · CI27 报错）⭐⭐⭐⭐⭐
//   上一轮只把 `struct SeededRandom` 圈进 `#if os(iOS)`，**import 留在守卫外面**
//   ⇒ macOS 编译 App target 时照样 `no such module 'UIKit'`（macOS 没有 UIKit）⭐⭐⭐
//   ⇒ 教训：**条件编译要把 import 一起圈进去**，否则守卫形同虚设 ⭐⭐⭐
import UIKit

struct SeededRandom {
    private var state: UInt32

    init(_ seed: String) {
        var s: UInt32 = 2_166_136_261
        for unit in seed.utf16 {
            s = (s ^ UInt32(unit)) &* 16_777_619
        }
        state = s
    }

    mutating func next() -> CGFloat {
        state = state &* 1_664_525 &+ 1_013_904_223
        return CGFloat(state) / 4_294_967_296
    }
}
#endif  // #if os(iOS)
