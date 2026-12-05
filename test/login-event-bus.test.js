#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **门禁：登录页的【书源事件总线】必须整条接通**（2026-12-01）⭐⭐⭐⭐⭐⭐⭐⭐⭐
 *
 * 跑法：node test/login-event-bus.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户现象（2026-12-01）**：
 *   「登录界面有些按钮是进去子菜单的」⇒ 点平台按钮**没反应** ⇒ 要重进登录才切得过去⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **根因（三段链，缺一段就静默失效）**：
 *   ① **站方脚本**：`nhMenuGo(tag)` ⇒ `source.put("nhMenuTag", tag)`
 *      ＋ `java.reLoginView()`（要求宿主**重画**登录界面）＋ `java.upUiData(...)`（往表单**写值**）⭐⭐⭐
 *   ② **引擎**：`JavaBridge` 把 `reLoginView` / `upLoginData` 注册进 `java`
 *      （⚠️ 安卓/Legado 的名字是 **`upUiData`** ⇒ 柴阅只注册 `upLoginData` ⇒ 站方那句**抛异常**
 *      而站方自己 `try/catch` 吞了 ⇒ **外面什么都看不到** ⇒ 「点了没反应」）⭐⭐⭐
 *   ③ **宿主**：以前**从来没注册过引擎的事件回调** ⇒ `.notify(.reLoginView)` **打到空气**
 *      ⇒ 登录页**不换行** ⇒ 二级菜单永远切不过去⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉的六件事**：
 *   ① **引擎侧**：`upUiData` 必须注册（= `upLoginData` 的别名）⇒ 且退出时要一起删⭐⭐⭐
 *   ② **宿主侧**：`ChaiyueRuntime.installUI()` 必须注册事件回调 ⇒ 交 `LoginEventBus`⭐⭐⭐
 *   ③ **登录页**：必须监听总线（重画 + 写值两路都要）⭐⭐⭐
 *   ④ **层级归位**：登录页**不许**再挂书源级的东西（变量设置 / 站方变量编辑）⭐⭐⭐
 *   ⑤ **接线完整性**：书源列表 → 详情面板 → 变量面板 / 登录面板⭐⭐⭐
 *   ⑥ **行为级**：总线**真编真跑**（不是文本匹配）⇒ 计数必须单调递增⭐⭐⭐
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

// 剥注释（项目纪律：注释里写的东西不算代码）
const stripComments = (src) => src
  .split('\n')
  .map((l) => {
    const t = l.trim();
    if (t.startsWith('//')) return '';
    const i = l.indexOf('//');
    return i >= 0 ? l.slice(0, i) : l;
  })
  .join('\n');

const BRIDGE_REL = 'LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift';
const BUS_REL = 'QiReaderLite/Core/LoginEventBus.swift';
const RUNTIME_REL = 'QiReaderLite/Core/ChaiyueRuntime.swift';
const HOST_REL = 'QiReaderLite/Features/Sources/SourceLoginSheet.swift';
const DETAIL_REL = 'QiReaderLite/Features/Sources/SourceDetailView.swift';
const VARS_REL = 'QiReaderLite/Features/Sources/SourceVariablesSheet.swift';
const LIST_REL = 'QiReaderLite/Features/Sources/SourcesView.swift';
const PANEL_REL = 'LegadoEngine/Sources/ChaiyueReader/ChaiyueSourceDetailPanel.swift';
const FACADE_REL = 'LegadoEngine/Sources/LegadoEngine/ChaiyueSourceDetailPanelBridge.swift';

const bridge = stripComments(read(BRIDGE_REL));
const bus = stripComments(read(BUS_REL));
const runtime = stripComments(read(RUNTIME_REL));
const host = stripComments(read(HOST_REL));
const detail = stripComments(read(DETAIL_REL));
const vars = stripComments(read(VARS_REL));
const list = stripComments(read(LIST_REL));
const panel = stripComments(read(PANEL_REL));
const facade = stripComments(read(FACADE_REL));

// ── ① 引擎侧：`upUiData` 必须是别名 ─────────────────────────────────
console.log('=== ① 引擎侧：`java.upUiData` 必须注册（= `upLoginData` 的别名）===');
ok(bridge.length > 0, `① ${BRIDGE_REL} 在`);
const extNames = (bridge.match(/loginExtensionNames\s*=\s*\[([^\]]*)\]/) || ['', ''])[1];
ok(/reLoginView/.test(extNames), '① 登录扩展名单里有 `reLoginView`（站方切子菜单靠它）');
ok(/upLoginData/.test(extNames), '① 登录扩展名单里有 `upLoginData`（柴阅原版）');
ok(/upUiData/.test(extNames),
   '⭐⭐⭐ 登录扩展名单里有 `upUiData`（★ 安卓/Legado 的名字 ⇒ 站方用的是这个）');
// ⭐ 两个名字必须走**同一份实现**（别名）⇒ 不许各写一份（会漂）
ok(/for name in \["upLoginData",\s*"upUiData"\]/.test(bridge),
   '⭐⭐⭐ `upLoginData` 与 `upUiData` 由**同一个循环**注册（⇒ 行为逐字一致）');
ok(/define\(java, name\)/.test(bridge), '⭐⭐⭐ 注册用的是循环变量 `name`（⇒ 两个名字都真的注册上了）');
// ⭐ 退出登录上下文时要把这两个名字都删掉（否则属性残留 ⇒ 别的上下文还能调）
ok(/for name in Self\.loginExtensionNames/.test(bridge),
   '⭐ 退出登录上下文时按**同一个名单**删属性（⇒ `upUiData` 也会被删干净）');
// ⭐ 两种事件都要真的发出去
ok(/\.notify\(\.reLoginView\(sourceKey:/.test(bridge), '① `reLoginView` 事件真的发出去');
ok(/\.notify\(\.upLoginData\(data:/.test(bridge), '① `upLoginData` 事件真的发出去（`upUiData` 走同一条）');

// ── ② 宿主侧：必须注册事件回调 ─────────────────────────────────────
console.log('\n=== ② 宿主侧：引擎事件必须有人接（以前打到空气 ⇒ 点了没反应）===');
ok(bus.length > 0, `② ${BUS_REL} 在`);
ok(/class LoginEventBus/.test(bus), '② 有 `LoginEventBus` 这只总线');
ok(/@Published private\(set\) var reloadTick/.test(bus), '② 总线有 `reloadTick`（重画计数）');
ok(/@Published private\(set\) var reloadKey/.test(bus), '② 总线有 `reloadKey`（这次重画针对哪个源）');
ok(/@Published private\(set\) var data/.test(bus), '② 总线有 `data`（站方写进来的表单值）');
ok(/@Published private\(set\) var dataKey/.test(bus), '② 总线有 `dataKey`（这批值属于哪个源）');
ok(/case \.reLoginView\(let key\)/.test(bus) && /case \.upLoginData\(let data, let key\)/.test(bus),
   '② 总线认识 `reLoginView` 与 `upLoginData` 两种事件');
ok(runtime.length > 0, `② ${RUNTIME_REL} 在`);
ok(/environment\.setEventHandler/.test(runtime),
   '⭐⭐⭐ `installUI()` 注册了引擎事件回调（★ 以前一次都没注册 ⇒ 通知打到空气）');
ok(/LoginEventBus\.shared\.handle\(event\)/.test(runtime),
   '⭐⭐⭐ 回调把事件交给 `LoginEventBus`（⇒ 登录页才收得到）');
ok(/Task \{ @MainActor in/.test(runtime),
   '⭐⭐⭐ 回调切主线程（★ 引擎回调来自后台线程 ⇒ `@Published` 必须主线程改）');

// ── ③ 登录页：必须监听总线 ─────────────────────────────────────────
console.log('\n=== ③ 登录页：必须监听总线（重画 + 写值两路都要）===');
ok(host.length > 0, `③ ${HOST_REL} 在`);
ok(/@ObservedObject private var bus = LoginEventBus\.shared/.test(host),
   '⭐⭐⭐ 登录页订阅了 `LoginEventBus`');
ok(/\.onChange\(of: bus\.reloadTick\)/.test(host),
   '⭐⭐⭐ 登录页监听 `reloadTick`（★ 站方 `java.reLoginView()` ⇒ 重画行）');
ok(/\.onChange\(of: bus\.data\)/.test(host),
   '⭐⭐⭐ 登录页监听 `data`（★ 站方 `java.upUiData()` ⇒ 往表单写值）');
ok(/bus\.reloadKey == source\.bookSourceUrl/.test(host),
   '⭐⭐⭐ 重画事件按**源键**过滤（⇒ 别的源在登录时不会把这一页换掉）');
ok(/bus\.dataKey == source\.bookSourceUrl/.test(host),
   '⭐⭐⭐ 写值事件按**源键**过滤');
ok(/await reloadRows\(\)/.test(host), '⭐⭐⭐ 收到重画事件 ⇒ 重新取行');
ok(/private func reloadRows\(\) async/.test(host), '⭐⭐⭐ 有 `reloadRows()`（重画专用入口）');
ok(/loadRows\(preferStation: true\)/.test(host),
   '⭐⭐⭐⭐⭐ `reloadRows()` 走 `preferStation: true`（★ 站方刚生成的行必须赢 ⇒ 否则还是旧菜单）');
ok(/private func loadRows\(preferStation: Bool\)/.test(host), '⭐⭐⭐ 有 `loadRows(preferStation:)`');
ok(/if preferStation \{/.test(host),
   '⭐⭐⭐⭐⭐ `loadRows` 里**站方行优先**的分支在（★ 少了它 ⇒ 菜单切不动）');
// ⚠️ 写值必须真的写进表单值（不然站方的「当前状态」永远是空的）
const dataHandler = (() => {
  const i = host.indexOf('.onChange(of: bus.data)');
  return i < 0 ? '' : host.slice(i, i + 1200);
})();
ok(/values = merged/.test(dataHandler) || /merged\[k\] = v/.test(dataHandler),
   '⭐⭐⭐ 写值事件 ⇒ 真的把值并进 `values`（★ 不写 ⇒ 站方写的东西看不到）');

// ── ④ 层级归位：登录页不许再挂书源级的东西 ─────────────────────────
console.log('\n=== ④ 层级归位：「变量设置」归【书源详情面板】，不在登录页 ===');
ok(!/entryRow\(icon: "slider\.horizontal\.3"/.test(host) && !/title: "变量设置"/.test(host),
   '⭐⭐⭐ 登录页没有「变量设置」入口行（★ 2026-12-01 用户截图实证：它在书源详情面板里）');
ok(!/private var varsBox/.test(host), '⭐⭐⭐ 登录页没有 `varsBox`（站方变量编辑器）');
ok(!/proxyBinding/.test(host), '⭐⭐⭐ 登录页没有「本地/云端」抓取方式开关（书源级）');
ok(!/probeLines/.test(host), '⭐⭐⭐ 登录页没有「测速并选最快线路」（书源级）');
ok(vars.length > 0, `④ ${VARS_REL} 在`);
ok(/private var varsBox/.test(vars) && /proxyBinding/.test(vars) && /probeLines/.test(vars),
   '⭐⭐⭐⭐⭐ 能力**搬到** `SourceVariablesSheet` 了（变量 / 抓取方式 / 测速 一个都没丢）');
ok(/fqTokenBox|番茄/.test(vars), '⭐⭐⭐ 番茄 sessionid 兜底也在变量面板里');

// ── ⑤ 接线完整性 ───────────────────────────────────────────────────
console.log('\n=== ⑤ 接线完整性：书源列表 → 详情面板 → 变量 / 登录 ===');
ok(list.length > 0, `⑤ ${LIST_REL} 在`);
// ⚠️ 2026-12-06：build400 加了「批量选择导出」⇒ 点行在选择模式下是勾选、平时才是开详情面板
//   ⇒ 断言改成「点按里必须能走到 detailTarget = s」（行为没变：非选择模式点行 = 开详情面板）
ok(/onTapGesture[\s\S]{0,420}?detailTarget = s/.test(list),
   '⭐⭐⭐ 点书源行 ⇒ 打开【书源详情面板】（★ 柴阅层级；选择模式下才是勾选）');
ok(/sheet\(item: \$detailTarget\)/.test(list) && /SourceDetailView\(sourceURL:/.test(list),
   '⭐⭐⭐ 详情面板是从书源列表弹出来的');
ok(detail.length > 0, `⑤ ${DETAIL_REL} 在`);
ok(/title: "变量设置"/.test(detail) && /showVars = true/.test(detail),
   '⭐⭐⭐ 详情面板里有「变量设置」行（⇒ 点它开变量面板）');
ok(/sheet\(isPresented: \$showVars\)/.test(detail) && /SourceVariablesSheet\(source:/.test(detail),
   '⭐⭐⭐ 「变量设置」⇒ 打开 `SourceVariablesSheet`');
// ⚠️ 2026-12-01：这行**改名成「登录」**（照搬柴阅措辞 ⇒ 见第 ⑩ 节）⭐⭐⭐
ok(/title: "登录"/.test(detail) && /showLogin = true/.test(detail),
   '⭐⭐⭐ 详情面板里有「登录」行（★ 柴阅原版措辞）');
ok(/sheet\(isPresented: \$showLogin\)/.test(detail) && /SourceLoginSheet\(source:/.test(detail),
   '⭐⭐⭐ 「登录与设置」⇒ 打开 `SourceLoginSheet`');
ok(panel.length > 0 && facade.length > 0, '⑤ 柴阅的书源详情面板 + 门面转发在');
ok(/public var extraRows: \[Row\]/.test(panel), '⭐ 柴阅面板有 `extraRows` 插槽（宿主扩展行）');
ok(/public typealias ChaiyueSourceDetailRow = ChaiyueReader\.ChaiyueSourceDetailPanel\.Row/.test(facade),
   '⭐ 门面转出了 `ChaiyueSourceDetailRow`（宿主不能 import ChaiyueReader）');
ok(/ChaiyueSourceDetailPanelBridge\(/.test(detail), '⭐ 详情面板用的是柴阅那层 UI');

// ── ⑥ 行为级：总线真编真跑 ─────────────────────────────────────────
console.log('\n=== ⑥ 行为级：书源事件总线（Linux 编 Swift 真跑）===');
const findSwiftc = () => {
  const cands = [];
  const tc = path.join(root, '..', '.toolchain');
  try {
    for (const e of fs.readdirSync(tc)) {
      if (/swift-6\.[2-9]/.test(e)) cands.push(path.join(tc, e, 'usr', 'bin', 'swiftc'));
    }
  } catch (e) { /* ignore */ }
  cands.push(path.join(root, '..', '.toolchain', 'swift', 'usr', 'bin', 'swiftc'));
  const which = spawnSync('bash', ['-lc', 'command -v swiftc || true'], { encoding: 'utf8' });
  if (which.stdout && which.stdout.trim()) cands.push(which.stdout.trim());
  for (const c of cands) {
    try { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; } catch (e) { /* ignore */ }
  }
  return null;
};
const swiftc = findSwiftc();
const probeSrc = read('test/login-event-bus-probe.swift');
const shimSrc = read('test/linux-shims/CombineShim.swift');
if (!swiftc) {
  ok(false, '⑥ 找得到 swiftc（★ 沙盒里没有 ⇒ 这条门禁验不到行为）');
} else if (!bus.trim() || !probeSrc.trim() || !shimSrc.trim()) {
  ok(false, '⑥ 总线源文件 / 行为探针 / Combine shim 在');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'login-bus-'));
  const wl = path.join(path.dirname(path.dirname(swiftc)), 'lib', 'swift', 'linux');
  const env = Object.assign({}, process.env);
  if (fs.existsSync(wl)) env.LD_LIBRARY_PATH = wl + ':' + (env.LD_LIBRARY_PATH || '');
  // ⚠️ 只去掉两个 import（SwiftUI / LegadoEngine）⇒ 桩由探针提供 ⇒ **其余一字不改** ⇒ 验的是真文件
  const busForProbe = bus.replace(/^\s*import\s+SwiftUI\s*$/m, '')
                          .replace(/^\s*import\s+LegadoEngine\s*$/m, '');
  fs.writeFileSync(path.join(tmp, 'main.swift'), probeSrc, 'utf8');
  fs.writeFileSync(path.join(tmp, 'LoginEventBus.swift'), busForProbe, 'utf8');
  fs.writeFileSync(path.join(tmp, 'CombineShim.swift'), shimSrc, 'utf8');
  const exe = path.join(tmp, 'probe');
  const c = spawnSync(swiftc, ['-swift-version', '5', 'main.swift', 'LoginEventBus.swift', 'CombineShim.swift', '-o', exe],
    { encoding: 'utf8', env, cwd: tmp });
  if (c.status !== 0) {
    ok(false, '⑥ 总线 + 探针编译通过', (c.stdout || '') + (c.stderr || ''));
  } else {
    const r = spawnSync(exe, [], { encoding: 'utf8', env, cwd: tmp });
    const out = r.stdout || '';
    const bad = out.split('\n').filter(l => l.startsWith('BAD'));
    const good = out.split('\n').filter(l => l.startsWith('OK'));
    ok(r.status === 0 && bad.length === 0,
       `⭐ 总线行为验证全过（${good.length} 项）—— 计数单调递增 / 键路由 / 写值 / 后台线程`,
       bad.join(' | '));
    for (const b of bad) console.log(`     ${b}`);
  }
}

// ── ⑦ ⭐⭐⭐ 柴阅 vendor 完整性：搬运时不能漏段 ⭐⭐⭐
//   ⚠️⭐⭐⭐ **2026-12-01 CI 实锤**：我们 vendor 柴阅 `SettingRows.swift` 时**漏了**上游那段
//   `extension SettingRow where Value == EmptyView`（不传右侧值的构造）⭐⭐⭐
//   ⇒ 于是书源详情面板里的「登录 / 分享 / 删除」行（不传右侧值）⇒ **泛型 `Value` 推不出来**
//     ⇒ CI 报「generic parameter 'Value' could not be inferred」⭐⭐⭐
//   ⇒ 沙盒编不了 SwiftUI ⇒ **只有 CI 能抓** ⇒ 这里用文本把「vendor 不能漏段」钉住 ⭐⭐⭐
console.log('\n=== ⑦ 柴阅 vendor 完整性（搬运时漏一段 ⇒ CI 才炸）===');
const settingRows = stripComments(read('LegadoEngine/Sources/ChaiyueReader/Shims/Support/SettingRows.swift'));
ok(settingRows.length > 0, '⑦ 柴阅的 SettingRows.swift 在');
ok(/extension SettingRow where Value == EmptyView/.test(settingRows),
   '⭐⭐⭐ vendor 里有「不传右侧值」的 SettingRow 构造（★ 上游有、我们曾漏 ⇒ CI 实锤）');
ok(/init\(icon: String\? = nil, title: String, chevron: Bool = true, tint: Color\? = nil\)/.test(settingRows),
   '⭐⭐⭐ 那个构造的参数与上游一致');
ok(/value = EmptyView\(\)/.test(settingRows), '⭐⭐⭐ 它的 value 置空（⇒ 右侧不画）');
// ⭐ 面板里「不传右侧值」的行必须存在（⇒ 依赖上面那个扩展）
ok(/SettingRow\(icon: "key", title: "登录"\)/.test(panel),
   '⭐ 详情面板里有「不传右侧值」的行（⇒ 编译期就依赖那个扩展）');

// ── ⑧ ⭐⭐⭐ 宿主不许用【柴阅模块的 internal API】（2026-12-01 CI 实锤）⭐⭐⭐
//   ⚠️⭐⭐⭐ **为什么要有这条**：柴阅的 `Tok` / `.serif()` / `.ui()` / `.num()` / `Image(icon:)` /
//     `.glassRow` / `.press` … **都是柴阅模块里的 internal** ⇒ 宿主（另一个模块）**用不了**⭐⭐⭐
//   ⚠️ **`glassCard` 不在禁列**：宿主**自己**就有一个 `glassCard`（`App/Components.swift`）⭐⭐⭐
//   ⇒ 禁它会误伤宿主自己的实现 ⇒ 只禁**柴阅独有**的那些 ⭐⭐⭐
//   ⇒ 用错 ⇒ **只有 CI 能抓**（沙盒编不了 SwiftUI）⇒ 已连错两次 ⇒ 这里用文本提前钉住 ⭐⭐⭐
console.log('\n=== ⑧ 宿主不许用柴阅 internal API（★ CI 才炸 ⇒ 这里提前钉）===');
const HOST_FILES = [
  'QiReaderLite/Features/Sources/SourceLoginSheet.swift',
  'QiReaderLite/Features/Sources/SourceDetailView.swift',
  'QiReaderLite/Features/Sources/SourceVariablesSheet.swift',
  'QiReaderLite/Features/Sources/ChaiyueActionButtonStyle.swift',
];
const CHAIYUE_ONLY = [
  [/\.serif\(/, '柴阅的 `.serif()` 字体扩展'],
  [/\.ui\(/, '柴阅的 `.ui()` 字体扩展'],
  [/\.num\(/, '柴阅的 `.num()` 字体扩展'],
  [/Tok\./, '柴阅的 `Tok` 颜色'],
  [/Image\(icon:/, '柴阅的 `Image(icon:)` 扩展'],
  [/\.glassRow\(/, '柴阅的 `.glassRow`'],
  [/\.cardSurface\(/, '柴阅的 `.cardSurface`'],
  [/\.qSheet\(/, '柴阅的 `.qSheet`'],
  [/\.groups\b/, '柴阅模型的 `groups` 属性（宿主模型只有 `groupPath`）'],
];
for (const rel of HOST_FILES) {
  const code = stripComments(read(rel));
  ok(code.length > 0, `⑧ ${rel.split('/').pop()} 在`);
  const hits = CHAIYUE_ONLY.filter(([pat]) => pat.test(code)).map(([, what]) => what);
  ok(hits.length === 0,
     `⭐ ${rel.split('/').pop()} 里没有柴阅 internal API（★ 宿主用不了）`,
     hits.join('、'));
}
// ⭐⭐⭐ **「嵌套类型跨文件看不见」**（CI 实锤：`ChaiyueActionButtonStyle` 原来是嵌套的 ⇒ 变量面板用不了）
ok(/^struct ChaiyueActionButtonStyle: ButtonStyle/m.test(read('QiReaderLite/Features/Sources/ChaiyueActionButtonStyle.swift')),
   '⭐⭐⭐ `ChaiyueActionButtonStyle` 是【文件级】类型（★ 嵌套类型别的文件用不了 ⇒ CI 实锤）');
ok(!/private struct ChaiyueActionButtonStyle/.test(read('QiReaderLite/Features/Sources/SourceLoginSheet.swift')),
   '⭐⭐⭐ 登录页里不再有嵌套的那份（⇒ 只有一份实现、两个面板共用）');

// ── ⑨ ⭐⭐⭐ 静态解析必须丢掉 label 行（与柴阅解析器一致）⭐⭐⭐
//   ⚠️ 站方的 loginUi 有几十条 `type: "label"`（分节标题）⭐⭐⭐
//   ⇒ 柴阅的解析器只认 5 种 type ⇒ label 被丢掉 ⭐⭐⭐
//   ⇒ 轻阅以前保留了 ⇒ 静态解析一成功 ⇒ 几十个 label 变成**几十个输入框** ⇒ 登录页没法看 ⭐⭐⭐
console.log('\n=== ⑨ 静态解析丢 label（★ 否则登录页会冒出一堆输入框）===');
ok(/== "label" \{ return nil \}/.test(host),
   '⭐⭐⭐ 静态解析跳过 `label` 行（★ 与柴阅解析器一致）');

// ── ⑩ ⭐⭐⭐⭐⭐ **层级：登录必须先进【书源详情面板】（柴阅层级）** ⭐⭐⭐⭐⭐
//   ⇒ 用户原话（2026-12-01）：「登录应该先进的是图二这种，然后点登录再试书源登录」⭐⭐⭐
//   ⇒ 柴阅：点源行 ⇒ 书源详情面板 ⇒ 点「登录」⇒ 才进书源登录页 ⭐⭐⭐
//   ⇒ 轻阅以前在列表行上直接给一个钥匙 ⇒ **绕过详情面板** ⇒ 层级不一致 ⭐⭐⭐
console.log('\n=== ⑩ 层级：登录只从【书源详情面板】进（柴阅层级）===');
ok(!/loginTarget/.test(list) && !/key\.horizontal/.test(list),
   '⭐⭐⭐⭐⭐ 书源列表页没有钥匙登录入口（★ 绕过详情面板 ⇒ 层级跟柴阅不一致）');
ok(/title: "登录"/.test(detail),
   '⭐⭐⭐⭐⭐ 详情面板里那行就叫「登录」（★ 柴阅原版的措辞）');
ok(/showLogin = true/.test(detail) && /SourceLoginSheet\(source:/.test(detail),
   '⭐⭐⭐⭐⭐ 点「登录」⇒ 进书源登录页');

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
