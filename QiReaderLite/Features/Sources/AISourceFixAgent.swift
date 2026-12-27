import Foundation

// ⭐⭐⭐ AI 修源 · 带工具的修源循环（build 1051）⭐⭐⭐
//
// 一轮一轮问模型：
//   · 模型回 tool_calls（要调工具）⇒ 真的去跑（AISourceToolRunner）⇒ 结果按 role=tool 塞回去再问
//   · 模型回正文 ⇒ 就当最终结论（照旧 AISourceFix.parsePlan 解析）
// 最多 AISourceTools.maxRounds 轮；每轮最多 maxCallsPerRound 个调用。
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

        for round in 1...AISourceTools.maxRounds {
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
        }

        let content = finalContent.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty {
            throw ServiceError.engineFailed("AI 调了 " + String(AISourceTools.maxRounds) + " 轮工具还没给最终结论，可以再点一次「开始分析」")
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
