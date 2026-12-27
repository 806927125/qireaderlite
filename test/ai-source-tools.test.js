#!/usr/bin/env node
/**
 * 门禁：AI 修源工具调用（build 1051）
 *
 *   ① Core/AISourceTools（工具清单 / tools JSON / 解析 tool_calls / 压文本）
 *   ② AIClient：带 tools 的请求体 / 解整条 message / chatMessage
 *   ③ AISourceToolRunner：8 个工具真接引擎与本地能力
 *   ④ AISourceFixAgent：多轮工具循环
 *   ⑤ AIFixSheet：接上循环 + 轨迹 + 开关（旧的无工具路径保留）
 *   ⑥ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① Core/AISourceTools ──');
const core = read('QiReaderLite/Core/AISourceTools.swift');
ok(core.includes('enum AISourceTools'), 'AISourceTools 在 Core');
ok(core.includes('static let maxRounds = 30') && core.includes('static let maxCallsPerRound = 12') && core.includes('static let digestLimit = 6000'), '常量：30 轮 / 12 个调用 / 6000 字');
ok((core.match(/AIToolSpec\(name: "/g) || []).length === 8, '8 个工具规格');
ok(core.includes('static func openAITools() -> [[String: Any]]'), 'openAITools()');
ok(core.includes('"type": "function"') && core.includes('"parameters": params'), 'OpenAI tools JSON 形状');
ok(core.includes('if p.required { required.append(p.name) }'), 'required 按规格填');
ok(core.includes('static let promptAddon: String'), 'promptAddon（提示词追加）');
ok(core.includes('static func parseToolCalls(from message: [String: Any]) -> [AIToolCall]'), 'parseToolCalls');
ok(core.includes('return Array(out.prefix(maxCallsPerRound))'), '每轮最多 maxCallsPerRound 个调用');
ok(core.includes('static func argsPreview(') && core.includes('static func digest(') && core.includes('static func traceSummary('), 'argsPreview / digest / traceSummary');

console.log('── ② AIClient 带 tools ──');
const ai = read('QiReaderLite/Core/AIClient.swift');
ok(ai.includes('static func requestBodyAny(model: String, messages: [[String: Any]],') && ai.includes('obj["tools"] = tools') && ai.includes('obj["tool_choice"] = "auto"'), 'requestBodyAny：tools + tool_choice auto');
ok(ai.includes('static func makeRequestAny('), 'makeRequestAny');
ok(ai.includes('static func decodeMessage(data: Data, status: Int) -> Result<[String: Any], AIError>') && ai.includes('let hasCalls = (message["tool_calls"] as? [[String: Any]])?.isEmpty == false') && ai.includes('if content.isEmpty && !hasCalls { return .failure(.empty) }'), 'decodeMessage：tool_calls 也算成功、全空才算空');
ok(ai.includes('static func chatMessage(messages: [[String: Any]], tools: [[String: Any]]? = nil,') && ai.includes('guard AIConfig.isEnabled else { throw AIError.disabled }') && ai.includes('guard !TeenMode.isEnabled else { throw AIError.teenBlocked }') && ai.includes('guard !key.isEmpty else { throw AIError.noKey }'), 'chatMessage：与 ask 同一套守卫（关着 / 青少年 / 没 key）');

console.log('── ③ AISourceToolRunner ──');
const runner = read('QiReaderLite/Features/Sources/AISourceToolRunner.swift');
ok(runner.includes('@MainActor') && runner.includes('enum AISourceToolRunner') && runner.includes('static func run(_ call: AIToolCall, source: BookSource) async -> String'), '执行器入口');
ok(['rule_debug', 'fetch_page', 'js_eval', 'regex_preview', 'rule_compare', 'source_state', 'ad_clean_preview', 'list_templates'].every((n) => runner.includes('case "' + n + '":')), '8 个工具都有分支');
ok(runner.includes('invoke("ruleDebug"') && runner.includes('invoke("ruleFetch"') && runner.includes('invoke("jsEval"') && runner.includes('invoke("ruleCompare"'), '4 个走引擎 op（ruleDebug/ruleFetch/jsEval/ruleCompare）');
ok(runner.includes('LegadoEngineBackend.shared.invokeAsync(op, payload, source: source)'), '真调引擎 invokeAsync');
ok(runner.includes('RegexTool.preview(sample: sample, pattern: pattern'), '正则预览走 RegexTool.preview');
ok(runner.includes('SourceHealthStore.shared.records[source.bookSourceUrl]') && runner.includes('SourceFixHistory.promptText(for: source.bookSourceUrl)'), '体检档案 = 健康记录 + 修改记录');
ok(runner.includes('AdPatternStore.patterns(for: source.bookSourceUrl)') && runner.includes('AdPatternLearner.strip(sample, patterns: pats)'), '广告清理预览用已学广告行');
ok(runner.includes('SourceTemplates.bundled'), '模板库吃内置模板');
ok(runner.includes('if let e = call.parseError { return "工具参数解析失败：" + e }') && runner.includes('if (dict["ok"] as? Bool) == false {'), '参数错 / op 报错都回人话');

console.log('── ④ AISourceFixAgent ──');
const agent = read('QiReaderLite/Features/Sources/AISourceFixAgent.swift');
ok(agent.includes('struct AIToolTrace: Identifiable, Hashable') && agent.includes('enum AISourceFixAgent'), '轨迹模型 + 循环');
ok(agent.includes('AISourceTools.promptAddon'), 'system 里追工具说明');
ok(agent.includes('let tools = AISourceTools.openAITools()'), '带 tools 请求');
ok(agent.includes('for round in 1...AISourceTools.maxRounds {') && agent.includes('AIClient.chatMessage(messages: messages, tools: tools, timeout: 180)'), '最多 30 轮，每轮 chatMessage');
ok(agent.includes('let calls = AISourceTools.parseToolCalls(from: msg)') && agent.includes('messages.append(["role": "tool", "tool_call_id": call.id, "content": AISourceTools.digest(result)])'), '回 role=tool 带 tool_call_id + 截断文本');
ok(agent.includes('AISourceToolRunner.run(call, source: source)'), '真跑工具');
ok((agent.match(/onTrace\(traces\)/g) || []).length >= 2, '调用前后都回调轨迹（实时刷）');
ok(agent.includes('messageForHistory(msg)') && agent.includes('static func messageForHistory'), 'assistant message 整理回传（tool_calls 保留）');
ok(agent.includes('AI 调了') && agent.includes('throw ServiceError.engineFailed'), '轮数用完没结论 ⇒ 报错说人话');

console.log('── ④b build 1053：工具可多轮（30 轮），到顶自动收尾不再失败重试 ──');
ok(core.includes('static let maxRounds = 30') && core.includes('static let maxCallsPerRound = 12'),
   '★ 轮数上限 30 / 每轮 12（不再是 5 轮就停）');
ok(core.includes('最多 30 轮工具调用') && !core.includes('最多 5 轮'), '★ 提示词写 30 轮，旧的「最多 5 轮」不再出现');
ok(core.includes('static let concludePrompt') && core.includes('static let skippedResult'),
   '核心常量：收尾提示 + 截断占位回复');
ok(core.includes('static func allToolCallIDs(from message: [String: Any]) -> [String]'),
   'allToolCallIDs（把被截掉的调用 id 也取出来）');
ok(agent.includes('var roundsUsed = 0') && agent.includes('roundsUsed = round'), '记录实际用了几轮');
ok(agent.includes('let handled = Set(calls.map { $0.id })')
   && agent.includes('for id in AISourceTools.allToolCallIDs(from: msg) where !handled.contains(id) {')
   && agent.includes('messages.append(["role": "tool", "tool_call_id": id, "content": AISourceTools.skippedResult])'),
   '★ 被 maxCallsPerRound 截掉的调用也补一条 tool 回复（协议完整，否则 400）');
ok(agent.includes('messages.append(["role": "user", "content": AISourceTools.concludePrompt])'),
   '★ 轮数用尽追加收尾提示');
ok(agent.includes('let tailMsg = try await AIClient.chatMessage(messages: messages, tools: nil, timeout: 180)'),
   '★ 收尾轮不再给 tools（模型只能给最终结论）');
ok(agent.indexOf('AISourceTools.concludePrompt') > 0
   && agent.indexOf('AISourceTools.concludePrompt') < agent.indexOf('throw ServiceError.engineFailed'),
   '★ 先自动收尾，实在没结论才报错（顺序钉住）');
ok(agent.includes('String(roundsUsed)') && !agent.includes('轮工具还没给最终结论'),
   '报错文案带实际轮数；旧的「5 轮没结论就报错」已移除');
ok((read('QiReaderLite/Features/Sources/AIFixSheet.swift').match(/AISourceTools\.maxRounds/g) || []).length >= 3, '面板 3 处文案都引用 maxRounds（最多 30 轮，随常量走）');
ok(!read('QiReaderLite/Features/Sources/AIFixSheet.swift').includes('最多等 180 秒'), '面板不再写「最多等 180 秒」（多轮工具总时长不封顶 180s）');

console.log('── ⑤ AIFixSheet 接线 ──');
const sheet = read('QiReaderLite/Features/Sources/AIFixSheet.swift');
ok(sheet.includes('@AppStorage("ai.tools.enabled") private var toolsEnabled = true') && sheet.includes('@State private var toolTrace: [AIToolTrace] = []'), '状态：开关（默认开）+ 轨迹');
ok(sheet.includes('Toggle(isOn: $toolsEnabled)') && sheet.includes('允许 AI 调用工具'), '开始前有开关');
ok(sheet.includes('if toolsEnabled {') && sheet.includes('r = try await AISourceFixAgent.run(source: source, input: inputText, history: hist) { traces in') && sheet.includes('toolTrace = traces'), '开了就走带工具的循环');
ok(sheet.includes('AIClient.ask(messages: AIClient.fixMessages(log: input), timeout: 180)') && sheet.includes('timeout: 180'), '关了仍走旧的无工具路径（长超时）');
ok(sheet.includes('private var toolTraceView: some View') && sheet.includes('if !toolTrace.isEmpty {') && sheet.includes('AI 调用了工具'), '轨迹视图展示');
ok(sheet.includes('正在分析（可调用工具自查'), '加载文案提示可调工具');

console.log('── ⑥ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
ok(lcg.includes('QiReaderLite/Core/AISourceTools.swift'), 'Linux 编译门禁含 AISourceTools.swift');
const rst = read('test/run-swift-tests.sh');
ok(rst.includes('test/ai-source-tools-test.swift') && rst.includes('Core/AISourceTools.swift'), 'swift 门禁注册 ai-source-tools-test');
const rag = read('test/run-all-gates.sh');
ok(rag.includes('ai-source-tools:test/ai-source-tools.test.js'), '全量门禁 node 列表登记 ai-source-tools');
ok(rag.includes('mutation-ai-source-tools.sh'), '全量门禁变异循环登记 mutation-ai-source-tools.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
