import Foundation
import Observation

// ⭐⭐⭐⭐⭐ 移植自 Leaflow（github.com/xekleey/Leaflow）`ReadMain/Views/Source/SourceDebugViewModel.swift`（build 1065）
//   · DebugStageSource（10 列表 / 20 详情 / 30 目录 / 40 正文 源码）
//   · DebugLogEntry（[mm:ss.cc] 相对时间 + 颜色状态）
//   · SourceDebugViewModel（输入 → 调试 → 实时日志 + 阶段源码 + 发现分类 + 登录）
//   ⚠️ 适配点：Leaflow 的 `LegadoWebBookClient.debugSource`（JVM 引擎）⇒ 我们的 `SourceDebugRunner`（Swift 引擎）
//             `LegadoExploreKindDTO` ⇒ 我们的 `SourceService.KindDTO`；`LegadoIO.run` ⇒ 直接 async 调用

enum DebugStageSource: Int, CaseIterable, Identifiable, Sendable {
    case list = 10
    case info = 20
    case toc = 30
    case content = 40

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .list: return "列表源码"
        case .info: return "详情源码"
        case .toc: return "目录源码"
        case .content: return "正文源码"
        }
    }
}

struct DebugLogEntry: Identifiable, Sendable {
    let id: Int
    let state: Int
    let elapsedMs: Int64
    let showTime: Bool
    let msg: String

    var formattedTime: String {
        let totalCs = max(0, elapsedMs) / 10
        let cs = totalCs % 100
        let totalSec = totalCs / 100
        let sec = totalSec % 60
        let min = totalSec / 60
        return String(format: "[%02d:%02d.%02d]", min, sec, cs)
    }

    var displayLine: String {
        guard showTime else { return msg }
        return "\(formattedTime) \(msg)"
    }
}

/// 调试事件（对齐 Leaflow `LegadoSourceDebugEvent`：state / elapsedMs / showTime / msg）
struct DebugSourceEvent: Sendable {
    let state: Int
    let elapsedMs: Int64
    let showTime: Bool
    let msg: String
}

/// 一次调试的结果（对齐 Leaflow `LegadoSourceDebugSummary`）
struct DebugRunSummary: Sendable {
    let ok: Bool
    let elapsedMs: Int64
}
