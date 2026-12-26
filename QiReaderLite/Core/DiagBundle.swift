import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **一键导出诊断包**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
//
//   · 把「书源 JSON + 测书源报告 + 静态检测 + 诊断日志 + 引擎规则库条目 + 快照数」拼成一个 txt
//   · 给开发者 / AI 修源 / 群里求助 都能直接看 ⇒ 不用一张张截图
//   · 纯 Foundation（SourceTestReport.reportText() 已在 Core）⇒ 沙盒能真编真跑
// =============================================================================

enum DiagBundle {
    static func build(source: BookSource,
                      reportText: String,
                      logs: [String],
                      issues: [SourceStaticIssue],
                      compatText: String,
                      snapshotCount: Int,
                      captureCount: Int) -> String {
        var out: [String] = []
        out.append("===== 轻阅 Lite 诊断包 =====")
        out.append("生成时间：" + ISO8601DateFormatter().string(from: Date()))
        out.append("书源：\(source.name) · \(source.bookSourceUrl)")
        out.append("快照：\(snapshotCount) 版 · 抓包：\(captureCount) 条")
        out.append("")

        out.append("===== 静态检测（\(issues.count) 条）=====")
        if issues.isEmpty {
            out.append("（没问题）")
        } else {
            for i in issues { out.append("· [\(i.whereKey)] \(i.message)") }
        }
        out.append("")

        out.append("===== 测书源报告 =====")
        out.append(reportText.isEmpty ? "（还没测过）" : reportText)
        out.append("")

        if !compatText.isEmpty {
            out.append("===== 引擎规则库条目（本源）=====")
            out.append(compatText)
            out.append("")
        }

        out.append("===== 书源 JSON =====")
        if let d = try? JSONEncoder().encode(source), let s = String(data: d, encoding: .utf8) {
            out.append(s.count > 30000 ? String(s.prefix(30000)) + "…" : s)
        } else {
            out.append("（序列化失败）")
        }
        out.append("")

        out.append("===== 诊断日志（最近 \(min(logs.count, 200)) 条）=====")
        out.append(logs.suffix(200).joined(separator: "\n"))
        return out.joined(separator: "\n")
    }

    /// 写到临时文件，返回 URL（给分享用）
    static func writeFile(_ text: String, name: String) -> URL? {
        let safe = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qrdiag-\(safe).txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }
}
