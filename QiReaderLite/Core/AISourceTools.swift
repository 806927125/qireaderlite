import Foundation

// ⭐⭐⭐ AI 修源 · 工具调用（build 1051）⭐⭐⭐
//
// 用户：「加了这么多工具，你让 AI 修源可以调用这些工具啊」
//   ⇒ AI 修源从「一次性给材料、只能猜」升级成 **可调工具**：模型可以多轮调用 App 里的工具自查：
//     规则调试器 / 抓页面 / JS Console / 正则预览 / 新旧规则对拍 / 书源体检档案 / 广告清理预览 / 书源模板库
//   ⇒ 这个文件是纯逻辑（工具清单 → OpenAI tools JSON、解析 tool_calls、结果压文本、参数摘要）
//      真正的执行在 Features/Sources/AISourceToolRunner.swift（要引擎 / 缓存 / 网络）
//
// 限制（写死）：
//   · 最多 maxRounds = 30 轮工具调用；每轮最多 maxCallsPerRound = 12 个调用
//     （2026-12-28 用户：「工具不能只调用 5 次，现在 5 次以后就要失败重试」
//      ⇒ 5 轮改成 30 轮；而且轮数到顶**不再失败**，自动进「收尾轮」让模型直接给结论 ⭐⭐⭐）
//   · 工具结果给模型前截到 digestLimit = 6000 字（防 body 爆 prompt）
//   · 只针对当前这个书源（runner 传的就是 source）

struct AIToolParam: Hashable {
    let name: String
    let required: Bool
    let hint: String
}

struct AIToolSpec: Hashable {
    let name: String
    let title: String
    let summary: String
    let params: [AIToolParam]
}

struct AIToolCall: Hashable {
    let id: String
    let name: String
    /// 参数全部字符串化（工具参数都是字符串/数字）
    let arguments: [String: String]
    let rawArguments: String
    /// 参数 JSON 解不开时的原因（call 仍然保留，交给 runner 报给模型）
    let parseError: String?
}

enum AISourceTools {
    /// 最多几轮工具调用（build 1053：5 → 30；够 AI 反复验证，又不会无限跑）
    static let maxRounds = 30
    /// 一轮（一次响应）里最多执行几个调用（build 1053：5 → 12）
    static let maxCallsPerRound = 12
    static let digestLimit = 6000

    /// ⭐ 本轮调用数被 maxCallsPerRound 截掉的那些调用，也要给模型回一条 tool 消息
    ///   （OpenAI 协议要求 assistant.tool_calls 里每个 id 都有对应 tool 回复 ⇒ 否则 400）
    static let skippedResult = "（本轮调用太多，这个调用被跳过了；需要的话下一轮再调）"

    /// ⭐ 轮数用尽后的「收尾提示」：这一轮不再给 tools（模型只能回正文）
    ///   ⇒ 依据已经查到的结果直接给最终结论，用户不用「失败重试」⭐⭐⭐
    static let concludePrompt: String = "（系统提示）工具调用轮数已经到上限（" + String(maxRounds) + " 轮），不能再调用工具了。请立刻根据上面已经查到的结果给出最终结论：按约定的 JSON 格式（reason + changes + 可选 compat/note），不要再呼叫工具；如果确实还缺信息，就在 reason 里写清楚缺什么、建议下一步查哪里。"

    static let all: [AIToolSpec] = [
        AIToolSpec(name: "rule_debug", title: "规则调试器",
                   summary: "用本源的 header/cookie/jsLib 真发一次请求，再把规则跑在响应上；返回 状态码 / 命中条数 / 命中样本 / 错误 / 响应片段。改完规则先用它验证再定稿。",
                   params: [
                       AIToolParam(name: "url", required: true, hint: "要请求的地址（搜索页 / 目录页 / 正文页）"),
                       AIToolParam(name: "rule", required: true, hint: "要试的规则（如 ruleToc.chapterList 的值）"),
                   ]),
        AIToolSpec(name: "fetch_page", title: "抓页面",
                   summary: "用本源的 header/cookie 真发一次请求，返回状态码 + 最终 URL + body 片段（不跑规则），看站点到底返回什么。",
                   params: [AIToolParam(name: "url", required: true, hint: "地址")]),
        AIToolSpec(name: "js_eval", title: "JS Console",
                   summary: "在本源上下文（java / source / cookie / cache / jsLib）里真跑一段 JS，返回输出或报错。",
                   params: [AIToolParam(name: "script", required: true, hint: "JS 代码")]),
        AIToolSpec(name: "regex_preview", title: "正则预览",
                   summary: "拿样本试一段正则替换，返回命中次数 + 替换后文本（看 replaceRegex 能不能清干净）。",
                   params: [
                       AIToolParam(name: "sample", required: true, hint: "样本文本"),
                       AIToolParam(name: "pattern", required: true, hint: "正则"),
                       AIToolParam(name: "replacement", required: false, hint: "替换成什么（空 = 删掉）"),
                   ]),
        AIToolSpec(name: "rule_compare", title: "规则对拍",
                   summary: "同一个 URL 上跑新旧两条规则，返回各自命中条数 / 样本 / 是否一样；判断新规则是不是更好。",
                   params: [
                       AIToolParam(name: "url", required: true, hint: "地址"),
                       AIToolParam(name: "old", required: true, hint: "旧规则"),
                       AIToolParam(name: "new", required: true, hint: "新规则"),
                   ]),
        AIToolSpec(name: "source_state", title: "书源体检档案",
                   summary: "返回本源的健康档案（最近检测成败 / 延迟 / 连败）和最近的 AI 修源修改记录（避免来回改同一字段）。",
                   params: []),
        AIToolSpec(name: "ad_clean_preview", title: "广告清理预览",
                   summary: "用已学到的广告行对本源正文样本做清理，返回删了几行 + 清理后片段。",
                   params: [AIToolParam(name: "sample", required: true, hint: "正文样本文本")]),
        AIToolSpec(name: "list_templates", title: "书源模板库",
                   summary: "列出内置书源模板（id / 名字 / 适用站点 / 说明）；传 id 可取某一套的骨架 JSON 当写法参考。",
                   params: [AIToolParam(name: "id", required: false, hint: "模板 id；不填 = 列清单")]),
    ]

    static func spec(_ name: String) -> AIToolSpec? { all.first { $0.name == name } }

    static func title(_ name: String) -> String { spec(name)?.title ?? name }

    // MARK: - OpenAI tools JSON

    /// 工具清单 → `tools` 数组（OpenAI / DeepSeek function calling 格式）
    static func openAITools() -> [[String: Any]] {
        all.map { s in
            var props: [String: Any] = [:]
            var required: [String] = []
            for p in s.params {
                props[p.name] = ["type": "string", "description": p.hint]
                if p.required { required.append(p.name) }
            }
            var params: [String: Any] = ["type": "object", "properties": props]
            if !required.isEmpty { params["required"] = required }
            return [
                "type": "function",
                "function": [
                    "name": s.name,
                    "description": s.summary,
                    "parameters": params,
                ] as [String: Any],
            ]
        }
    }

    /// 追加到 system prompt 后面的「工具使用说明」
    static let promptAddon: String = """

    ===== 可用工具（你可以多次调用，自己查证再下结论）=====
    你可以用工具调用（function calling）调用 App 里的工具：
    · rule_debug：规则调试器 —— 用本源 header/cookie/jsLib 真发请求并跑一条规则，返回命中条数 / 样本 / 状态码 / 报错 / 响应片段
    · fetch_page：抓页面 —— 看站点到底返回了什么
    · js_eval：JS Console —— 在本源上下文真跑一段 JS
    · regex_preview：正则预览 —— 拿样本试正则替换，看 replaceRegex 效果
    · rule_compare：规则对拍 —— 同一 URL 跑新旧两条规则对比命中
    · source_state：书源体检档案 —— 健康档案 + 最近修改记录
    · ad_clean_preview：广告清理预览 —— 用已学广告行清一下正文样本
    · list_templates：书源模板库 —— 内置骨架参考
    规则：① 改规则前先用 rule_debug / rule_compare 真跑一遍，看到命中样本再定稿；② 最多 30 轮工具调用（上限是给你反复验证的空间：该调就调，查够了再下结论）；③ 工具报错或查不到就说明白，不要编；④ **最终结论仍然按上面的 JSON 格式输出（reason + changes + 可选 compat/note）**，不要只回一段话。
    """

    // MARK: - 解析 tool_calls

    /// assistant message 里**全部** tool_call id（含被 maxCallsPerRound 截掉的）
    /// ⚠️ 被截掉的调用也要回一条 tool 消息（否则协议里 tool_call_id 缺回复 ⇒ 400）⭐
    static func allToolCallIDs(from message: [String: Any]) -> [String] {
        guard let arr = message["tool_calls"] as? [[String: Any]] else { return [] }
        var ids: [String] = []
        for (i, c) in arr.enumerated() {
            let id = (c["id"] as? String) ?? ("call_" + String(i + 1))
            ids.append(id)
        }
        return ids
    }

    /// 从 assistant message 里取出 `tool_calls`（最多 maxCallsPerRound 个）
    static func parseToolCalls(from message: [String: Any]) -> [AIToolCall] {
        guard let arr = message["tool_calls"] as? [[String: Any]] else { return [] }
        var out: [AIToolCall] = []
        for (i, c) in arr.enumerated() {
            let id = (c["id"] as? String) ?? ("call_" + String(i + 1))
            let fn = (c["function"] as? [String: Any]) ?? [:]
            let name = (fn["name"] as? String) ?? ""
            guard !name.isEmpty else { continue }
            var rawArgs = ""
            if let s = fn["arguments"] as? String {
                rawArgs = s
            } else if let obj = fn["arguments"], JSONSerialization.isValidJSONObject(obj),
                      let d = try? JSONSerialization.data(withJSONObject: obj),
                      let s = String(data: d, encoding: .utf8) {
                rawArgs = s
            }
            var args: [String: String] = [:]
            var err: String? = nil
            let trimmed = rawArgs.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if let d = trimmed.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    for (k, v) in obj { args[k] = scalarText(v) }
                } else {
                    err = "参数不是合法 JSON"
                }
            }
            out.append(AIToolCall(id: id, name: name, arguments: args, rawArguments: rawArgs, parseError: err))
        }
        return Array(out.prefix(maxCallsPerRound))
    }

    /// 标量转文本（字符串原样；数字 / 布尔转字符串；对象 / 数组转 JSON）
    static func scalarText(_ v: Any) -> String {
        if let s = v as? String { return s }
        if let b = v as? Bool { return b ? "true" : "false" }
        if let n = v as? NSNumber { return n.stringValue }
        if JSONSerialization.isValidJSONObject(v), let d = try? JSONSerialization.data(withJSONObject: v),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return String(describing: v)
    }

    // MARK: - 展示 / 压文本

    /// 一行参数摘要（UI 用）：「规则调试器：rule=.list a@href · url=https://…」
    static func argsPreview(_ call: AIToolCall, maxLength: Int = 60) -> String {
        let head = title(call.name)
        let keys = call.arguments.keys.sorted()
        let body = keys.map { k -> String in
            let v = call.arguments[k] ?? ""
            return k + "=" + v.replacingOccurrences(of: "\n", with: " ")
        }.joined(separator: " · ")
        let full = body.isEmpty ? head : head + "：" + body
        if full.count <= maxLength { return full }
        return String(full.prefix(maxLength)) + "…"
    }

    /// 给模型的结果文本：空结果写一句；超长截到 limit 并注明原长度
    static func digest(_ text: String, limit: Int = digestLimit) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "（工具没有返回内容）" }
        if t.count <= limit { return t }
        return String(t.prefix(limit)) + "\n…（截断：原文共 " + String(t.count) + " 字）"
    }

    /// 工具结果的一行摘要（轨迹条用）
    static func traceSummary(name: String, result: String, maxLength: Int = 90) -> String {
        var s = result.replacingOccurrences(of: "\n", with: " ")
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = title(name) + "：没有返回内容" }
        if s.count > maxLength { s = String(s.prefix(maxLength)) + "…" }
        return s
    }
}
