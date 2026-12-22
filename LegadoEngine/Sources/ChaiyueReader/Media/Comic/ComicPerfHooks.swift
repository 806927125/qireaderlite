#if os(iOS)
// ⭐⭐⭐⭐⭐ **条漫性能采样钩子**（2026-12-22 · 观测引擎 ③）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么需要**：条漫是**柴阅 vendor 包**（ChaiyueReader）⇒ **不能引用宿主模块**的
//   ObsBus（跨模块反向依赖 ⇒ 编不过）⭐⭐⭐
// ⇒ 所以这里只暴露**一个单向钩子**：vendor 打点 ⇒ 宿主在启动时接上 ⇒ 转发进观测总线 ⭐⭐⭐
//
// ⚠️ **许可**：本文件是**轻阅新增**（非柴阅上游代码）⇒ 登记在 vendor diff 清单里 ⭐⭐⭐
//
// ⚠️⚠️ **与上游的 diff**（**本文件整个是新增** ⇒ 去掉整个文件即可回到柴阅原样）⭐⭐⭐
//   ① 轻阅新增的**单向采样钩子**：§onSample§（宿主接）＋ §emit§（条漫打点）⭐⭐⭐
//      ⇒ 柴阅上游**没有**这个文件 ⇒ 合并上游时**不会被冲掉**（本来就没东西可冲）⭐⭐⭐
import Foundation

/// **条漫性能采样钩子**（vendor ⇒ 宿主的唯一通道）
public enum ComicPerfHooks {

    /// 一条采样
    ///
    /// ⚠️⚠️ **属性必须标 nonisolated**（CI build959 实证）⭐⭐⭐
    ///   ⇒ 本包是 Swift 6 + **默认 MainActor 隔离** ⇒ 存储属性默认是 MainActor 隔离的
    ///   ⇒ 宿主的 `@Sendable` 闭包里读 `sample.name` 就**编不过**
    ///     （error: main actor-isolated property 'name' can not be referenced from a Sendable closure）⭐⭐⭐
    ///   ⇒ 标成 `nonisolated let`（不可变 + Sendable ⇒ 可以跨 actor 读）⭐⭐⭐
    public struct Sample: Sendable {
        /// 采样名（layoutTiles / applyDirtyHeights / prefetch / …）
        public nonisolated let name: String
        /// 耗时（毫秒）
        public nonisolated let ms: Double
        /// 附加信息（行数、页数…）
        public nonisolated let detail: String

        public init(name: String, ms: Double, detail: String = "") {
            self.name = name
            self.ms = ms
            self.detail = detail
        }
    }

    /// ⭐⭐⭐ 宿主接上的回调（宿主在 App 启动时设 ⇒ 之后条漫的打点进观测时间线）⭐⭐⭐
    /// ⚠️ Swift 6 ⇒ 全局可变状态必须 nonisolated(unsafe)（与本包其它做法一致）⭐⭐⭐
    nonisolated(unsafe) public static var onSample: (@Sendable (Sample) -> Void)?

    /// 打一条采样（没接回调就是空转 ⇒ 零成本）
    @inline(__always)
    public static func emit(_ name: String, ms: Double, detail: String = "") {
        onSample?(Sample(name: name, ms: ms, detail: detail))
    }
}
#endif
