#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **门禁：站方能力面体检 + 柴阅 store 映射层的【行为级】验证**（2026-11-30 重建）⭐⭐⭐⭐⭐⭐⭐⭐⭐
 *
 * 跑法：node test/station-capability-audit.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户的要求（2026-10-27）**：
 *   「以后这种源能直接用，别只有这几个源能用」
 *   ⇒ ⇒ **不能靠逐源适配** ⇒ ⇒ 要做的是：
 *   **① 拿真实语料（125 源 + 聚合源）扫出「站方用到的 API 面」**
 *   **② 跟「实际实现的 API 面」对账**
 *   **③ 缺口按【能力】补进引擎**（一类能力修一次 ⇒ 所有源受益）⭐⭐⭐
 *   **④ 缺口清单当门禁钉住** ⇒ 以后新增源 ⇒ 缺口自动暴露 ⇒ **不用人肉适配** ⭐
 *
 * ────────────────────────────────────────────────────────────
 * ⚠️⚠️⚠️ **为什么本门禁在 2026-11-30 被【重建】**（前车之鉴，别再踩）⭐⭐⭐⭐⭐
 *   老版本扫的是**老引擎的 JS**（`QiReaderLite/Resources/engine/*.js`）
 *   ⇒ 而那套 JS 在 **build331「引擎侧清理：老引擎的残留全删」时已被物理删除** ⭐⭐⭐
 *   ⇒ 老门禁从此**每次都崩在 ENOENT**，而且**没注册进 run-all-gates.sh**
 *   ⇒ ⇒ **源变量/站方能力这条链的审计事实上死了半年，压根没人发现** ⭐⭐⭐⭐⭐
 *   ⇒ 重建后的四点变化（**别再退回老写法**）⭐⭐⭐：
 *     ① 实现面改扫**柴阅的 Swift 实现**（权威）
 *        · `java.*`   ⇒ `ChaiyueEngine/JS/JavaBridge.swift` 的 `d("name")`
 *        · `source.*`/`book.*`/`chapter.*`/`cookie.*`/`cache.*`/`element.*`/`response.*`
 *          ⇒ `ChaiyueEngine/JS/JSObjects.swift` 的 `@objc protocol JS*Exports` 成员 ⭐⭐⭐
 *     ② 登记清单**按柴阅重新校准**（老清单里 8 条已实现 ⇒ 必删，否则清单会骗人）⭐⭐⭐
 *     ③ ⭐⭐⭐ **新增【行为级】验证**：映射层真跑一遍（不是文本匹配）⭐⭐⭐
 *     ④ ⭐⭐⭐ **新增「宿主映射完备性」**：宿主 switch 必须覆盖**每一个** Slot case
 *        （case 名单由**编译出来的**探针给 ⇒ 不会漂 ⇒ 加了新 case 立刻被抓）⭐⭐⭐⭐⭐
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const root = path.join(__dirname, '..');
const read = (rel) => {
  const p = path.join(root, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log(`  ✓ ${m}`); }
  else { fail++; console.log(`  ✗ ${m}${extra ? '  → ' + extra : ''}`); }
};

/** ⭐ 已登记的缺口（= 有意不实现 / 已改名等价）—— **每条都要写清原因** ⭐ */
const REGISTERED = {
  // ⚠️⭐⭐⭐ **2026-12-18 段评协议补全**：`java.qread`（轻阅读环境探针）与
  //   `source.putLoginInfoMap`（整份写登录信息 map）**已经实现** ⇒ 按「清单不许骗人」删掉 ⭐⭐⭐
  'java.reUiView': '站方自造的 UI 钩子（NovelHub）· try/catch 包着 ⇒ 缺了不影响',
  'java.ajaxTestAll': '站方自造（NovelHub 的批量测速）· try/catch 包着',
  'java.openVideoPlayer': '轻阅没有站方那种内嵌视频页 ⇒ 站方 try/catch 包着 ⇒ 降级到网页播放',
  'source.putVariable': '站方防御式调用（`typeof fqS_.putVariable === "function"` 才调）· 缺了没事',
  'source.refreshExplore': '站方自造的 UI 钩子（NovelHub 聚合源 · 2026-11）· try/catch 包着 ⇒ 缺了不影响（App 跑完 action 自己刷新发现页）',
  // ⚠️⭐⭐⭐ **2026-12-18 定性**：`chapter.substring` 是**误报**（与 cache.reduce 同类）——
  //   晋江 replaceRegex 里 `chapter = result.match(/◎…◎/)[1]…` 是**局部字符串变量**，
  //   不是章节绑定对象 ⇒ `"字串".substring(0,10)` 是 JS 原生方法 ⇒ 不需要实现 ⭐⭐⭐
  'chapter.substring': '误报：晋江 replaceRegex 的局部字符串变量（chapter = result.match(…)[1]）· JS 原生 String.substring · 不修',
  // ⚠️⭐⭐⭐ **改名等价**（不是真缺口，但必须登记，否则门禁红）⭐⭐⭐
  'java.getAbsoluteURL': '**改名等价**：柴阅叫 `java.resolveURL(base, rel)`（`JavaBridge.swift` · 注释「与 Legado NetworkUtils.getAbsoluteURL 一致」）⇒ 语义相同',
  'cache.reduce': '误报（正则把 `Object.keys(…).sort().reduce(…)` 当成了 cache.reduce）· 不修',
  // ⚠️⭐⭐⭐ 2026-12-25 番茄源（六神本地）—— 适配规则库（热更新）post / 源 jsLib 垫片兜底，不是引擎必补能力
  'java.getThemeMode': '适配规则库（热更新）post 给番茄源兜底默认值（0=跟随系统）；不影响取书',
  'java.getThemeConfigMap': '适配规则库 post 兜底 `{}`（番茄段评主题色，缺省走默认）',
  'java.getReadBookConfigMap': '适配规则库 post 兜底 `{}`（番茄阅读配置）',
  'java.upConfig': '适配规则库 post 兜底空函数（番茄设置回写）',
  'java.downloadFile': '适配规则库 post 兜底成 java.cacheFile（番茄音视频缓存用）',
  'java.deleteFile': '适配规则库 post 兜底空函数（番茄清理缓存用）',
  'java.removeCookie': '番茄 ruleContent 里 try { java.removeCookie(...) } catch（真正清 Cookie 走 cookie.removeCookie）',
  'source.delete': '番茄 jsLib 里 try { source.delete(KEY) } catch（缓存清理防御式调用）',
  'chapter.putImgUrl': '番茄 jsLib 里 try { chapter.putImgUrl("") } catch（插图 URL 清理防御式调用）',
};

// ── ① 语料：站方用到的 API 面 ─────────────────────────────────────
function walkStrings(o, out = []) {
  if (typeof o === 'string') out.push(o);
  else if (Array.isArray(o)) o.forEach(v => walkStrings(v, out));
  else if (o && typeof o === 'object') Object.values(o).forEach(v => walkStrings(v, out));
  return out;
}

console.log('=== 1. 扫语料：站方用到的 API 面 ===');
const srcDir = path.join(root, 'sources');
const used = new Map();
if (!fs.existsSync(srcDir)) {
  console.log('  ✗ 没有 sources/ 目录 ⇒ 门禁必须失败（不许跳过）');
  process.exit(1);
}
for (const f of fs.readdirSync(srcDir).filter(x => x.endsWith('.json'))) {
  let data;
  try { data = JSON.parse(fs.readFileSync(path.join(srcDir, f), 'utf8')); }
  catch (e) { continue; }
  const list = Array.isArray(data) ? data : [data];
  for (const s of list) {
    const blob = walkStrings(s).join('\n');
    const re = /\b(java|source|cookie|cache|book|chapter)\.([A-Za-z_][A-Za-z0-9_]*)\s*\(/g;
    let m;
    while ((m = re.exec(blob)) !== null) {
      const k = `${m[1]}.${m[2]}`;
      if (!used.has(k)) used.set(k, { count: 0, files: new Set() });
      used.get(k).count++; used.get(k).files.add(f);
    }
  }
}
console.log(`  语料用到的 API：${used.size} 个`);

// ── ② 实现面：柴阅的 Swift 实现（权威）────────────────────────────
console.log('\n=== 2. 扫实现：柴阅提供的 API 面 ===');
const ENG = 'LegadoEngine/Sources/ChaiyueEngine';
const bridgeTxt = read(`${ENG}/JS/JavaBridge.swift`);
const objectsTxt = read(`${ENG}/JS/JSObjects.swift`);
ok(bridgeTxt.length > 0 && objectsTxt.length > 0,
   '② 柴阅的 JS 实现文件在（JavaBridge.swift / JSObjects.swift）');

const impl = {};
impl.java = new Set([...bridgeTxt.matchAll(/d\("([A-Za-z_][A-Za-z0-9_]*)"/g)].map(m => m[1]));
// ⭐⭐⭐⭐⭐ **登录扩展也要算进实现面**（2026-12-01 实锤漏了）⭐⭐⭐⭐⭐
//   ⇒ `java.reLoginView` / `java.upLoginData` / `java.upUiData` 是用
//     **`Self.define(java, "名字")`** 注册的（不是 `d("名字")`）⭐⭐⭐
//   ⇒ 老扫描看不见它们 ⇒ 清单说「reLoginView【待补】」而**它早就实现了** ⇒ 清单在骗人⭐⭐⭐
//   ⇒ 而且 `upUiData` 与 `upLoginData` 是**别名**（同一个循环注册）⇒ 名单里有几个就注册几个⭐⭐⭐
for (const m of bridgeTxt.matchAll(/define\(java,\s*"([A-Za-z_][A-Za-z0-9_]*)"/g)) impl.java.add(m[1]);
const extList = (bridgeTxt.match(/loginExtensionNames\s*=\s*\[([^\]]*)\]/) || ['', ''])[1];
for (const m of extList.matchAll(/"([^"]+)"/g)) impl.java.add(m[1]);

// `@objc protocol JS*Exports` ⇒ 命名空间与成员的对应表
const NS_MAP = {
  JSBookExports: 'book', JSChapterExports: 'chapter', JSSourceExports: 'source',
  JSCookieExports: 'cookie', JSCacheExports: 'cache', JSElementExports: 'element',
  JSResponseExports: 'response',
};
for (const m of objectsTxt.matchAll(/@objc\s+protocol\s+(JS\w+Exports)[^{]*\{([\s\S]*?)\n\}/g)) {
  const ns = NS_MAP[m[1]];
  if (!ns) continue;
  const body = m[2];
  const names = new Set([...body.matchAll(/func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(/g)].map(x => x[1]));
  for (const x of body.matchAll(/var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:/g)) names.add(x[1]);
  impl[ns] = impl[ns] || new Set();
  for (const n of names) impl[ns].add(n);
}
for (const ns of Object.keys(impl).sort()) {
  console.log(`  ${ns}: ${impl[ns].size} 个`);
}

// ── ③ 对账：缺口必须全部登记在册 ──────────────────────────────────
console.log('\n=== 3. 对账：缺口必须全部登记在册 ===');
const gaps = [];
for (const [k, info] of used) {
  const [ns, fn] = k.split('.');
  if (!impl[ns] || !impl[ns].has(fn)) gaps.push({ k, ...info });
}
gaps.sort((a, b) => b.count - a.count);
for (const g of gaps) {
  const reg = REGISTERED[g.k];
  console.log(`  ${reg ? '📌' : '❓'} ${g.k.padEnd(26)} 语料用了 ${String(g.count).padStart(4)} 次` +
    (reg ? `  登记：${reg}` : `  **未登记 ⇒ 门禁红**`));
}
const unregistered = gaps.filter(g => !REGISTERED[g.k]);
ok(unregistered.length === 0,
   `没有「未登记」的缺口（${unregistered.length} 个）⇒ 新出现的站方 API 必须当场定性`,
   unregistered.map(g => g.k).join(', '));

// ⭐⭐⭐ 双向校验：登记项若已实现 ⇒ 清单在骗人 ⇒ 【待补】类必须删
const implementedNow = [...used.keys()].filter(k => {
  const [ns, fn] = k.split('.');
  return impl[ns] && impl[ns].has(fn);
});
const staleTodo = Object.keys(REGISTERED).filter(k =>
  (REGISTERED[k] || '').indexOf('【待补】') >= 0 && implementedNow.includes(k));
ok(staleTodo.length === 0,
   '⭐ 登记清单里没有「已实现却还标着【待补】」的条目（清单会骗人 ⇒ 必须删）',
   staleTodo.join(', '));
const staleOther = Object.keys(REGISTERED).filter(k =>
  (REGISTERED[k] || '').indexOf('【待补】') < 0 && implementedNow.includes(k) && !gaps.some(g => g.k === k));
if (staleOther.length) {
  console.log(`  ⚠️ 登记里已不成立的条目（已实现 ⇒ 可清，但只提示不判红）：${staleOther.join(', ')}`);
}

// ── ④ ⭐⭐⭐ 映射层的【行为级】验证（真编真跑，不是文本匹配）────────
console.log('\n=== 4. 行为级验证：柴阅 store 映射层（Linux 编 Swift 真跑）===');
const findSwiftc = () => {
  const cands = [];
  const tc = path.join(root, '..', '.toolchain');
  if (fs.existsSync(tc)) {
    for (const e of fs.readdirSync(tc)) {
      if (/swift-6\.[2-9]/.test(e)) cands.push(path.join(tc, e, 'usr', 'bin', 'swiftc'));
    }
  }
  cands.push(path.join(root, '..', '.toolchain', 'swift', 'usr', 'bin', 'swiftc'));
  const which = spawnSync('bash', ['-lc', 'command -v swiftc || true'], { encoding: 'utf8' });
  if (which.stdout && which.stdout.trim()) cands.push(which.stdout.trim());
  for (const c of cands) {
    try { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; } catch (e) { /* ignore */ }
  }
  return null;
};

let slotCases = [];
const swiftc = findSwiftc();
const mappingSrc = read(`${ENG}/Compat/ChaiyueStoreMapping.swift`);
const probeSrc = read('test/station-capability-probe.swift');
if (!swiftc) {
  console.log('  ⏭ 跳过行为级验证：没找到 swiftc（静态部分已跑完）');
  console.log('     （沙盒里下工具链：swift.org ⇒ 6.2+ 才认 -default-isolation）');
} else if (!mappingSrc.trim() || !probeSrc.trim()) {
  ok(false, '④ 映射层源文件 / 行为探针在');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'station-cap-'));
  const wl = path.join(path.dirname(path.dirname(swiftc)), 'lib', 'swift', 'linux');
  const env = Object.assign({}, process.env);
  if (fs.existsSync(wl)) env.LD_LIBRARY_PATH = wl + ':' + (env.LD_LIBRARY_PATH || '');
  fs.writeFileSync(path.join(tmp, 'ChaiyueStoreMapping.swift'), mappingSrc, 'utf8');
  fs.writeFileSync(path.join(tmp, 'main.swift'), probeSrc, 'utf8');
  const exe = path.join(tmp, 'probe');
  const c = spawnSync(swiftc, ['-swift-version', '5', 'ChaiyueStoreMapping.swift', 'main.swift', '-o', exe],
    { encoding: 'utf8', env, cwd: tmp });
  if (c.status !== 0) {
    ok(false, '④ 映射层 + 探针编译通过', (c.stdout || '') + (c.stderr || ''));
  } else {
    const r = spawnSync(exe, [], { encoding: 'utf8', env, cwd: tmp });
    const out = r.stdout || '';
    const bad = out.split('\n').filter(l => l.startsWith('BAD'));
    const good = out.split('\n').filter(l => l.startsWith('OK'));
    slotCases = out.split('\n').filter(l => l.startsWith('CASE ')).map(l => l.slice(5).trim());
    ok(bad.length === 0,
       `⭐ 映射层行为验证全过（${good.length} 项）—— 键路由 / 切分规则 / deadline 前缀 / 单项写`,
       bad.join(' | '));
    for (const b of bad) console.log(`     ${b}`);
    console.log(`     探针给出的 Slot case 名单：${slotCases.join(', ')}`);
  }
}

// ── ⑤ ⭐⭐⭐ 宿主映射完备性：switch 必须覆盖每一个 Slot case ─────────
console.log('\n=== 5. 宿主映射完备性（漏一个 ⇒ 解锁态存不下来 ⇒ 发现页 0 分类）===');
const runtimeTxt = read('QiReaderLite/Core/ChaiyueRuntime.swift');
ok(runtimeTxt.length > 0, '⑤ 宿主 ChaiyueRuntime.swift 在');
const slotOf = (fn) => {
  const i = runtimeTxt.indexOf(`static func ${fn}(`);
  if (i < 0) return '';
  const seg = runtimeTxt.slice(i, i + 2600);
  const end = seg.indexOf('\n    static func ');
  return end > 0 ? seg.slice(0, end) : seg;
};
for (const fn of ['readSlot', 'writeSlot']) {
  const body = slotOf(fn);
  // ⚠️ 一个 case 分支行可能有【多个】case（`.plainCache(let key), .opaque(let key):`）
  //   ⇒ 只抓第一个会误报「漏 case」⇒ 必须把该分支里的所有 `.name` 都收进来 ⭐⭐⭐
  const covered = new Set();
  for (const m of body.matchAll(/\bcase\s+([^:\n]+):/g)) {
    for (const x of m[1].matchAll(/\.(\w+)/g)) covered.add(x[1]);
  }
  const missing = slotCases.filter(c => !covered.has(c));
  ok(missing.length === 0,
     `⭐ 宿主的 ${fn} 覆盖了全部 ${slotCases.length} 个 Slot case（case 名单由编译出的探针给 ⇒ 不会漂）`,
     missing.join(', '));
}
// ⭐ 枚举路径必须「不切前缀」（源 URL 含下划线时切前缀会错）
const storeTxt = read('LegadoEngine/Sources/LegadoEngine/ChaiyueKeyValueStore.swift');
const keysFn = (storeTxt.match(/func keys\(withPrefix[\s\S]*?\n    \}/) || [''])[0];
ok(/listAllSourceVars/.test(keysFn) && /hasPrefix/.test(keysFn) && !/dropFirst\(.*prefix\.count\)/.test(keysFn),
   '⭐ 枚举路径走【全量枚举 + 前缀过滤】且不切前缀（源 URL 含下划线时无歧义）',
   keysFn ? (keysFn.match(/dropFirst\([^)]*\)/g) || []).join(' ') : '（找不到 keys(withPrefix:)）');

// ── ⑥ 关键能力不能退化（通用性的地基）──────────────────────────────
console.log('\n=== 6. 关键能力不能退化 ===');
ok(/func getVariable\(\) -> String \{\s*session\.state\.variable/.test(objectsTxt),
   '⭐ source.getVariable() 走【站方变量】（session.state.variable），不是整份书籍变量');
ok(/func setVariable\(_ value: JSValue\)/.test(objectsTxt),
   '⭐ source.setVariable() 存在（站方变量整串替换）');
ok(/session\.sourcePut\(/.test(objectsTxt) && /session\.sourceGet\(/.test(objectsTxt),
   '⭐ source.put/get 走【书源变量 map】（session.sourcePut/sourceGet）');
ok(/func putVariable\(_ key: String, _ value: JSValue\) -> Bool/.test(objectsTxt),
   '⭐ book.putVariable() 存在（书籍变量写回）');
const sv = read('QiReaderLite/Core/SourceVariables.swift');
ok(/sourcevariable\./.test(sv) && /sourcevars\./.test(sv) && /sourcelogin\./.test(sv),
   '⭐ App 侧【站方变量 / 书源变量 / 登录信息】三套槽位彼此分开（不互污）');
// ⭐ URL 规则里的 `@js:` / `<js>` 求值 = 柴阅的 `AnalyzeUrl.analyzeJs()`（权威位置）
const analyzeUrlTxt = read(`${ENG}/Network/AnalyzeUrl.swift`);
ok(/func analyzeJs\(\) throws/.test(analyzeUrlTxt) && /evalJS\(/.test(analyzeUrlTxt) &&
   /try analyzeJs\(\)/.test(analyzeUrlTxt),
   '⭐ 柴阅支持 URL 里的 @js:/<js>（AnalyzeUrl.analyzeJs 真跑 JS · 老引擎事实标准 · 站方大量依赖）');
// ⭐ 登录脚本的 @js: 也要能取出来（RuleSession.inlineJs）
ok(/static func inlineJs\(/.test(read(`${ENG}/Engine/RuleSession.swift`)),
   '⭐ 柴阅能从 loginUi 里取出 @js:/<js> 脚本（RuleSession.inlineJs）');

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
