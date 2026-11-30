// ⭐⭐⭐⭐⭐ **隔离类型探针模板**（由 `test/isolation-type-gate.test.js` 生成 + 编译）
//
// ⚠️ **这个文件不是编译进 App 的代码** —— 它是**门禁用的最小复刻**：
//   · `Store`    = 复刻 `LocalVoiceStore`（我们包里开了 `-default-isolation MainActor` ⇒ 整个类 @MainActor 隔离）
//   · `Transfer` = 复刻 `VoicePackTransfer`（`nonisolated final class`，方法跑在**后台 OperationQueue** 上）
//   · `AppModel` = 复刻 `LocalVoiceStore.init` 的注册现场（**@MainActor** 上下文里注册观察者）
//
// ⭐⭐⭐⭐⭐ **判据（编译器就是裁判）**⭐⭐⭐⭐⭐
//   ① 观察者类型带 `@MainActor` ⇒ 从后台队列**直接**调它 ⇒ **编译错误**（编译器逼你切主线程）
//   ② 观察者类型是 nonisolated `@Sendable` ⇒ 从后台队列直接调它 ⇒ **编译器一声不吭地放行**
//      ⇒ 运行时隔离被**静默擦除** ⇒ 真机上 `assumeIsolated` 断言炸 ⇒ 💥 **这就是 build335 闪退的机制**
//
//   ⚠️⭐⭐⭐ **为什么复刻里要写 `@MainActor` 闭包标注** ⭐⭐⭐
//     我们那个包开了 `-default-isolation MainActor` ⇒ **闭包字面量默认就是 @MainActor** ⇒
//     把它塞进 nonisolated `@Sendable` 参数 ⇒ Swift 6.2 **放行**并插一个**运行时隔离检查**（`@isolated(any)`）⭐⭐⭐
//     ⇒ 而 Linux 上的 Swift 6.1.2 **不支持 `-default-isolation`** ⇒ 用显式标注**等价复刻**那个形态 ⭐⭐⭐
//     ⇒ （6.1.2 对这个转换直接报「loses global actor 'MainActor'」⇒ 说明**这个转换本身就是危险的**）
import Foundation

struct Snapshot: Sendable { let n: Int }

/// 复刻 LocalVoiceStore（@MainActor 隔离）
@MainActor
final class Store {
    var value = 0
    func apply(_ s: Snapshot) { value += s.n }
}

/// 复刻 VoicePackTransfer（nonisolated + 后台队列）
nonisolated final class Transfer: NSObject, @unchecked Sendable {
    static let shared = Transfer()
    private let queue = OperationQueue()
    private var observer: (@@OBSERVER_TYPE@@)?
    func observe(_ observer: @escaping @@OBSERVER_TYPE@@) {
        self.observer = observer
        queue.addOperation { [self] in notify(force: true) }
    }
    private func notify(force: Bool = false) {
        guard let observer = self.observer else { return }
        let snapshot = Snapshot(n: 1)
        @@NOTIFY_CALL@@
    }
}

/// 复刻 LocalVoiceStore.init（@MainActor 上下文里注册观察者）
@MainActor
final class AppModel {
    let store = Store()
    init() {
        let transfer = Transfer.shared
        transfer.observe { @@CALLER_ISO@@snapshot in
            @@CALLER_BODY@@
        }
    }
}
