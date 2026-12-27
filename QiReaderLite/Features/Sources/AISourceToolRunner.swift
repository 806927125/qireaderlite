import Foundation

// ⭐⭐⭐ AI 修源 · 工具执行器（build 1051）⭐⭐⭐
//
// 工具清单 / 解析 / 压文本在 Core/AISourceTools.swift（纯逻辑）；这里真的去跑：
//   · 规则调试器 / 抓页面 / JS Console / 规则对拍 → 引擎 op（ruleDebug / ruleFetch / jsEval / ruleCompare）
//   · 正则预览 → Core/RegexTool.preview
//   · 书源体检档案 → SourceHealthStore + SourceFixHistory
//   · 广告清理预览 → AdPatternStore + AdPatternLearner.strip
//   · 书源模板库 → SourceTemplates.bundled
// 返回「喂给模型的文本」（已截断）。

@MainActor
enum AISourceToolRunner {

    static func run(_ call: AIToolCall, source: BookSource) async -> String {
        if let e = call.parseError { return "工具参数解析失败：" + e }
        switch call.name {
        case "rule_debug":
            let url = call.arguments["url"] ?? ""
            let rule = call.arguments["rule"] ?? ""
            guard !url.isEmpty, !rule.isEmpty else { return "参数不对：url 和 rule 都要填" }
            return await invoke("ruleDebug", ["url": url, "rule": rule], source: source) { dict in
                var lines: [String] = []
                lines.append("状态码：" + text(dict["状态码"]))
                lines.append("命中条数：" + text(dict["命中条数"]))
                let err = text(dict["错误"])
                if !err.isEmpty { lines.append("错误：" + err) }
                let samples = (dict["命中样本"] as? [String]) ?? []
                if !samples.isEmpty {
                    lines.append("命中样本：")
                    for (i, s) in samples.enumerated() { lines.append(String(i + 1) + ". " + s) }
                }
                let body = text(dict["body"])
                if !body.isEmpty { lines.append("响应片段：" + String(body.prefix(1500))) }
                return lines.joined(separator: "\n")
            }
        case "fetch_page":
            let url = call.arguments["url"] ?? ""
            guard !url.isEmpty else { return "参数不对：url 要填" }
            return await invoke("ruleFetch", ["url": url], source: source) { dict in
                var lines: [String] = []
                lines.append("状态码：" + text(dict["状态码"]))
                lines.append("最终URL：" + text(dict["最终URL"]))
                lines.append("响应字节：" + text(dict["响应字节"]))
                let body = text(dict["body"])
                if !body.isEmpty { lines.append("body 片段：\n" + String(body.prefix(4000))) }
                return lines.joined(separator: "\n")
            }
        case "js_eval":
            let script = call.arguments["script"] ?? ""
            guard !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "参数不对：script 要填" }
            return await invoke("jsEval", ["script": script], source: source) { dict in
                var lines: [String] = []
                let out = text(dict["output"])
                let err = text(dict["error"])
                if !out.isEmpty { lines.append("输出：\n" + String(out.prefix(2000))) }
                if !err.isEmpty { lines.append("错误：" + err) }
                let ms = text(dict["ms"])
                if !ms.isEmpty { lines.append("耗时：" + ms + " ms") }
                return lines.isEmpty ? "（没有输出也没有报错）" : lines.joined(separator: "\n")
            }
        case "regex_preview":
            let sample = call.arguments["sample"] ?? ""
            let pattern = call.arguments["pattern"] ?? ""
            guard !sample.isEmpty, !pattern.isEmpty else { return "参数不对：sample 和 pattern 都要填" }
            let r = RegexTool.preview(sample: sample, pattern: pattern, replacement: call.arguments["replacement"] ?? "")
            if let e = r.error { return "正则报错：" + e }
            return "命中 " + String(r.count) + " 次\n替换后：\n" + String(r.output.prefix(1500))
        case "rule_compare":
            let url = call.arguments["url"] ?? ""
            let old = call.arguments["old"] ?? ""
            let new = call.arguments["new"] ?? ""
            guard !url.isEmpty, !old.isEmpty, !new.isEmpty else { return "参数不对：url / old / new 都要填" }
            return await invoke("ruleCompare", ["url": url, "ruleA": old, "ruleB": new], source: source) { dict in
                var lines: [String] = []
                lines.append("旧规则命中：" + text(dict["countA"]) + " 条")
                lines.append("新规则命中：" + text(dict["countB"]) + " 条")
                lines.append("两边是否一样：" + text(dict["same"]))
                let sa = (dict["samplesA"] as? [String]) ?? []
                let sb = (dict["samplesB"] as? [String]) ?? []
                if !sa.isEmpty { lines.append("旧规则样本：" + sa.prefix(5).joined(separator: " ｜ ")) }
                if !sb.isEmpty { lines.append("新规则样本：" + sb.prefix(5).joined(separator: " ｜ ")) }
                let ea = text(dict["errorA"])
                let eb = text(dict["errorB"])
                if !ea.isEmpty { lines.append("旧规则报错：" + ea) }
                if !eb.isEmpty { lines.append("新规则报错：" + eb) }
                return lines.joined(separator: "\n")
            }
        case "source_state":
            var lines: [String] = []
            if let rec = SourceHealthStore.shared.records[source.bookSourceUrl] {
                let f = DateFormatter()
                f.dateFormat = "yyyy-MM-dd HH:mm"
                var s = "最近检测：" + (rec.ok ? "成功" : "失败")
                if let ms = rec.latencyMs { s += " · 延迟 " + String(ms) + " ms" }
                s += " · 连败 " + String(rec.failStreak) + " 次 · " + f.string(from: rec.checkedAt)
                lines.append(s)
            } else {
                lines.append("还没有检测记录")
            }
            let hist = SourceFixHistory.promptText(for: source.bookSourceUrl)
            lines.append(hist.isEmpty ? "还没有 AI 修源修改记录" : "历史修改记录：\n" + hist)
            return lines.joined(separator: "\n")
        case "ad_clean_preview":
            let sample = call.arguments["sample"] ?? ""
            guard !sample.isEmpty else { return "参数不对：sample 要填" }
            let pats = AdPatternStore.patterns(for: source.bookSourceUrl)
            guard !pats.isEmpty else { return "这个源还没学过广告行（先到 书源管理 → 广告模式学习 学一轮），这次没法预览清理" }
            let cleaned = AdPatternLearner.strip(sample, patterns: pats)
            let before = sample.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).count
            let after = cleaned.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).count
            return "已学广告行 " + String(pats.count) + " 条 · 删了 " + String(max(0, before - after)) + " 行\n清理后片段：\n" + String(cleaned.prefix(800))
        case "list_templates":
            let id = call.arguments["id"] ?? ""
            let list = SourceTemplates.bundled
            if list.isEmpty { return "App 里没有内置模板" }
            if id.isEmpty {
                return list.map { $0.id + "｜" + $0.name + "｜" + $0.site + "｜" + $0.summary }.joined(separator: "\n")
            }
            guard let t = list.first(where: { $0.id == id }) else { return "没有这个模板：" + id }
            return t.name + "\n" + t.summary + "\n" + t.json
        default:
            return "没有这个工具：" + call.name
        }
    }

    private static func invoke(_ op: String, _ payload: [String: Any], source: BookSource,
                               format: ([String: Any]) -> String) async -> String {
        do {
            let raw = try await LegadoEngineBackend.shared.invokeAsync(op, payload, source: source)
            guard let dict = raw as? [String: Any] else { return "工具没有返回结果" }
            if (dict["ok"] as? Bool) == false {
                let e = text(dict["error"])
                return "工具报错：" + (e.isEmpty ? "未知错误" : e)
            }
            return format(dict)
        } catch {
            return "工具出错：" + error.localizedDescription
        }
    }

    /// 宽松取值（字符串 / 数字 / 缺 → 字符串）
    private static func text(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
}
