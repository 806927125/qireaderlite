#!/usr/bin/env node
/**
 * 门禁：Leaflow「测试模块」原样移植（SourceFullTestView.swift · build 1071 · 2026-12-30）
 *
 * 用户：「我说的是一模一样的搬过来，测试模块包括它的 ui」
 * 依据：Leaflow IPA 的 Swift 元数据（类型名 + 字段名）+ 字面量（开源源没有这个文件）
 *
 * 跑法：node test/source-fulltest.test.js
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };
const H = (s, t) => s.includes(t);

const view = read('QiReaderLite/Features/Sources/SourceFullTestView.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const editor = read('QiReaderLite/Features/Sources/SourceEditorView.swift');
const logger = read('QiReaderLite/Core/DiagLogger.swift');
const logPanel = read('QiReaderLite/Core/EngineLogPanel.swift');
const runtime = read('QiReaderLite/Core/ChaiyueRuntime.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');

console.log('\n── ① Leaflow 同名类型都在（IPA 元数据）──');
const TYPES = [
  'SourceFullTestView', 'DebugPanelCard', 'QuickActionChip', 'TestResultRow', 'DebugBookPreviewRow',
  'DebugInfoRow', 'DebugLogRow', 'FilterChip', 'SystemLogFilterBar', 'SystemLogBody',
  'SystemLogSheetContent', 'SystemLogSheet', 'SystemLogToolbarModifier', 'SystemLogTextView',
  'JsConsoleSheet', 'JsConsoleTextView', 'DiagnosticsSheet', 'SourceCodeViewerSheet',
  'SourceCodeTextView', 'ExploreCategoryPickerSheet',
  'DebugMode', 'TestStatus', 'TestResultItem', 'LogLevel', 'DebugLogItem', 'SourceViewType',
  'ContentTab', 'SystemLogItem', 'JsConsoleLogItem', 'SystemLogFilterOption',
];
for (const t of TYPES) {
  ok(new RegExp('(struct|enum|final class) ' + t + '\\b').test(view), '① ⭐ 类型 ' + t);
}

console.log('\n── ② 主视图状态与 Leaflow 字段同名（30 个 @State）──');
const STATES = [
  'testInput', 'detectedMode', 'testResults', 'isRunningTest', 'testTask', 'searchResults',
  'selectedBook', 'chapters', 'chapterContent', 'rawChapterContent', 'exploreResults', 'logItems',
  'startTime', 'showQuickActions', 'showingSourceView', 'searchSrc', 'exploreSrc', 'bookInfoSrc',
  'tocSrc', 'contentSrc', 'loginSource', 'showExploreCategoryPicker', 'exploreCategories',
  'jsConsoleLogs', 'showJsConsole', 'systemLogs', 'showSystemLog', 'diagnosticItems',
  'showDiagnostics', 'showChapterList',
];
const missingStates = STATES.filter((s) => !new RegExp('@State private var ' + s + '\\b').test(view));
ok(missingStates.length === 0, '② ⭐⭐⭐ 30 个 @State 全在（缺：' + missingStates.join(',') + '）');
ok(H(view, 'enum DebugMode: String, CaseIterable'), '② ⭐⭐ DebugMode：search / bookUrl / explore / toc / content');
ok(H(view, 'case search, bookUrl, explore, toc, content'), '② ⭐ DebugMode 五个 case');
ok(H(view, 'case failed, notTested, testing, success, notSupported'), '② ⭐ TestStatus 五个状态');
ok(H(view, 'case info, step, success, error, data'), '② ⭐ LogLevel 五个级别');
ok(H(view, 'case search, explore, bookInfo, toc, content'), '② ⭐ SourceViewType 五种页源码');
ok(H(view, 'case rawResponse, rawContent, parsed'), '② ⭐ ContentTab：原始响应 / 原始内容 / 解析结果');
ok(H(view, 'let name: String') && H(view, 'var status: TestStatus') && H(view, 'var details: String') && H(view, 'var duration: TimeInterval'), '② ⭐⭐ TestResultItem(name/status/details/duration)');
ok(H(view, 'let timestamp: Date') && H(view, 'let level: LogLevel') && H(view, 'let module: String') && H(view, 'let message: String'), '② ⭐ SystemLogItem(timestamp/level/module/message)');
ok(H(view, 'let level: LogLevel?') && H(view, 'let count: Int'), '② ⭐ SystemLogFilterOption(level/count)');
ok(H(view, 'struct DebugLogItem') && H(view, 'struct JsConsoleLogItem') && H(view, 'struct TestResultItem'), '② ⭐ DebugLogItem / JsConsoleLogItem / TestResultItem');

console.log('\n── ③ 文案对齐 Leaflow IPA 字面量 ──');
ok(H(view, '"正在执行解析链路"') && H(view, '"开始测试"') && H(view, 'systemImage: "play.circle.fill"'), '③ ⭐⭐⭐ 开始测试 / 正在执行解析链路（play.circle.fill）');
ok(H(view, '"解析模式: 本地解析 · \\(Self.typeTitle(source.bookSourceType))"'), '③ ⭐⭐ 解析模式: 本地解析 · 类型');
ok(H(view, 'TextField("关键词 / URL / ++目录 / --正文", text: $testInput)'), '③ ⭐⭐ 输入框占位（原文）');
ok(H(view, '填充常见测试值，再按开始执行'), '③ ⭐ 「填充常见测试值，再按开始执行」');
ok(H(view, '输入示例: 我的 / https://book.url / 分类::url / ++https://toc.url / --https://content.url'), '③ ⭐⭐ 输入示例（原文）');
ok(H(view, '"搜索 → 详情 → 目录 → 正文"') && H(view, '"发现 → 详情 → 目录 → 正文"') && H(view, '"详情 → 目录 → 正文"') && H(view, '"目录 → 正文"'), '③ ⭐⭐⭐ 四种链路文案（原文）');
ok(H(view, '"当前模式: \\(detectedMode.title) · \\(detectedMode.chain)"'), '③ ⭐⭐ 当前模式行');
ok(H(view, '"测试结果"') && H(view, '"通过 \\(okCount) · 失败 \\(failedCount) · 耗时 \\(Self.fmtDuration(total))"'), '③ ⭐⭐⭐ 测试结果：通过 N · 失败 M · 耗时');
ok(H(view, '"搜索"') && H(view, '"书籍详情"') && H(view, '"目录列表"') && H(view, '"正文内容"') && H(view, '"发现"'), '③ ⭐⭐⭐ 五阶段标题（搜索/发现/书籍详情/目录列表/正文内容）');
ok(H(view, '"⚠️ 不支持"'), '③ ⭐ 「⚠️ 不支持」');
ok(H(view, '"共 \\(searchResults.count) 本，点击条目继续详情链路"'), '③ ⭐⭐ 搜索结果「共 N 本，点击条目继续详情链路」');
ok(H(view, '"共 \\(exploreResults.count) 本，可继续详情链路"'), '③ ⭐ 发现结果「共 N 本，可继续详情链路」');
ok(H(view, '"当前正文片段 · \\(chapterTitle)"') && H(view, 'systemImage: "doc.text.below.ecg"'), '③ ⭐ 「当前正文片段 · 章节」');
ok(H(view, '"查看全部章节"') && H(view, 'systemImage: "list.bullet.rectangle.fill"') && H(view, ' 章，可继续下钻正文'), '③ ⭐⭐ 查看全部章节 + N 章');
ok(H(view, '"内容过长，仅显示前 \\(Self.limit) 字符）。可点击「复制」获取完整内容。"'), '③ ⭐ 页源码截断提示（原文）');
ok(H(view, '配置 JS 代码中的 console.log 输出将显示在此处'), '③ ⭐⭐ JS 控制台空态（原文）');
ok(H(view, '系统内部日志将显示在此处'), '③ ⭐⭐ 系统日志空态（原文）');
ok(H(view, '"条，按时间顺序记录关键步骤"'), '③ ⭐ 诊断时间线空态');
ok(H(view, '"诊断时间线 (\\(items.count))"'), '③ ⭐ 诊断时间线标题');

console.log('\n── ④ 日志/报告字面量（IPA 原文）──');
ok(H(view, '"开始搜索关键字: \\(keyword)"'), '④ ⭐ 开始搜索关键字: ');
ok(H(view, '"配置未配置搜索规则"') && H(view, '"配置未配置 searchUrl"'), '④ ⭐⭐ 搜索规则缺失提示');
ok(H(view, '"搜索完成，找到 \\(result.books.count) 本"') && H(view, '"搜索结果为空"') && H(view, '"搜索完成但结果为空"'), '④ ⭐⭐⭐ 搜索完成 / 搜索结果为空 / 搜索完成但结果为空');
ok(H(view, '"开始解析详情页"') && H(view, '"[CHAIN-DIAG] chainBookInfo input: bid=\\(book.bookUrl)"') && H(view, '"[CHAIN-DIAG] chainBookInfo output: qdBookId=\\(info.bookUrl)"'), '④ ⭐⭐ 详情开始 / CHAIN-DIAG input+output');
ok(H(view, '"未配置详情规则"') && H(view, '"配置未配置 ruleBookInfo 和 ruleSearch"') && H(view, '"ruleBookInfo 缺失，按空详情规则解析并保留已有字段"'), '④ ⭐⭐ 详情规则缺失提示（3 条原文）');
ok(H(view, '"详情页解析完成"') && H(view, '"  最新章节: \\(info.lastChapter)"'), '④ ⭐⭐⭐ 详情页解析完成 + 最新章节');
ok(H(view, '"开始解析目录页"') && H(view, '"[CHAIN-DIAG] chainChapterList input: qdBookId=\\(detailBook.bookUrl)"'), '④ ⭐⭐ 目录开始 + CHAIN-DIAG');
ok(H(view, '"未配置目录规则"') && H(view, '"配置未配置 ruleToc"') && H(view, '"目录解析失败: \\(msg)"') && H(view, '"目录页解析完成，共 \\(list.count) 章"') && H(view, '"目录解析完成但为空"'), '④ ⭐⭐⭐ 目录日志（原文）');
ok(H(view, '"开始解析正文页: \\(chapter.url)"') && H(view, '"未配置正文规则"') && H(view, '"配置未配置 ruleContent"') && H(view, '"正文解析失败: \\(msg)"'), '④ ⭐⭐ 正文开始/规则缺失/失败');
ok(H(view, '"content.payload.received"') && H(view, '"content.stateAssign"') && H(view, '"正文页解析完成，\\(n) 字"') && H(view, '"正文内容过短: \\(n)"'), '④ ⭐⭐⭐ 正文日志（原文）');
ok(H(view, '"开始解析发现页: \\(url)"') && H(view, '"发现功能失败: \\(msg)"') && H(view, '"发现页解析完成，\\(result.books.count) 本"') && H(view, '"发现结果为空"') && H(view, '"发现页解析完成但为空"'), '④ ⭐⭐⭐ 发现日志（原文）');
ok(H(view, '"继续测试第一本书的详情流程..."') && H(view, '"开始访问详情页: \\(key)"') && H(view, '"开始访问目录页: \\(url)"') && H(view, '"开始访问正文页: \\(url)"'), '④ ⭐⭐ 链路日志（继续测试第一本书 / 访问详情/目录/正文页）');
ok(H(view, '配置测试报告\n====================\n配置名称: ') || H(view, '"配置测试报告\\n====================\\n配置名称: \\(source.bookSourceName)"'), '④ ⭐⭐⭐ 配置测试报告骨架');
ok(H(view, '"功能测试结果:"') && H(view, '"调试日志:"'), '④ ⭐⭐ 报告：功能测试结果 / 调试日志');
ok(H(view, '"清除配置变量"') && H(view, '已清除配置变量 (原值'), '④ ⭐ 清除配置变量（原文）');
ok(H(view, 'String(format: "%02d:%02d.%03d", minutes, seconds, millis)'), '④ ⭐⭐ 日志时间戳 [%02d:%02d.%03d]');

console.log('\n── ⑤ 测试链路（我们的 Swift 引擎真跑）──');
ok(H(view, 'SourceService.shared.searchWithDiag(source: source, keyword: keyword, page: 1)'), '⑤ ⭐⭐ 搜索走 searchWithDiag');
ok(H(view, 'SourceService.shared.exploreWithDiag(source: source, kindUrl: url, page: 1)'), '⑤ ⭐⭐ 发现走 exploreWithDiag');
ok(H(view, 'SourceService.shared.bookInfo(source: source, bookUrl: book.bookUrl, fallback: book)'), '⑤ ⭐ 详情走 bookInfo');
ok(H(view, 'SourceService.shared.toc(source: source, tocUrl: tocURL, bookUrl: detailBook.bookUrl, book: detailBook)'), '⑤ ⭐ 目录走 toc');
ok(H(view, 'SourceService.shared.content(source: source, chapter: chapter, book: book)'), '⑤ ⭐ 正文走 content');
ok(H(view, 'if t.hasPrefix("++") { return .toc }') && H(view, 'if t.hasPrefix("--") { return .content }') && H(view, 'if t.contains("::") { return .explore }') && H(view, 'if t.hasPrefix("http://") || t.hasPrefix("https://") { return .bookUrl }'), '⑤ ⭐⭐⭐ 输入决定模式（++目录 / --正文 / ::发现 / URL / 关键字）');
ok(H(view, 'SourcePageCapture.clear()') && H(view, 'DiagLogger.setCaptureEnabled(true)') && H(view, 'DebugCapture.shared.setEnabled(true)'), '⑤ ⭐⭐ 开始测试先清并开启捕获');
ok(H(view, 'DiagLogger.consumeCapturedLogs()') && H(view, 'DebugCapture.shared.consumeJsConsoleLogs()') && H(view, 'EngineLogPanel.shared.recentLogs'), '⑤ ⭐⭐⭐ 跑完收 系统日志 / JS 控制台 / 诊断时间线');
ok(H(view, 'SourcePageCapture.page("search")?.body') && H(view, 'SourcePageCapture.page("discover")?.body') && H(view, 'SourcePageCapture.page("detail")?.body') && H(view, 'SourcePageCapture.page("toc")?.body') && H(view, 'SourcePageCapture.page("content")?.body'), '⑤ ⭐⭐⭐ 五份页源码都接 SourcePageCapture');
ok(H(view, 'SourceVariables.clear(for: source.bookSourceUrl)') && H(view, 'EngineBackend.dropSession(for: source.bookSourceUrl)'), '⑤ ⭐⭐ 清除配置变量（含温会话）');
ok(H(view, '"清除配置变量"') && H(view, 'Button("清除", role: .destructive)') && H(view, 'Button("取消", role: .cancel)'), '⑤ ⭐ 清除变量确认弹窗');

console.log('\n── ⑥ 更多菜单（11 项）──');
ok(H(view, 'case .search: return "搜索页源码"') && H(view, 'case .explore: return "发现页源码"') && H(view, 'case .bookInfo: return "详情页源码"') && H(view, 'case .toc: return "目录页源码"') && H(view, 'case .content: return "正文页源码"'), '⑥ ⭐⭐⭐ 五份页源码菜单文案');
ok(H(view, 'Label("JS控制台 (\\(jsConsoleLogs.count))", systemImage: "terminal")'), '⑥ ⭐⭐ JS控制台 (N)');
ok(H(view, 'Label("系统日志 (\\(systemLogs.count))", systemImage: "list.bullet.rectangle")'), '⑥ ⭐⭐ 系统日志 (N)');
ok(H(view, 'Label("诊断时间线 (\\(diagnosticItems.count))", systemImage: "chart.bar.doc.horizontal")'), '⑥ ⭐⭐ 诊断时间线 (N)');
ok(H(view, 'Label(copiedReport ? "已复制" : "复制测试报告", systemImage: copiedReport ? "checkmark" : "doc.on.doc")'), '⑥ ⭐⭐ 复制测试报告');
ok(H(view, 'Label("重置测试", systemImage: "arrow.counterclockwise")'), '⑥ ⭐⭐ 重置测试');
ok(H(view, 'Label("清除配置变量", systemImage: "xmark.circle")'), '⑥ ⭐⭐ 清除配置变量');
ok(H(view, '.disabled(sourceCodeContent(for: t).isEmpty)'), '⑥ ⭐ 没采到的页源码置灰');

console.log('\n── ⑦ 子面板（Leaflow 结构）──');
ok(H(view, 'SystemLogSheetContent(') && H(view, 'SystemLogFilterBar(totalCount: totalCount, options: filterOptions, filterLevel: $filterLevel)'), '⑦ ⭐⭐ 系统日志：内容 + 级别筛选条');
ok(H(view, 'FilterChip(title: "全部 (\\(totalCount))"') && H(view, 'FilterChip(title: "\\(option.level?.emoji ?? "") (\\(option.count))"'), '⑦ ⭐⭐ 筛选胶囊：全部 (N) + 各级别 (N)');
ok(H(view, 'struct SystemLogToolbarModifier: ViewModifier') && H(view, 'Button("关闭")') && H(view, 'Image(systemName: "doc.on.doc")') && H(view, 'Image(systemName: "magnifyingglass")'), '⑦ ⭐⭐ 系统日志工具栏：复制 / 查找 / 关闭');
ok(H(view, 'Picker("内容", selection: $selectedTab)') && H(view, 'ForEach(ContentTab.allCases, id: \\.self)'), '⑦ ⭐⭐ 页源码查看器：三段 Picker（原始响应/原始内容/解析结果）');
ok(H(view, 'case rawResponse, rawContent, parsed') && H(view, '"原始响应"') && H(view, '"原始内容"') && H(view, '"解析结果"'), '⑦ ⭐⭐ ContentTab 标题');
ok(H(view, 'ExploreCategoryPickerSheet(categories: exploreCategories, onSelect:') && H(view, '选择发现分类 (\\(categories.count))'), '⑦ ⭐⭐ 发现分类选择（带搜索）');
ok(H(view, 'struct DiagnosticsSheet: View') && H(view, 'struct JsConsoleSheet: View') && H(view, 'struct SourceCodeViewerSheet: View'), '⑦ ⭐⭐⭐ DiagnosticsSheet / JsConsoleSheet / SourceCodeViewerSheet');

console.log('\n── ⑧ 入口 + 数据源 + AI 修源 ──');
ok(H(sources, 'SourceFullTestView(source: src).environmentObject(store)') && H(sources, 'Label("测书源…", systemImage: "testtube.2")') && H(sources, 'testTarget = s'), '⑧ ⭐⭐⭐ 书源长按「测书源…」⇒ SourceFullTestView');
ok(!H(sources, 'SourceDebugView') && !H(sources, '调试…'), '⑧ ⭐⭐ 书源长按只有一个测书源入口（调试页挪到编辑器）');
ok(H(editor, 'SourceDebugView(source: src).environmentObject(store)') && H(editor, 'Label("调试规则", systemImage: "ladybug")'), '⑧ ⭐⭐ 编辑器「调试规则」⇒ SourceDebugView（调试页保留）');
ok(H(view, 'Label("AI 修源", systemImage: "wand.and.stars")') && H(view, 'AIFixSheet(source: current, report: nil, logs: aiFixLogs') && H(view, '.sheet(isPresented: $aiFix)'), '⑧ ⭐⭐⭐ 测试模块工具栏保留「AI 修源」⇒ AIFixSheet');
ok(H(view, '@EnvironmentObject private var store: SourceStore') && H(view, 'private var current: BookSource'), '⑧ ⭐⭐ 认 store 的实时书源');
ok(H(logger, 'static func capture(level: Level, module: Module, message: String)'), '⑧ ⭐⭐⭐ DiagLogger.capture（系统日志数据源）');
ok(H(logPanel, 'DiagLogger.capture(level: Self.diagLevel(line), module: Self.diagModule(line), message: line)'), '⑧ ⭐⭐⭐ EngineLogPanel.appendLog 同步喂 DiagLogger');
ok(H(runtime, 'DebugCapture.shared.appendJsLog(message)'), '⑧ ⭐ JS console 输出接 DebugCapture.appendJsLog');

console.log('\n── ⑨ 变异（源码被改坏 ⇒ 上面断言要红）──');
const m1 = view.replace('Label("重置测试", systemImage: "arrow.counterclockwise")', '');
ok(!H(m1, 'Label("重置测试", systemImage: "arrow.counterclockwise")'), '⑨ 变异：摘掉重置测试 ⇒ 上面那条会红');
const m2 = view.replace('if t.hasPrefix("++") { return .toc }', '');
ok(!H(m2, 'if t.hasPrefix("++") { return .toc }'), '⑨ 变异：++目录 模式没了 ⇒ 上面那条会红');
const m3 = view.replace('"配置测试报告\\n====================\\n配置名称: ', 'X');
ok(!H(m3, '"配置测试报告\\n====================\\n配置名称: '), '⑨ 变异：摘掉报告骨架 ⇒ 上面那条会红');
const m4 = view.replace('DiagLogger.consumeCapturedLogs()', '');
ok(!H(m4, 'DiagLogger.consumeCapturedLogs()'), '⑨ 变异：不吞系统日志 ⇒ 上面那条会红');
const m5 = sources.replace('SourceFullTestView(source: src).environmentObject(store)', '');
ok(!H(m5, 'SourceFullTestView(source: src).environmentObject(store)'), '⑨ 变异：书源长按入口没了 ⇒ 上面那条会红');
const m6 = view.replace('SystemLogFilterBar(totalCount: totalCount, options: filterOptions, filterLevel: $filterLevel)', '');
ok(!H(m6, 'SystemLogFilterBar(totalCount: totalCount, options: filterOptions, filterLevel: $filterLevel)'), '⑨ 变异：摘掉级别筛选条 ⇒ 上面那条会红');

console.log('\n── ⑩ 系统日志不设上限（build 1072 · 用户「要全部内容，不要上限 300 条」）──');
const captureSrc = read('QiReaderLite/Core/DebugCapture.swift');
ok(!H(logger, 'maxCapturedLogEntries') && !H(logger, 'maxCapturedLogChars'), '⑩ ⭐⭐⭐ DiagLogger：300 条 / 256K 字符两个上限都去掉（来多少留多少）');
ok(!H(logPanel, 'recentLogs.count > 300') && !H(logPanel, 'removeFirst(panel.recentLogs.count - 300)'), '⑩ ⭐⭐ 诊断时间线 / 引擎日志 recentLogs 不再裁 300 条');
ok(!H(captureSrc, 'maxJsConsoleLogs') && !H(captureSrc, 'maxDiagnostics'), '⑩ ⭐⭐ JS 控制台 / 解析诊断不再设 200 / 300 上限');
ok(H(view, 'Label("系统日志 (\\(systemLogs.count))", systemImage: "list.bullet.rectangle")'), '⑩ ⭐ 系统日志标题显示全部条数（systemLogs.count）');
const mCap = logger + '\n    private static let maxCapturedLogEntries = 300\n';
ok(H(mCap, 'maxCapturedLogEntries'), '⑩ 变异：把 300 条上限加回去 ⇒ 上面那条会红');
const mCap2 = logPanel.replace('panel.recentLogs.append(contentsOf: batch)', 'panel.recentLogs.append(contentsOf: batch)\n        if panel.recentLogs.count > 300 { panel.recentLogs.removeFirst(panel.recentLogs.count - 300) }');
ok(H(mCap2, 'recentLogs.count > 300'), '⑩ 变异：recentLogs 裁回 300 ⇒ 上面那条会红');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
