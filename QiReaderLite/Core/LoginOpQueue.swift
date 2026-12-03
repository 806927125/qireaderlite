import Foundation

/// ⭐⭐⭐⭐⭐ **登录相关 op 的串行队列**（2026-12-03 · 用户「我要的就是只剩门面」）⭐⭐⭐⭐⭐
///
/// ## 为什么
/// 2026-01 真机现象：「有些书源登录是有了，但是是**概率性**的，第二次点进去又变回原样了」。
/// 根因三段：① 柴阅的 setter **无条件整份写穿** ② 轻阅登录页**同时跑好几个 op**
/// ③ **先开始的 op 后结束** ⇒ 它写穿的是**它开始时读到的旧快照** ⇒ **盖掉新值** ⭐⭐⭐
///
/// ## 这一步的意义
/// 以前用「按键级保守合并」打补丁（代价：站方换令牌 / logout 都不生效）。
/// 用户要求**删掉那个补丁、只留门面** ⇒ 那就必须**从根上消掉并发** ⇒ 这个队列就是干这个的 ⭐⭐⭐
/// ⇒ 串行之后「先开始的 op 后结束」不再发生 ⇒ **保守合并就可以删**（真正照搬柴阅的整份写穿）⭐⭐⭐
actor LoginOpQueue {
    static let shared = LoginOpQueue()

    /// 上一个 op 的收尾任务（新 op 必须等它彻底结束）
    private var tail: Task<Void, Never>?

    /// ⭐⭐⭐ **排队执行**一个 op ⇒ 保证前一个**彻底结束**才跑下一个 ⭐⭐⭐
    func run<T>(_ work: @escaping () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task<T, Error> {
            await previous?.value
            return try await work()
        }
        tail = Task { _ = try? await task.value }
        return try await task.value
    }
}
