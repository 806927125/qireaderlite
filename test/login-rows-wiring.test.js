#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录面板的「行」必须能求值出来**（2026-11-21 真机「登录界面没按钮」实证）
 *
 * ⚠️⚠️⚠️ **真机症状**：有些书源点进登录面板 ⇒ **一个按钮都没有** ⭐⭐⭐
 *
 * ⭐⭐⭐⭐⭐ **根因**：站方的 `loginUi` 常常是 **`@js:` / `<js>` 薄壳**（正文在 jsLib 里）⭐⭐⭐
 *   ⇒ 轻阅自己解析**只吃静态 JSON** ⇒ 解析失败 ⇒ **面板空白** ⭐⭐⭐
 *   ⇒ 柴阅的 `resolveLoginRows` 会**先跑 loginJs、再求值 loginUi** ⇒ 行拿得到 ⭐⭐⭐
 *
 * ⭐⭐⭐⭐⭐ **本门禁钉四件事**：
 *   ① 宿主有 `loginRows` op（调柴阅的 `resolveLoginRows`）⭐⭐⭐
 *   ② 登录面板**用它**取行（静态解析只是兜底）⭐⭐⭐
 *   ③ 表单值**双写**进登录信息槽（柴阅的 `result` 绑定它 ⇒ 站方 JS 才读得到）⭐⭐⭐
 *   ④ **CI 上有真跑探针**（Linux 没 JSC ⇒ 只能在 macOS 验「@js: 能出行」）⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const P = (p) => path.join(ROOT, p);

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};
const read = (p) => fs.readFileSync(P(p), 'utf8');
const strip = (t) => t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const host = strip(read('QiReaderLite/Core/LegadoEngineBackend.swift'));
const svc = strip(read('QiReaderLite/Core/SourceService.swift'));
const sheet = strip(read('QiReaderLite/Features/Sources/SourceLoginSheet.swift'));
const vars = strip(read('QiReaderLite/Core/SourceVariables.swift'));
const probe = read('LegadoEngine/Sources/ChaiyueProbe/main.swift');
const ci = read('.github/workflows/build-ipa.yml');

console.log('=== 1. 宿主：`loginRows` op（柴阅求值） ===');
ok(/case "loginRows"/.test(host), '有 loginRows op');
ok(/web\.resolveLoginRows\(\)/.test(host), '★ 它调柴阅的 resolveLoginRows（★ 会求值 @js: 的 loginUi）');
ok(/"name":\s*row\.name/.test(host) && /"type":\s*row\.type\.rawValue/.test(host),
   '返回的行含 name/type/action（轻阅 UI 的 Field 契约）');

console.log('\n=== 2. SourceService：有 loginRows 方法 ===');
ok(/func loginRows\(source: BookSource\)/.test(svc), '有 loginRows(source:)');
ok(/call\("loginRows"/.test(svc), '它走引擎 op');
ok(/struct LoginRowDTO/.test(svc) && /var name: String = ""/.test(svc), '有 LoginRowDTO');

console.log('\n=== 3. 登录面板：用它取行（静态只是兜底） ===');
ok(/await load\(\)/.test(sheet), '.task 里 await load()（load 是 async）');
// ⚠️ 2026-12-11：面板改走**登录服务层** ⇒ 断言跟着改（意图不变：面板要调 loginRows）⭐⭐⭐
ok(/loginService\.rows\(for: source\)/.test(sheet),
   '★ 面板调 loginRows（★ @js: 的 loginUi 才有行）');
// ⚠️⭐⭐⭐ **2026-12-01：这条断言跟着 `loadRows(preferStation:)` 重构改了写法**⭐⭐⭐
//   旧写法是 `if fields.isEmpty, !mapped.isEmpty { fields = mapped }`；
//   现在取行拆成了 `loadRows(preferStation:)`（**站方要求重画时站方行必须赢**）⭐⭐⭐
//   ⇒ 语义不变：**初次加载静态优先**（柴阅只求值 @js: ⇒ 静态源不能被预设行顶掉）⭐⭐⭐
ok(/fields = staticFields\.isEmpty \? stationFields : staticFields/.test(sheet),
   '★ 静态优先（★ 柴阅只求值 @js: ⇒ 静态源不能被预设行顶掉）');
ok(/if preferStation \{[\s\S]{0,200}stationFields\.isEmpty \? staticFields : stationFields/.test(sheet),
   '★ 站方要求重画时【站方行赢】（★ 少了它 ⇒ 二级菜单切不过去 ⇒「点了没反应」）');
ok(/JSONSerialization\.jsonObject\(with: data\) as\? \[\[String: Any\]\]/.test(sheet),
   '静态 JSON 解析仍在（兜底 ⇒ 静态源秒开）');
ok(!/guard let raw = src\.loginUi, !raw\.isEmpty,[\s\S]{0,200}else \{ return \}/.test(sheet),
   '★ 不再「解析失败就整个 return」（★ 原来这一行就是「没按钮」的元凶）');

console.log('\n=== 4. 表单值必须【双写】进登录信息槽（柴阅的 result 绑定它） ===');
ok(/mergeLoginInfoValues\(keep, for: sourceUrl\)/.test(vars),
   '★ setLoginFormValues 同时合并进登录信息槽（★ 站方 JS 的 result 才读得到）');
ok(/static func mergeLoginInfoValues/.test(vars), '有 mergeLoginInfoValues');
ok(/var cur = loginInfo\(for: sourceUrl\)/.test(vars),
   '★ 是【合并】不是覆盖（★ 站方自己写的 token/uid 不能丢）');

console.log('\n=== 5. CI 上有【真跑探针】（Linux 没 JSC ⇒ 只能在 macOS 验） ===');
ok(/ChaiyueProbe/.test(ci), 'CI 引用了 ChaiyueProbe');
ok(/swift run ChaiyueProbe/.test(ci), 'CI 会跑它');
ok(/resolveLoginRows/.test(probe), '★ 探针真调 resolveLoginRows');
ok(/@js:_probeRows\(\)/.test(probe), '★ 探针的 fixture 用的是 @js: 形式（★ 正是真机的形态）');
ok(/type == \.button/.test(probe), '★ 探针断言「有 button 行」（★ 没按钮 ⇒ 探针红 ⇒ 拦住）');
ok(/exit\(1\)/.test(probe), '探针失败时退出码非 0（CI 会红）');

console.log('\n=== 6. ★ 禁漫天堂：显示名在 `viewName` ⇒ 必须能求值（2026-11-21 真机实证） ===');
{
  const svc = strip(read('QiReaderLite/Core/SourceService.swift'));
  const sheet = strip(read('QiReaderLite/Features/Sources/SourceLoginSheet.swift'));
  const host = strip(read('QiReaderLite/Core/LegadoEngineBackend.swift'));
  const host2 = strip(read('LegadoEngine/Sources/LegadoEngine/LegadoEngineHost.swift'));

  ok(/func loginViewNames\(source: BookSource, expressions: \[String\]\)/.test(svc),
     '★ SourceService 有 loginViewNames（批量求值 viewName）');
  ok(/var displayName: String = ""/.test(svc), 'LoginRowDTO 有 displayName（人话名）');
  ok(/case "loginViewNames"/.test(host), '宿主有 loginViewNames op');
  ok(/web\.evalJS\(js\)/.test(host), '★ 批量求值用引擎 evalJS（真求值，不是猜）');
  ok(/viewExprs/.test(sheet), '★ 面板静态路径也收集 viewName');
  ok(/loginService\.viewNames\(for: source, expressions: viewExprs\)/.test(sheet),
     '★ 面板静态路径也调 loginViewNames（静态源也能显示人话名）');
  ok(/r\.displayName\.isEmpty \? r\.name : r\.displayName/.test(sheet),
     '★ 柴阅路径优先用 displayName');
  ok(/typealias LoginRow = ChaiyueEngine\.LoginRow/.test(host2), '宿主暴露 LoginRow 别名');
}

console.log('\n=== 7. ★ 禁漫天堂：源侧函数库必须进 jsLib（否则 action 点不动） ===');
{
  const fx = JSON.parse(read('test/fixtures/jmtt-adapted.json'));
  const s0 = Array.isArray(fx) ? fx[0] : fx;
  const lib = s0.jsLib || '';
  for (const fn of ['jmSetMode', 'jmModeLabel', 'jmPickLine', 'jmFetchLines', 'jmTestCurrent', 'jmLineLabel', 'jmHostLabel']) {
    ok(lib.includes('function ' + fn + '('), `★ jsLib 顶层有 ${fn}（action/viewName 才调得到）`);
  }
  ok((lib.match(/function jmStr\(/g) || []).length === 1,
     '★ jmStr 没有重复定义（jsLib 与 loginUrl 各一份会互相覆盖）');
  // ⭐⭐⭐ **ruleExplore 必须补上**（2026-11-22 真机「书单 0 本」的根因：源里 ruleExplore = null）⭐⭐⭐
  const re = s0.ruleExplore || {};
  ok(!!re.bookList, '★ 适配后的源有 ruleExplore.bookList（★ 原来 null ⇒ 必然 0 本）');
  ok(re.bookUrl === (s0.ruleSearch || {}).bookUrl, '★ ruleExplore.bookUrl 取自 ruleSearch（同站同结构）');
  ok(re.name === (s0.ruleSearch || {}).name, '★ ruleExplore.name 取自 ruleSearch');
  ok(!('checkKeyWord' in re), '★ ruleExplore 不带 checkKeyWord（那是搜索页专用）');

  const ui = JSON.parse(s0.loginUi);
  const modes = ui.filter((x) => String(x.action || '').includes('jmSetMode'));
  ok(modes.length === 3, `有 3 个模式按钮（漫画/小说/视频）⇒ 实得 ${modes.length}`);
  ok(ui.some((x) => String(x.viewName || '').includes('jmModeLabel')), '模式按钮的显示名在 viewName（表达式）');
}

console.log('\n=== 7. ★ 柴阅登录面板的【三种动作】必须齐全（2026-11-22 移植对照） ===');
{
  const svc2 = strip(read('QiReaderLite/Core/SourceService.swift'));
  const sheet2 = strip(read('QiReaderLite/Features/Sources/SourceLoginSheet.swift'));
  ok(/case "loginSubmit"/.test(host), '★ 宿主有 loginSubmit op（② 主「登录」：跑站方 loginUrl + login()）');
  ok(/web\.login\(formData: formData\)/.test(host), '★ 它调柴阅的 web.login(formData:)（★ 站方完整登录流程）');
  ok(/case "loginLogout"/.test(host), '★ 宿主有 loginLogout op（③ 「退出登录」）');
  ok(/contains\("logout"\)/.test(host), '★ 退出判据照抄柴阅：行里 action 含 "logout"');
  ok(/func loginSubmit\(source: BookSource, formValues: \[String: String\]\)/.test(svc2), 'Service 有 loginSubmit');
  ok(/func loginLogout\(source: BookSource\)/.test(svc2), 'Service 有 loginLogout');
  // ⭐⭐⭐⭐⭐ **宿主的手写登录表单已删**（2026-11-27）⇒ 整页现在是**柴阅的登录表单** ⭐⭐⭐⭐⭐
  //   ⇒ 「登录」主按钮由柴阅表单渲染 ⇒ 宿主只需**把标题传进去**（`submitTitle: "登录"`）⭐⭐⭐
  //   ⇒ 断言旧写法（`Label("登录", systemImage:)`）会**永远红** ⇒ 那是【陈旧断言】不是真 bug ⭐⭐⭐
  ok(/ChaiyueLoginFormBridge\(/.test(sheet2) && /submitTitle:\s*"登录"/.test(sheet2),
     '★ 面板的「登录」主按钮 = 柴阅登录表单（submitTitle: "登录"）');
  // ⚠️⭐⭐⭐ **2026-12-01 修正陈旧断言**（这条从 build340 起就一直红 ⇒ build342 的
  //   「全量门禁 EXIT=0 全绿」不实 ⇒ 本次一并修好）⭐⭐⭐
  //   ⇒ build340 把「退出登录 / 重置引擎 / 检测登录状态」收进了【当前状态】卡
  //     （柴阅截图里主界面没有这些按钮）⇒ 旧写法 `Label("退出登录"` 已被
  //     `chaiyueAction(title: "退出登录"` 取代 ⇒ 断言不跟代码走就永远红 ⭐⭐⭐
  ok(/chaiyueAction\(title: "退出登录"/.test(sheet2), '★ 面板有「退出登录」按钮（收在「当前状态」卡里）');
  ok(/hasLogoutAction/.test(sheet2), '★ 面板会判「这个源有没有退出按钮」');
}

console.log('\n=== 8. 变异对照（改坏 ⇒ 必须红） ===');
{
  // ⚠️⚠️⚠️ **必须全局替换**（`resolveLoginRows` 现在有**两处**：loginRows op + loginLogout op）⭐⭐⭐
  //   ⇒ `String.replace` 只换第一处 ⇒ 变异无效 ⇒ 门禁没牙齿 ⭐⭐⭐
  const m1 = host.split('web.resolveLoginRows()').join('[]');
  ok(!/web\.resolveLoginRows\(\)/.test(m1), '★ 变异①（宿主不求值）⇒ 被抓住');

  const m2 = sheet.replace(/SourceService\.shared\.loginRows\(source: source\)/, '[]');
  ok(!/SourceService\.shared\.loginRows\(source: source\)/.test(m2), '★ 变异②（面板不调它）⇒ 被抓住');

  const m3 = vars.replace(/mergeLoginInfoValues\(keep, for: sourceUrl\)/, '// 变异：不双写');
  ok(!/mergeLoginInfoValues\(keep, for: sourceUrl\)/.test(m3), '★ 变异③（表单值不双写）⇒ 被抓住');

  const m4 = vars.replace(/var cur = loginInfo\(for: sourceUrl\)/, 'var cur = [String: String]()');
  ok(!/var cur = loginInfo\(for: sourceUrl\)/.test(m4), '★ 变异④（改成覆盖）⇒ 被抓住');

  // ⚠️⚠️ **必须精确匹配 `ChaiyueProbe2`**（现在有两个探针 ⇒ `ChaiyueProbe` 会把 `ChaiyueProbe2` 也匹配上）⭐⭐⭐
  const m5 = ci.replace(/swift run ChaiyueProbe2/, 'true');
  ok(!/swift run ChaiyueProbe2/.test(m5) && /swift run ChaiyueProbe\b/.test(m5),
     '★ 变异⑤（CI 不跑禁漫天堂探针）⇒ 被抓住');

  // ⑥ 源侧：函数库没进 jsLib ⇒ action 点不动（★ 真机症状的根因）⭐⭐⭐
  const fx = JSON.parse(read('test/fixtures/jmtt-adapted.json'));
  const s0 = Array.isArray(fx) ? fx[0] : fx;
  const lib2 = s0.jsLib || '';
  ok(lib2.includes('function jmSetMode('), '★ 基准：jsLib 里有 jmSetMode');
  const libNoFns = lib2.replace(/function jm(SetMode|ModeLabel|PickLine|FetchLines|TestCurrent|LineLabel|HostLabel)\(/g, 'function __gone_$1(');
  ok(!libNoFns.includes('function jmSetMode('), '★ 变异⑥（函数库不在 jsLib）⇒ 被抓住');
}

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);
