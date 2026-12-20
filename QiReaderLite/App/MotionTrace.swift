import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐ **MotionEngine · 打点层（纯逻辑）**（2026-12-20 动画引擎 1A）⭐⭐⭐
//
//  ⚠️ 依赖纪律：只 import Foundation ⇒ 沙盒 swiftc 真编真跑（G7）
//  ⚠️ 开销纪律：
//    · 发布构建只留**定长计数数组**（每 kind 一个 Int，零分配）
//    · 明细 ring buffer（256 条）只在 #if DEBUG 存 ⇒ 真机 Release 零明细开销 ⭐⭐⭐
//    · 时钟注入 ⇒ 探针可确定性回放
// ══════════════════════════════════════════════════════════════════

final class MotionTrace {
    static let shared = MotionTrace()

    struct Entry {
        let time: TimeInterval
        let kind: MotionKind
        let tier: MotionTier
        let backend: MotionBackend
        /// 决策本身耗掉的秒数（组装输入 + resolve；不含动画时长）
        let cost: TimeInterval
    }

    private let lock = NSLock()
    private let clock: () -> TimeInterval
    /// 定长计数：MotionKind.rawValue 直接当下标 ⇒ 零分配
    private var counts = [Int](repeating: 0, count: MotionKind.allCases.count)
    #if DEBUG
    private var ring = [Entry?](repeating: nil, count: 256)
    private var head = 0
    #endif

    init(clock: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 }) {
        self.clock = clock
    }

    func record(kind: MotionKind, tier: MotionTier, backend: MotionBackend, cost: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        counts[kind.rawValue] += 1
        #if DEBUG
        ring[head] = Entry(time: clock(), kind: kind, tier: tier, backend: backend, cost: cost)
        head = (head + 1) % ring.count
        #endif
    }

    /// 某个 kind 一共播过多少次（G5：每个 kind 都要有打点）
    func count(_ kind: MotionKind) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[kind.rawValue]
    }

    var totalCount: Int {
        lock.lock(); defer { lock.unlock() }
        return counts.reduce(0, +)
    }

    #if DEBUG
    /// 最近 256 条明细（按时间序；诊断面板 / 探针用）
    var recent: [Entry] {
        lock.lock(); defer { lock.unlock() }
        return ring.compactMap { $0 }.sorted { $0.time < $1.time }
    }
    #endif
}