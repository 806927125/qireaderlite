import Foundation

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) { if c { pass += 1; print("  ✓", m) } else { fail += 1; print("  ✗", m) } }

// ① DiagLogger（Leaflow Logger 移植）
ok(DiagLogger.Level.debug.emoji == "🔍" && DiagLogger.Level.info.emoji == "ℹ️"
   && DiagLogger.Level.warning.emoji == "⚠️" && DiagLogger.Level.error.emoji == "❌",
   "① 四级 emoji 与 Leaflow 一致（🔍/ℹ️/⚠️/❌）")
ok(DiagLogger.Level.debug < DiagLogger.Level.error, "① 级别可比较（debug < error）")
ok(DiagLogger.Module.search.rawValue == "搜索" && DiagLogger.Module.general.rawValue == "通用", "① 模块名（中文，同 Leaflow）")

DiagLogger.setCaptureEnabled(true)
DiagLogger.debug("d1", module: .search)
DiagLogger.info("i1", module: .network)
DiagLogger.warning("w1", module: .sourceParser)
DiagLogger.error("e1", module: .js)
let snap = DiagLogger.captureSnapshot()
ok(snap.enabled && snap.count == 4, "① 捕获开启 + 4 条")
let cap = DiagLogger.consumeCapturedLogs()
ok(cap.count == 4, "① consume 拿到 4 条")
ok(cap.first?.message == "d1" && cap.first?.level == .debug && cap.first?.module == .search, "① 第 1 条：debug/搜索/d1")
ok(cap.last?.level == .error && cap.last?.module == .js, "① 最后一条：error/JS执行")
ok(DiagLogger.captureSnapshot().count == 0, "① consume 后清空")
DiagLogger.setCaptureEnabled(false)
DiagLogger.error("off", module: .general)
ok(DiagLogger.captureSnapshot().count == 0, "① 关掉捕获 ⇒ 不再记录")
ok(DiagLogger.captureSnapshot().extraParts().contains("logCaptureEnabled=0"), "① snapshot.extraParts")
// ⭐ build 1072：不设上限（用户「要全部内容，不要上限 300 条」）⇒ 305 条全保留 + 超 256K 字符也不丢
DiagLogger.setCaptureEnabled(true)
for i in 0..<305 { DiagLogger.warning("w\(i)") }
let capped = DiagLogger.consumeCapturedLogs()
ok(capped.count == 305 && capped.first?.message == "w0" && capped.last?.message == "w304", "① 不设 300 条上限（305 条全保留、不丢最旧）")
let big = String(repeating: "x", count: 1000)
for i in 0..<400 { DiagLogger.warning("big\(i)-\(big)") }
let bigCap = DiagLogger.consumeCapturedLogs()
ok(bigCap.count == 400 && bigCap.first?.message.hasPrefix("big0-") == true, "① 不设 256K 字符上限（400×1000 字全保留）")
DiagLogger.setCaptureEnabled(false)

// ② DebugCapture（Leaflow DebugCapture 移植）
let dc = DebugCapture.shared
ok(!dc.isEnabled, "② 默认不开捕获")
dc.storeResponse("ignored")
ok(dc.consumeLastRawResponse() == nil, "② 没开 ⇒ 不存响应")
var hookValues: [Bool] = []
DebugCapture.onRecordingChanged = { v in hookValues.append(v) }
dc.setEnabled(true)
ok(dc.isEnabled && hookValues == [true], "② setEnabled(true) + 钩子收到 true")
dc.storeResponse("<html>body</html>")
ok(dc.consumeLastRawResponse() == "<html>body</html>", "② 存/取原始响应")
ok(dc.consumeLastRawResponse() == nil, "② 取完即清")
dc.storeRawContent("content")
ok(dc.consumeLastRawContent() == "content", "② 存/取未渲染正文")
for i in 0..<205 { dc.appendJsLog("log\(i)") }
let js = dc.consumeJsConsoleLogs()
ok(js.count == 205 && js.first == "log0", "② JS 控制台不设上限（205 条全保留）")
ok(dc.consumeJsConsoleLogs().isEmpty, "② consume 后清空")
dc.recordDiagnostic(ParseDiagnostic(step: .httpRequest, rule: nil, result: .success(count: 10), duration: 0.01))
dc.recordDiagnostic(ParseDiagnostic(step: .ruleExecution, rule: "x", result: .empty, duration: 0.02))
let diags = dc.consumeDiagnostics()
ok(diags.count == 2 && diags.first?.step == .httpRequest, "② 解析诊断记录")
for i in 0..<305 { dc.recordDiagnostic(ParseDiagnostic(step: .ruleExecution, rule: "r\(i)", result: .empty, duration: 0.001)) }
ok(dc.consumeDiagnostics().count == 305, "② 解析诊断不设 300 条上限（305 条全保留）")
ok(dc.snapshot().enabled, "② snapshot.enabled")
dc.setEnabled(false)
ok(!dc.isEnabled && hookValues == [true, false], "② setEnabled(false) + 钩子收到 false")
ok(dc.consumeJsConsoleLogs().isEmpty, "② 关闭时清空")

// ③ 事件/阶段常量（Leaflow 协议）
ok(DebugStageSource.list.rawValue == 10 && DebugStageSource.info.rawValue == 20
   && DebugStageSource.toc.rawValue == 30 && DebugStageSource.content.rawValue == 40, "③ 阶段 state：10/20/30/40")
ok(DebugStageSource.allCases.map { $0.title } == ["列表源码", "详情源码", "目录源码", "正文源码"], "③ 阶段标题")
let e = DebugLogEntry(id: 1, state: 1, elapsedMs: 61230, showTime: true, msg: "⇒ x")
ok(e.formattedTime == "[01:01.23]", "③ [mm:ss.cc] 相对时间")
ok(e.displayLine == "[01:01.23] ⇒ x", "③ displayLine 带时间")
let e2 = DebugLogEntry(id: 2, state: 1, elapsedMs: 100, showTime: false, msg: "raw")
ok(e2.displayLine == "raw", "③ showTime=false 不带时间")

print("\n\(fail == 0 ? "✅" : "❌") 通过 \(pass) / 失败 \(fail)\n")
exit(fail == 0 ? 0 : 1)
