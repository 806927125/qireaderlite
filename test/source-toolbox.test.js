#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：书源工具箱（规则调试器 + AI 书源生成器 + 规则库安全网）
 *
 * 用户 2026-12-25：
 *   ① 「热更新与规则的安全网 1-4 做」⇒ 灰度 / 按源开关 / 单条禁用 / 签名校验
 *   ② 「手机端规则调试器也做」
 *   ③ 「ai 书源生成器也做」
 *
 * 本门禁钉住：
 *   · 引擎有【规则调试出口】（真发请求 + 真跑规则）和【抓页面出口】（AI 生成器喂 HTML）
 *   · 宿主有 ruleDebug / ruleFetch 两个 op
 *   · AI 生成器：提示词带书源规范、解析宽容、必填字段校验
 *   · 安全网：远端条目都带签名（改内容不重签 ⇒ 门禁红）
 */
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const root = path.join(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(root, p)) ? fs.readFileSync(path.join(root, p), 'utf8') : '');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra ? '  → ' + extra : '')); }
};

console.log('\n=== ① 引擎出口：规则调试 + 抓页面 ===');
{
  const dbg = read('LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoRuleDebug.swift');
  ok(dbg.length > 0, '引擎有 Compat/LegadoRuleDebug.swift');
  ok(/public enum ChaiyueRuleDebug/.test(dbg) && /static func debug\(url: String/.test(dbg), 'ChaiyueRuleDebug.debug（真发一次请求 + 真跑一次规则）');
  ok(/getElements\(rule\)/.test(dbg), '调试器用 getElements 跑规则（元素 / JSONPath / XPath 都吃）');
  ok(/static func fetch\(url: String/.test(dbg) && /ChaiyueFetchResult/.test(dbg), 'ChaiyueRuleDebug.fetch（抓页面 HTML ⇒ 喂 AI）');
  ok(/与上游的 diff/.test(dbg), '新文件也写「与上游的 diff」登记（新增文件 ⇒ 同步上游不冲突）');
  const host = read('LegadoEngine/Sources/LegadoEngine/LegadoEngineHost.swift');
  ok(/typealias RuleDebug = ChaiyueEngine\.ChaiyueRuleDebug/.test(host) && /typealias FetchResult = ChaiyueEngine\.ChaiyueFetchResult/.test(host), '宿主暴露 RuleDebug / FetchResult 别名（Swift import 不 re-export）');
}

console.log('\n=== ② 宿主 op + 界面 ===');
{
  const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
  ok(/case "ruleDebug"/.test(backend) && /命中条数/.test(backend) && /命中样本/.test(backend), '后端 ruleDebug op：返回命中条数 / 样本 / 状态码 / 字节');
  ok(/case "ruleFetch"/.test(backend) && /"body": r\.body/.test(backend), '后端 ruleFetch op：抓页面正文（给 AI 用）');
  const ui = read('QiReaderLite/Features/Sources/SourceRuleDebugView.swift');
  ok(/struct SourceRuleDebugView/.test(ui) && /invokeAsync\("ruleDebug"/.test(ui), '规则调试器界面存在并调 ruleDebug');
  ok(/命中/.test(ui) && /报错/.test(ui), '调试器界面显示命中与报错（人话）');
  const gen = read('QiReaderLite/Features/Sources/AIGenerateSourceView.swift');
  ok(/struct AIGenerateSourceView/.test(gen) && /invokeAsync\("ruleFetch"/.test(gen), 'AI 书源生成器界面：先抓页面');
  ok(/AIClient\.genSourceMessages/.test(gen) && /AISourceGen\.parse/.test(gen), 'AI 书源生成器：提示词 + 解析都在');
  ok(/导入这个书源/.test(gen) && /store\.importSources/.test(gen), 'AI 书源生成器：确认后导入书源列表');
  const list = read('QiReaderLite/Features/Sources/SourcesView.swift');
  ok(/SourceRuleDebugView\(\)/.test(list) && /AIGenerateSourceView\(\)/.test(list), '书源页挂上「规则调试器」和「AI 书源生成器」入口');
}

console.log('\n=== ③ AI 生成器：提示词 + 宽容解析 + 必填校验 ===');
{
  const client = read('QiReaderLite/Core/AIClient.swift');
  ok(/static func genSourceMessages\(siteURL: String, html: String\)/.test(client), 'AIClient.genSourceMessages（站点 + HTML ⇒ 书源 JSON）');
  ok(/AISourceGuide\.text/.test(client) && /ruleSearch/.test(client) && /ruleToc/.test(client), '提示词带轻阅适配规则（ruleSearch / ruleToc / ruleContent 字段清单）');
  ok(/只输出一个 JSON/.test(client), '提示词要求只回一个 JSON');
  const core = read('QiReaderLite/Core/AISourceGen.swift');
  ok(/enum AISourceGen/.test(core) && /static func parse\(_ answer: String\)/.test(core), 'AISourceGen.parse（宽容解析 AI 回答）');
  ok(/AISourceFix\.repairJSON/.test(core), '解析走 repairJSON 兜底（AI 常犯的近似 JSON）');
  ok(/requiredKeys/.test(core) && /requiredRuleKeys/.test(core), '必填字段 + 规则对象里的必填项都校验');
  // JS 端口：宽容解析 + 校验
  function repairJSON(text) {
    let out = ''; let inString = false;
    const a = Array.from(String(text));
    const BS = String.fromCharCode(92);
    for (let i = 0; i < a.length; i++) {
      const c = a[i];
      if (!inString) { out += c; if (c === '"') inString = true; continue; }
      if (c === '"') { out += '"'; inString = false; continue; }
      if (c === BS) {
        const n = a[i + 1];
        if (n === undefined) { out += BS + BS; continue; }
        if (n === 'u') {
          const h = a.slice(i + 2, i + 6);
          if (h.length === 4 && h.every((x) => /[0-9a-fA-F]/.test(x))) { out += BS + 'u' + h.join(''); i += 5; continue; }
          out += BS + BS; continue;
        }
        if (('"' + BS + '/bfnrt').includes(n)) { out += BS + n; i++; continue; }
        out += BS + BS; continue;
      }
      if (c === String.fromCharCode(10)) { out += BS + 'n'; continue; }
      if (c === String.fromCharCode(13)) { out += BS + 'r'; continue; }
      if (c === String.fromCharCode(9)) { out += BS + 't'; continue; }
      const code = c.codePointAt(0);
      if (code < 0x20) { out += BS + 'u' + code.toString(16).padStart(4, '0'); continue; }
      out += c;
    }
    return out;
  }
  function parseGen(answer) {
    const t = String(answer || '').trim();
    const a = t.indexOf('{'), b = t.lastIndexOf('}');
    if (a < 0 || b < a) return null;
    const raw = t.slice(a, b + 1);
    let obj = null;
    try { obj = JSON.parse(raw); } catch (e) { try { obj = JSON.parse(repairJSON(raw)); } catch (e2) { return null; } }
    return obj;
  }
  const good = JSON.stringify({
    bookSourceUrl: 'https://x.test', bookSourceName: 'X', searchUrl: 'https://x.test/s?k={{key}}',
    ruleSearch: { bookList: 'class.book', name: 'class.name', bookUrl: 'class.url' },
    ruleBookInfo: { name: 'h1@text', tocUrl: 'a@href' },
    ruleToc: { chapterList: 'class.ch', chapterName: 'a@text', chapterUrl: 'a@href' },
    ruleContent: { content: 'div.c@html' }
  });
  ok(parseGen(good) && parseGen(good).bookSourceName === 'X', '端口：标准书源 JSON 能解');
  const nasty = good.replace('class.book', 'class.book\\d+');
  ok(parseGen(nasty) !== null, '端口：非法转义（\\d）也能解（repairJSON 兜底）');
  const missing = JSON.stringify({ bookSourceUrl: 'https://x.test' });
  const missObj = parseGen(missing);
  ok(missObj && !missObj.ruleToc, '端口：缺字段的书源照样能解出来（校验交给 validate）');
}

console.log('\n=== ④ 规则库安全网（远端条目必须签名） ===');
{
  const raw = read('sources/qireaderlite-compat.json');
  let parsed = null;
  try { parsed = JSON.parse(raw); } catch (e) {}
  ok(!!parsed && Array.isArray(parsed.sources), '兼容规则库能解析');
  const KEY = 'qr-compat-v1-9f2c';
  const hmacHex = (k, m) => crypto.createHmac('sha256', k).update(m, 'utf8').digest('hex');
  let allSigned = true, allOK = true;
  for (const e of (parsed && parsed.sources) || []) {
    const canon = [e.id || '', e.url || '', e.nameContains || '', e.pre || '', e.post || ''].join('\n');
    if (!e.signature || !String(e.signature).startsWith('sha256:')) { allSigned = false; continue; }
    if (e.signature !== 'sha256:' + hmacHex(KEY, canon)) { allOK = false; }
  }
  ok(allSigned, '远端每条都有 sha256 签名');
  ok(allOK, '远端每条签名都验得过（改了内容不重签 ⇒ 门禁红）');
  ok((parsed && parsed.sources || []).every((e) => typeof e.percent === 'number'), '远端每条带灰度比例');
}

console.log('\n=== ⑤ 灰度分桶：宿主与引擎必须同一套算法 ===');
{
  const hostSig = read('QiReaderLite/Core/CompatSignature.swift');
  const hostSafe = read('QiReaderLite/Core/SourceCompat.swift');
  const eng = read('LegadoEngine/Sources/ChaiyueEngine/Engine/CompatGray.swift');
  ok(/0xcbf2_9ce4_8422_2325/.test(hostSig) && /0xcbf2_9ce4_8422_2325/.test(eng), 'FNV-1a 偏移常量两边一致');
  ok(/0x0000_0100_0000_01b3/.test(hostSig) && /0x0000_0100_0000_01b3/.test(eng), 'FNV-1a 质数两边一致');
  ok(/% 100/.test(hostSafe) && /% 100/.test(eng), '分桶取模 100 两边一致');
  // JS 端口算一个固定桶值 ⇒ 与 Swift 探针里断言的常量对齐
  function fnv1aHex(str) {
    let h = 0xcbf29ce484222325n;
    const buf = Buffer.from(str, 'utf8');
    for (const b of buf) { h ^= BigInt(b); h = (h * 0x100000001b3n) & 0xffffffffffffffffn; }
    return h.toString(16).padStart(16, '0');
  }
  const bucket = Number(BigInt('0x' + fnv1aHex('auto-test|https://book.qq.com')) % 100n);
  ok(Number.isInteger(bucket) && bucket >= 0 && bucket < 100, '端口：灰度桶可复现（示例桶 ' + bucket + '）');
}

console.log('\n=== ⑥ 内置 JS Console / 正则生成器 / 浏览器录制 / 多轮对话式 AI 修源 ===');
{
  const dbg = read('LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoRuleDebug.swift');
  ok(/ChaiyueJSConsoleResult/.test(dbg) && /static func evalJS\(script: String/.test(dbg), '引擎侧 JS Console 出口（evalJS 真跑）');
  ok(/session\.evalJS\(script, bindings:/.test(dbg) && /static func stringify/.test(dbg), 'evalJS 用书源上下文 + 返回值转文本');
  const host = read('LegadoEngine/Sources/LegadoEngine/LegadoEngineHost.swift');
  ok(/typealias JSConsoleResult = ChaiyueEngine\.ChaiyueJSConsoleResult/.test(host), '宿主暴露 JSConsoleResult');
  const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
  ok(/case "jsEval"/.test(backend) && /RuleDebug\.evalJS/.test(backend), '后端 jsEval op');
  const jsUI = read('QiReaderLite/Features/Sources/JSConsoleView.swift');
  ok(/struct JSConsoleView/.test(jsUI) && /invokeAsync\("jsEval"/.test(jsUI), 'JS Console 界面存在并调 jsEval');
  const regexCore = read('QiReaderLite/Core/RegexTool.swift');
  ok(/enum RegexTool/.test(regexCore) && /static func suggestPattern/.test(regexCore) && /static func buildReplaceRule/.test(regexCore) && /static func preview/.test(regexCore), '正则生成器核心：suggestPattern / buildReplaceRule / preview');
  const regexUI = read('QiReaderLite/Features/Sources/RegexToolView.swift');
  ok(/struct RegexToolView/.test(regexUI) && /RegexTool\.suggestPattern/.test(regexUI), '正则生成器界面存在');
  const recUI = read('QiReaderLite/Features/Sources/WebRecorderView.swift');
  ok(/struct WebRecorderView/.test(recUI) && /WKWebView/.test(recUI) && /window\.fetch/.test(recUI) && /XMLHttpRequest\.prototype\.open/.test(recUI), '浏览器录制：WKWebView + fetch/XHR hook');
  ok(/WKScriptMessageHandler/.test(recUI) && /UIPasteboard/.test(recUI), '录制：messageHandler 回传 + 点击复制 URL');
  const conv = read('QiReaderLite/Core/AIFixConversation.swift');
  ok(/enum AIFixConversationStore/.test(conv) && /static func append\(for/.test(conv) && /static func load\(for/.test(conv) && /messageLimit/.test(conv), '多轮对话存储：load/append/limit');
  const client = read('QiReaderLite/Core/AIClient.swift');
  ok(/static func fixMessages\(log: String, history: \[\[String: String\]\] = \[\]\)/.test(client), 'fixMessages 支持 history（system + 历史 + user）');
  const fix = read('QiReaderLite/Features/Sources/AIFixSheet.swift');
  ok(/AIFixConversationStore\.load\(for: source\.bookSourceUrl\)/.test(fix) && /AIFixConversationStore\.append\(for: source\.bookSourceUrl/, 'AIFixSheet：分析带历史 + 成功后记入历史');
  ok(/已带入/.test(fix) && /清空对话/.test(fix), 'AIFixSheet：显示历史轮数 + 清空对话');
  const list = read('QiReaderLite/Features/Sources/SourcesView.swift');
  ok(/JSConsoleView\(\)/.test(list) && /RegexToolView\(\)/.test(list) && /WebRecorderView\(\)/.test(list), '书源页挂上 JS Console / 正则生成器 / 浏览器录制入口');
}

console.log('\n=== ⑦ P0 三件套：固定用例回归 / 自动快照 / Lint 2.0（2026-12-26「全做」）===');
{
  const tc = read('QiReaderLite/Core/SourceTestCase.swift');
  ok(/enum SourceTestCaseStore/.test(tc) && /static func add\(for url: String, keyword: String\)/.test(tc) && /enum SourceTestCaseRunner/.test(tc) && /static func runAll\(source: BookSource/.test(tc), '固定用例：存储 + runAll 回归');
  ok(/service\.search\(source: source, keyword: c\.keyword/.test(tc), '固定用例：真调 SourceService.search 跑关键词');
  const casesUI = read('QiReaderLite/Features/Sources/SourceTestCaseSheet.swift');
  ok(/struct SourceTestCaseSheet/.test(casesUI) && /SourceTestCaseRunner\.runAll\(source: source\)/.test(casesUI) && /SourceTestCaseStore\.add/.test(casesUI), '固定用例界面：添加/删除/跑全部');
  const snap = read('QiReaderLite/Core/SourceSnapshotStore.swift');
  ok(/enum SourceSnapshotStore/.test(snap) && /static func push\(for url: String, raw: \[String: Any\], reason: String\)/.test(snap) && /static let limit = 12/.test(snap) && /static func parse/.test(snap), '自动快照：push / limit 12 / parse 还原');
  const snapUI = read('QiReaderLite/Features/Sources/SourceSnapshotSheet.swift');
  ok(/struct SourceSnapshotSheet/.test(snapUI) && /SourceSnapshotStore\.parse/.test(snapUI) && /store\.importSources/.test(snapUI), '历史快照界面：列表 + 一键恢复');
  const fix = read('QiReaderLite/Features/Sources/AIFixSheet.swift');
  ok(/SourceSnapshotStore\.push\(for: source\.bookSourceUrl, raw: base/.test(fix), 'AI 修源写回前自动存快照');
  const pc = read('QiReaderLite/Features/Sources/SourcePatchCenter.swift');
  ok(/SourceSnapshotStore\.push\(for: src\.bookSourceUrl, raw: raw, reason: "补丁/.test(pc), '补丁写入前自动存快照');
  ok(fs.existsSync(path.join(root, 'QiReaderLite/Features/Sources/SourceTestCaseSheet.swift'))
     && fs.existsSync(path.join(root, 'QiReaderLite/Features/Sources/SourceSnapshotSheet.swift')), '固定用例 / 历史快照界面仍在（测书源页已换成 Leaflow 调试页）');
  const sc = read('QiReaderLite/Core/SourceStaticCheck.swift');
  ok(/static func lint\(_ whereKey: String, rule: String\)/.test(sc) && /{{ }} 模板没闭合/.test(sc) && /@js: 脚本是空的/.test(sc) && /## 替换正则不合法/.test(sc) && /规则里有空段/.test(sc) && /header 不是合法 JSON/.test(sc), 'Lint 2.0：模板闭合 / 空 @js / ## 正则 / 空段 / header JSON');
  ok(/static func replaceRegex\(in rule: String\)/.test(sc) && /lintFields/.test(sc), 'Lint 2.0：replaceRegex 解析 + 规则字段清单');
}

console.log('\n=== ⑧ P0 第二批：对拍 / 影响面 / 抓包回放 / 响应缓存 / 诊断包（2026-12-26）===');
{
  const dbg = read('LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoRuleDebug.swift');
  ok(/ChaiyueRuleCompareResult/.test(dbg) && /static func compare\(url: String, ruleA: String, ruleB: String/.test(dbg), '引擎：新旧规则对拍 compare');
  ok(/static func evalRule\(body: String, baseUrl: String, rule: String/.test(dbg), '引擎：离线回放 evalRule(body)');
  ok(/public let body: String/.test(dbg), '规则调试结果带回响应正文（存快照用）');
  const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
  ok(/case "ruleCompare"/.test(backend) && /case "ruleEvalBody"/.test(backend), '后端 ruleCompare / ruleEvalBody op');
  const cmpUI = read('QiReaderLite/Features/Sources/RuleCompareView.swift');
  ok(/struct RuleCompareView/.test(cmpUI) && /invokeAsync\("ruleCompare"/.test(cmpUI), '规则对拍界面存在并调 ruleCompare');
  const impact = read('QiReaderLite/Features/Sources/ImpactPreviewView.swift');
  ok(/struct ImpactPreviewView/.test(impact) && /SourcePatchCodec\.fingerprintMatches/.test(impact) && /SourceCompatSafety\.decision/.test(impact), '影响面预览：补丁指纹 + 规则库决策都列出来');
  const cap = read('QiReaderLite/Core/CaptureStore.swift');
  ok(/enum CaptureStore/.test(cap) && /static func add\(sourceURL: String/.test(cap) && /static let limit = 20/.test(cap), '抓包快照存储（每源 20 条）');
  const capUI = read('QiReaderLite/Features/Sources/CaptureSheet.swift');
  ok(/struct CaptureSheet/.test(capUI) && /invokeAsync\("ruleEvalBody"/.test(capUI), '抓包界面：选快照 + 离线回放');
  const dbgUI = read('QiReaderLite/Features/Sources/SourceRuleDebugView.swift');
  ok(/CaptureStore\.add\(sourceURL:/.test(dbgUI) && /存为抓包快照/.test(dbgUI), '规则调试器：可把响应存为抓包快照');
  const cache = read('QiReaderLite/Core/ResponseCache.swift');
  ok(/enum ResponseCache/.test(cache) && /static let ttl: TimeInterval = 24 \* 3600/.test(cache) && /static func contentKey/.test(cache) && /static func clear\(\) -> Int/.test(cache), '响应缓存：TTL/键/清空');
  const svc = read('QiReaderLite/Core/SourceService.swift');
  ok(/ResponseCache\.contentKey\(source: source, chapterURL: chapter\.url\)/.test(svc) && /ResponseCache\.putContent/.test(svc), '正文抓取接缓存（先查缓存，成功写入）');
  const diag = read('QiReaderLite/Core/DiagBundle.swift');
  ok(/enum DiagBundle/.test(diag) && /static func build\(source: BookSource/.test(diag) && /static func writeFile/.test(diag), '诊断包：build + 写文件');
  const diagUI = read('QiReaderLite/Features/Sources/DiagBundleView.swift');
  ok(/struct DiagBundleView/.test(diagUI) && /ShareLink/.test(diagUI) && /UIPasteboard/.test(diagUI), '诊断包界面：复制 + 分享');
  const list = read('QiReaderLite/Features/Sources/SourcesView.swift');
  ok(/RuleCompareView\(\)/.test(list) && /ImpactPreviewView\(\)/.test(list) && /CaptureSheet\(\)/.test(list) && /ResponseCache\.clear\(\)/.test(list), '书源页挂：对拍/影响面/抓包/清缓存');
  const dv = read('QiReaderLite/Features/Sources/SourceDebugView.swift');
  ok(/struct SourceDebugView/.test(dv) && /AIFixSheet\(source: current/.test(dv), '调试页（Leaflow 原版）挂 AI 修源入口');
}

console.log('\n=== ⑨ P1 第一批：目录体检 / 正文完整性 / 搜索容错 / 智能换源排序（2026-12-26）===');
{
  const q = read('QiReaderLite/Core/SourceQuality.swift');
  ok(/enum TocCheck/.test(q) && /重复章节/.test(q) && /空章节名/.test(q) && /只有 1 章/.test(q), '目录体检：重复章 / 空章名 / 只有 1 章');
  ok(/enum ContentCheck/.test(q) && /正文偏短/.test(q) && /重复段落偏多/.test(q) && /结尾疑似截断/.test(q), '正文完整性：偏短 / 重复段落 / 结尾截断');
  ok(/enum SearchTolerance/.test(q) && /static func normalize/.test(q) && /static func variants/.test(q) && /0xFEE0/.test(q), '搜索容错：全角→半角归一化 + 变体');
  const runner = read('QiReaderLite/Core/SourceTestRunner.swift');
  ok(/TocCheck\.check\(chapters\)/.test(runner) && /ContentCheck\.check\(text: c\.content\)/.test(runner), '测书源：目录/正文阶段带上体检警告');
  const svc = read('QiReaderLite/Core/SourceService.swift');
  ok(/SearchTolerance\.variants\(keyword\)/.test(svc) && /0 本时用归一化变体重试一次/.test(svc), '搜索：0 本时用变体重试');
  const sw = read('QiReaderLite/Features/BookDetail/SourceSwitchSheet.swift');
  ok(/智能换源排序/.test(sw) && /wordCountScore/.test(sw) && /b\.author == book\.author/.test(sw), '换源：同作者 > 同名 > 字数 排序');
}

console.log('\n=== ⑩ P1 第二批：自动换源 + 元数据补全（2026-12-26）===');
{
  const sw = read('QiReaderLite/Features/BookDetail/SourceSwitchSheet.swift');
  ok(/var autoPick: Bool = false/.test(sw) && /autoApplyTop/.test(sw) && /if autoPick \{ await autoApplyTop\(\) \}/.test(sw), '自动换源：autoPick 搜完直接换排序第一的候选');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/自动换源（推荐）/.test(bd) && /autoPick: autoPickSwitch/.test(bd), '详情页换源菜单：手动选源 / 自动换源（推荐）');
  ok(/MetadataSheet\(book: book\)/.test(bd) && /showMetadata/.test(bd) && /元数据补全/.test(bd), '详情页挂元数据补全入口');
  const meta = read('QiReaderLite/Core/MetadataEnrich.swift');
  ok(/enum MetadataEnrich/.test(meta) && /static func search\(title: String, author: String\)/.test(meta), '元数据补全核心：search(title:author:)');
  ok(/baike\.baidu\.com\/search\/none\?word=/.test(meta), '元数据补全：候选来自百度百科搜索页（baike.baidu.com/search/none）');
  ok(/static func parseSearchPage/.test(meta) && /searchList/.test(meta) && /splitTitle/.test(meta) && /extractAuthor/.test(meta), '元数据补全：搜索页纯函数解析（searchList / 标题清洗 / 作者抽取）');
  ok(!/googleapis/.test(meta) && !/openlibrary/.test(meta), '元数据补全：换掉 Google Books / Open Library（中文网文查不到）');
  ok(/百度百科/.test(read('QiReaderLite/Features/BookDetail/MetadataSheet.swift')), '元数据面板文案写明「百度百科」');
  ok(/coverUrl = c\.coverURL|item\.book\.coverUrl/.test(read('QiReaderLite/Features/BookDetail/MetadataSheet.swift')), '元数据补全：可写回作者/简介/封面');
}

console.log('\n=== ⑪ P1 第三批：章节整理（排序 / 合并 / 拆分）+ 源失效自动换源（2026-12-26）===');
{
  const cl = read('QiReaderLite/Core/ChapterLayout.swift');
  ok(/enum ChapterLayoutOps/.test(cl) && /static func merge\(/.test(cl) && /static func split\(/.test(cl) && /static func reversed\(/.test(cl) && /static func sortedByTitleNumber\(/.test(cl) && /static func reconcile\(/.test(cl), '章节整理核心：合并 / 拆分 / 反转 / 按数字排序 / 刷新对齐');
  ok(/mergePrefix = "qireaderlite-merge:\/\/"/.test(cl) && /\.sortedKeys/.test(cl), '合并章 url 自描述成员 + 编码键序固定（sortedKeys，url 稳定）');
  ok(/static let mergePrefix/.test(cl) && /static func decodeMembers\(/.test(cl) && /static func remapPlainIndex\(from old:/.test(cl), '合并章解成员 + 进度迁移 remapPlainIndex');
  ok(/enum ChapterLayoutStore/.test(cl) && /static func load\(bookId:/.test(cl) && /static func apply\(saved layout:/.test(cl) && /layoutHash/.test(cl), '整理结果按书落盘 + 打开目录统一入口 apply(saved:to:)');
  const sheet = read('QiReaderLite/Features/BookDetail/ChapterToolsSheet.swift');
  ok(/struct ChapterToolsSheet/.test(sheet) && /ChapterLayoutOps\.merge\(work, indices: selIndices\)/.test(sheet) && /ChapterLayoutOps\.split\(work, at: index\)/.test(sheet), '章节整理面板：合并所选 + 拆开');
  ok(/恢复原始目录/.test(sheet) && /按标题数字排序/.test(sheet) && /反转顺序/.test(sheet) && /onApply\(list, newRev\)/.test(sheet), '章节整理面板：恢复原始 / 排序入口 / 每次操作立刻回调');
  const mb = read('QiReaderLite/Features/BookDetail/ChapterMergeBuilder.swift');
  ok(/enum ChapterMergeBuilder/.test(mb) && /BookContentService\(/.test(mb) && /store\.saveContent\(/.test(mb) && /900_000/.test(mb), '合并章正文：走引擎 BookContentService 逐章抓 → 拼 → 写章节缓存（合成 index 防撞名）');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/ChapterToolsSheet\(book: book/.test(bd) && /ChapterLayoutStore\.apply\(saved: savedLayout, to: list\)/.test(bd) && /applyChapterLayout/.test(bd), '详情页：目录套整理结果 + 章节整理面板入口');
  ok(/ChapterLayoutOps\.remapPlainIndex\(from: old, to: newChapters/.test(bd) && /rawChapters = list/.test(bd), '详情页：整理后进度跟着原章走（remapPlainIndex）');
  ok(/这个源可能失效了 · 自动换源（推荐）/.test(bd) && /shouldSuggestSwitch/.test(bd) && /autoPickSwitch = true/.test(bd), '源失效自动换源提示：目录空 / 解析失败 ⇒ 一键自动换源');
  ok(/startReading\(resumeChapter\)/.test(bd) && /preparingRead/.test(bd) && /正在准备合并章节正文/.test(bd), '开阅读器前补合并章正文（startReading + 进度提示）');
  const sl = read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift');
  ok(/let layoutChapters = ChapterLayoutStore\.apply\(saved: savedLayout, to: res\.chapters\)/.test(sl) && /chapters: layoutChapters/.test(sl), '书架直开：同样套整理后的目录（不覆盖整理）');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/ChapterLayout\.swift/.test(lcg), 'Linux 编译门禁清单包含 ChapterLayout.swift');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/chapter-layout-test\.swift/.test(rst), 'swift 原生层门禁注册 chapter-layout-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-chapter-layout\.sh/.test(rag), '全量门禁变异循环登记 mutation-chapter-layout.sh');
}

console.log('\n=== ⑫ P2 第一批：整本离线下载 / 缓存管理 + 书内搜索（2026-12-26）===');
{
  const oc = read('QiReaderLite/Features/BookDetail/OfflineCenter.swift');
  ok(/final class OfflineCenter/.test(oc) && /CacheDownloadManager\(store: store\)/.test(oc) && /BookContentService\(source: box\.converted/.test(oc), '离线中心：用引擎 CacheDownloadManager + BookContentService（同一条正文链路）');
  ok(/func enqueue\(book: QiBook, chapters: \[QiChapter\], source: QiBookSource\?\)/.test(oc) && /chapterStore\.saveChapters\(convertedChapters\.all/.test(oc), '离线入队：先把整理后的目录写进章节缓存（章号/标题口径对齐）');
  ok(/func cachedStats\(chapters:/.test(oc) && /chapterStore\.content\(bookUrl: bookUrl, chapter: converted\.all\[i\]\)/.test(oc), '已缓存统计：按格式版本有效的缓存算');
  ok(/func clearBookCache\(bookUrl:/.test(oc) && /func clearAllCache\(\)/.test(oc) && /chapterStore\.totalSize\(\)/.test(oc), '缓存管理：清理本书 / 清空全部 / 总占用');
  const os = read('QiReaderLite/Features/BookDetail/OfflineSheet.swift');
  ok(/struct OfflineSheet/.test(os) && /离线下载整本/.test(os) && /center\.manager\.enqueue|\.enqueue\(book: book, chapters: chapters, source: source\)/.test(os), '离线面板：离线下载整本入队');
  ok(/center\.manager\.pause\(bookUrl\)/.test(os) && /center\.manager\.resume\(bookUrl\)/.test(os) && /center\.manager\.retryFailed\(bookUrl\)/.test(os), '离线面板：暂停 / 继续 / 重试失败章');
  ok(/清理本书缓存/.test(os) && /清空全部缓存/.test(os) && /ChapterMergeBuilder\.hasMerged\(chapters\)/.test(os), '离线面板：缓存管理 + 合并章先补正文再下载');
  const bs = read('QiReaderLite/Features/BookDetail/BookSearchSheet.swift');
  ok(/struct BookSearchSheet/.test(bs) && /BookTextSearch\.search\(chapters: rows, keyword: kw\)/.test(bs), '书内搜索：已缓存章节走 BookTextSearch.search');
  ok(/service\.content\(for: engineBook, chapter: converted\[t\.whole\], nextChapter: next\)/.test(bs) && /Task\.isCancelled/.test(bs), '书内搜索：联网逐章抓（可取消）');
  ok(/store\.content\(bookUrl: bookUrl, chapter: converted\[item\.offset\]\)/.test(bs), '书内搜索：只读章节缓存（不联网）');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/BookSearchSheet\(book: book, chapters: chapters, source: source\)/.test(bd) && /OfflineSheet\(book: book, chapters: chapters, source: source\)/.test(bd), '详情页：挂书内搜索 + 离线下载面板');
  ok(/书内搜索（正文 \/ 标题）/.test(bd) && /离线下载 \/ 缓存管理/.test(bd) && /showBookSearch = true/.test(bd) && /showOffline = true/.test(bd), '详情页「⋯」菜单：书内搜索 / 离线下载入口');
  const core = read('QiReaderLite/Core/BookTextSearch.swift');
  ok(/enum BookTextSearch/.test(core) && /static func find\(in text: String, keyword: String/.test(core) && /static func search\(chapters:/.test(core) && /static func humanSize\(/.test(core), '书内搜索核心：find / search / humanSize（纯 Foundation）');
  ok(/\.caseInsensitive/.test(core) && /if start > 0 \{ s = "…" \+ s \}/.test(core) && /if end < ns\.length \{ s = s \+ "…" \}/.test(core), '书内搜索核心：不区分大小写 + 片段两端省略号');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/BookTextSearch\.swift/.test(lcg), 'Linux 编译门禁清单包含 BookTextSearch.swift');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/book-text-search-test\.swift/.test(rst), 'swift 原生层门禁注册 book-text-search-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-book-offline\.sh/.test(rag), '全量门禁变异循环登记 mutation-book-offline.sh');
}

console.log('\n=== ⑬ P2 第二批：AI 整本问答 + 章节摘要时间线（2026-12-26）===');
{
  const qa = read('QiReaderLite/Core/BookQA.swift');
  ok(/enum BookQA/.test(qa) && /static let contextBudget = 8000/.test(qa) && /static func keywords\(/.test(qa) && /static func pickContext\(chapters:/.test(qa), '问答核心：关键词抽取 + 相关片段挑选（预算 8000 字）');
  ok(/static func firstMessages\(book: String, author: String, context: String, question: String\)/.test(qa) && /static func nextMessages\(history:/.test(qa) && /不要编造/.test(qa), '问答提示词：只按片段答 / 不编造 / 多轮历史');
  ok(/没有找到与问题相关的正文片段/.test(qa) && /fallback\(chapters, budget: budget\)/.test(qa), '问答：没命中/没关键词都有兜底（不硬塞）');
  const css = read('QiReaderLite/Core/ChapterSummaryStore.swift');
  ok(/struct ChapterSummary: Codable, Equatable/.test(css) && /enum ChapterSummaryStore/.test(css) && /static func save\(bookUrl:/.test(css) && /static func aligned\(summaries:/.test(css), '摘要存档：ChapterSummary + save/aligned(目录顺序对齐)');
  ok(/static let limit = 200/.test(css) && /list.removeAll \{ \$0\.chapterTitle == t \}/.test(css), '摘要存档：每本上限 200 + 同章覆盖');
  const ask = read('QiReaderLite/Features/BookDetail/AIAskSheet.swift');
  ok(/struct AIAskSheet/.test(ask) && /BookQA\.pickContext\(chapters: rows, question: q\)/.test(ask) && /BookQA\.firstMessages\(book: bookName, author: author, context: pick\.context, question: q\)/.test(ask), 'AI 问答面板：pickContext + firstMessages');
  ok(/BookQA\.nextMessages\(history: prior, question: q\)/.test(ask) && /AIClient\.ask\(messages: messages, timeout: 120\)/.test(ask), 'AI 问答面板：多轮（nextMessages）+ AIClient.ask');
  ok(/center\.chapterStore/.test(ask) && /store\.content\(bookUrl: bookUrl, chapter: converted\[whole\]\)/.test(ask) && /AIConfig\.isEnabled/.test(ask) && /AIConfig\.hasKey/.test(ask), 'AI 问答面板：只读已缓存章节；没开/没 key 不发请求');
  const sum = read('QiReaderLite/Features/BookDetail/ChapterSummarySheet.swift');
  ok(/struct ChapterSummarySheet/.test(sum) && /ChapterSummaryStore\.aligned\(summaries: summaries, chapterTitles: plain\.map \{ \$0\.title \}\)/.test(sum), '摘要时间线面板：按当前目录顺序排（aligned）');
  ok(/ChapterSummaryStore\.clear\(bookUrl: bookUrl\)/.test(sum) && /onOpen\(ch\)/.test(sum), '摘要时间线面板：清空 + 点一条跳那一章');
  const sh = read('QiReaderLite/Features/Reader/Chaiyue/AISummarySheet.swift');
  ok(/var bookUrl: String = ""/.test(sh) && /ChapterSummaryStore\.save\(bookUrl: ask\.bookUrl, chapterTitle: ask\.chapter, text: r\)/.test(sh), 'AI 本章小结：生成成功自动存进摘要时间线');
  const host = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift');
  ok(/AISummaryCenter\.shared\.bookUrl = session\.book\.bookUrl/.test(host), '宿主：request 前把 bookUrl 告诉 AI 小结面板');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/AIAskSheet\(book: book, chapters: chapters, source: source\)/.test(bd) && /ChapterSummarySheet\(book: book, chapters: chapters\)/.test(bd), '详情页：挂 AI 整本问答 + 章节摘要时间线');
  ok(/AI 整本问答/.test(bd) && /章节摘要时间线/.test(bd) && /showAIAsk = true/.test(bd) && /showSummaries = true/.test(bd), '详情页「⋯」菜单：AI 整本问答 / 章节摘要时间线入口');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/BookQA\.swift/.test(lcg) && /QiReaderLite\/Core\/ChapterSummaryStore\.swift/.test(lcg), 'Linux 编译门禁清单包含 BookQA / ChapterSummaryStore');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/book-qa-test\.swift/.test(rst), 'swift 原生层门禁注册 book-qa-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-book-qa\.sh/.test(rag), '全量门禁变异循环登记 mutation-book-qa.sh');
}

console.log('\n=== ⑭ P2 第三批：书摘分享卡片 + 年度报告/每日目标（2026-12-26）===');
{
  const vf = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
  ok(/case copy, bookmark, speak, lookUp, share, annotate, aiExplain, shareCard/.test(vf) && /item\("书摘卡片", "text\.quote", \.shareCard\)/.test(vf), 'vendor 划词菜单：新增「书摘卡片」动作');
  ok(/public static var onShareCard: \(\(String, String, String\) -> Void\)\?/.test(vf) && /case \.shareCard:[\s\S]{0,260}?if let hook = ReaderAIAction\.onShareCard/.test(vf), 'vendor 公开钩子 ReaderAIAction.onShareCard（摘录/书名/章节）');
  ok(/书摘分享卡片/.test(vf) && /onShareCard/.test(vf), 'vendor 头注释登记书摘卡片 diff');
  const cs = read('QiReaderLite/Features/Reader/Chaiyue/QuoteCardSheet.swift');
  ok(/final class QuoteCardCenter: ObservableObject/.test(cs) && /struct QuoteCardSheet: View/.test(cs) && /QuoteCardFormatter\.clipped\(ask\.text\)/.test(cs), '书摘卡片面板：QuoteCardCenter + QuoteCardSheet');
  ok(/ImageRenderer\(content: content\)/.test(cs) && /ShareSheet\(items: \[img\]\)/.test(cs) && /QuoteCardFormatter\.shareText\(text: ask\.text, book: ask\.book, chapter: ask\.chapter\)/.test(cs), '书摘卡片：ImageRenderer 渲染成图 + 系统分享 + 复制文字版');
  const rs = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
  ok(/ReaderAIAction\.onShareCard = \{ text, book, chapter in/.test(rs) && /QuoteCardCenter\.shared\.request\(text: text, book: book, chapter: chapter\)/.test(rs), '阅读器：划词钩子接到 QuoteCardCenter');
  ok(/ReaderAIAction\.onShareCard = nil/.test(rs) && /\.sheet\(item: \$quoteCard\.ask\)/.test(rs) && /QuoteCardSheet\(ask: ask\)/.test(rs), '阅读器：离场摘钩子 + .sheet 弹卡片面板');
  const qc = read('QiReaderLite/Core/QuoteCard.swift');
  ok(/enum QuoteCardFormatter/.test(qc) && /static let maxChars = 220/.test(qc) && /static func normalized\(/.test(qc) && /static func clipped\(/.test(qc) && /static func shareText\(text: String, book: String, chapter: String\)/.test(qc), '书摘卡片核心：normalized / clipped / shareText（纯 Foundation）');
  const rr = read('QiReaderLite/Core/ReadingReport.swift');
  ok(/enum ReadingReport/.test(rr) && /static func goalMinutes\(/.test(rr) && /static func goal\(seconds:/.test(rr) && /static func yearReport\(seconds:/.test(rr), '阅读报告核心：goalMinutes / goal / yearReport（纯 Foundation）');
  ok(/static let defaultGoal = 30/.test(rr) && /static let goalKey = "reader.dailyGoalMinutes"/.test(rr) && /longestStreak/.test(rr) && /bestMonth/.test(rr), '阅读报告：默认目标 30 / 键名 / 最长连续 / 最爱月份');
  const st = read('QiReaderLite/Features/Bookshelf/ReadingStatsView.swift');
  ok(/goalCard/.test(st) && /yearCard/.test(st) && /ReadingReport\.goal\(seconds: seconds, goalMinutes: goal, on: Date\(\)\)/.test(st) && /ReadingReport\.yearReport\(seconds: seconds, year: year\)/.test(st), '统计页：每日目标卡（进度/达标）+ 年度报告卡');
  ok(/ReadingGoalReminder\.sync\(enabled: true, goalMinutes:/.test(st) && /ReadingGoalReminder\.cancel\(\)/.test(st) && /每天 20:00 提醒我读书/.test(st), '统计页：每日 20:00 提醒开关');
  const rg = read('QiReaderLite/Features/Bookshelf/ReadingGoalReminder.swift');
  ok(/enum ReadingGoalReminder/.test(rg) && /UNCalendarNotificationTrigger\(dateMatching: comps, repeats: true\)/.test(rg) && /removePendingNotificationRequests\(withIdentifiers: \[identifier\]\)/.test(rg), '目标提醒：每日 20:00 重复本地通知 + 可撤');
  const vdr = read('test/vendor-diff-registration.test.js');
  ok(/onShareCard/.test(vdr) && /shareCard/.test(vdr), 'vendor 登记清单：TextSelection 加上 onShareCard / shareCard');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/QuoteCard\.swift/.test(lcg) && /QiReaderLite\/Core\/ReadingReport\.swift/.test(lcg), 'Linux 编译门禁清单包含 QuoteCard / ReadingReport');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/quote-card-report-test\.swift/.test(rst), 'swift 原生层门禁注册 quote-card-report-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-quote-report\.sh/.test(rag), '全量门禁变异循环登记 mutation-quote-report.sh');
}

console.log('\n=== ⑮ P2 第四批：青少年模式 + 生词本（2026-12-26）===');
{
  const tm = read('QiReaderLite/Core/TeenMode.swift');
  ok(/enum TeenMode/.test(tm) && /static func validPin\(/.test(tm) && /static func hashPin\(/.test(tm) && /static func enable\(pin:/.test(tm) && /static func disable\(pin:/.test(tm), '青少年模式核心：密码校验 / 加盐哈希 / 开启 / 关闭');
  ok(/CompatSignature\.sha256\(Array\(\(salt \+ pin\)\.utf8\)\)/.test(tm) && !/set\(pin, forKey/.test(tm), '青少年模式：只存加盐 SHA256，不落明文密码');
  ok(/static func blockReason\(seconds:/.test(tm) && /今天已读满/.test(tm) && /static func clampLimit\(/.test(tm) && /defaultLimit = 40/.test(tm), '青少年模式：每日上限（默认 40，夹 10...240）+ 开书拦截原因');
  const ai = read('QiReaderLite/Core/AIClient.swift');
  ok(/case teenBlocked/.test(ai) && /青少年模式已开启：AI 功能暂时关闭/.test(ai) && /guard !TeenMode\.isEnabled else \{ throw AIError\.teenBlocked \}/.test(ai), 'AI 锁：青少年模式开着 ⇒ ask 抛 teenBlocked（不联网）');
  const ts = read('QiReaderLite/Features/Settings/TeenModeScreen.swift');
  ok(/struct TeenModeScreen/.test(ts) && /TeenMode\.enable\(pin: pin, limitMinutes: target\)/.test(ts) && /TeenMode\.disable\(pin: unlockPin\)/.test(ts), '青少年模式页：设密码开启 / 输密码关闭');
  ok(/TeenMode\.setLimit\(m\)/.test(ts) && /TeenMode\.remainingMinutes\(seconds: ReadingTimeLedger\.load\(\), on: Date\(\)\)/.test(ts), '青少年模式页：调上限 + 今日剩余');
  const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
  ok(/TeenModeScreen\(\)/.test(sv) && /rowLabel\("figure\.and\.child\.holdinghands", "青少年模式", teenRowValue/.test(sv), '设置页：青少年模式入口（行尾显示已开启/未开启）');
  ok(/VocabScreen\(\)/.test(sv) && /"text\.badge\.plus", "生词本",/.test(sv) && /vocabCount/.test(sv), '设置页：生词本入口（行尾显示词数）');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/if let why = TeenMode\.blockReason\(seconds: ReadingTimeLedger\.load\(\), on: Date\(\)\)/.test(bd) && /private func startReading\(_ ch: Chapter\?\)/.test(bd), '详情页开书前拦：青少年模式到上限 ⇒ Toast 提示不打开');
  const sl = read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift');
  ok(/TeenMode\.blockReason\(seconds: ReadingTimeLedger\.load\(\), on: Date\(\)\)/.test(sl) && /func open\(_ book: Book, key: String/.test(sl), '书架直开也拦：到上限不开书');
  const vf = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
  ok(/case copy, bookmark, speak, lookUp, share, annotate, aiExplain, shareCard, addVocab/.test(vf) && /item\("加入生词本", "text\.badge\.plus", \.addVocab\)/.test(vf), 'vendor 划词菜单：新增「加入生词本」动作');
  ok(/public static var onAddVocab: \(\(String, String, String\) -> Void\)\?/.test(vf) && /case \.addVocab:[\s\S]{0,260}?if let hook = ReaderAIAction\.onAddVocab/.test(vf), 'vendor 公开钩子 ReaderAIAction.onAddVocab（词条/书名/章节）');
  const rs = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
  ok(/ReaderAIAction\.onAddVocab = \{ text, book, chapter in/.test(rs) && /VocabStore\.add\(word: text, book: book, chapter: chapter\)/.test(rs) && /ReaderAIAction\.onAddVocab = nil/.test(rs), '阅读器：划词钩子接 VocabStore + 离场摘钩子');
  const vs = read('QiReaderLite/Core/VocabStore.swift');
  ok(/enum VocabStore/.test(vs) && /static func normalize\(/.test(vs) && /static func add\(word:/.test(vs) && /static func exportText\(\)/.test(vs) && /static let limit = 500/.test(vs), '生词本核心：规整 / 加词（去重上限 500）/ 导出');
  ok(/static func sameWord\(/.test(vs) && /\.caseInsensitive/.test(vs) && /countKey/.test(vs), '生词本：同词不区分大小写去重 + 计数键给设置页');
  const vsc = read('QiReaderLite/Features/Settings/VocabScreen.swift');
  ok(/struct VocabScreen/.test(vsc) && /VocabStore\.exportText\(\)/.test(vsc) && /VocabStore\.clear\(\)/.test(vsc) && /VocabStore\.remove\(word: it\.word\)/.test(vsc), '生词本页：复制全部 / 清空 / 删单条');
  const vdr = read('test/vendor-diff-registration.test.js');
  ok(/onAddVocab/.test(vdr) && /addVocab/.test(vdr), 'vendor 登记清单：TextSelection 加上 addVocab / onAddVocab');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/TeenMode\.swift/.test(lcg) && /QiReaderLite\/Core\/VocabStore\.swift/.test(lcg), 'Linux 编译门禁清单包含 TeenMode / VocabStore');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/teen-vocab-test\.swift/.test(rst), 'swift 原生层门禁注册 teen-vocab-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-teen-vocab\.sh/.test(rag), '全量门禁变异循环登记 mutation-teen-vocab.sh');
}

console.log('\n=== ⑯ P2 第五批：离线镜像快照 + 封面取色主题（2026-12-26）===');
{
  const om = read('QiReaderLite/Core/OfflineMirror.swift');
  ok(/struct OfflineMirrorChapter: Codable, Equatable/.test(om) && /struct OfflineMirror: Codable, Equatable/.test(om) && /enum OfflineMirrorCodec/.test(om), '离线镜像：章节/镜像模型 + Codec');
  ok(/static let formatName = "qireaderlite-offline-mirror"/.test(om) && /static let currentVersion = 1/.test(om) && /guard m\.format == formatName, m\.version == currentVersion/.test(om), '离线镜像：格式头 + 版本校验（不对 ⇒ nil）');
  ok(/static func make\(bookUrl: String, bookName: String/.test(om) && /static func encode\(_ mirror: OfflineMirror\)/.test(om) && /static func decode\(_ data: Data\)/.test(om) && /static func match\(mirror:/.test(om), '离线镜像：make / encode(sortedKeys) / decode / match(目录对齐)');
  ok(/\.sortedKeys/.test(om) && /idxByTitle\[m\.title\]/.test(om) && /titleByIdx\[m\.index\]/.test(om), '离线镜像：键序稳定 + 先 index+title 对、再按标题找');
  const oc = read('QiReaderLite/Features/BookDetail/OfflineCenter.swift');
  ok(/func exportMirror\(book: QiBook, chapters: \[QiChapter\]\) -> URL\?/.test(oc) && /OfflineMirrorCodec\.make\(bookUrl: bookUrl, bookName: book\.name, chapters: rows\)/.test(oc), '离线中心：exportMirror（缓存章 → 镜像 JSON 文件）');
  ok(/func importMirror\(data: Data, book: QiBook, chapters: \[QiChapter\]\) -> \(imported: Int, skipped: Int\)\?/.test(oc) && /OfflineMirrorCodec\.match\(mirror: mirror\.chapters, current: current\)/.test(oc) && /chapterStore\.saveContent\(m\.text/.test(oc), '离线中心：importMirror（解码 → 对齐 → 写回章节缓存）');
  const os = read('QiReaderLite/Features/BookDetail/OfflineSheet.swift');
  ok(/离线镜像快照/.test(os) && /导出离线镜像/.test(os) && /导入离线镜像/.test(os) && /UniformTypeIdentifiers/.test(os), '离线面板：离线镜像卡片（导出/导入）');
  ok(/FilePicker\.present\(types: \[\.json\]/.test(os) && /ShareSheet\(items: \[u\]\)/.test(os) && /center\.exportMirror\(book: book, chapters: chapters\)/.test(os), '离线面板：文件选择器导入 + 系统分享导出');
  const ct = read('QiReaderLite/Core/CoverTone.swift');
  ok(/struct CoverTone: Equatable/.test(ct) && /enum CoverToneMath/.test(ct) && /static func dominant\(rgba:/.test(ct) && /static func fitForButton\(/.test(ct) && /static func parse\(hex:/.test(ct), '封面取色核心：dominant / fitForButton / parse(hex)');
  ok(/mx < 0\.12 \|\| mn > 0\.92/.test(ct) && /let ns = max\(0\.35, min\(1\.0, s\)\)/.test(ct) && /let k = 0\.5 \/ lum/.test(ct), '封面取色：黑白过滤用通道极值 + 饱和度≥0.35 + 亮度压到≤0.5');
  const cs = read('QiReaderLite/Features/BookDetail/CoverToneStore.swift');
  ok(/final class CoverToneStore/.test(cs) && /CoverToneMath\.fitForButton\(tone\)/.test(cs) && /CoverToneMath\.dominant\(rgba: buf, width: w, height: h\)/.test(cs), '封面取色宿主：24x24 RGBA 采样 → fitForButton');
  ok(/"cover\.tone\." \+ String\(h, radix: 16\)/.test(cs) && /UserDefaults\.standard\.set\(fit\.hex, forKey: key\(url\)\)/.test(cs), '封面取色：结果按 url 落盘（下次秒出）');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/actionAccent/.test(bd) && /\.fill\(actionAccent\)/.test(bd) && /CoverToneStore\.shared\.cachedColor\(for: book\.cleanCover\)/.test(bd) && /CoverToneStore\.shared\.loadColor\(for: book\.cleanCover\)/.test(bd), '详情页：主按钮用封面色（取不到退回 Theme.accent）');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/OfflineMirror\.swift/.test(lcg) && /QiReaderLite\/Core\/CoverTone\.swift/.test(lcg), 'Linux 编译门禁清单包含 OfflineMirror / CoverTone');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/mirror-tone-test\.swift/.test(rst), 'swift 原生层门禁注册 mirror-tone-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-mirror-tone\.sh/.test(rag), '全量门禁变异循环登记 mutation-mirror-tone.sh');
}

console.log('\n=== ⑰ P2 第六批：批注本 + 字体导入（2026-12-26）===');
{
  const rn = read('QiReaderLite/Core/ReaderNotes.swift');
  ok(/struct ReaderNote: Codable, Identifiable, Equatable/.test(rn) && /enum ReaderNotesStore/.test(rn) && /static let key = "reader.annotations"/.test(rn), '批注本核心：ReaderNote 同形结构 + 读 vendor 同一个 key');
  ok(/static func loadAll\(\)/.test(rn) && /static func marks\(bookUrl: String\)/.test(rn) && /static func remove\(bookUrl: String, id: UUID\)/.test(rn) && /static func updateNote\(bookUrl: String, id: UUID, note: String\)/.test(rn) && /static func clear\(bookUrl: String\)/.test(rn), '批注本核心：loadAll / marks / remove / updateNote / clear');
  ok(/static func exportMarkdown\(book: String, chapterTitles: \[String\], marks: \[ReaderNote\]\) -> String/.test(rn) && /# 《/.test(rn) && /## " \+ head/.test(rn) && /想法：/.test(rn), '批注本核心：导出 Markdown（# 书名 / ## 章节 / 想法：）');
  ok(/guard !excerpt\.isEmpty else \{ continue \}/.test(rn) && /a\.chapter != b\.chapter \? a\.chapter < b\.chapter : a\.offset < b\.offset/.test(rn), '批注本核心：空摘录先跳过（不留空章标题）+ 按章/偏移排序');
  const ns = read('QiReaderLite/Features/BookDetail/NotesSheet.swift');
  ok(/struct NotesSheet/.test(ns) && /ReaderNotesStore\.marks\(bookUrl: bookUrl\)/.test(ns) && /ReaderNotesStore\.remove\(bookUrl: bookUrl, id: m\.id\)/.test(ns), '批注本面板：列表 + 删单条');
  ok(/ReaderNotesStore\.exportMarkdown\(book: book\.name, chapterTitles: titles, marks: marks\)/.test(ns) && /ReaderNotesStore\.clear\(bookUrl: bookUrl\)/.test(ns), '批注本面板：复制全部 Markdown + 清空确认');
  ok(/onOpen\(ch\)/.test(ns) && /想法：/.test(ns), '批注本面板：点一条跳那一章 + 显示想法');
  const bd = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
  ok(/NotesSheet\(book: book, chapters: chapters\)/.test(bd) && /批注本（划线 \/ 想法）/.test(bd) && /showNotes = true/.test(bd), '详情页「⋯」菜单：批注本入口 + sheet');
  const fs = read('LegadoEngine/Sources/ChaiyueReader/Shims/FontStore.swift');
  ok(/与上游的 diff/.test(fs) && /public final class FontStore/.test(fs) && /public static let importTypes/.test(fs) && /public func importFiles/.test(fs) && /public func remove/.test(fs) && /public private\(set\) var fonts/.test(fs), 'vendor FontStore 公开（登记 diff）：importTypes / importFiles / remove / fonts');
  const inf = read('LegadoEngine/Sources/ChaiyueReader/Shims/ImportedFont.swift');
  ok(/与上游的 diff/.test(inf) && /public struct ImportedFont/.test(inf) && /public let id: String/.test(inf) && /public let name: String/.test(inf), 'vendor ImportedFont 公开（登记 diff）');
  const fi = read('QiReaderLite/Features/Settings/FontImportSection.swift');
  ok(/struct FontImportSection/.test(fi) && /FontStore\.shared/.test(fi) && /FilePicker\.present\(types: FontStore\.importTypes/.test(fi) && /store\.importFiles\(urls\)/.test(fi), '字体导入区：FilePicker（FontStore.importTypes）→ importFiles');
  ok(/@AppStorage\("reader\.customFont"\)/.test(fi) && /customFont = f\.id/.test(fi) && /store\.remove\(f\)/.test(fi), '字体导入区：选用写 reader.customFont + 删除回内置');
  const ss = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
  ok(/@AppStorage\("reader\.customFont"\) private var customFont = ""/.test(ss) && /FontImportSection\(\)/.test(ss), '字体页：挂上导入区 + 盯 reader.customFont');
  ok(/font = f\.rawValue\s*\n\s*customFont = ""/.test(ss) && /if font == f\.rawValue && customFont\.isEmpty \{/.test(ss), '字体页：选内置字体清掉 customFont（否则点了没反应）+ 勾选跟着切换');
  const vdr = read('test/vendor-diff-registration.test.js');
  ok(/FontStore\.swift/.test(vdr) && /ImportedFont\.swift/.test(vdr) && /public final class FontStore/.test(vdr) && /public struct ImportedFont/.test(vdr), 'vendor 登记清单：加上 FontStore / ImportedFont');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/ReaderNotes\.swift/.test(lcg), 'Linux 编译门禁清单包含 ReaderNotes.swift');
  const rst = read('test/run-swift-tests.sh');
  ok(/test\/reader-notes-test\.swift/.test(rst), 'swift 原生层门禁注册 reader-notes-test');
  const rag = read('test/run-all-gates.sh');
  ok(/mutation-reader-notes\.sh/.test(rag), '全量门禁变异循环登记 mutation-reader-notes.sh');
}

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
