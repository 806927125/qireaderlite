import SwiftUI
import LocalAuthentication

// ⭐⭐⭐⭐⭐ **应用锁（Face ID / Touch ID / 密码）**（2026-12-16 用户：「app 锁，这个要联通 faceid」）⭐⭐⭐⭐⭐
//
// 设计（三条铁律）：
//   ① **冷启动即锁**：开关开着 ⇒ init 里 locked = true ⇒ 首帧就是锁屏，内容一帧都不露 ⭐⭐⭐
//   ② **退后台即锁**：scenePhase 到 .inactive 就上锁 ⇒ **App 切换器的系统快照拍到的也是锁屏**
//     （只等 .background 就晚了：快照在 resignActive 前后拍 ⇒ 书架内容会留在切换器里）⭐⭐⭐
//   ③ **验证走 `.deviceOwnerAuthentication`**：系统自动 Face ID → 失败退 Touch ID → 再退锁屏密码，
//     不用自己管降级链；开/关开关本身也要先验证一次（防止别人拿到已解锁的手机直接关掉锁）⭐⭐⭐
//
// ⚠️ Info.plist 必须有 `NSFaceIDUsageDescription`（没有它 Face ID 请求直接静默失败）⭐⭐⭐
@MainActor
final class AppLockController: ObservableObject {
    static let shared = AppLockController()
    static let enabledKey = "applock.enabled"

    /// 开关（落 UserDefaults；只有验证通过才写）
    @Published private(set) var enabled: Bool
    /// 当前是否盖着锁屏
    @Published private(set) var locked: Bool
    /// 开/关失败的原因（设置页弹 alert）
    @Published var authError: String?
    /// 正在弹系统验证（防止 .active 连发把验证弹两层）
    private var authenticating = false

    private init() {
        let on = UserDefaults.standard.bool(forKey: Self.enabledKey)
        enabled = on
        locked = on
    }

    /// 这台设备的生物识别叫什么（按钮文案用；没有生物识别就写「密码」）
    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "密码"
        }
    }

    /// 开/关应用锁（都要先过一次系统验证；开之前还要确认设备能验证）
    func setEnabled(_ want: Bool) async {
        guard want != enabled else { return }
        if want {
            let ctx = LAContext()
            var err: NSError?
            guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
                authError = "这台设备还没设置锁屏密码，先去系统设置里设一个，再回来开应用锁"
                return
            }
        }
        let ok = await authenticate(reason: want ? "开启轻阅应用锁" : "关闭轻阅应用锁")
        guard ok else { return }
        enabled = want
        UserDefaults.standard.set(want, forKey: Self.enabledKey)
        if !want { locked = false }
    }

    /// 系统验证（Face ID → Touch ID → 锁屏密码，系统自己降级）
    func authenticate(reason: String) async -> Bool {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "输入密码"
        return await withCheckedContinuation { cont in
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
                cont.resume(returning: ok)
            }
        }
    }

    /// 解锁（锁屏按钮 / 回到前台时调；验证失败保持锁定，可以再点）
    func unlock() {
        guard enabled, locked, !authenticating else { return }
        authenticating = true
        Task { @MainActor in
            let ok = await authenticate(reason: "解锁轻阅")
            authenticating = false
            if ok { locked = false }
        }
    }

    /// 场景切换（App 层 onChange(of: scenePhase) 转发进来）
    func scenePhaseChanged(_ phase: ScenePhase) {
        guard enabled else { return }
        switch phase {
        case .inactive, .background:
            // ⭐⭐⭐ .inactive 就上锁 ⇒ 切换器快照拍到的是锁屏，不是书架内容 ⭐⭐⭐
            locked = true
        case .active:
            unlock()
        @unknown default:
            break
        }
    }
}

// MARK: - 锁屏（盖在一切之上：开屏动画、阅读器、弹窗都在它下面）

struct AppLockScreen: View {
    @ObservedObject var lock: AppLockController

    var body: some View {
        ZStack {
            // 与 PageBackdrop 同一套页面渐变 ⇒ 锁屏与 App 皮肤一致（不硬编码颜色）
            LinearGradient(colors: [Terminal.pageTop, Terminal.pageBottom],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Terminal.cyan)
                Text("轻阅已锁定")
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Text("验证 \(lock.biometryName) 后继续阅读")
                    .font(.system(size: 13))
                    .foregroundStyle(Terminal.dim)
                Button {
                    lock.unlock()
                } label: {
                    Label("立即解锁", systemImage: "faceid")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Terminal.bg)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 11)
                        .terminalGradientButton()
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
    }
}