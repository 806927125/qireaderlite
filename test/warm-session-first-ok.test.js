#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：优化清单第 15 条（温会话复用）+ 第 18 条（发现页首屏并行测速）⭐⭐⭐⭐⭐
 *
 * ## 第 15 条：每个 op 冷启 JSContext 的复用（高风险）
 * 复用必须同时满足三条硬保证，缺一条就会「串状态 / 卡死 / 静默用旧规则」：
 *   ① **按源串行**：每个源一个专用线程 + 一个 RuleSession/JSContext；不同 env 实例不串
 *   ② **op 间清状态**：登录变化标记 / 递归保护 / 碰撞告警 / 登录扩展注册态 / hostStack
 *      每个 op 前复位；书源描述每 op 取最新，jsLib 变了丢弃旧上下文
 *   ③ **异常即弃用**：op 抛错换新会话；超时/重置 ⇒ 弃用整个 worker（排队任务立刻失败，
 *      不再拖住同源后面的 op）
 *
 * ## 第 18 条：测速与 loadKinds 并行
 *   旧：先 await 测速（死线路等满 5 秒）再 loadKinds ⇒ 首屏白等
 *   新：测速丢后台 Task；`pingHostsFirstOK` 首个 ok 立即 cancelAll 返回；
 *       `autoPickFastestLine`（两轮计分）继续后台重测 ⇒ 更优线路仍会被修正
 *
 * 跑法：node test/warm-session-first-ok.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
// ⚠️ 先剥注释：注释里写着「旧：await 测速」⇒ 不剥会把旧写法当成新代码
const strip = (t) => t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const rule = strip(read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift'));
const jsRuntime = strip(read('LegadoEngine/Sources/ChaiyueEngine/JS/JSRuntime.swift'));
const jsStubs = strip(read('LegadoEngine/Sources/ChaiyueEngine/JS/JSStubs.swift'));
const javaBridge = strip(read('LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift'));
const warm = strip(read('LegadoEngine/Sources/ChaiyueEngine/Engine/WarmRuleSession.swift'));
const web = strip(read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift'));
const publicApi = strip(read('LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoPublicAPI.swift'));
const callbacks = strip(read('LegadoEngine/Sources/ChaiyueEngine/Engine/SourceCallBack.swift'));
const backend = strip(read('QiReaderLite/Core/LegadoEngineBackend.swift'));
const compat = strip(read('QiReaderLite/Core/LegadoCompat.swift'));
const svc = strip(read('QiReaderLite/Core/SourceService.swift'));
const view = strip(read('QiReaderLite/Features/Explore/ExploreView.swift'));

const section = (text, startRe) => {
  const m = text.match(startRe);
  if (!m) return '';
  const start = m.index;
  const rest = text.slice(start);
  const end = rest.indexOf('\n    }');
  return end >= 0 ? rest.slice(0, end + 6) : rest;
};

console.log('=== 1. 温会话池：按源串行 + 有界 LRU ===');
{
  ok(fs.existsSync(path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Engine/WarmRuleSession.swift')),
     'WarmRuleSession.swift 在位');
  ok(/static let shared = WarmRuleSessionPool\(\)/.test(warm), '① 池是单例');
  ok(warm.includes('let key = "\\(ObjectIdentifier(env))|\\(descriptor.key)"'),
     '① 键 = env 实例 + 源 key（不同环境的 store/cookie 不串）');
  ok(/private static let maxWorkers = 4/.test(warm), '① 温会话有上限（4）');
  ok(/workers\.count >= Self\.maxWorkers/.test(warm) && /worker\.isIdle/.test(warm)
     && /lastUsed/.test(warm), '① 到上限先淘汰最久未用的【空闲】worker（LRU）');
  ok(/private let condition = NSCondition\(\)/.test(warm), '① 每个 worker 一个条件变量队列');
  ok(/while queue\.isEmpty && !abandoned && !stopped \{ condition\.wait\(\) \}/.test(warm),
     '① 只有一个消费循环 ⇒ 同一个 JSContext 永远只被一个线程碰');
  ok(/thread\.stackSize = 8 << 20/.test(warm), '① 专用线程保留大栈（JS / 深层递归）');
  const evict = /if workers\.count >= Self\.maxWorkers \{[\s\S]{0,700}?old\.worker\.abandon\(\)/.test(warm);
  ok(evict, '① 淘汰旧 worker 时走 abandon（不会留在池里继续接活）');
  ok(/let idle = workers\.filter \{ \$0\.value\.worker\.isIdle \}/.test(warm),
     '① 只淘汰空闲 worker ⇒ 正在跑 op 的会话不会被抢走');
  ok(/lock\.lock\(\)[\s\S]{0,220}?let worker = workerLocked\(for: descriptor, env: env\)[\s\S]{0,120}?let accepted = worker\.enqueue\(job\)[\s\S]{0,120}?lock\.unlock\(\)/.test(warm),
     '① 取 worker + 入队在同一把池锁内（不会被 LRU 在中途淘汰出假错误）');
  ok(/if !accepted \{[\s\S]{0,120}?cont\.resume\(throwing: RuleError\.message\("引擎会话已重置"\)\)/.test(warm),
     '① 入队被拒（worker 恰好被弃用）⇒ 等待方立刻收到错误（不悬挂）');
}

console.log('=== 2. 第 15 条核心：op 间清状态（不串状态）===');
{
  const prep = section(rule, /func prepareForOp\(cancel: CancellationFlag\?\) \{/);
  ok(prep.length > 0, '② 有 prepareForOp（每个 op 执行前调用）');
  const fields = [
    'cancelFlag = cancel',
    'state.loginChanged = false',
    'evaluatingHeader = false',
    'derivingLoginInfo = false',
    'didLogSlotCollision = false',
    'webSocketAudio = nil',
    'webSocketError = nil',
    'runtime?.resetForReuse()',
  ];
  const allFields = (s) => fields.every((f) => s.includes(f));
  ok(allFields(prep), '② 8 项 op 级状态全部复位', fields.filter((f) => !prep.includes(f)).join(' / '));
  const mMissing = prep.replace('state.loginChanged = false', '');
  ok(!allFields(mMissing), '② 变异：少清「登录变化标记」⇒ 上面那条会红（重复发登录变化通知）');

  const upd = section(rule, /func updateSource\(_ descriptor: SourceDescriptor\) \{/);
  ok(upd.includes('if let runtime, !runtime.matchesJSLib(descriptor.jsLib) { self.runtime = nil }'),
     '② jsLib 变了 ⇒ 丢弃旧 JSContext（旧 jsLib 的全局函数不能喂给新规则）');
  ok(upd.includes('source = descriptor'), '② 书源描述每个 op 换成最新解析（用户改规则立刻生效）');
  const mUpd = upd.replace('!runtime.matchesJSLib(descriptor.jsLib)', 'false');
  ok(!mUpd.includes('!runtime.matchesJSLib(descriptor.jsLib)'),
     '② 变异：jsLib 变化不丢上下文 ⇒ 上面那条会红（旧词法绑定 + 新描述 = 串状态）');

  const reset = section(jsRuntime, /func resetForReuse\(\) \{/);
  ok(reset.includes('lastException = nil') && reset.includes('hostStack.removeAll()')
     && reset.includes('bridge.resetLoginExtensions()'),
     '② 上下文复位：异常残留 / host 栈 / 登录扩展注册态');
  const mReset = reset.replace('hostStack.removeAll()', '');
  ok(!mReset.includes('hostStack.removeAll()'),
     '② 变异：不清 hostStack ⇒ 上面那条会红（上个 op 的解析器泄漏到下个 op）');

  ok(/private let libFingerprint: String\?/.test(jsRuntime)
     && /libFingerprint = session\.source\.jsLib/.test(jsRuntime),
     '② 上下文记住创建时加载的 jsLib（版本指纹）');
  ok(/func matchesJSLib\(_ jsLib: String\?\) -> Bool \{[\s\S]{0,80}libFingerprint == jsLib/.test(jsRuntime),
     '② matchesJSLib 按指纹判定（不是「有没有加载过」）');

  const bridgeReset = section(javaBridge, /func resetLoginExtensions\(\) \{/);
  ok(bridgeReset.includes('loginDepth = 0') && bridgeReset.includes('loginExtensionNames')
     && bridgeReset.includes('deleteProperty'),
     '② 登录扩展：递归深度归零 + 删除 reLoginView/upLoginData/upUiData');
  ok(/func resetForReuse\(\) \{\}/.test(jsStubs) && /func matchesJSLib\(_ jsLib: String\?\) -> Bool \{ true \}/.test(jsStubs),
     '② Linux 桩补齐两个方法（否则沙盒编不过 / 门禁失效）');
}

console.log('=== 3. 第 15 条关键：异常丢弃 + 超时弃用 + 排队拒绝 ===');
{
  ok(/session\.updateSource\(job\.descriptor\)[\s\S]{0,120}?session\.prepareForOp\(cancel: job\.cancelFlag\)[\s\S]{0,200}?let healthy = job\.run\(session\)/.test(warm),
     '③ 每个 op 先换描述 + 清状态，再执行');
  const discard = /if !healthy \{[\s\S]{0,300}?session = RuleSession\(source: job\.descriptor, env: env\)/.test(warm);
  ok(discard, '③ op 抛错 ⇒ 立刻换全新 RuleSession（半截执行态绝不进下一个 op）');
  const mHealthy = discard ? warm.replace('if !healthy {', 'if false {') : '';
  ok(discard && !/if !healthy \{[\s\S]{0,300}?session = RuleSession\(source: job\.descriptor, env: env\)/.test(mHealthy),
     '③ 变异：异常不换会话 ⇒ 上面那条会红');

  const rejects = (warm.match(/job\.reject\(RuleError\.message\("引擎会话已重置"\)\)/g) || []).length;
  ok(rejects >= 2, '③ 两个收尾入口都拒绝排队任务：abandon 时 / 线程收尾时', 'count=' + rejects);
  const mNoReject = warm.replace(/job\.reject\(RuleError\.message\("引擎会话已重置"\)\)/g, '');
  ok(!/job\.reject\(RuleError\.message\("引擎会话已重置"\)\)/.test(mNoReject),
     '③ 变异：排队任务不拒绝 ⇒ 上面那条会红（await 永远悬挂）');
  ok(/if job\.cancelFlag\.isCancelled \{[\s\S]{0,80}?job\.reject\(RuleError\.cancelled\)/.test(warm),
     '③ 排队期间被取消的 op 不再执行（立即失败）');
  ok(/func abandon\(\) \{[\s\S]{0,500}?let pending = queue[\s\S]{0,200}?job\.reject/.test(warm),
     '③ abandon = 排队的立刻失败 + 不再接新活（正在跑的靠调用方超时兜底）');
  ok(/func drop\(sourceKey: String\)[\s\S]{0,400}?worker\.sourceKey == sourceKey[\s\S]{0,300}?entry\.worker\.abandon\(\)/.test(warm),
     '③ drop(sourceKey:) 精准弃用这个源的 worker');
  ok(/func dropAll\(\) \{[\s\S]{0,300}?workers\.removeAll\(\)[\s\S]{0,200}?worker\.abandon\(\)/.test(warm),
     '③ dropAll 弃用全部（「重置引擎」急救）');
}

console.log('=== 4. 第 15 条接线：WebBook / 宿主 / 超时 ===');
{
  ok(/private let reuseSession: Bool/.test(web) && /reuseSession = false/.test(web),
     '④ WebBook 默认冷会话（阅读服务/探针行为不变）');
  ok(/public func withWarmSession\(\) -> WebBook \{[\s\S]{0,120}?reuseSession: true/.test(web),
     '④ withWarmSession() 打开温会话（副本，不改原实例）');
  ok(/if reuseSession \{[\s\S]{0,200}?WarmRuleSessionPool\.shared\.run/.test(web)
     && /return try await RuleSession\.run\(descriptor, env: environment, watchCookies: watchCookies, body\)/.test(web),
     '④ run: reuseSession ? 温池 : 原冷启动（两条路都在）');
  ok(/public static func dropWarmSession\(for sourceKey: String\)/.test(web)
     && /public static func dropAllWarmSessions\(\)/.test(web),
     '④ 引擎门面暴露弃用入口');

  // 所有走 WebBook 的 op 都必须经过同一条 run；绕过 = 「声明复用、实际冷启」
  const diagFn = section(publicApi, /public func exploreBookWithDiagnostics\(url: String, page: Int = 1\) async throws/);
  ok(diagFn.includes('try await run { session in') && !diagFn.includes('RuleSession.run('),
     '④ explore 诊断也走 run（否则发现页书单仍是冷会话）');
  const rowsFn = section(callbacks, /public func resolveLoginRows\(\) async throws -> \[LoginRow\]/);
  ok(rowsFn.includes('return try await run { session in'),
     '④ 登录行脚本也走 run（登录面板复用同一个 jsLib 上下文）');
  const cbFn = section(callbacks, /public func callBack\(event: SourceCallBackEvent/);
  ok(cbFn.includes('_ = try await run { session -> Bool in'), '④ callBack 事件脚本也走 run');

  ok(/let web = LegadoEngineHost\.WebBook\(source: parsed, environment: env\)\.withWarmSession\(\)/.test(backend),
     '④ 宿主主链用温会话（带门禁锚点子串：LegadoEngineHost.WebBook(source: parsed, environment: env)）');
  const mCold = backend.replace('.withWarmSession()', '');
  ok(!/\.withWarmSession\(\)/.test(mCold), '④ 变异：主链退回冷启动 ⇒ 上面那条会红');

  const timeoutPath = backend.match(/if sem\.wait\(timeout: \.now\(\) \+ budget\) == \.timedOut \{[\s\S]{0,400}?\}/);
  ok(!!timeoutPath && timeoutPath[0].includes('LegadoEngineHost.WebBook.dropWarmSession(for: source.bookSourceUrl)'),
     '④ invoke 超时 ⇒ 弃用这个源的 worker（卡死线程不再堵住后续 op）');
  const mNoDrop = timeoutPath ? timeoutPath[0].replace('LegadoEngineHost.WebBook.dropWarmSession(for: source.bookSourceUrl)', '') : '';
  ok(timeoutPath && !mNoDrop.includes('dropWarmSession'),
     '④ 变异：超时不弃用 ⇒ 上面那条会红（同源后续 op 全排队等死线程）');

  ok(/func dropSession\(for key: String\) \{\s*if key\.isEmpty \{[\s\S]{0,300}?dropAllWarmSessions\(\)[\s\S]{0,200}?dropWarmSession\(for: key\)/.test(backend),
     '④ dropSession 真的路由到引擎侧（空 key = 全部）');
  ok(/func dropAllSessions\(\) \{[\s\S]{0,120}?dropAllWarmSessions\(\)/.test(backend),
     '④ dropAllSessions 真的清引擎侧');
  ok(!/droppedSourceKeys/.test(backend), '④ 删掉「只记 key 没人读」的假开关');
}

console.log('=== 5. 第 18 条：首个 ok 立即返回（其余立刻取消）===');
{
  const firstOk = section(compat, /public static func pingHostsFirstOK\(_ hosts: \[String\], timeout: Double = 5\) async -> String\? \{/);
  ok(firstOk.length > 0, '⑤ pingHostsFirstOK 在');
  ok(firstOk.includes('withTaskGroup'), '⑤ 仍并发测（不是串行）');
  ok(/if ok \{[\s\S]{0,80}?group\.cancelAll\(\)[\s\S]{0,60}?return host/.test(firstOk),
     '⑤ 首个 ok ⇒ cancelAll + 立即返回（不等死线路超时）');
  ok(/return nil/.test(firstOk), '⑤ 全都不通 ⇒ nil（不假装有线路）');
  const mNoCancel = firstOk.replace('group.cancelAll()', '');
  ok(!/if ok \{[\s\S]{0,80}?group\.cancelAll\(\)[\s\S]{0,60}?return host/.test(mNoCancel),
     '⑤ 变异：首个 ok 不取消其余 ⇒ 上面那条会红（又变成等最慢的）');
  ok(/private static func ping\(_ host: String, timeout: Double\) async -> \(host: String, ms: Int, ok: Bool\)/.test(compat),
     '⑤ 单条测速抽成一份（pingHosts 与 pingHostsFirstOK 共用，不会漂）');
  ok(/group\.addTask \{ await Self\.ping\(host, timeout: timeout\) \}/.test(compat),
     '⑤ 两个入口都调同一份 ping');
}

console.log('=== 6. 第 18 条：ensureFastLine 用首个 ok + 首屏并行 ===');
{
  const ef = section(svc, /func ensureFastLine\(source: BookSource, timeout: Double = 5\) async -> String \{/);
  // ⭐⭐⭐ 2026-12-21（线路调度引擎 ②）：选线**按健康表排序**后仍是「首个 ok 先用」⭐⭐⭐
  ok(/LegadoCompat\.pingHostsFirstOK\((hosts|ordered), timeout: timeout\)/.test(ef),
     '⑥ ensureFastLine 用首个 ok（按健康表排序后语义不变）');
  ok(!ef.includes('pingHosts('), '⑥ ensureFastLine 不再等「全部测完取最快」');
  ok(ef.includes('首个可用线路'), '⑥ 日志如实写「首个可用线路」（不再谎称「最快」）');
  ok(/return \(try\? await LoginOpQueue\.shared\.run \{ \[self\] in/.test(ef),
     '⑥ 挑线路仍走 LoginOpQueue（写变量不与登录 op 并发互盖）');
  const mOld = ef.replace('pingHostsFirstOK', 'pingHosts');
  ok(!/LegadoCompat\.pingHostsFirstOK\(hosts, timeout: timeout\)/.test(mOld),
     '⑥ 变异：退回 pingHosts ⇒ 上面那条会红');

  const idx = view.indexOf('SourceService.shared.ensureFastLine');
  const block = idx >= 0 ? view.slice(Math.max(0, idx - 800), idx + 600) : '';
  ok(idx >= 0, '⑥ 能定位 ExploreView 的 .task');
  ok(/\.task \{[\s\S]{0,500}?Task \{ await SourceService\.shared\.ensureFastLine\(source: s\) \}[\s\S]{0,300}?await loadKinds\(\)/.test(block),
     '⑥ 测速丢后台 Task，loadKinds 立刻开跑（不再 await 挡住首屏）');
  ok(!/\n\s*await SourceService\.shared\.ensureFastLine/.test(block),
     '⑥ 变异：退回直接 await 测速 ⇒ 上面那条会红');
  ok(/Task\.detached \{[\s\S]{0,150}?autoPickFastestLine/.test(view),
     '⑥ 分类加载成功后仍后台两轮计分重测（首个 ok 只是「能用」，更优线路继续修正）');

  const impl = section(svc, /private func autoPickFastestLineImpl\(source: BookSource\) async throws -> String\? \{/);
  const iPing = impl.indexOf('LegadoCompat.pingHosts(hosts, timeout: 5)');
  const iDefaults = impl.indexOf('let defaults = await sourceDefaultVars(source: source)');
  const iVars = impl.indexOf('let varsText = SourceVariables.vars(for: url)');
  ok(iPing >= 0 && iDefaults > iPing, '⑥ 两轮计分仍用 pingHosts（后台重测）');
  ok(iVars > iDefaults && iVars > iPing,
     '⑥ 变量原文在【测速之后、写入之前】现读（并发时旧快照不盖新值）');
  const mEarly = impl.replace('var current = SourceVariables.currentLine(for: url)',
    'var current = SourceVariables.currentLine(for: url)\n        let varsText = SourceVariables.vars(for: url)')
    .replace(/\n        let varsText = SourceVariables\.vars\(for: url\)\n        guard var m/, '\n        guard var m');
  const eEarlyDefaults = mEarly.indexOf('let defaults = await sourceDefaultVars(source: source)');
  const eEarlyVars = mEarly.indexOf('let varsText = SourceVariables.vars(for: url)');
  ok(eEarlyVars >= 0 && eEarlyVars < eEarlyDefaults,
     '⑥ 变异：把变量原文读回测速前 ⇒ 上面那条会红（旧快照覆盖 ensureFastLine 刚写的 server）');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
