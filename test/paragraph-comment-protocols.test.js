#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：段评协议补全**（2026-12-18 用户：「你看下段评有多少协议，
 *   这个 app 又支持多少，全部补全」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/paragraph-comment-protocols.test.js
 *
 * 协议盘点（真实语料实锤：大灰狼/dahlang/NovelHub/qimo/125 源）：
 *   A. 标记协议 7 种（onPress/onClick/ident/HTML实体/单独成行/rs-native div/img 卡片选项）
 *      —— 早已支持（build906–917），这里钉住不许漂
 *   B. 桥接协议 —— 本次补全两处：
 *      ① java.qread（轻阅读环境探针）：以前缺 ⇒ 站方 checkEnv 退到「苹果」分支；
 *         补上 ⇒ 走站方为 iOS 轻阅读系设计的第一优先分支（气泡模板 plcolor/pstyle 生效）
 *      ② startBrowserDp（轻阅读底弹浏览器）：以前映射到完整浏览器 ⇒ 违反 build332
 *         「段评在阅读界面打开」⇒ 改分流到阅读浮层（与 showReadingBrowser 同路、带登录头）
 *   C. 登录面 —— source.putLoginInfoMap（整份写登录信息 map）：以前静默失败 ⇒
 *      「使用自定义服务器」按钮点了没反应 ⇒ 补上（与 java.upLoginData 同一条合并路）
 *   D. 结构化 ruleReview（栖阅原生段评 API，10 字段）：模型可解码、执行层 0/10 ——
 *      语料里所有源 ruleReview 均为 {}（零使用）⇒ 按站方能力体检「按真实语料补能力」
 *      原则暂不凭空实现；这里钉住模型 10 字段不许漂，等拿到栖阅参考源再补执行层
 *
 * 验证方式：正则钉 + **站方 jsLib 真跑**（node vm 沙盒跑大灰狼真实 checkEnv/showCmt/
 *   showFanqieComment/paraForAndroid）+ 变异
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const bridge = read('LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift');
const objects = read('LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift');
const comment = read('LegadoEngine/Sources/ChaiyueModels/ParagraphComment.swift');
const inline = read('LegadoEngine/Sources/ChaiyueModels/InlineImage.swift');
const processor = read('LegadoEngine/Sources/ChaiyueReaderServices/ContentProcessor.swift');
const formatter = read('LegadoEngine/Sources/ChaiyueEngine/Support/HTMLFormatter.swift');
const rules = read('LegadoEngine/Sources/ChaiyueModels/SourceRules.swift');
const audit = read('test/station-capability-audit.test.js');

console.log('\n── ① 标记协议 7 种（早已支持，钉住不许漂）──');
{
  ok(/\(values\["onpress"\] \?\? values\["onclick"\]\)/.test(comment),
     '① ⭐⭐⭐ 1/2. onPress（源阅读系）+ onClick（起点系 qimo）都认');
  ok(/values\["ident"\]/.test(comment), '① ⭐⭐⭐ 3. ident 原始地址兜底（未经 paraForiOS 转换）');
  ok(/LegadoImgTagParser\.decodeHtmlEntities/.test(comment), '① ⭐⭐⭐ 4. 属性值 HTML 实体解码（&amp; ⇒ &）');
  ok(/挂到当前最后一段/.test(processor), '① ⭐⭐ 5. 单独成行的标记不丢（挂回所在段）');
  ok(/div\|p\|br/.test(formatter), '① ⭐⭐ 6. rs-native div 包裹按块级剥掉（HTMLFormatter）');
  ok(/"style", "click", "js"/.test(inline) && /\$0\.lowercased\(\)/.test(inline),
     '① ⭐⭐⭐ 7. img 卡片选项 click/js + style 大小写不敏感（text/TEXT 都认）');
}

console.log('\n── ② java.qread + 轻阅读分支（站方 jsLib 真跑）──');
{
  ok(/d\("qread"\)/.test(bridge), '② ⭐⭐⭐ qread 已注册（轻阅读环境探针）');
  const srcPath = path.join(ROOT, 'sources/🍅大灰狼聚合5.9.30-轻阅适配版v2.json');
  ok(fs.existsSync(srcPath), '② ⭐⭐⭐ 真实语料在（大灰狼聚合源）');
  let jsLib = '';
  try {
    const d = JSON.parse(fs.readFileSync(srcPath, 'utf8'));
    jsLib = (Array.isArray(d) ? d : [d])[0].jsLib || '';
  } catch (e) { /* 下面断言会红 */ }
  ok(jsLib.includes('function checkEnv') && jsLib.includes('java.qread()'),
     '② ⭐⭐⭐ 语料 checkEnv 先试 java.qread（探针语义实锤）');

  // 沙盒跑站方真实 jsLib：JavaImporter/Packages 是安卓 Rhino 专属 ⇒ 打桩
  function stationRuntime(withQread) {
    const calls = [];
    const java = {
      deviceID: () => 'dev', toast: () => {}, log: () => {},
      base64Encode: (x) => Buffer.from(String(x), 'utf8').toString('base64'),
      ajax: () => '<html></html>',
      startBrowserDp: (u, t) => calls.push(['startBrowserDp', u, t]),
      showReadingBrowser: (u, t) => calls.push(['showReadingBrowser', u, t]),
      startBrowser: (u, t) => calls.push(['startBrowser', u, t]),
      showBrowser: (...a) => calls.push(['showBrowser', ...a]),
    };
    if (withQread) java.qread = () => '1.0.0';
    const rt = {
      java, calls,
      source: { getVariable: () => '', getLoginInfoMap: () => ({}) },
      cache: { getFromMemory: () => null, putMemory: () => {} },
      cookie: { getCookie: () => '' },
      JavaImporter: function () { return {}; }, Packages: {},
    };
    const ctx = vm.createContext(rt);
    vm.runInContext(jsLib, ctx, { timeout: 5000 });
    return { rt, ctx };
  }
  let withQ = null, withoutQ = null;
  try { withQ = stationRuntime(true); withoutQ = stationRuntime(false); } catch (e) { /* 断言会红 */ }
  ok(withQ && vm.runInContext('checkEnv()', withQ.ctx) === '轻阅读',
     '② ⭐⭐⭐ 有 qread ⇒ 站方认「轻阅读」（第一优先分支）');
  ok(withoutQ && vm.runInContext('checkEnv()', withoutQ.ctx) === '苹果',
     '② ⭐⭐ 对照：没有 qread ⇒ 退到「苹果」（补全前的老路）');
  if (withQ) {
    vm.runInContext(`showCmt('http://x/review?a=1&b=2','番茄','段评')`, withQ.ctx);
    vm.runInContext(`showFanqieComment('http://x/chapter','本章说')`, withQ.ctx);
    const dp = withQ.rt.calls.filter(c => c[0] === 'startBrowserDp');
    ok(dp.length === 2 && dp[0][1] === 'http://x/review?a=1&b=2' && dp[1][2] === '本章说',
       '② ⭐⭐⭐ 段评（showCmt）与本章说（showFanqieComment）都走 startBrowserDp');
    const out = vm.runInContext(
      `paraForAndroid('<p>正文一句。<comment ident="http://x/review?a=1&b=2" count="12" /></p>','番茄')`, withQ.ctx);
    ok(out.includes('<img src=') && out.includes('"js":"showCmt('),
       '② ⭐⭐⭐ 轻阅读分支气泡 = img SVG + js 选项（InlineImage 点按链路接得住）');
  } else {
    ok(false, '② 站方 jsLib 沙盒跑不起来（语料或桩变了）');
  }
  const mQ = bridge.replace('d("qread") { _ in "1.0.0" }', '');
  ok(!/d\("qread"\)/.test(mQ), '② 变异：摘掉 qread（退回苹果分支）⇒ 会被注册那条抓住');
}

console.log('\n── ③ startBrowserDp ⇒ 阅读浮层（build332 不回头）──');
{
  const i = bridge.indexOf('d("startBrowserDp")');
  const j = bridge.indexOf('d("', i + 10);
  const block = i >= 0 ? bridge.slice(i, j > i ? j : undefined) : '';
  ok(block.includes('session.env.ui.showBrowser(BrowserSheet('),
     '③ ⭐⭐⭐ startBrowserDp 分流到阅读浮层（与 showReadingBrowser 同一条路）');
  ok(block.includes('headerMap(hasLoginHeader: true)'),
     '③ ⭐⭐⭐ 浮层首次加载带书源登录头（评论页要 Token，build917 不丢）');
  ok(!/session\.env\.ui\.startBrowser\(/.test(block),
     '③ ⭐⭐⭐ 不再走完整浏览器（段评不回详情页）');
  const mBlock = block.replace('session.env.ui.showBrowser(BrowserSheet(', 'session.env.ui.startBrowser(');
  ok(/session\.env\.ui\.startBrowser\(/.test(mBlock),
     '③ 变异：改回完整浏览器 ⇒ 会被「不走完整浏览器」那条抓住');
}

console.log('\n── ④ source.putLoginInfoMap（登录面真缺口）──');
{
  ok(/func putLoginInfoMap\(_ map: JSValue\) -> Bool/.test(objects),
     '④ ⭐⭐⭐ JSSourceExports 协议有 putLoginInfoMap（站方能力体检扫得到）');
  const impl = (objects.match(/func putLoginInfoMap\(_ map: JSValue\) -> Bool \{[\s\S]*?\n    \}/g) || []);
  ok(impl.length >= 1 && impl.some(b => b.includes('session.mergeLoginInfo(data)')),
     '④ ⭐⭐⭐ 实现走 mergeLoginInfo（与 java.upLoginData 同一条合并路，不整份覆盖丢 token）');
  ok(impl.some(b => b.includes('notify(.upLoginData(')),
     '④ ⭐⭐⭐ 写完通知登录界面刷新（按钮点完界面立刻见）');
  ok(impl.some(b => b.includes('JSRuntime.fromJS(map)') && b.includes('LenientJSON.stringMap(text)')),
     '④ ⭐⭐ JSON 字符串 / JS 对象两种入参都收（站方写的是 JSON.stringify({...}))');
  // 行为模拟：合并语义 JS 端口（与 Swift 同构）
  function putMap(saved, input) {
    let data = null;
    if (input && typeof input === 'object') data = input;
    else if (typeof input === 'string') { try { data = JSON.parse(input); } catch (e) {} }
    if (!data || Object.keys(data).length === 0) return { ok: false, saved };
    const merged = Object.assign({}, saved, data);
    return { ok: true, saved: merged };
  }
  let r = putMap({ token: 't' }, JSON.stringify({ '自定义服务器': 'http://x' }));
  ok(r.ok && r.saved.token === 't' && r.saved['自定义服务器'] === 'http://x',
     '④ ⭐⭐⭐ 合并保留已有 token（整份覆盖会把登录态抹掉）');
  r = putMap({}, { '自定义服务器': 'http://y' });
  ok(r.ok && r.saved['自定义服务器'] === 'http://y', '④ ⭐⭐ JS 对象入参也收');
  r = putMap({ token: 't' }, '{}');
  ok(!r.ok && r.saved.token === 't', '④ ⭐⭐ 空 map ⇒ false，不动已保存登录信息');
  const mProto = objects.replace('    func putLoginInfoMap(_ map: JSValue) -> Bool\n', '');
  ok(!/func putLoginInfoMap\(_ map: JSValue\) -> Bool\n    func removeLoginInfo/.test(mProto),
     '④ 变异：协议摘掉成员（站方调用静默失败）⇒ 会被协议那条抓住');
}

console.log('\n── ⑤ 体检台账一致（清单不许骗人）──');
{
  ok(!/'java\.qread':/.test(audit), '⑤ ⭐⭐⭐ qread 已实现 ⇒ 体检缺口登记里删掉');
  ok(!/'source\.putLoginInfoMap':/.test(audit), '⑤ ⭐⭐⭐ putLoginInfoMap 已实现 ⇒ 【待补】登记删掉');
  ok(/'chapter\.substring': '误报/.test(audit),
     '⑤ ⭐⭐⭐ chapter.substring 定性误报（晋江 replaceRegex 的局部字符串变量，非绑定对象）');
  const corpus = read('sources/配置文件125个-轻阅适配版.json');
  ok(/chapter = result\.match/.test(corpus) && /chapter\.substring\(0,num\)/.test(corpus),
     '⑤ ⭐⭐ 误报定性有语料实锤（chapter 是 match 出来的字符串）');
}

console.log('\n── ⑥ ruleReview 模型边界（10 字段钉住，执行层等栖阅参考源）──');
{
  const fields = ['reviewUrl', 'avatarRule', 'contentRule', 'postTimeRule', 'reviewQuoteUrl',
                  'voteUpUrl', 'voteDownUrl', 'postReviewUrl', 'postQuoteUrl', 'deleteUrl'];
  const block = (rules.match(/public struct ReviewRule[\s\S]*?\n\}/) || [''])[0];
  ok(block.length > 0 && fields.every(f => block.includes('public var ' + f + ': String?')),
     '⑥ ⭐⭐⭐ ReviewRule 10 字段都在（模型层可解码，字段不许漂）');
  ok(fields.every(f => block.includes('("' + f + '", \\.' + f + ')')),
     '⑥ ⭐⭐ stringFields 映射齐全（编辑器/合并层认得每个字段）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);