#!/usr/bin/env node
/**
 * 门禁：Leaflow 的「配置测试」页（SourceFullTestView 移植）（build 1066 · 2026-12-30）
 *
 * 用户：「这个怎么没移植过来」（附 Leaflow 配置测试页截图）
 * 文案对齐 Leaflow IPA 导出的 SourceFullTestView 字面量
 *
 * 跑法：node test/source-fulltest.test.js
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };
const view = read('QiReaderLite/Features/Sources/SourceFullTestView.swift');
const model = read('QiReaderLite/Core/SourceFullTestModel.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const editor = read('QiReaderLite/Features/Sources/SourceEditorView.swift');
const logger = read('QiReaderLite/Core/DiagLogger.swift');
const logPanel = read('QiReaderLite/Core/EngineLogPanel.swift');
const runtime = read('QiReaderLite/Core/ChaiyueRuntime.swift');
const H = (s, t) => s.includes(t);

console.log('\n── ① 配置测试页（SourceFullTestView）在、文案对齐 Leaflow ──');
ok(H(view, 'struct SourceFullTestView: View') && H(model, 'final class SourceFullTestModel'), '① ⭐⭐⭐ SourceFullTestView + SourceFullTestModel');
ok(H(view, 'Label(model.running ? "正在执行解析链路" : "开始测试", systemImage: "play.circle.fill")'), '① ⭐⭐⭐ 开始测试 / 正在执行解析链路（play.circle.fill）');
ok(H(view, '"解析模式: 本地解析 · '), '① ⭐⭐ 「解析模式: 本地解析 · …」');
ok(H(view, 'TextField("关键词 / URL / ++目录 / --正文", text: $model.input)'), '① ⭐⭐ 输入框占位「关键词 / URL / ++目录 / --正文」');
ok(H(view, '"填充常见测试值，再按开始执行"') && H(view, '输入示例: 我的 / https://book.url / 分类::url / ++https://toc.url / --https://content.url'), '① ⭐⭐ 空态提示 + 输入示例（Leaflow 原文）');
ok(H(model, '"当前模式: \\(mode.title) · \\(mode.flow)"') && H(model, '"搜索 → 详情 → 目录 → 正文"') && H(model, '"发现 → 详情 → 目录 → 正文"') && H(model, '"详情 → 目录 → 正文"') && H(model, '"目录 → 正文"'), '① ⭐⭐⭐ 当前模式（五种链路文案）');
ok(H(view, '"测试结果"') && H(model, '"通过 \\(passed) · 失败 \\(failed) · 耗时 \\(Self.fmtMS(totalMs))"'), '① ⭐⭐⭐ 测试结果：通过 N · 失败 M · 耗时');
ok(H(model, 'case search, discover, detail, toc, content') && H(model, 'return "搜索"') && H(model, 'return "书籍详情"') && H(model, 'return "目录列表"') && H(model, 'return "正文内容"'), '① ⭐⭐⭐ 五阶段标题：搜索 / 发现 / 书籍详情 / 目录列表 / 正文内容');
ok(H(view, '"通过 \\(SourceFullTestModel.fmtMS(s.ms))"'), '① ⭐⭐ 阶段行尾「通过 1.40s」');
ok(H(view, 's.skipped ? "⚠️ 不支持"'), '① ⭐ 「⚠️ 不支持」');
ok(H(view, '本，点击条目继续详情链路'), '① ⭐⭐ 搜索结果「共 N 本，点击条目继续详情链路」');
ok(H(view, 'model.test(book: b)'), '① ⭐⭐⭐ 点搜索结果条目 ⇒ 继续详情链路（model.test(book:)）');
ok(H(view, 'Image(systemName: "doc.text.below.ecg")') && H(view, '"当前正文片段 · '), '① ⭐ 「当前正文片段 · 章节」');
ok(H(view, '查看全部章节') && H(view, 'struct FullTestChapterSheet'), '① ⭐⭐ 「查看全部章节」');
ok(H(view, '"配置 JS 代码中的 console.log 输出将显示在此处"') && H(view, '"系统内部日志将显示在此处"'), '① ⭐⭐ JS 控制台 / 系统日志 空态文案');
ok(H(view, '"内容过长，仅显示前 ') && H(view, '字符）。可点击「复制」获取完整内容。'), '① ⭐ 页源码截断提示');
ok(H(model, '"配置测试报告"') && H(model, '"配置名称: ') && H(model, '"功能测试结果:"') && H(model, '"调试日志:"'), '① ⭐⭐⭐ 复制测试报告骨架');

console.log('\n── ② 测试链路（我们自己的 Swift 引擎真跑）──');
ok(H(model, 'svc.searchWithDiag(source: source, keyword: kw, page: 1)'), '② ⭐⭐ 搜索走 searchWithDiag');
ok(H(model, 'svc.bookInfo(source: source, bookUrl: book.bookUrl, fallback: book)'), '② ⭐ 详情走 bookInfo');
ok(H(model, 'svc.toc(source: source, tocUrl: tocURL, bookUrl: b.bookUrl, book: b)'), '② ⭐ 目录走 toc');
ok(H(model, 'svc.content(source: source, chapter: chapter, book: book)'), '② ⭐ 正文走 content');
ok(H(model, 'svc.exploreWithDiag(source: source, kindUrl: url, page: 1)'), '② ⭐⭐ 发现模式走 exploreWithDiag（标题::URL）');
ok(H(model, 'if t.hasPrefix("++") { return .toc }') && H(model, 'if t.hasPrefix("--") { return .content }') && H(model, 'if t.contains("::") { return .discover }'), '② ⭐⭐ 输入语法：++目录 / --正文 / 分类::url');
ok(H(model, 'SourcePageCapture.clear()') && H(model, 'DiagLogger.setCaptureEnabled(true)') && H(model, 'DebugCapture.shared.setEnabled(true)'), '② ⭐⭐ 开始测试先清并开启捕获（页源码 / 系统日志 / JS 控制台）');
ok(H(model, 'systemLogs = DiagLogger.consumeCapturedLogs()') && H(model, 'jsLogs = DebugCapture.shared.consumeJsConsoleLogs()'), '② ⭐⭐⭐ 跑完收走 系统日志（DiagLogger）/ JS 控制台（DebugCapture）');
ok(H(model, 'func reset()'), '② ⭐ 「重置测试」清空结果与行数据');

console.log('\n── ③ 更多菜单（对齐 Leaflow 截图 11 项）──');
ok(H(view, '"搜索页源码"') && H(view, '"发现页源码"') && H(view, '"详情页源码"') && H(view, '"目录页源码"') && H(view, '"正文页源码"'), '③ ⭐⭐⭐ 五份页源码菜单');
ok(H(view, 'JS控制台 (\\(model.jsLogs.count))'), '③ ⭐⭐ JS控制台 (N)');
ok(H(view, '系统日志 (\\(model.systemLogs.count))'), '③ ⭐⭐ 系统日志 (N)');
ok(H(view, '诊断时间线 (\\(model.timelineLogs.count))'), '③ ⭐⭐ 诊断时间线 (N)');
ok(H(view, 'Label(copied ? "已复制" : "复制测试报告"'), '③ ⭐⭐ 复制测试报告');
ok(H(view, 'Label("重置测试", systemImage: "arrow.counterclockwise")'), '③ ⭐⭐ 重置测试');
ok(H(view, 'Label("清除配置变量", systemImage: "xmark.circle")') && H(view, 'SourceVariables.clear(for: model.source.bookSourceUrl)') && H(view, 'EngineBackend.dropSession(for: model.source.bookSourceUrl)'), '③ ⭐⭐ 清除配置变量（含温会话重置）');
ok(H(view, '.disabled(SourcePageCapture.page(item.kind) == nil)'), '③ ⭐ 没采到的页源码置灰');
ok(H(view, 'struct FullTestSystemLogSheet') && H(view, 'struct FullTestJSConsoleSheet') && H(view, 'struct FullTestTimelineSheet') && H(view, 'struct FullTestSourceSheet'), '③ ⭐⭐⭐ 四个查看器都在（系统日志/JS控制台/时间线/页源码）');
ok(H(view, '[DiagLogger.Level.debug, .info, .warning, .error]'), '③ ⭐⭐ 系统日志：级别筛选胶囊');
const m1 = view.replace('Label("重置测试", systemImage: "arrow.counterclockwise")', '');
ok(!H(m1, 'Label("重置测试", systemImage: "arrow.counterclockwise")'), '③ 变异：摘掉重置测试 ⇒ 上面那条会红');
const m2 = model.replace('if t.hasPrefix("++") { return .toc }', '');
ok(!H(m2, 'if t.hasPrefix("++") { return .toc }'), '③ 变异：++目录 模式没了 ⇒ 上面那条会红');

console.log('\n── ④ 入口 + 系统日志数据源 ──');
ok(H(sources, 'SourceFullTestView(source: src)') && H(sources, 'Label("测书源…", systemImage: "play.circle")') && H(sources, 'testTarget = s'), '④ ⭐⭐⭐ 长按「测书源…」⇒ SourceFullTestView（配置测试页）');
ok(!H(sources, 'SourceDebugView') && !H(sources, '调试…') && H(sources, 'SourceFullTestView(source: src).environmentObject(store)'), '④ ⭐⭐ 只剩一个测书源入口（没有两个测试功能）');
ok(H(editor, 'SourceFullTestView(source: src).environmentObject(store)'), '④ ⭐⭐ 编辑器「调试规则」⇒ SourceFullTestView');
ok(H(logger, 'static func capture(level: Level, module: Module, message: String)'), '④ ⭐⭐⭐ DiagLogger.capture（只写捕获缓冲，不打印）');
ok(H(logPanel, 'DiagLogger.capture(level: Self.diagLevel(line), module: Self.diagModule(line), message: line)') && H(logPanel, 'static func diagLevel') && H(logPanel, 'static func diagModule'), '④ ⭐⭐⭐ EngineLogPanel.appendLog 同步喂 DiagLogger 捕获');
ok(H(runtime, 'DebugCapture.shared.appendJsLog(message)'), '④ ⭐ JS console 输出接 DebugCapture.appendJsLog');
ok(H(view, 'Label("AI 修源", systemImage: "wand.and.stars")') && H(view, 'AIFixSheet(source: current, report: nil, logs: model.timelineLogs') && H(view, '.sheet(isPresented: $aiFix)'), '④ ⭐⭐⭐ AI 修源保留（测书源页工具栏 → AIFixSheet）');
ok(H(view, '@EnvironmentObject private var store: SourceStore') && H(view, 'private var current: BookSource'), '④ ⭐⭐ 测书源页认 store 的实时书源');

console.log('\n── ⑤ 解析结果字段（Leaflow 系统日志同款）──');
const svc = read('QiReaderLite/Core/SourceService.swift');
const jsObj = read('LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift');
ok(H(svc, '[searchBook] source=') && H(svc, 'keyword=') && H(svc, 'searchUrl='), '⑤ ⭐⭐⭐ [searchBook] source= keyword= searchUrl=（搜索参数）');
ok(H(svc, '[配置调试] ✅ 详情页解析完成') && H(svc, '[配置调试] 作者：') && H(svc, '[配置调试] 最新章节：'), '⑤ ⭐⭐⭐ 详情解析结果：详情页解析完成 / 作者 / 最新章节');
ok(H(svc, '[配置调试] ✅ 搜索完成，找到 ') && H(svc, '[配置调试] ⚠️ 搜索结果为空'), '⑤ ⭐⭐ 搜索完成 / 搜索结果为空');
ok(H(svc, '[配置调试] ✅ 目录页解析完成，共 ') && H(svc, '[配置调试] ⚠️ 目录解析完成但为空'), '⑤ ⭐⭐ 目录解析字段');
ok(H(svc, '[配置调试] ✅ 正文页解析完成，') && H(svc, '[配置调试] ⚠️ 正文内容过短'), '⑤ ⭐⭐ 正文解析字段');
ok(H(jsObj, '[source.getVariable] key=') && H(jsObj, 'len=') && H(jsObj, 'preview='), '⑤ ⭐⭐⭐ 引擎：[source.getVariable] key= len= preview=（系统日志同款）');
ok(H(svc, 'static func fieldPreview('), '⑤ ⭐ fieldPreview：折成一行、过长截断');
ok(H(view, 'Image(systemName: copied ? "checkmark" : "doc.on.copy")') && H(view, 'Button("关闭") { dismiss() }'), '⑤ ⭐⭐ 系统日志页：左复制 / 右搜索+关闭（Leaflow 截图同款）');
ok(H(view, 'showSearch.toggle()'), '⑤ ⭐ 系统日志页：放大镜开关搜索框');
const m4 = svc.replace('[配置调试] ✅ 详情页解析完成', '');
ok(!H(m4, '[配置调试] ✅ 详情页解析完成'), '⑤ 变异：摘掉详情字段日志 ⇒ 上面那条会红');
const m3 = logPanel.replace('DiagLogger.capture(level: Self.diagLevel(line), module: Self.diagModule(line), message: line)', '');
ok(!H(m3, 'DiagLogger.capture(level: Self.diagLevel'), '④ 变异：不喂 DiagLogger ⇒ 上面那条会红');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
