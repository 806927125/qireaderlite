#!/usr/bin/env node
/**
 * 门禁：P3 剩余六项（build 1044）
 *
 *   ① 限速与反爬（Core/RateLimitPolicy.swift + HostPacer）
 *   ② 实验室 / 灰度开关（Core/LabsFlags.swift）
 *   ③ 网页调试器（Core/WebDebugLog.swift + WebDebuggerView）
 *   ④ 书源模板库（Core/SourceTemplates.swift + Resources/SourceTemplates.json）
 *   ⑤ 广告模式学习（Core/AdPatternLearner.swift + AdLearningView）
 *   ⑥ JS 沙盒权限（Core/JSSandboxPolicy.swift + VideoJSRuntime 真的拦）
 *   ⑦ 定时巡检（Core/SourcePatrol.swift + SourcePatrolCenter）
 *   ⑧ 接线：BookSource.concurrentRate / SourceStore / 设置页 / 书源页 / 影视首页 / 图片引擎
 *   ⑨ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 限速与反爬 ──');
const rate = read('QiReaderLite/Core/RateLimitPolicy.swift');
ok(/static let intervalKey = "rateLimit\.intervalMs"/.test(rate)
   && /static let cooldownEnabledKey = "rateLimit\.cooldownEnabled"/.test(rate)
   && /static let imagePacingKey = "rateLimit\.imagePacing"/.test(rate)
   && /static let videoPacingKey = "rateLimit\.videoPacing"/.test(rate), '键名固定（interval / cooldown / imagePacing / videoPacing）');
ok(/static let intervalChoices = \[0, 500, 1000, 2000, 3000\]/.test(rate), '五档间隔（0 / 0.5 / 1 / 2 / 3 秒）');
ok(/static func concurrentRate\(forIntervalMs ms: Int\) -> String \{ String\(clampInterval\(ms\)\) \}/.test(rate), '并发率字符串 = n 毫秒（引擎 concurrentRate 语义）');
ok(/static func needsFill\(existing: String\?\) -> Bool/.test(rate) && /return t\.isEmpty \|\| t == "0"/.test(rate), 'needsFill：没设 / 空 / 0 才补');
ok(/static func fillPlan\(sources: \[\(url: String, existing: String\)/.test(rate) || /static func fillPlan\(sources: \[\(url: String, existing: String\?\)\]\) -> \[String\]/.test(rate), 'fillPlan 只挑没设的源（不覆盖站方设置）');
ok(/defaults\.object\(forKey: cooldownEnabledKey\) == nil \? true/.test(rate), '反爬冷却默认开');
ok(/code == 403 \|\| code == 429 \|\| code == 503/.test(rate), '反爬状态码：403 / 429 / 503');
ok(/static func backoffSeconds\(streak: Int, base: Int\) -> Int/.test(rate) && /v = min\(maxCooldownSeconds, v \* 2\)/.test(rate), '冷却退避：连挂翻倍、封顶 600');
ok(/final class HostPacer: @unchecked Sendable/.test(rate) && /func waitMs\(host: String, now: Date = Date\(\)\) -> Int/.test(rate), 'HostPacer：每主机要等多久');
ok(/func pace\(host: String\)/.test(rate) && /func waitTurn\(host: String\) async/.test(rate), '同步 / 异步两种礼让');
ok(/func noteResponse\(host: String, statusCode: Int, now: Date = Date\(\)\) -> Int/.test(rate), '记响应触发冷却');

console.log('── ② 实验室 / 灰度开关 ──');
const labs = read('QiReaderLite/Core/LabsFlags.swift');
ok(/static let prefix = "labs\."/.test(labs) && /static func key\(_ id: String\) -> String \{ prefix \+ id \}/.test(labs), '键名 labs.<id>');
const labIds = ['rateLimit', 'sourcePatrol', 'sourceTemplates', 'adLearning', 'webDebugger', 'jsSandbox'];
ok(labIds.every((id) => labs.includes('id: "' + id + '"')), '六个开关都在（限速/巡检/模板库/广告学习/网页调试器/JS 沙盒）');
ok((labs.match(/defaultOn: true/g) || []).length === 6, '默认全开（关闭是用户自己选的）');
ok(/static func isOn\(_ id: String, defaults: UserDefaults = \.standard\) -> Bool/.test(labs), 'isOn 读键 / 回落默认');
ok(/static func resetAll\(defaults: UserDefaults = \.standard\)/.test(labs) && /defaults\.removeObject\(forKey: key\(f\.id\)\)/.test(labs), 'restore 默认 = 删掉覆盖');

console.log('── ③ 网页调试器 ──');
const wdl = read('QiReaderLite/Core/WebDebugLog.swift');
ok(/struct WebDebugEntry: Codable, Hashable, Identifiable/.test(wdl) && /enum Kind: String, Codable \{ case console, error, request \}/.test(wdl), '三类条目：日志 / 报错 / 请求');
ok(/static let maxEntries = 400/.test(wdl) && /if list\.count > maxEntries \{ list\.removeLast\(list\.count - maxEntries\) \}/.test(wdl), '上限 400 条');
ok(/static func summary\(_ entries: \[WebDebugEntry\]\) -> String/.test(wdl) && /static func export\(_ entries: \[WebDebugEntry\], url: String = ""\) -> String/.test(wdl), '摘要 / 导出');
ok(/case \.request:\s*\n\s*let code = e\.status > 0 \? String\(e\.status\) : "失败"/.test(wdl), '请求行有状态码（0 = 失败）');
const wdv = read('QiReaderLite/Features/Sources/WebDebuggerView.swift');
ok(/struct WebDebuggerView: View/.test(wdv) && /struct DebugWebView: UIViewRepresentable/.test(wdv), '界面 + WKWebView 包装都在');
ok(/WKWebView\(frame: \.zero, configuration: config\)/.test(wdv) && /window\.webkit\.messageHandlers\.dbg\.postMessage/.test(wdv), 'WKWebView + messageHandler（dbg）');
ok(/console\[lv\] = function/.test(wdv) && /window\.addEventListener\('error'/.test(wdv), '注入 console / error 钩子');
ok(/window\.fetch = function/.test(wdv) && /XMLHttpRequest\.prototype\.open/.test(wdv), '注入 fetch / XHR 钩子（带状态码 / 耗时）');
ok(/UIPasteboard\.general\.string = WebDebugLog\.export\(entries, url: pageURL\)/.test(wdv), '整份日志能复制');

console.log('── ④ 书源模板库 ──');
const st = read('QiReaderLite/Core/SourceTemplates.swift');
ok(/struct SourceTemplate: Codable, Hashable, Identifiable/.test(st), 'SourceTemplate 模型');
ok(/static func decode\(_ data: Data\) -> \[SourceTemplate\]\?/.test(st) && /static let bundled: \[SourceTemplate\]/.test(st), '资源解析 + 打包资源读取');
ok(/static func validate\(_ template: SourceTemplate\) -> \[String\]/.test(st) && /for key in \["bookSourceName", "bookSourceUrl", "ruleSearch", "ruleToc", "ruleContent"\]/.test(st), '自检：必填字段在 + bookSourceUrl 不空');
ok(/static func matching\(_ keyword: String, in list: \[SourceTemplate\]\? = nil\) -> \[SourceTemplate\]/.test(st), '按关键词搜');
const tplRaw = read('QiReaderLite/Resources/SourceTemplates.json');
let tplDoc = null;
try { tplDoc = JSON.parse(tplRaw); } catch (e) { tplDoc = null; }
ok(!!tplDoc && Array.isArray(tplDoc.templates), 'Resources/SourceTemplates.json 能解析');
const tpls = (tplDoc && tplDoc.templates) || [];
ok(tpls.length === 6, '六套模板（实际 ' + tpls.length + '）');
ok(new Set(tpls.map((t) => t.id)).size === tpls.length, '模板 id 不重复');
let allGood = true; const badNotes = [];
for (const t of tpls) {
  if (!t.id || !t.name || !t.site || !t.summary || !t.json || !Array.isArray(t.tips) || t.tips.length === 0) { allGood = false; badNotes.push(t.id + ': 缺字段/没 tips'); continue; }
  let inner = null;
  try { inner = JSON.parse(t.json); } catch (e) { allGood = false; badNotes.push(t.id + ': 骨架不是 JSON'); continue; }
  for (const key of ['bookSourceName', 'bookSourceUrl', 'ruleSearch', 'ruleToc', 'ruleContent']) {
    if (inner[key] === undefined) { allGood = false; badNotes.push(t.id + ': 缺 ' + key); }
  }
  if (typeof inner.bookSourceUrl !== 'string' || !inner.bookSourceUrl.trim()) { allGood = false; badNotes.push(t.id + ': 域名是空的'); }
}
ok(allGood, '每套模板：字段全 + 骨架 JSON 合法 + 必填项在', badNotes.join('；'));
ok(tpls.every((t) => t.json.indexOf('Legado') === -1) && tpls.every((t) => t.tips.length >= 2), '模板里不出现引擎名，且每套至少 2 条提示');
const stv = read('QiReaderLite/Features/Sources/SourceTemplateLibraryView.swift');
ok(/struct SourceTemplateLibraryView: View/.test(stv) && /SourceTemplates\.matching\(keyword\)/.test(stv), '模板列表页（能搜）');
ok(/struct SourceTemplateDetailSheet: View/.test(stv) && /SourceTemplates\.validate\(template\)/.test(stv), '模板详情页（自检 + 提示）');
// ⭐⭐⭐ 2026-12-28（build 1059）：导入解析不许写存档（archive:false）+ 元组解包
ok(/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(stv)
   && /BookSourceParser\.parse\(data, archive: false\)/.test(stv), '能导入为书源（解析不碰存档 + 元组解包）');

console.log('── ⑤ 广告模式学习 ──');
const ad = read('QiReaderLite/Core/AdPatternLearner.swift');
ok(/static let defaultMinChapters = 3/.test(ad) && /static let defaultMinLength = 6/.test(ad), '默认 ≥3 章、行长 ≥6 字');
ok(/static func learn\(chapters: \[String\], minChapters: Int = defaultMinChapters,/.test(ad), 'learn 按章统计（同章去重）');
ok(/static func strip\(_ text: String, patterns: \[String\]\) -> String/.test(ad) && /line == \$0 \|\| line\.contains\(\$0\)/.test(ad), 'strip：整行等于 / 包含模式 ⇒ 删整行');
ok(/static func merge\(_ existing: \[String\], _ learned: \[String\], limit: Int = maxPatterns\) -> \[String\]/.test(ad), 'merge 去重封顶');
ok(/static func cleaningRule\(patterns: \[String\]\) -> String/.test(ad) && /return "##\(\?:\^\|/.test(ad.replace(/\\n/g, '\\n')), 'cleaningRule 生成 ##正则## 净化规则');
ok(/enum AdPatternStore/.test(ad) && /static func key\(_ owner: String\) -> String \{ "adPatterns\." \+ owner \}/.test(ad), '按来源存（adPatterns.<owner>）');
const adv = read('QiReaderLite/Features/Sources/AdLearningView.swift');
ok(/struct AdLearningView: View/.test(adv) && /OfflineCenter\.shared\.chapterStore/.test(adv), '界面读离线缓存（章节 + 正文）');
ok(/chapterStore\.loadChapters\(bookUrl: bookUrl\)/.test(adv) && /chapterStore\.content\(bookUrl: bookUrl, chapter: c\)/.test(adv), '拿已缓存的章 + 正文');
ok(/AdPatternLearner\.learn\(chapters: texts\)/.test(adv) && /AdPatternStore\.save\(merged, for: owner\)/.test(adv), '学完存起来');
ok(/store\.appendContentCleaningRule\(rule, for: owner\)/.test(adv) && /AdPatternLearner\.cleaningRule\(patterns: patterns\)/.test(adv), '一键写进书源净化规则');

console.log('── ⑥ JS 沙盒权限 ──');
const js = read('QiReaderLite/Core/JSSandboxPolicy.swift');
ok(/struct JSSandboxPolicy: Codable, Equatable/.test(js) && /var allowNetwork: Bool = true/.test(js) && /var allowCookies: Bool = true/.test(js) && /var allowStorage: Bool = true/.test(js), '三开关：联网 / Cookie / 缓存');
ok(/func allows\(host: String\) -> Bool/.test(js) && /h == a \|\| h\.hasSuffix\("\." \+ a\)/.test(js), '域名白名单：自己和子域');
ok(/enum JSSandboxStore/.test(js) && /static func allowsNetwork\(id: String, host: String, defaults: UserDefaults = \.standard\) -> Bool/.test(js), '按来源存 + 快捷判定');
ok(/static func allowsStorage\(id: String, defaults: UserDefaults = \.standard\) -> Bool/.test(js) && /static func allowsCookies\(id: String, defaults: UserDefaults = \.standard\) -> Bool/.test(js), '存储 / Cookie 判定');
const vjr = read('QiReaderLite/Core/VideoJSRuntime.swift');
ok(/guard JSSandboxStore\.allowsNetwork\(id: sourceId, host: host\) else/.test(vjr) && /联网权限被关了/.test(vjr), '影视宿主：关掉联网 ⇒ 直接拒');
ok((vjr.match(/guard JSSandboxStore\.allowsStorage\(id: sourceId\) else \{ return nil \}/g) || []).length === 2, '影视宿主：cacheSet / saveState 都拦（静默不写）');
ok(/let cookiesAllowed = JSSandboxStore\.allowsCookies\(id: sourceId\)/.test(vjr) && /if cookiesAllowed && !cookie\.isEmpty/.test(vjr), '影视宿主：不允许 Cookie ⇒ 不带');
const jsv = read('QiReaderLite/Features/Sources/JSSandboxSheet.swift');
ok(/struct JSSandboxSheet: View/.test(jsv) && /JSSandboxStore\.policy\(for: ownerId\)/.test(jsv) && /JSSandboxStore\.save\(p, for: ownerId\)/.test(jsv), '面板能读 / 存这份档案');
ok(/Toggle\("允许联网（fetch \/ fetchText）"/.test(jsv) && /Toggle\("允许写缓存（cacheSet \/ saveState）"/.test(jsv), '面板三个开关都在');

console.log('── ⑦ 定时巡检 ──');
const sp = read('QiReaderLite/Core/SourcePatrol.swift');
ok(/static let enabledKey = "patrol\.enabled"/.test(sp) && /defaults\.object\(forKey: enabledKey\) == nil \? false/.test(sp), '默认关（巡检会真发请求）');
ok(/static let defaultIntervalHours = 24/.test(sp) && /static let intervalChoices = \[6, 12, 24, 72\]/.test(sp), '默认 24 小时，四档');
ok(/static func due\(now: Date = Date\(\), defaults: UserDefaults = \.standard\) -> Bool/.test(sp), 'due：开着 + 从没跑过或超间隔');
ok(/static func nextRunText\(now: Date = Date\(\), defaults: UserDefaults = \.standard\) -> String/.test(sp), '下次什么时候（人话）');
ok(/static func summary\(total: Int, ok: Int, dead: Int, newDead: Int\) -> String/.test(sp), '结果摘要');
const spp = read('QiReaderLite/Features/Settings/SourcePatrolScreen.swift');
ok(/final class SourcePatrolCenter: ObservableObject/.test(spp) && /func runIfDue\(_ store: SourceStore\)/.test(spp), '中心：到点就跑');
ok(/health\.checkAll\(store, force: true\)/.test(spp) && /health\.isDead\(\$0\)/.test(spp), '走书源健康看板那套检测（算新增失效）');
ok(/BackgroundTaskCenter\.shared\.enqueue\(kind: \.update, title: "书源巡检"/.test(spp), '后台任务看板留一条');
ok(/NoticeCenter\.shared\.post\(kind: \.sourceFailed, title: "书源巡检", detail: detail\)/.test(spp), '通知中心发一条');
ok(/SourcePatrol\.setLastRun\(now\)/.test(spp) && /SourcePatrol\.setLastSummary\(text\)/.test(spp), '记下上次时间 + 摘要');
ok(/struct SourcePatrolScreen: View/.test(spp) && /SourcePatrolCenter\.shared\.run\(store\)/.test(spp), '界面能「现在巡检一轮」');

console.log('── ⑧ 接线 ──');
const bs = read('QiReaderLite/Core/BookSource.swift');
ok(/var concurrentRate: String\? = nil/.test(bs), 'BookSource 加了 concurrentRate 字段（以前没这个 ⇒ 导进来就丢）');
ok(/concurrentRate = \(try\? c\.decodeIfPresent\(String\.self, forKey: \.concurrentRate\)\) \?\? nil/.test(bs), '解码读 concurrentRate');
ok(/case header, concurrentRate, jsLib/.test(bs), 'CodingKey 里有 concurrentRate（不然编码不出去）');
ok(/if \(s\.concurrentRate \?\? ""\)\.isEmpty \{ s\.concurrentRate = raw\["concurrentRate"\] as\? String \}/.test(bs), '老源从原始 JSON 存档补回来');
const store = read('QiReaderLite/Core/Store.swift');
ok(/func applyConcurrentRate\(ms: Int\) -> Int/.test(store) && /let rate = RateLimitPolicy\.concurrentRate\(forIntervalMs: ms\)/.test(store) && /sources\[i\]\.concurrentRate = rate/.test(store), 'SourceStore.applyConcurrentRate（写进每个源）');
ok(/func appendContentCleaningRule\(_ rule: String, for id: String\) -> Bool/.test(store) && /old\.isEmpty \? rule : old \+ /.test(store), 'SourceStore.appendContentCleaningRule（追加不冲掉原有规则）');
const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
ok(/RateLimitScreen\(\)/.test(sv) && /pageZoomDestination\("set-rate", in: zoomNS\)/.test(sv) && /pageZoomSource\("set-rate", in: zoomNS\)/.test(sv), '设置页挂「限速与反爬」（set-rate）');
ok(/SourcePatrolScreen\(\)/.test(sv) && /pageZoomDestination\("set-patrol", in: zoomNS\)/.test(sv), '设置页挂「定时巡检」（set-patrol）');
ok(/LabsScreen\(\)/.test(sv) && /pageZoomDestination\("set-labs", in: zoomNS\)/.test(sv), '设置页挂「实验室」（set-labs）');
ok(/if labsRateLimit \{/.test(sv) && /if labsSourcePatrol \{/.test(sv), '实验室开关真管着入口（关掉就藏）');
ok(/@AppStorage\(LabsFlags\.key\("rateLimit"\)\) private var labsRateLimit = LabsFlags\.defaultOn\("rateLimit"\)/.test(sv), '@AppStorage 键 + 默认值都走 LabsFlags');
ok(/rowLabel\("speedometer", "限速与反爬"/.test(sv) && /rowLabel\("stethoscope", "定时巡检"/.test(sv) && /rowLabel\("eyeglasses", "实验室"/.test(sv), '三个入口的名字都在');
const srcv = read('QiReaderLite/Features/Sources/SourcesView.swift');
ok(/@State private var showWebDebugger = false/.test(srcv) && /@State private var showTemplates = false/.test(srcv) && /@State private var showAdLearning = false/.test(srcv), '书源页三个新入口的 state 在');
ok(/WebDebuggerView\(\)/.test(srcv) && /SourceTemplateLibraryView\(\)\.environmentObject\(store\)/.test(srcv) && /AdLearningView\(\)\.environmentObject\(store\)/.test(srcv), '三个 sheet 都挂上了');
ok(/Label\("网页调试器", systemImage: "ladybug"\)/.test(srcv) && /Label\("书源模板库", systemImage: "square\.stack\.3d\.up"\)/.test(srcv) && /Label\("广告模式学习", systemImage: "scissors"\)/.test(srcv), '菜单里有三项');
ok(/if labsWebDebugger \{/.test(srcv) && /if labsTemplates \{/.test(srcv) && /if labsAdLearning \{/.test(srcv), '三项都受实验室开关管');
ok(/SourcePatrolCenter\.shared\.runIfDue\(store\)/.test(srcv) && /SourceHealthStore\.shared\.checkAll\(store\)/.test(srcv), '进书源页先巡检（到点才跑），没开就走原检测');
const sdv = read('QiReaderLite/Features/Sources/SourceDetailView.swift');
ok(/title: "JS 沙盒权限"/.test(sdv) && /JSSandboxSheet\(ownerId: sourceURL/.test(sdv), '书源详情面板挂 JS 沙盒权限');
ok(/@AppStorage\(LabsFlags\.key\("jsSandbox"\)\)/.test(sdv) && /if labsJSSandbox \{/.test(sdv), 'JS 沙盒入口受实验室开关管');
const vhv = read('QiReaderLite/Features/Video/VideoHomeView.swift');
ok(/JSSandboxSheet\(ownerId: sourceId, title: current\?\.name \?\? ""\)/.test(vhv) && /JS 沙盒权限（当前来源）/.test(vhv), '影视首页能管当前来源的 JS 权限');
const ime = read('QiReaderLite/Core/ImageEngine.swift');
ok(/await HostPacer\.shared\.waitTurn\(host: paceHost\)/.test(ime) && /RateLimitPolicy\.imagePacing\(\)/.test(ime), '图片请求按主机礼让（受 imagePacing 开关管）');
ok(/HostPacer\.shared\.noteResponse\(host: paceHost, statusCode: code\)/.test(ime), '图片响应记状态码（403/429 ⇒ 冷却）');
ok(/if RateLimitPolicy\.videoPacing\(\) \{ HostPacer\.shared\.pace\(host: host\) \}/.test(vjr), '影视接口同步礼让（受 videoPacing 开关管）');
ok(/HostPacer\.shared\.noteResponse\(host: host, statusCode: status\)/.test(vjr), '影视响应记状态码');

console.log('── ⑨ 设置页三页结构 ──');
const rlv = read('QiReaderLite/Features/Settings/RateLimitScreen.swift');
ok(/struct RateLimitScreen: View/.test(rlv) && /store\.applyConcurrentRate\(ms: intervalMs\)/.test(rlv), '限速页：能套用到书源');
ok(/ForEach\(RateLimitPolicy\.intervalChoices, id: \\.self\)/.test(rlv) && /SettingsToggleRow\(icon: "hand\.raised"/.test(rlv), '限速页：间隔选择 + 反爬开关');
ok(/说明：书源的搜索 \/ 目录 \/ 正文请求走引擎/.test(rlv), '限速页：说清哪条路受控');
const lbv = read('QiReaderLite/Features/Settings/LabsScreen.swift');
ok(/struct LabsScreen: View/.test(lbv) && (lbv.match(/SettingsToggleRow\(icon:/g) || []).length === 6, '实验室页：六个开关');
ok(/恢复默认（全部打开）/.test(lbv) && /LabsFlags\.defaultOn\("webDebugger"\)/.test(lbv), '实验室页：能恢复默认');

console.log('── ⑩ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
const cores = ['RateLimitPolicy', 'LabsFlags', 'WebDebugLog', 'SourceTemplates', 'AdPatternLearner', 'JSSandboxPolicy', 'SourcePatrol'];
ok(cores.every((n) => new RegExp('QiReaderLite/Core/' + n + '\\.swift').test(lcg)), 'Linux 编译门禁清单含 7 个新 Core 文件');
const rst = read('test/run-swift-tests.sh');
ok(/test\/p3-rest-test\.swift/.test(rst) && cores.every((n) => rst.includes('Core/' + n + '.swift')), 'swift 原生层门禁注册 p3-rest-test + 7 个 Core');
const rag = read('test/run-all-gates.sh');
ok(/p3-rest:test\/p3-rest\.test\.js/.test(rag), '全量门禁 node 列表登记 p3-rest');
ok(/mutation-p3-rest\.sh/.test(rag), '全量门禁变异循环登记 mutation-p3-rest.sh');
const pz = read('test/page-zoom-transitions.test.js');
ok(/set-rate/.test(pz) && /set-patrol/.test(pz) && /set-labs/.test(pz), '页面转场门禁：三个新子页在清单里');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
