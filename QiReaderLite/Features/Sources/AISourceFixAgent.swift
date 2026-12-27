import Foundation

// ⭐⭐⭐ AI 修源 · 带工具的修源循环（build 1051）⭐⭐⭐
//
// 一轮一轮问模型：
//   · 模型回 tool_calls（要调工具）⇒ 真的去跑（AISourceToolRunner）⇒ 结果按 role=tool 塞回去再问
//   · 模型回正文 ⇒ 就当最终结论（照旧 AISourceFix.parsePlan 解析）
// 最多 AISourceTools.maxRounds 轮；每轮最多 maxCallsPerRound 个调用。
// ⭐ build 1053（2026-12-28 用户：「工具不能只调用 5 次，现在 5 次以后就要失败重试」）：
//   · 轮数上限 5 → 30；每轮调用数 5 → 12
//   · 轮数用尽**不再报错让用户重试** ⇒ 自动进「收尾轮」（不再给 tools + 追加 concludePrompt）
//     ⇒ 模型只能依据已查到的结果直接给最终结论 ⭐⭐⭐
//   · 被 maxCallsPerRound 截掉的调用也补一条 tool 回复（保持 OpenAI 协议完整）⭐
// 轨迹（AIToolTrace）通过 onTrace 回传给面板展示。

struct AIToolTrace: Identifiable, Hashable {
    let id = UUID()
    let round: Int
    let name: String
    let title: String
    let args: String
    var summary: String
    var done: Bool
}

@MainActor
enum AISourceFixAgent {

    /// - Parameters:
    ///   - input: `SourceTestView.aiFixInput(...)` 生成的诊断材料（不截断）
    ///   - history: 本源之前几轮的对话（user 诊断 + assistant 原文）
    ///   - onTrace: 每轮工具调用前后都回调一次（面板实时刷轨迹）
    static func run(source: BookSource, input: String, history: [[String: String]] = [],
                    onTrace: @escaping ([AIToolTrace]) -> Void) async throws -> String {
        var base = AIClient.fixMessages(log: input, history: history)
        // system 里追加「可用工具」说明（工具清单 + 用法 + 轮数限制）
        if var sys = base.first, sys["role"] == "system" {
            sys["content"] = (sys["content"] ?? "") + AISourceTools.promptAddon
            base[0] = sys
        }
        var messages: [[String: Any]] = base.map { m in
            ["role": m["role"] ?? "user", "content": m["content"] ?? ""]
        }
        let tools = AISourceTools.openAITools()
        var traces: [AIToolTrace] = []
        var finalContent = ""
        var roundsUsed = 0

        for round in 1...AISourceTools.maxRounds {
            roundsUsed = round
            let msg = try await AIClient.chatMessage(messages: messages, tools: tools, timeout: 180)
            messages.append(messageForHistory(msg))
            let calls = AISourceTools.parseToolCalls(from: msg)
            if calls.isEmpty {
                finalContent = (msg["content"] as? String) ?? ""
                break
            }
            for call in calls {
                let args = AISourceTools.argsPreview(call)
                var trace = AIToolTrace(round: round, name: call.name, title: AISourceTools.title(call.name),
                                        args: args, summary: "运行中…", done: false)
                traces.append(trace)
                onTrace(traces)
                let result = await AISourceToolRunner.run(call, source: source)
                if let idx = traces.firstIndex(where: { $0.id == trace.id }) {
                    trace.summary = AISourceTools.traceSummary(name: call.name, result: result)
                    trace.done = true
                    traces[idx] = trace
                }
                onTrace(traces)
                messages.append(["role": "tool", "tool_call_id": call.id, "content": AISourceTools.digest(result)])
            }
            // ⭐ 被 maxCallsPerRound 截掉的调用也补一条 tool 回复（assistant.tool_calls 里每个 id 都要有回复）⭐
            let handled = Set(calls.map { $0.id })
            for id in AISourceTools.allToolCallIDs(from: msg) where !handled.contains(id) {
                messages.append(["role": "tool", "tool_call_id": id, "content": AISourceTools.skippedResult])
            }
        }

        // ⭐ build 1053：轮数用尽**不再失败重试** ⇒ 自动进「收尾轮」
        //   ① 这一轮**不给 tools**（模型只能回正文）② 追加一句收尾提示
        //   ⇒ 模型依据已经查到的结果直接给最终结论（用户拿到结果，不用再点一次「开始分析」）⭐⭐⭐
        if finalContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            messages.append(["role": "user", "content": AISourceTools.concludePrompt])
            let tailMsg = try await AIClient.chatMessage(messages: messages, tools: nil, timeout: 180)
            finalContent = (tailMsg["content"] as? String) ?? ""
        }

        let content = finalContent.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty {
            // 只有「收尾轮也没回正文」才报错（极少见；提示让用户重试并说明已到上限）
            throw ServiceError.engineFailed("AI 调了 " + String(roundsUsed) + " 轮工具（上限 " + String(AISourceTools.maxRounds) + " 轮）并且收尾轮也没给出结论，可以再点一次「开始分析」")
        }
        return finalContent
    }

    /// 把 assistant message（content / tool_calls）整理成能原样回传的字典
    static func messageForHistory(_ msg: [String: Any]) -> [String: Any] {
        var out: [String: Any] = ["role": "assistant"]
        if let c = msg["content"] as? String { out["content"] = c }
        if let calls = msg["tool_calls"] as? [[String: Any]] {
            out["tool_calls"] = calls.map { c -> [String: Any] in
                var d: [String: Any] = ["id": (c["id"] as? String) ?? "",
                                        "type": (c["type"] as? String) ?? "function"]
                if let fn = c["function"] as? [String: Any] {
                    d["function"] = ["name": (fn["name"] as? String) ?? "",
                                     "arguments": (fn["arguments"] as? String) ?? "{}"]
                }
                return d
            }
        }
        return out
    }
}
