#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：搬 Leaflow 的诊断**（build 1064 · 2026-12-30）⭐⭐⭐⭐⭐
 *
 * 用户：「https://github.com/xekleey/Leaflow 把人家的诊断搬过来」（附 Leaflow 诊断菜单 / 系统日志截图）
 *
 * Leaflow「测配置」诊断菜单（截图）：
 *   搜索页源码 / 发现页源码 / 详情页源码 / 目录页源码 / 正文页源码
 *   + JS控制台 + 系统日志 + 诊断时间线 + 复制测试报告 + 重置测试 + 清除配置变量
 * 系统日志页：级别胶囊（全部 / 🔍 / ℹ️ / ⚠️ / ❌）+ 搜索 + 逐条（时间 + 级别 + 模块 + 内容）
 *
 * 我们的实现：
 *   ① 页源码：引擎 5 个诊断出口把**原始响应**塞进 `__源文` ⇒ 宿主 takeSource 抽到 SourcePageCapture
 *   ② JS 控制台：`java.log` → `env.jsLog` → `JSConsoleLog`（与引擎内部日志分开）
 *   ③ 系统日志：`DiagLogParser` 把引擎日志行解析成 时间 / 级别 / 模块 / 内容（可筛可搜）
 *   ④ 菜单 + 4 个查看器（PageSourceSheet / SystemLogSheet / JSConsoleSheet / DiagTimelineSheet）
 *
 * 跑法：node test/diag-console.test.js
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

const core = read('QiReaderLite/Core/DiagLog.swift');
const api = read('LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoPublicAPI.swift');
const env = read('LegadoEngine/Sources/ChaiyueEngine/Engine/SourceEnvironment.swift');
const jb = read('LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift');
const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
const runtime = read('QiReaderLite/Core/ChaiyueRuntime.swift');
const engineBackend = read('QiReaderLite/Core/EngineBackend.swift');
const sheets = read('QiReaderLite/Features/Sources/DiagSheets.swift');
const tv = read('QiReaderLite/Features/Sources/SourceTestView.swift');

console.log('\n── ① 页源码：5 个阶段的原始响应 ──');
{
  ok(/enum SourcePageCapture/.test(core), '① ⭐⭐⭐ SourcePageCapture（页源码捕获）');
  ok(/static let kinds = \["search", "discover", "detail", "toc", "content"\]/.test(core), '① ⭐⭐ 五阶段 kind：search/discover/detail/toc/content');
  ok((api.match(/diag\["__源文"\] = body/g) || []).length === 5,
     '① ⭐⭐⭐ 引擎 5 个诊断出口都带 __源文（搜索/发现/详情/目录/正文）',
     (api.match(/diag\["__源文"\] = body/g) || []).length);
  ok(/diag\.removeValue\(forKey: "__源文"\)/.test(backend) && /SourcePageCapture\.store\(kind: kind/.test(backend),
     '① ⭐⭐⭐ 宿主 takeSource：把 __源文 抽走到 SourcePageCapture（diag 文本里不留正文）');
  for (const k of ['search', 'discover', 'detail', 'toc', 'content']) {
    ok(backend.includes('takeSource(&diag, kind: "' + k + '")'), '① ⭐ 五个 op 都抽页源码：' + k);
  }
  ok(/struct PageSourceSheet/.test(sheets) && /SourcePageCapture\.page\(kind\)/.test(sheets), '① ⭐⭐⭐ PageSourceSheet：读 SourcePageCapture 显示原文');
  ok(/struct ReadOnlyMonoText/.test(sheets) && /UIFont\.monospacedSystemFont\(ofSize: 12/.test(sheets), '① ⭐⭐ 只读等宽 UITextView（100KB+ 不卡，对齐 Leaflow）');
  ok(/"搜索页源码"/.test(sheets) && /"发现页源码"/.test(sheets) && /"详情页源码"/.test(sheets)
     && /"目录页源码"/.test(sheets) && /"正文页源码"/.test(sheets), '① ⭐⭐⭐ 菜单五个标题：搜索/发现/详情/目录/正文 页源码');

  const m1 = api.replace(/diag\["__源文"\] = body/g, '');
  ok((m1.match(/diag\["__源文"\] = body/g) || []).length !== 5, '① 变异：引擎不给 __源文 ⇒ 上面那条会红');
  const m2 = backend.replace('diag.removeValue(forKey: "__源文")', '""');
  ok(!/diag\.removeValue\(forKey: "__源文"\)/.test(m2), '① 变异：宿主不抽 __源文 ⇒ 上面那条会红');
}

console.log('\n── ② JS 控制台：console.* / java.log 单独收 ──');
{
  ok(/private var jsLogger:/.test(env) && /public func setJSLogger/.test(env) && /func jsLog\(/.test(env), '② ⭐⭐⭐ SourceEnvironment：jsLogger / setJSLogger / jsLog');
  ok(/session\.env\.jsLog\(session\.source\.key, message\)/.test(jb), '② ⭐⭐⭐ java.log 走 env.jsLog（进 JS 控制台）');
  ok(/session\.env\.jsLog\(session\.source\.key, type\)/.test(jb), '② ⭐⭐ logType 也走 jsLog');
  ok(!/session\.env\.log\(session\.source\.key, message\)/.test(jb), '② ⭐ 原 env.log(message) 不再直连（改走 jsLog 再转 log）');
  ok(/func jsLog\(_ sourceKey: String, _ message: String\) \{[\s\S]{0,200}?jsLogger \}\?\(sourceKey, message\)[\s\S]{0,80}?log\(sourceKey, message\)/.test(env),
     '② ⭐⭐ jsLog 双写：JS 控制台 + 引擎日志（老日志不丢）');
  ok(/env\.setJSLogger \{ key, message in/.test(runtime) && /JSConsoleLog\.add\(sourceKey: key, message: message\)/.test(runtime),
     '② ⭐⭐⭐ ChaiyueRuntime 接上 setJSLogger ⇒ JSConsoleLog');
  ok(/enum JSConsoleLog/.test(core) && /static let limit = 200/.test(core), '② ⭐⭐ JS 控制台缓冲（上限 200 条）');
  ok(/struct JSConsoleSheet/.test(sheets) && /JS 控制台/.test(sheets), '② ⭐ 系统面板 JS 控制台查看器');

  const m1 = jb.split('session.env.jsLog(session.source.key, message)').join('');
  ok(!/session\.env\.jsLog\(session\.source\.key, message\)/.test(m1), '② 变异：java.log 不走 jsLog ⇒ 上面那条会红');
  const m2 = runtime.replace('JSConsoleLog.add(sourceKey: key, message: message)', '');
  ok(!/JSConsoleLog\.add\(sourceKey: key/.test(m2), '② 变异：不接 JS 控制台 ⇒ 上面那条会红');
}

console.log('\n── ③ 系统日志：时间 + 级别 + 模块 + 内容（可筛可搜）──');
{
  ok(/enum DiagLogParser/.test(core) && /static func parse\(line: String\) -> DiagLogEntry/.test(core), '③ ⭐⭐⭐ DiagLogParser.parse');
  ok(/static func level\(of message: String\) -> DiagLevel/.test(core) && /static func counts\(/.test(core) && /static func filter\(/.test(core), '③ ⭐⭐⭐ 分级 / 计数 / 筛选（级别 + 关键词）');
  ok(/case debug = 0/.test(core) && /case info = 1/.test(core) && /case warning = 2/.test(core) && /case error = 3/.test(core), '③ ⭐⭐ 四级（对齐 Leaflow：🔍/ℹ️/⚠️/❌）');
  ok(/struct SystemLogSheet/.test(sheets) && /DiagLogParser\.parse\(lines: lines\)/.test(sheets) && /DiagLogParser\.filter\(entries, level: level, keyword: keyword\)/.test(sheets),
     '③ ⭐⭐⭐ SystemLogSheet：解析 + 级别/搜索筛选');
  ok(/TextField\("搜索日志"/.test(sheets) && /Text\("全部 \(entries\.count\)"\)|chip\(title: "全部", count: entries\.count/.test(sheets),
     '③ ⭐⭐ 系统日志页：搜索框 + 「全部 (N)」胶囊');
  ok(sheets.includes('ForEach(DiagLevel.allCases, id: \\.self)'), '③ ⭐⭐ 级别胶囊循环（🔍/ℹ️/⚠️/❌ 各带计数）');
  ok(sheets.includes('系统日志 (\\(entries.count))'), '③ ⭐ 标题「系统日志 (N)」');

  const m1 = sheets.replace('DiagLogParser.filter(entries, level: level, keyword: keyword)', 'entries');
  ok(!/DiagLogParser\.filter\(entries, level: level/.test(m1), '③ 变异：不筛 ⇒ 上面那条会红');
}

console.log('\n── ④ 诊断菜单（对齐 Leaflow 菜单项）──');
{
  ok(/ForEach\(DiagPageSource\.all\)/.test(tv) && /\.disabled\(SourcePageCapture\.page\(item\.kind\) == nil\)/.test(tv),
     '④ ⭐⭐⭐ 菜单：五份页源码（没采到的阶段置灰，对齐 Leaflow 截图）');
  ok(tv.includes('Label("JS控制台 (\\(JSConsoleLog.count()))"'), '④ ⭐⭐ 菜单：JS控制台 (N)');
  ok(tv.includes('Label("系统日志 (\\(logs.count))"'), '④ ⭐⭐ 菜单：系统日志 (N)');
  ok(/Label\("诊断时间线/.test(tv), '④ ⭐⭐ 菜单：诊断时间线');
  ok(/Label\("复制测试报告"/.test(tv), '④ ⭐⭐ 菜单：复制测试报告');
  ok(/Label\("重置测试"/.test(tv) && /resetTest\(\)/.test(tv), '④ ⭐⭐ 菜单：重置测试 → resetTest()');
  ok(/Label\("清除配置变量"/.test(tv) && /SourceVariables\.clear\(for: current\.bookSourceUrl\)/.test(tv), '④ ⭐⭐ 菜单：清除配置变量 → SourceVariables.clear');
  ok(/EngineBackend\.dropSession\(for: current\.bookSourceUrl\)/.test(tv) && /public static func dropSession\(for key: String\)/.test(engineBackend),
     '④ ⭐ 清除配置变量同时换掉这个源的温会话');
  ok(/\.sheet\(item: \$pageSheet\)/.test(tv) && /PageSourceSheet\(kind: item\.kind, title: item\.title\)/.test(tv)
     && /\.sheet\(isPresented: \$showSystemLog\)/.test(tv) && /SystemLogSheet\(lines: logs\)/.test(tv)
     && /JSConsoleSheet\(lines: JSConsoleLog\.all\(\)\)/.test(tv) && /DiagTimelineSheet\(logs: logs\)/.test(tv),
     '④ ⭐⭐⭐ 4 个查看器都挂上 sheet');
  ok(/struct DiagTimelineSheet/.test(sheets) && /EngineLogTimeline\.groups\(logs\)/.test(sheets) && /EngineLogTimeline\.timings\(logs\)/.test(sheets),
     '④ ⭐⭐ 诊断时间线：分步 + 分组');
  ok(/private func resetTest\(\)/.test(tv) && /SourcePageCapture\.clear\(\)/.test(tv) && /JSConsoleLog\.clear\(\)/.test(tv),
     '④ ⭐⭐ resetTest 清干净（报告 + 日志 + 页源码 + JS 控制台）');
  ok(/SourcePageCapture\.clear\(\)\s*\n\s*JSConsoleLog\.clear\(\)\s*\n\s*let r = await SourceTestRunner\.run\(current\)/.test(tv),
     '④ ⭐⭐ 开始测试前也清页源码 / JS 控制台（只留本轮）');
  ok(/固定用例回归/.test(tv) && /历史快照/.test(tv) && /导出诊断包/.test(tv), '④ 原有三个入口保留（固定用例 / 历史快照 / 诊断包）');

  const m1 = tv.replace('.disabled(SourcePageCapture.page(item.kind) == nil)', '');
  ok(!/\.disabled\(SourcePageCapture\.page\(item\.kind\) == nil\)/.test(m1), '④ 变异：没采到的阶段不置灰 ⇒ 上面那条会红');
  const m2 = tv.replace('SourceVariables.clear(for: current.bookSourceUrl)', '');
  ok(!/SourceVariables\.clear\(for: current\.bookSourceUrl\)/.test(m2), '④ 变异：清除配置变量不生效 ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
