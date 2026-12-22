import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **观测引擎（Observability）**（2026-12-21 · ③）⭐⭐⭐⭐⭐
//
//  动机：现在有 6 套观测设施各写各的（帧探针 / 动画打点 / 引擎日志 /
//  脱敏 / 发现页诊断 / 条漫帧探针）⇒ **没有一条统一时间线** ⇒
//  一次卡顿要人工把五个来源的时间对齐才能归因 ⭐⭐⭐
//
//  目标：**一个事件模型 + 一个总线 + 一条跨域时间线**；
//  各子系统内部实现**不改**，只换记录入口 ⭐⭐⭐
//
//  ⚠️ 纪律：
//   · 本文件**只 import Foundation** ⇒ 沙盒 swiftc 真编真跑（门禁探针）⭐⭐⭐
//   · **热路径零分配零日志**（发布构建只做一次数组自增）⭐⭐⭐
//   · **明细环常驻**（定长 512 条）⇒ 发布版也能看/导出 ⭐⭐⭐（名字计数仍在 #if DEBUG）
// ══════════════════════════════════════════════════════════════════

/// **观测的域**（跨域时间线的分组）
enum ObsDomain: String, CaseIterable, Sendable {
    /// 帧率 / 掉帧
    case frame
    /// 动画决策（kind / 档位 / 后端）
    case motion
    /// 书源引擎（op / 步骤 / 错误）
    case engine
    /// 网络 / 线路（请求 / 重试 / 熔断）
    case net
    /// 图片（命中 / 下载 / 解码）
    case image
}

/// **一条观测事件**
struct ObsEvent: Sendable, Equatable {
    /// 时间戳（秒，注入的时钟 ⇒ 可确定性回放）
    let time: TimeInterval
    /// 域
    let domain: ObsDomain
    /// 事件名（同域内可自定义）
    let name: String
    /// 数值（耗时 / 字节 / 掉帧率…；没有就 0）
    let value: Double
    /// 附加标签（key=value）
    let tags: [String: String]
    /// 级别：0 普通 / 1 注意 / 2 错误
    let level: Int

    /// 一行文本（导出 / 面板用）
    var line: String {
        var s = "[" + String(format: "%.3f", time) + "] [" + domain.rawValue + "] " + name
        if value != 0 { s += " " + String(format: "%.2f", value) }
        if !tags.isEmpty {
            let t = tags.keys.sorted().map { k in k + "=" + (tags[k] ?? "") }.joined(separator: " ")
            s += " · " + t
        }
        if level >= 2 { s += " ❗" }
        return s
    }
}

/// ⭐⭐⭐ **观测总线**（定长计数 + DEBUG 明细环）⭐⭐⭐
///
/// ⚠️ **明细环常驻**（定长 512 条 ⇒ 几十 KB）⇒ **发布版也能看/导出**（2026-12-22 真机反馈：「发布构建里面板啥也没有」）⭐⭐⭐
///   ⇒ 只有**名字计数**（无界字典）留在 `#if DEBUG` 里 ⭐⭐⭐
final class ObsBus: @unchecked Sendable {

    static let shared = ObsBus()

    /// 明细环长度（DEBUG）
    static let ringSize = 512

    private let lock = NSLock()
    /// 时钟（注入 ⇒ 探针可确定性回放）
    private let clock: () -> TimeInterval
    /// ⭐⭐⭐ 定长计数（每域一个）⇒ 发布构建**零分配** ⭐⭐⭐
    private var domainCounts: [Int] = [Int](repeating: 0, count: ObsDomain.allCases.count)

    /// ⭐⭐⭐ **明细环（常驻！发布版也有）**⭐⭐⭐
    ///   ⚠️⚠️ **2026-12-22 真机反馈：「发布构建里面板啥也没有」** ⇒ 诊断没法用 ⇒ **明细必须常驻** ⭐⭐⭐
    ///   ⇒ 定长 512 条 ⇒ 内存几十 KB ⇒ 换「随时能看/导出」很划算 ⭐⭐⭐
    private var ring: [ObsEvent?] = [ObsEvent?](repeating: nil, count: ObsBus.ringSize)
    private var head = 0
    private var filled = 0
    #if DEBUG
    /// 按名字的计数（**只在 DEBUG**：无界字典 ⇒ 不进发布版）⭐⭐⭐
    private var nameCountMap: [String: Int] = [:]
    #endif

    init(clock: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 }) {
        self.clock = clock
    }

    /// 记一条（**最常用**）
    func record(_ domain: ObsDomain, _ name: String,
                value: Double = 0, tags: [String: String] = [:], level: Int = 0) {
        let idx = ObsDomain.allCases.firstIndex(of: domain) ?? 0
        lock.lock()
        domainCounts[idx] += 1
        // ⭐⭐⭐ **明细常驻**（发布版也要能看 ⇒ 面板/导出才有用）⭐⭐⭐
        let e = ObsEvent(time: clock(), domain: domain, name: name, value: value, tags: tags, level: level)
        ring[head] = e
        head = (head + 1) % ObsBus.ringSize
        if filled < ObsBus.ringSize { filled += 1 }
        #if DEBUG
        let nk = domain.rawValue + "." + name
        nameCountMap[nk] = (nameCountMap[nk] ?? 0) + 1
        #endif
        lock.unlock()
    }

    /// 各域的事件数（**发布构建也有** ⇒ 面板能看到「有没有动静」）
    func counts() -> [ObsDomain: Int] {
        lock.lock()
        var out: [ObsDomain: Int] = [:]
        for (i, d) in ObsDomain.allCases.enumerated() where i < domainCounts.count {
            out[d] = domainCounts[i]
        }
        lock.unlock()
        return out
    }

    /// 明细（**发布版也有** ⇒ 面板/导出随时可用）⭐⭐⭐
    func snapshot() -> [ObsEvent] {
        lock.lock()
        var out: [ObsEvent] = []
        out.reserveCapacity(filled)
        for i in 0..<filled {
            let idx = (head - filled + i + ObsBus.ringSize * 2) % ObsBus.ringSize
            if let e = ring[idx] { out.append(e) }
        }
        lock.unlock()
        return out
    }

    /// 按名字的计数（DEBUG）
    func nameCounts() -> [String: Int] {
        #if DEBUG
        lock.lock()
        let out = nameCountMap
        lock.unlock()
        return out
        #else
        return [:]
        #endif
    }

    func clear() {
        lock.lock()
        domainCounts = [Int](repeating: 0, count: ObsDomain.allCases.count)
        ring = [ObsEvent?](repeating: nil, count: ObsBus.ringSize)
        head = 0
        filled = 0
        #if DEBUG
        nameCountMap = [:]
        #endif
        lock.unlock()
    }

    /// 导出成文本（跨域时间线 ⇒ 排查时直接贴出来）
    func exportText() -> String {
        snapshot().map { $0.line }.joined(separator: "\n")
    }
}
