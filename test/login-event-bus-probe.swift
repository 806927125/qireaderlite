// ⭐⭐⭐⭐⭐ **行为探针：书源事件总线（`LoginEventBus`）**（2026-12-01）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么要有这个探针**：
//   站方的登录页是**二级菜单**（点「UAA」⇒ 换成 UAA 那个子菜单），
//   靠的是 `java.reLoginView()`（要求重画）+ `java.upUiData()`（往表单写值）⭐⭐⭐
//   ⇒ 宿主以前**从来没注册过引擎的事件回调** ⇒ 通知打到空气
//     ⇒ 用户看到的现象就是「**点按钮没反应**」⭐⭐⭐
//   ⇒ 这只总线就是那条**唯一缺失的链路** ⇒ 必须**真跑**验它，不能只查文本⭐⭐⭐
//
// ⚠️ **本探针怎么跑**（见 test/login-event-bus.test.js）：
//   ① 拿**真实的** `QiReaderLite/Core/LoginEventBus.swift`（只把 `import SwiftUI`
//      与 `import LegadoEngine` 两行去掉 ⇒ 换成探针里的桩）⭐⭐⭐
//   ② 配上 `test/linux-shims/CombineShim.swift`（Linux 上没有 Combine）⭐⭐⭐
//   ③ `swiftc` 真编 ⇒ **真跑** ⇒ 断言输出的行为⭐⭐⭐
//
// ⚠️ **桩必须与真实 `SourceEvent` 一致**（case 名与载荷）⇒ 不一致 ⇒ 编译不过 ⇒ 立刻暴露⭐⭐⭐
import Foundation

// ── 桩：`LegadoEngineHost.SourceEvent`（与 ChaiyueEngine/Engine/SourceUI.swift 同形）──
public enum LegadoEngineHost {
    public enum SourceEvent: Sendable {
        case refreshExplore(sourceKey: String)
        case searchBook(key: String, sourceKey: String)
        case open(name: String, url: String?, title: String?, sourceKey: String)
        case addBook(bookUrl: String, sourceKey: String)
        case reLoginView(sourceKey: String)
        case upLoginData(data: [String: String], sourceKey: String)
        case refreshContent(sourceKey: String)
    }
}

// ── 断言小工具 ──
var pass = 0
var fail = 0
func check(_ cond: Bool, _ msg: String) {
    if cond {
        pass += 1
        print("OK \(msg)")
    } else {
        fail += 1
        print("BAD \(msg)")
    }
}

let bus = LoginEventBus.shared
let key = "https://cumuluer.sunianxincue.love"

// ① 重画事件 ⇒ 计数 +1、键对上
check(bus.reloadTick == 0, "初始 reloadTick = 0")
check(bus.reloadKey.isEmpty, "初始 reloadKey 为空")
bus.handle(.reLoginView(sourceKey: key))
check(bus.reloadTick == 1, "reLoginView ⇒ reloadTick 变成 1")
check(bus.reloadKey == key, "reLoginView ⇒ reloadKey = 事件里的源键")

// ② ⭐⭐⭐ **同一源连发两次** ⇒ 计数必须**递增**
//   ⇒ 否则第二次切菜单就没反应了（SwiftUI 的 onChange 只在值变化时才触发）⭐⭐⭐
bus.handle(.reLoginView(sourceKey: key))
check(bus.reloadTick == 2, "⭐ 同一源第二次 reLoginView ⇒ reloadTick 递增到 2（★ 不许被同值吞掉）")

// ③ 写值事件 ⇒ 数据 + 键
bus.handle(.upLoginData(data: ["📌 当前状态（点击复制）": "已解锁 · 切到 UAA"], sourceKey: key))
check(bus.dataKey == key, "upLoginData ⇒ dataKey = 事件里的源键")
check(bus.data["📌 当前状态（点击复制）"] == "已解锁 · 切到 UAA",
      "upLoginData ⇒ 站方写进来的值进了 data（★ 这一格就是站方的「当前状态」行）")
check(bus.reloadTick == 2, "upLoginData **不**动 reloadTick（⇒ 两件事各自独立触发）")

// ④ 别的源的事件 ⇒ 不许污染这只源的数据
bus.handle(.upLoginData(data: ["x": "y"], sourceKey: "https://other.example/"))
check(bus.dataKey == "https://other.example/", "别的源的事件 ⇒ dataKey 跟着换（⇒ 宿主按 key 自己过滤）")
check(bus.data["x"] == "y", "别的源的事件 ⇒ data 跟着换")

// ⑤ 无关事件 ⇒ 总线不反应
let beforeTick = bus.reloadTick
let beforeData = bus.data
bus.handle(.refreshExplore(sourceKey: key))
bus.handle(.searchBook(key: "三体", sourceKey: key))
bus.handle(.addBook(bookUrl: "https://x/y", sourceKey: key))
check(bus.reloadTick == beforeTick, "无关事件（刷新发现页/加书架）⇒ 不动 reloadTick")
check(bus.data == beforeData, "无关事件 ⇒ 不动 data")

// ⑥ ⭐⭐⭐ **后台线程发的事件也必须落到主线程**（引擎回调来自工作线程）⭐⭐⭐
//   ⚠️ 主线程必须**转起来**（后台线程的 publish 是 `DispatchQueue.main.async` ⇒ 主线程堵着就等不到）⭐⭐⭐
//   ⚠️ **不能等后台任务本身**（它 signal 的时候，main 那一步还没跑）⇒ 等**值真的落地**⭐⭐⭐
let expSem = DispatchSemaphore(value: 0)
DispatchQueue(label: "probe").async {
    bus.handle(.reLoginView(sourceKey: key))
    expSem.signal()
}
let deadline = Date().addingTimeInterval(5)
while Date() < deadline {
    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    if bus.reloadTick == beforeTick + 1 { break }
}
check(bus.reloadTick == beforeTick + 1, "⭐ 后台线程发的事件 ⇒ 也被接住（★ 引擎回调就在后台线程）")

print("通过 \(pass) / 失败 \(fail)")
exit(fail == 0 ? 0 : 1)
