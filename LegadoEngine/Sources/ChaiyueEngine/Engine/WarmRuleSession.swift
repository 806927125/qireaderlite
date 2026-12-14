import Foundation

/// ⭐⭐⭐⭐⭐ **按源复用的「温」会话池**（2026-12-14 · 优化清单第 15 条）⭐⭐⭐⭐⭐
///
/// ## 为什么要它
/// 旧实现每个 op 都 `WebBook → RuleSession → JSRuntime/JSContext` 从零建：
///   · `JSContext()` + 跑 `JSPrelude` + 绑定 java/source/cookie/cache
///   · 首次求值还要把整段 jsLib（聚合源 1MB）灌进上下文
/// ⇒ 同一个源连着做「分类 → 书单 → 详情 → 目录 → 正文」= 每步都重付一遍冷启动。
///
/// ## 语义（高风险项 ⇒ 三条硬保证）
///  ① **按源串行**：每个源一个专用线程 + 一个 `RuleSession`/`JSContext`，
///     多个 op 排队执行 ⇒ JS 上下文永远只被一个线程碰 ⇒ 不并发串状态。
///  ② **op 间清状态**：`RuleSession.prepareForOp` 复位登录变化标记 / 递归保护 / 登录扩展注册态 +
///     `JSRuntime.resetForReuse` 清 `hostStack`/`lastException`；书源描述每个 op 以最新解析为准，
///     jsLib 变了直接丢弃旧上下文（`RuleSession.updateSource`）。
///  ③ **异常即弃用**：op 抛错 ⇒ 这个 JSContext 里可能残留半截执行态 ⇒ 换一个全新的会话跑下一个 op；
///     超时/引擎重置 ⇒ `drop` 让整个 worker 失效（卡死的线程收不回来，但**不再拖住后面的 op**）。
final class WarmRuleSessionPool: @unchecked Sendable {
    static let shared = WarmRuleSessionPool()

    /// 最多保留几个温会话（每个都攥着一个 JSContext + jsLib ⇒ 太多会涨内存）
    private static let maxWorkers = 4

    private struct Entry {
        let worker: Worker
        var lastUsed: Int
    }

    private let lock = NSLock()
    private var workers: [String: Entry] = [:]
    private var tick = 0

    private init() {}

    // MARK: - 对外

    func run<T: Sendable>(_ descriptor: SourceDescriptor, env: SourceEnvironment,
                          watchCookies: Bool = false,
                          _ body: @escaping @Sendable (RuleSession) throws -> T) async throws -> T {
        let flag = CancellationFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<T, Error>) in
                let job = Job(descriptor: descriptor, cancelFlag: flag, run: { session in
                    guard !flag.isCancelled else {
                        cont.resume(throwing: RuleError.cancelled)
                        return true
                    }
                    let cookies = watchCookies ? env.cookies.digest() : nil
                    let result = Result { try body(session) }
                    if session.state.loginChanged || (cookies != nil && cookies != env.cookies.digest()) {
                        env.sourceLoginDidChange(descriptor.key)
                    }
                    cont.resume(with: result)
                    if case .failure = result { return false }
                    return true
                }, reject: { error in
                    cont.resume(throwing: error)
                })
                // ⚠️⚠️ **取 worker 与入队必须在同一把池锁内完成**（2026-12-14）：
                //   否则「刚拿到 worker、还没入队」这一瞬间它可能被 LRU 淘汰 ⇒
                //   任务会拿到「引擎会话已重置」的假错误（并发多源时才会撞上，极难复现）⭐⭐⭐
                lock.lock()
                let worker = workerLocked(for: descriptor, env: env)
                let accepted = worker.enqueue(job)
                lock.unlock()
                if !accepted {
                    cont.resume(throwing: RuleError.message("引擎会话已重置"))
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    /// 弃用某个源的全部温会话（超时 / 引擎重置）。排队中的 op 立刻收到错误；在跑的 op 自行超时。
    func drop(sourceKey: String) {
        lock.lock()
        let victims = workers.filter { $0.value.worker.sourceKey == sourceKey }
        for key in victims.keys { workers.removeValue(forKey: key) }
        lock.unlock()
        for entry in victims.values { entry.worker.abandon() }
    }

    func dropAll() {
        lock.lock()
        let all = workers.values.map(\.worker)
        workers.removeAll()
        lock.unlock()
        for worker in all { worker.abandon() }
    }

    // MARK: - worker 取用 / LRU

    /// ⚠️ **调用方必须持有 `lock`**（取用与入队要原子完成，见 `run`）
    private func workerLocked(for descriptor: SourceDescriptor, env: SourceEnvironment) -> Worker {
        // 同一个 env 实例 + 同一个源才能复用（不同 env 的 store/cookie 不同 ⇒ 不能串）
        let key = "\(ObjectIdentifier(env))|\(descriptor.key)"
        tick += 1
        if var entry = workers[key] {
            entry.lastUsed = tick
            workers[key] = entry
            return entry.worker
        }
        if workers.count >= Self.maxWorkers {
            let idle = workers.filter { $0.value.worker.isIdle }
            if let victim = idle.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key,
               let old = workers.removeValue(forKey: victim) {
                old.worker.abandon()
                if let existing = workers[key] {
                    if var e = workers[key] { e.lastUsed = tick; workers[key] = e }
                    return existing.worker
                }
            }
        }
        let created = Worker(sourceKey: descriptor.key, env: env)
        workers[key] = Entry(worker: created, lastUsed: tick)
        return created
    }

    // MARK: - 任务

    fileprivate final class Job: @unchecked Sendable {
        let descriptor: SourceDescriptor
        let cancelFlag: CancellationFlag
        /// 在会话线程上跑；返回 false ⇒ 会话必须弃用
        let run: (RuleSession) -> Bool
        /// 会话已失效 / 任务取消 ⇒ 恢复等待方（只能被调用一次）
        let reject: (Error) -> Void

        init(descriptor: SourceDescriptor, cancelFlag: CancellationFlag,
             run: @escaping (RuleSession) -> Bool, reject: @escaping (Error) -> Void) {
            self.descriptor = descriptor
            self.cancelFlag = cancelFlag
            self.run = run
            self.reject = reject
        }
    }

    // MARK: - 专用线程

    fileprivate final class Worker: @unchecked Sendable {
        let sourceKey: String
        private let env: SourceEnvironment
        private let condition = NSCondition()
        private var queue: [Job] = []
        private var initialDescriptor: SourceDescriptor?
        private var stopped = false
        private var abandoned = false
        private var started = false
        private var thread: Thread?
        /// 只用来持有生命周期（真正使用在 runLoop 的局部变量里）
        private var session: RuleSession?

        init(sourceKey: String, env: SourceEnvironment) {
            self.sourceKey = sourceKey
            self.env = env
        }

        var isIdle: Bool {
            condition.lock(); defer { condition.unlock() }
            return !started || (queue.isEmpty && !executing)
        }

        /// runLoop 内维护：当前有没有 op 在跑（isIdle 用）
        private var executing = false

        func enqueue(_ job: Job) -> Bool {
            condition.lock()
            if stopped || abandoned {
                condition.unlock()
                return false
            }
            if initialDescriptor == nil { initialDescriptor = job.descriptor }
            queue.append(job)
            if !started {
                started = true
                let thread = Thread { [self] in runLoop() }
                // JS 与深层规则递归需要更大的栈
                thread.stackSize = 8 << 20
                thread.qualityOfService = .userInitiated
                self.thread = thread
                thread.start()
            }
            condition.broadcast()
            condition.unlock()
            return true
        }

        /// 弃用：排队中的任务立刻失败；正在执行的任务等它自己结束（卡死就由调用方超时兜底）
        func abandon() {
            condition.lock()
            if abandoned {
                condition.unlock()
                return
            }
            abandoned = true
            stopped = true
            let pending = queue
            queue.removeAll()
            condition.broadcast()
            condition.unlock()
            for job in pending { job.reject(RuleError.message("引擎会话已重置")) }
        }

        private func runLoop() {
            condition.lock()
            let descriptor = initialDescriptor
            condition.unlock()
            guard let descriptor else { return }
            var session = RuleSession(source: descriptor, env: env)
            self.session = session
            while true {
                condition.lock()
                while queue.isEmpty && !abandoned && !stopped { condition.wait() }
                if queue.isEmpty { condition.unlock(); break }
                let job = queue.removeFirst()
                executing = true
                condition.unlock()

                if job.cancelFlag.isCancelled {
                    job.reject(RuleError.cancelled)
                } else {
                    session.updateSource(job.descriptor)
                    session.prepareForOp(cancel: job.cancelFlag)
                    let healthy = job.run(session)
                    if !healthy {
                        // ⭐ 异常后的上下文可能残留半截状态 ⇒ 直接换新的（不冒串状态的风险）
                        self.session = nil
                        session = RuleSession(source: job.descriptor, env: env)
                        self.session = session
                    }
                }

                condition.lock()
                executing = false
                let closing = abandoned || stopped
                condition.unlock()
                if closing { break }
            }
            condition.lock()
            stopped = true
            let pending = queue
            queue.removeAll()
            condition.unlock()
            for job in pending { job.reject(RuleError.message("引擎会话已重置")) }
            self.session = nil
            self.thread = nil
        }
    }
}
