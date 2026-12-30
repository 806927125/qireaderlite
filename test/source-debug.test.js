#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：搬 Leaflow 的调试页（全换）**（build 1065 · 2026-12-30）⭐⭐⭐⭐⭐
 *
 * 用户：「把你自己的这套去掉，检测全操它的」＋确认「全换，但是 ai 修源那个要保留的」
 *
 * 做法：
 *   · 删掉我自己的「测书源」页（SourceTestView / SourceTestRunner 的 UI 部分）和 1064 的自定义诊断
 *     （DiagSheets / DiagLog / diag-console 门禁）
 *   · 检测/调试 = Leaflow 原版实现（移植）：
 *       DiagLogger（Leaflow Logger.swift）/ DebugCapture（DebugCapture.swift）
 *       SourceDebugTypes + SourceDebugModel（SourceDebugViewModel）/ SourceDebugView（调试页 UI）
 *       SourceDebugRunner（用我们的 Swift 引擎复刻 Leaflow 的 `source.debug` 事件协议）
 *   · AI 修源保留：AIFixSheet 的输入构建搬到 AIFixInput.swift；入口挂到 SourceDebugView 工具栏
 *
 * 跑法：node test/source-debug.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const logger = read('QiReaderLite/Core/DiagLogger.swift');
const capture = read('QiReaderLite/Core/DebugCapture.swift');
const lock = read('QiReaderLite/Core/LeaflowLockedState.swift');
const types = read('QiReaderLite/Core/SourceDebugTypes.swift');
const model = read('QiReaderLite/Core/SourceDebugModel.swift');
const runner = read('QiReaderLite/Core/SourceDebugRunner.swift');
const pageCap = read('QiReaderLite/Core/SourcePageCapture.swift');
const view = read('QiReaderLite/Features/Sources/SourceDebugView.swift');
const aiInput = read('QiReaderLite/Features/Sources/AIFixInput.swift');
const fixSheet = read('QiReaderLite/Features/Sources/AIFixSheet.swift');
const sourcesView = read('QiReaderLite/Features/Sources/SourcesView.swift');
const editor = read('QiReaderLite/Features/Sources/SourceEditorView.swift');
const runtime = read('QiReaderLite/Core/ChaiyueRuntime.swift');

console.log('\n── ① Leaflow 原版文件都移植进来了 ──');
{
  ok(/移植自 Leaflow/.test(logger) && /enum DiagLogger/.test(logger), '① ⭐⭐⭐ DiagLogger（Leaflow Logger.swift 移植）');
  ok(/case debug = 0/.test(logger) && /case info = 1/.test(logger) && /case warning = 2/.test(logger) && /case error = 3/.test(logger),
     '① ⭐⭐ 四级：debug/info/warning/error（同 Leaflow Logger.Level）');
  ok(/"🔍"/.test(logger) && /"ℹ️"/.test(logger) && /"⚠️"/.test(logger) && /"❌"/.test(logger), '① ⭐ 级别 emoji 一致');
  ok(/func setCaptureEnabled/.test(logger) && /func consumeCapturedLogs/.test(logger) && !/maxCapturedLogEntries/.test(logger) && !/maxCapturedLogChars/.test(logger),
     '① ⭐⭐ 日志捕获：setCaptureEnabled / consumeCapturedLogs / 不设上限（build 1072 用户「要全部内容，不要上限 300 条」）');
  ok(/移植自 Leaflow/.test(capture) && /final class DebugCapture/.test(capture) && /func storeResponse/.test(capture)
     && /func appendJsLog/.test(capture) && /func recordDiagnostic/.test(capture) && /func consumeJsConsoleLogs/.test(capture),
     '① ⭐⭐⭐ DebugCapture（原始响应 / JS console / 解析诊断）');
  ok(!/maxJsConsoleLogs/.test(capture) && !/maxDiagnostics/.test(capture), '① ⭐⭐ JS 控制台 / 解析诊断不设上限（200 / 300 去掉 · build 1072）');
  ok(/final class LockedState/.test(lock) && /NSLock/.test(lock), '① ⭐⭐ LockedState（Leaflow 同款；换 NSLock 以便沙盒能编）');
  ok(/enum DebugStageSource/.test(types) && /case list = 10/.test(types) && /case info = 20/.test(types)
     && /case toc = 30/.test(types) && /case content = 40/.test(types), '① ⭐⭐⭐ DebugStageSource：10/20/30/40（同 Leaflow）');
  ok(/"列表源码"/.test(types) && /"详情源码"/.test(types) && /"目录源码"/.test(types) && /"正文源码"/.test(types), '① ⭐⭐ 阶段标题同 Leaflow');
  ok(/struct DebugLogEntry/.test(types) && /"\[%02d:%02d.%02d\]"/.test(types), '① ⭐⭐ DebugLogEntry 相对时间 [mm:ss.cc]');
  ok(/struct DebugSourceEvent/.test(types) && /struct DebugRunSummary/.test(types), '① ⭐ 事件 / 结果类型（同 Leaflow 协议）');
  ok(/移植自 Leaflow/.test(model) && /final class SourceDebugViewModel/.test(model) && /@Observable/.test(model),
     '① ⭐⭐⭐ SourceDebugViewModel（Leaflow 同款：输入/日志/阶段源码/发现分类）');
  ok(/SourceDebugRunner\.run\(source: capturedSource, key: effectiveKey, onEvent: onEvent\)/.test(model),
     '① ⭐⭐ ViewModel 调我们的 SourceDebugRunner（替换 Leaflow 的 JVM debugSource）');
  ok(/移植自 Leaflow/.test(view) && /struct SourceDebugView: View/.test(view), '① ⭐⭐⭐ SourceDebugView（Leaflow 调试页 UI 移植）');
}

console.log('\n── ② 调试引擎事件协议（Leaflow source.debug 同款）──');
{
  ok(/enum SourceDebugRunner/.test(runner) && /static func run\(source: BookSource,/.test(runner), '② ⭐⭐⭐ SourceDebugRunner.run(source:key:onEvent:)');
  ok(/state: -1/.test(runner) && /state: 1000/.test(runner), '② ⭐⭐ 成功 1000 / 失败 -1（同 Leaflow 事件 state）');
  ok(/state: stage\.rawValue/.test(runner), '② ⭐⭐ 阶段源码事件 state = 10/20/30/40');
  ok(/hasPrefix\("\+\+"\)/.test(runner) && /hasPrefix\("--"\)/.test(runner) && /range\(of: "::"\)/.test(runner)
     && /hasPrefix\("http:\/\/"\)/.test(runner), '② ⭐⭐⭐ 输入语法同 Leaflow：关键字 / URL / 标题::发现URL / ++目录 / --正文');
  ok(/svc\.searchWithDiag\(source: source, keyword: kw, page: 1\)/.test(runner) && /svc\.bookInfo\(source: source, bookUrl:/.test(runner)
     && /svc\.toc\(source: source, tocUrl:/.test(runner) && /svc\.content\(source: source, chapter:/.test(runner),
     '② ⭐⭐⭐ 真跑链路：搜索 → 详情 → 目录 → 正文（我们自己的 Swift 引擎）');
  ok(/emitStage\(\.list/.test(runner) && /emitStage\(\.info/.test(runner) && /emitStage\(\.toc\)/.test(runner) && /emitStage\(\.content\)/.test(runner),
     '② ⭐⭐ 四阶段源码 event 都发');
  ok(/enum SourcePageCapture/.test(pageCap) && /static let kinds = \["search", "discover", "detail", "toc", "content"\]/.test(pageCap),
     '② ⭐⭐ SourcePageCapture（五阶段原始响应，独立文件）');

  const m1 = runner.replace('state: 1000', 'state: 999');
  ok(!/state: 1000/.test(m1), '② 变异：成功 state 改掉 ⇒ 上面那条会红');
  const m2 = runner.replace('state: stage.rawValue', 'state: 1');
  ok(!/state: stage\.rawValue/.test(m2), '② 变异：阶段源码不进 stageSources ⇒ 上面那条会红');
}

console.log('\n── ③ 调试页 UI（Leaflow 原版结构）──');
{
  ok(/TextField\("关键字 \/ 详情URL \/ 标题::发现URL \/ \+\+目录 \/ --正文", text: \$viewModel\.inputKey\)/.test(view),
     '③ ⭐⭐⭐ 输入框占位文案同 Leaflow（关键字 / 详情URL / 标题::发现URL / ++目录 / --正文）');
  ok(/chipButton\("默认: /.test(view) && /chipButton\("发现分类"/.test(view) && /chipButton\("\+\+目录"/.test(view)
     && /chipButton\("--正文"/.test(view) && /chipButton\("登录"/.test(view), '③ ⭐⭐ 快捷 chips：默认 / 发现分类 / ++目录 / --正文 / 登录');
  ok(/ForEach\(DebugStageSource\.allCases\)/.test(view) && /activeStageSheet = stage/.test(view) && /\.disabled\(raw == nil\)/.test(view),
     '③ ⭐⭐⭐ 阶段源码 pills（列表/详情/目录/正文）⇒ 点开看源码，没采到置灰');
  ok(/struct SourceRawTextViewerSheet/.test(view) && /struct ReadOnlyMonospacedTextView/.test(view)
     && /UIFont\.monospacedSystemFont\(ofSize: 12/.test(view), '③ ⭐⭐ 只读等宽源码查看器（Leaflow 同款，100KB+ 不卡）');
  ok(/ContentUnavailableView\(\s*"准备调试"/.test(view), '③ ⭐ 空状态「准备调试」（同 Leaflow）');
  ok(/formattedTime|displayLine|isHeading \? \.semibold/.test(view) && /entry\.state == -1/.test(view) && /entry\.state == 1000/.test(view),
     '③ ⭐⭐ 日志着色：-1 红 / 1000 绿 / ⇒︾︽ 强调色（同 Leaflow color(for:)）');
  ok(/func cancelDebug/.test(model) && /SourceDebugRunner|debugTask\?\.cancel\(\)/.test(model) && /载入|exploreKinds/.test(model)
     && /formattedLogsForCopy/.test(model), '③ ⭐⭐ ViewModel：取消 / 复制 / 发现分类');
  ok(/exploreKinds\(source: capturedSource, force: force\)/.test(model), '③ ⭐ 发现分类走我们自己的 SourceService.exploreKinds');
  ok(/SourceLoginSheet\(source: current\)/.test(view), '③ ⭐ 登录 chip ⇒ 我们的 SourceLoginSheet');
  ok(/UIPasteboard\.general\.string = viewModel\.formattedLogsForCopy\(\)/.test(view) && /viewModel\.clearLogs\(\)/.test(view),
     '③ ⭐⭐ 工具栏：复制日志 / 清空日志（同 Leaflow）');

  const m1 = view.replace('ForEach(DebugStageSource.allCases)', '');
  ok(!/ForEach\(DebugStageSource\.allCases\)/.test(m1), '③ 变异：摘掉阶段源码 pills ⇒ 上面那条会红');
}

console.log('\n── ④ 我自己的那套已删掉 + 入口改好 + AI 修源保留 ──');
{
  ok(!fs.existsSync(path.join(ROOT, 'QiReaderLite/Features/Sources/SourceTestView.swift')), '④ ⭐⭐⭐ 删掉 SourceTestView（测书源页）');
  ok(!fs.existsSync(path.join(ROOT, 'QiReaderLite/Features/Sources/DiagSheets.swift')), '④ ⭐⭐ 删掉 DiagSheets（1064 自定义诊断）');
  ok(!fs.existsSync(path.join(ROOT, 'QiReaderLite/Core/DiagLog.swift')), '④ ⭐⭐ 删掉 DiagLog（1064 自定义日志解析）');
  ok(!fs.existsSync(path.join(ROOT, 'test/source-test.test.js')) && !fs.existsSync(path.join(ROOT, 'test/diag-console.test.js')),
     '④ ⭐⭐ 删掉旧门禁（source-test / diag-console）');
  ok(/SourceFullTestView\(source: src\)\.environmentObject\(store\)/.test(sourcesView) && /Label\("测书源…", systemImage: "testtube\.2"\)/.test(sourcesView),
     '④ ⭐⭐⭐ 书源长按菜单：「测书源…」⇒ SourceFullTestView（Leaflow 测试模块 · build 1071）');
  ok(/SourceDebugView\(source: src\)\.environmentObject\(store\)/.test(editor) && /Label\("调试规则", systemImage: "ladybug"\)/.test(editor),
     '④ ⭐⭐ 调试页挪到编辑器「调试规则」⇒ SourceDebugView');
  ok(!/SourceTestView/.test(sourcesView) && !/SourceTestView\(/.test(editor), '④ ⭐ 入口里不再有 SourceTestView');

  // AI 修源保留
  ok(/enum AIFixInput/.test(aiInput) && /static func aiFixInput\(source: BookSource, report: SourceTestReport\?, scope: AIFixScope\?, logs: \[String\]\) -> String/.test(aiInput),
     '④ ⭐⭐⭐ AI 修源输入搬到 AIFixInput.swift（aiFixInput 保留）');
  ok(/AIFixInput\.aiFixInput\(source: source, report: report, scope: scope, logs: logs\)/.test(fixSheet), '④ ⭐⭐ AIFixSheet 调 AIFixInput.aiFixInput');
  ok(/Label\("AI 修源", systemImage: "wand\.and\.stars"\)/.test(view) && /AIFixSheet\(source: current, report: nil, logs: viewModel\.logs\.map/.test(view)
     && /\.sheet\(isPresented: \$aiFix\)/.test(view) && /\.environmentObject\(store\)/.test(view),
     '④ ⭐⭐⭐ 调试页工具栏保留「AI 修源」⇒ AIFixSheet（带本源这一轮日志）');
  ok(/@EnvironmentObject private var store: SourceStore/.test(view) && /private var current: BookSource/.test(view),
     '④ ⭐⭐ 调试页认 store 的实时书源（写回后跟着变）');
  ok(/DebugCapture\.shared\.appendJsLog\(message\)/.test(runtime), '④ ⭐⭐ JS console 输出接到 DebugCapture.appendJsLog');
  ok(!/JSConsoleLog|DiagLogParser|SourcePageCapture\.store\(kind: kind/.test(runtime), '④ ⭐ 旧的自定义 JS 缓冲不再接线');

  const m1 = view.replace('AIFixSheet(source: current, report: nil, logs: viewModel.logs.map', 'X(');
  ok(!/AIFixSheet\(source: current, report: nil, logs: viewModel\.logs\.map/.test(m1), '④ 变异：摘掉 AI 修源 sheet ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
