import Foundation

/// ⭐⭐⭐⭐⭐ **AI 修源输入**（build 1065：从删掉的「测书源」页搬到独立文件；内容一字不动）
///   AIFixSheet 用它现拍「本源 + 本环节 + 测试结果 + 静态检测 + 历史修改 + 本源日志」的完整诊断材料（不截断）
enum AIFixInput {
/// ⭐⭐⭐ **AI 修源的输入 = 完整诊断（全部发，不截断）**（2026-12-24 用户：「把诊断全部内容丢给 ai」）
///   ① 本源名称/地址/类型/分组  ② 规则：**按环节分开**（scope 给了 ⇒ 只带这一环的规则 + header；nil ⇒ 完整书源 JSON）
///   ③ 完整测试报告 reportText()  ④ **全部**引擎诊断日志 fullLogText()
///   ⭐ 2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」⇒ scope = AIFixScope?（nil = 全部）
@MainActor
static func aiFixInput(source: BookSource, report: SourceTestReport?, scope: AIFixScope?, logs: [String]) -> String {
    var lines: [String] = []
    lines.append("======== 书源 ========")
    lines.append("名称：\(source.name)")
    lines.append("地址：\(source.bookSourceUrl)")
    lines.append("类型：\(source.bookSourceType)")
    if !source.bookSourceGroup.isEmpty { lines.append("分组：\(source.bookSourceGroup)") }
    lines.append("")
    if let scope {
        lines.append("======== 本次要修的环节 ========")
        lines.append("\(scope.title)（\(scope.ruleKey)）—— 只修这一环；公共字段（header 等）确有问题也可改")
        lines.append("")
        lines.append("======== 本环节规则原文（\(scope.ruleTitle)）========")
        lines.append(scopeJSON(source: source, scope: scope))
    } else {
        lines.append("======== 本次要修的环节 ========")
        lines.append("全部（整个书源都能修）")
        lines.append("")
        lines.append("======== 书源完整 JSON（要修的就是这份）========")
        if let raw = SourceRawArchive.raw(for: source.bookSourceUrl),
           JSONSerialization.isValidJSONObject(raw),
           let d = try? JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted, .sortedKeys]),
           let s = String(data: d, encoding: .utf8) {
            lines.append(s)
        } else if let d = try? AppEncoder.encode(source), let s = String(data: d, encoding: .utf8) {
            lines.append(s)
        } else {
            lines.append("（拿不到这个书源的 JSON）")
        }
    }
    lines.append("")
    lines.append("======== 测试结果 ========")
    if let report {
        // ⚠️ 用 stageText()（只有环节 + 摘要），**不用 reportText**：它末尾拼了全局 fullLogText（含别的源 / 磁盘日志）
        lines.append(report.stageText())
    } else {
        lines.append("（这个源还没跑过测试）")
    }
    // ⭐ 静态检测（2026-12-25 用户：「书源检测…jsLib 里也要算进去」）—— 不联网就能看出的问题也发给 AI
    lines.append("")
    lines.append("======== 静态检测（规则缺失 / jsLib 语法 / @js 脚本语法）========")
    let issues = SourceStaticCheck.check(source)
    if issues.isEmpty {
        lines.append("（没发现问题）")
    } else {
        for it in issues { lines.append("· [\(it.whereKey)] \(it.message)") }
    }
    // ⭐ 这个书源之前的修改记录（2026-12-25 用户：「把修改记录加上，不然修改好几次同样的规则在来回改」）
    let hist = SourceFixHistory.promptText(for: source.bookSourceUrl)
    if !hist.isEmpty {
        lines.append("")
        lines.append(hist)
    }
    // ⭐ 本源当前的引擎规则库条目（远端 + 本机 AI 写的）：AI 修源判断引擎缺 API 时在这里补 pre/post
    let compatInfo = SourceCompatLocalStore.promptText(forURL: source.bookSourceUrl)
    if !compatInfo.isEmpty {
        lines.append("")
        lines.append("======== 本源当前的引擎规则库条目（远端 + 本机 AI）========")
        lines.append(compatInfo)
    }
    lines.append("")
    lines.append("======== 本源诊断日志（只有这个书源、这一轮测试）========")
    lines.append(logs.isEmpty ? "（还没有本源日志——先在测书源页点「开始测试」）" : logs.joined(separator: "\n"))
    return lines.joined(separator: "\n")
}

/// 书源类型（0 文本 / 1 图片 / 2 音频 / 3 视频）
static func typeTitle(_ t: Int) -> String {
    switch t {
    case 1: return "图片"
    case 2: return "音频"
    case 3: return "视频"
    default: return "文本"
    }
}

/// 只取这个环节要修的字段：规则原文 + header（搜索再带 searchUrl、发现带 exploreUrl）
///   ⇒ 「分开修」时输入更小、AI 更聚焦（2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」）
private static func scopeJSON(source: BookSource, scope: AIFixScope) -> String {
    let raw: [String: Any]
    if let archived = SourceRawArchive.raw(for: source.bookSourceUrl) {
        raw = archived
    } else if let d = try? AppEncoder.encode(source),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
        raw = o
    } else {
        return "（拿不到这个书源的 JSON）"
    }
    var pick: [String: Any] = [:]
    if let r = raw[scope.ruleKey], !(r is NSNull) { pick[scope.ruleKey] = r } else { pick[scope.ruleKey] = [:] }
    if let h = raw["header"], !(h is NSNull) { pick["header"] = h }
    switch scope {
    case .search:
        if let u = raw["searchUrl"], !(u is NSNull) { pick["searchUrl"] = u }
    case .explore:
        if let u = raw["exploreUrl"], !(u is NSNull) { pick["exploreUrl"] = u }
    default:
        break
    }
    guard JSONSerialization.isValidJSONObject(pick),
          let d = try? JSONSerialization.data(withJSONObject: pick, options: [.prettyPrinted, .sortedKeys]),
          let s = String(data: d, encoding: .utf8) else { return "（拼不出这一环的 JSON）" }
    return s
}

// MARK: - 诊断动作（build 1064 · 搬 Leaflow 的诊断菜单）

/// 「重置测试」：清掉本轮测试结果 + 日志 + 页源码 + JS 控制台，回到初始态
@MainActor
private func resetTest() {
    report = nil
    testLogs = []
    copied = false
    staticIssues = SourceStaticCheck.check(current)
    SourcePageCapture.clear()
    JSConsoleLog.clear()
    EngineLogPanel.shared.clearLogs()
}

}
