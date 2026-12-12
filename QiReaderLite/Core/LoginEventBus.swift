import Foundation
import SwiftUI
import LegadoEngine

// ⭐⭐⭐⭐⭐ **书源事件总线**（引擎 → 宿主 UI）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么必须有这一层**（2026-12-01 用户「登录界面有些按钮是进去子菜单的」）⭐⭐⭐⭐⭐
//   柴阅的书源脚本在登录页里能**切二级菜单**，靠的是两个引擎扩展：⭐⭐⭐
//     · `java.reLoginView()`  ⇒ **重新生成登录界面**（读 `nhMenuTag` ⇒ 取子菜单）⭐⭐⭐
//     · `java.upLoginData(map)`（安卓写法 `java.upUiData(map)`）⇒ **往登录界面写输入框** ⭐⭐⭐
//   ⇒ 柴阅宿主（`AppModel`）把这两件事接成 `loginSignal` ⇒ 开着的登录页收到就**重画** ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **轻阅以前把这条链【整条丢了】** ⭐⭐⭐⭐⭐
//   轻阅**从来没注册过引擎的事件回调**（`environment.setEventHandler` 一次都没调）⭐⭐⭐
//   ⇒ 引擎 `.notify(.reLoginView(...))` ⇒ **打到空气** ⇒ 站方脚本以为重画了 ⭐⭐⭐
//   ⇒ 而轻阅的登录页**只加载一次行** ⇒ ⇒ **菜单永远切不过去**⭐⭐⭐
//   ⇒ 用户看到的现象：「点按钮没反应，**要重进登录**才会切到子菜单」⭐⭐⭐
//   ⇒ ⇒ 正解：**注册事件回调** ⇒ 事件进这只总线 ⇒ 开着的登录页收到就换行 ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **为什么分成两个 @Published**（而不是一个信号）⭐⭐⭐⭐⭐
//   站方 `nhSay(msg)` 的顺序是：**先 `reLoginView()`（重画）⇒ 再 `upUiData`（写值）** ⭐⭐⭐
//   ⇒ 若把两件事塞进**同一个**信号 ⇒ SwiftUI 同一轮只发一次 `onChange` ⇒ **后到的那个会吞掉前一个** ⭐⭐⭐
//   ⇒ ⇒ 拆成 `reloadTick`（重画）与 `data`（写值）⇒ **各自独立触发** ⇒ 一条都不丢 ⭐⭐⭐
final class LoginEventBus: ObservableObject {
    static let shared = LoginEventBus()

    /// ⭐⭐⭐ **重画计数**（每次 `java.reLoginView()` +1）⭐⭐⭐
    @Published private(set) var reloadTick: Int = 0
    /// ⭐⭐⭐ **这次重画针对的书源**⭐⭐⭐
    @Published private(set) var reloadKey: String = ""
    /// ⭐⭐⭐ **站方写进来的输入框值**（`java.upLoginData` / `java.upUiData`）⭐⭐⭐
    @Published private(set) var data: [String: String] = [:]
    /// ⭐⭐⭐ **这批值属于哪个书源**⭐⭐⭐
    @Published private(set) var dataKey: String = ""
    /// ⭐⭐⭐⭐⭐ **发现页要刷新**（站方 `java.refreshExplore()`）⭐⭐⭐⭐⭐
    ///   ⚠️⚠️ 以前这个事件落进 `default` ⇒ **空操作** ⇒ 站方登录完 / 切平台后，
    ///   发现页**不会自动刷新** ⇒ 用户只能手动下拉 ⇒ 「登录了怎么没变化」⭐⭐⭐
    @Published private(set) var exploreRefreshTick: Int = 0
    @Published private(set) var exploreRefreshKey: String = ""

    private let lock = NSLock()
    private var tick = 0

    private init() {}

    /// ⭐⭐⭐ **引擎事件 ⇒ 总线**（回调来自后台线程 ⇒ 统一切主线程）⭐⭐⭐
    func handle(_ event: LegadoEngineHost.SourceEvent) {
        switch event {
        case .reLoginView(let key):
            publish { bus in
                bus.reloadKey = key
                bus.reloadTick = bus.nextTick()
            }
        case .upLoginData(let data, let key):
            publish { bus in
                bus.dataKey = key
                bus.data = data
            }
        case .refreshExplore(let key):
            // ⭐⭐⭐⭐⭐ **站方让刷新发现页** ⇒ 发现页自己监听 `exploreRefreshTick` ⭐⭐⭐⭐⭐
            //   ⚠️⚠️ **必须用独立计数**（不能复用 `nextTick()`）⭐⭐⭐
            //   ⇒ 共用一个计数器 ⇒ 登录重画的 tick 会被「发现页刷新」偷偷吃掉一个
            //     ⇒ 登录页 `onChange(reloadTick)` 之外的计数语义全乱（门禁 probe 实测抓到）⭐⭐⭐
            publish { bus in
                bus.exploreRefreshKey = key
                bus.exploreRefreshTick = bus.nextExploreTick()
            }
        default:
            // 其它事件（加书架 / 打开链接 …）不由登录页处理
            break
        }
    }

    /// ⭐⭐⭐⭐⭐ **取一个新计数**（单调递增 ⇒ 每次事件都能触发 `onChange`）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **不能跟 `@Published` 的写入放在同一把锁里**（2026-12-01）⭐⭐⭐
    ///   ⇒ `@Published` 写会同步发 `objectWillChange` ⇒ 观察者可能**回头再碰这只总线**⭐⭐⭐
    ///   ⇒ 锁不是递归的 ⇒ 那样会**死锁** ⇒ 所以：**计数单独加锁，写值不持锁** ⭐⭐⭐
    private func nextTick() -> Int {
        lock.lock()
        defer { lock.unlock() }
        tick += 1
        return tick
    }

    /// ⭐⭐⭐ **发现页刷新的独立计数**（2026-12-12）⇒ 不跟登录重画抢同一个计数器 ⭐⭐⭐
    private var exploreTick = 0
    private func nextExploreTick() -> Int {
        lock.lock()
        defer { lock.unlock() }
        exploreTick += 1
        return exploreTick
    }

    /// ⭐⭐⭐⭐⭐ **宿主主动要求刷新发现页**（2026-12-12）⭐⭐⭐⭐⭐
    ///   ⇒ 登录面板里跑过站方动作（改了站方变量 / 切了模式）⇒ **关掉面板时刷一次**
    ///   ⇒ 站方 toast 自己写的是「刷新发现页后生效」⇒ 我们替用户刷 ⭐⭐⭐
    func requestExploreRefresh(_ key: String) {
        publish { bus in
            bus.exploreRefreshKey = key
            bus.exploreRefreshTick = bus.nextExploreTick()
        }
    }

    /// ⭐⭐⭐ **在主线程上发布**（`@Published` 必须在主线程改 ⇒ 否则 SwiftUI 偶发不刷新）⭐⭐⭐
    private func publish(_ mutate: @escaping (LoginEventBus) -> Void) {
        let work = { [weak self] in
            guard let self else { return }
            mutate(self)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
