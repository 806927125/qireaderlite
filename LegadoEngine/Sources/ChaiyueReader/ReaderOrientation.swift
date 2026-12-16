#if os(iOS)
// ⭐⭐⭐⭐⭐ **【改造·新增】横屏双页「开关直转」**（2026-12-16 用户拍板：「改成开关形式，开启直接进横屏双页，关掉回到竖屏」）⭐⭐⭐⭐⭐
//
//   以前：开关只决定「横屏时要不要双栏」⇒ 转屏得靠用户自己把手机横过来
//   ⇒ 真机日志实证：整个会话 尺寸=440x956 · 横屏=false ⇒ 界面从来没横过来（系统竖排锁定/没转）⇒ 双页永远没舞台 ⭐⭐⭐
//
//   现在：开关 = 转屏指令
//   · 开 ⇒ requestGeometryUpdate 直接请求**横屏**（App 主动转屏，**不受系统「竖排方向锁定」限制**）
//   · 关 ⇒ 请求**竖屏**回去
//   · 合书时也回竖屏（书架/详情页不跟着横）；开关状态保留 ⇒ 下次开书若开关还开着 ⇒ 直接又进横屏双页 ⭐⭐⭐
//
// ⚠️ 用 iOS 16+ 的 UIWindowScene.requestGeometryUpdate（本工程部署目标 iOS 26 ⇒ 直接可用）
//   不许用 UIDevice.setValue(forKey: "orientation") 那种私有路数 ⭐⭐⭐
import SwiftUI
import UIKit

@MainActor
enum ReaderOrientation {
    /// 开 ⇒ 横屏（双页舞台）；关 ⇒ 竖屏
    static func apply(dualPage: Bool) {
        guard let window = AppearanceStore.keyWindow, let scene = window.windowScene else {
            ChaiyueLogBridge.log("[横屏双页] 转屏失败：没拿到 keyWindow/scene")
            return
        }
        // 告诉系统「重新问一遍支持的方向」（plist 里横竖都有 ⇒ 请求会被接受）
        window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: dualPage ? .landscape : .portrait)) { error in
            ChaiyueLogBridge.log("[横屏双页] 转屏被拒：\(error.localizedDescription)")
        }
        ChaiyueLogBridge.log("[横屏双页] 请求转屏 ⇒ \(dualPage ? "横屏（双页）" : "竖屏")")
    }
}
#endif  // #if os(iOS)