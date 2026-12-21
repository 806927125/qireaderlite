import UIKit
import QuartzCore

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐ **MotionEngine · 掉帧探针**（2026-12-20 动画引擎 1A）⭐⭐⭐
//
//  App 级 CADisplayLink（common modes ⇒ 滚动中也走针）：
//    · 定长 120 帧时间戳环，算最近 0.5s 的掉帧率
//    · **每帧只做一次相减 + 定长数组写入，零分配零日志**（探针不许自己吃帧）⭐⭐⭐
//    · droppedRatio 只在 MotionEngine.play 时**按需**算（不每帧算）
//
//  ⚠️ 只在主线程读写（CADisplayLink 挂 main runloop；play/body 都在主线程）
//  ⚠️ 与条漫 ComicPerfProbe 互不干扰（那个在阅读器里，这个不碰阅读器）
// ══════════════════════════════════════════════════════════════════

final class FrameMonitor: NSObject {
    static let shared = FrameMonitor()

    private var link: CADisplayLink?
    /// 定长帧时间戳环（120 帧 ≈ 120Hz 下 1s / 60Hz 下 2s，足够覆盖 0.5s 窗口）
    private var stamps = [CFTimeInterval](repeating: 0, count: 120)
    private var head = 0
    private var filled = 0
    /// 当前帧间隔（ProMotion 上会在 1/120 ~ 1/60 间浮动）
    private var frameInterval: CFTimeInterval = 1.0 / 60.0
    /// 观测引擎的节流计数（每 30 帧报一次掉帧率）
    private var framesSinceReport = 0

    private override init() { super.init() }

    /// App.init 调一次（主线程）。重复调不叠加。
    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick(_ l: CADisplayLink) {
        // ⚠️ 热路径：一次相减 + 定长写入，别的什么都不做 ⭐⭐⭐
        frameInterval = max(l.targetTimestamp - l.timestamp, 1.0 / 120.0)
        stamps[head] = l.timestamp
        head = (head + 1) % stamps.count
        if filled < stamps.count { filled += 1 }
        // ⭐⭐⭐ **观测引擎**（2026-12-21 · ③）：每 30 帧报一次掉帧率 ⭐⭐⭐
        //   ⇒ **节流** ⇒ 热路径几乎零成本（一次整数比较）⭐⭐⭐
        //   ⇒ 面板里就能看到「什么时候开始掉帧」，不用再对着录像猜 ⭐⭐⭐
        framesSinceReport += 1
        if framesSinceReport >= 30 {
            framesSinceReport = 0
            ObsBus.shared.record(.frame, "dropped", value: droppedRatio,
                                 tags: ["fps": String(Int((1.0 / frameInterval).rounded()))])
        }
    }

    /// 最近 0.5s 掉帧率（0 = 满帧率；1 = 全掉）。按需计算，零分配。
    var droppedRatio: Double {
        guard filled >= 2 else { return 0 }
        let n = stamps.count
        let newest = stamps[(head + n - 1) % n]
        let cutoff = newest - 0.5
        var actual = 0
        var i = 0
        while i < filled {
            let s = stamps[(head + n - 1 - i) % n]
            if s < cutoff { break }
            actual += 1
            i += 1
        }
        guard actual >= 2 else { return 0 }
        let expected = 0.5 / frameInterval
        guard expected > 1 else { return 0 }
        return min(1, max(0, (expected - Double(actual)) / expected))
    }
}