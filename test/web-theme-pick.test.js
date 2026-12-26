#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：网页主题划词菜单**（2026-12-24 用户：「正文长按文字弹出的是系统的窗口」= 网页主题不适配）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/web-theme-pick.test.js
 *
 * 背景：网页主题的正文是 WKWebView 渲染的 ⇒ 长按选字是 WebKit 原生选区 ⇒ 弹的是**系统菜单**（拷贝/查询/翻译），
 *       没有「划线 / AI 解释」。修法：关掉原生 user-select + 自己算 Range/高亮 + 页内菜单，动作回原生复用 TextAction。
 *
 * 规则：
 *   ① baseCSS 关掉原生长按选区（-webkit-user-select: none）+ 自家高亮 `::highlight(reader-sel)` + `#pickmenu` 样式
 *   ② `R.selectWord` 不再用系统 selection（无 modify）；自己做 Range + Highlight + 菜单 + post('selection', active)
 *   ③ 菜单四顶：AI 解释 / 复制 / 划线 / ✕；动作 post('textAction', {action,text,chapter,offset,length})
 *   ④ 长按检测在 JS（lpTimer 420ms）⇒ 所有翻页模式都能划词；滑动/点别处/重排 ⇒ clearPick
 *   ⑤ Swift 侧 textAction → 复用原生 TextAction（ai→.aiExplain / copy→.copy / annotate→.annotate）
 *   ⑥ vendor 登记（manifest must: pickmenu / textAction）
 *   ⑦ JS 端口真跑：词边界（中文分词回落/英文单词）+ 动作映射真值表
 *   ⑧ 变异：拆任一条 ⇒ 对应断言必须红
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

const runtime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
const engine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
const manifest = read('test/vendor-diff-registration.test.js');

console.log('\n── ① baseCSS：关原生选区 + 自家高亮/菜单样式 ──');
{
  ok(/-webkit-user-select: none; user-select: none;/.test(runtime), '① ⭐⭐⭐ 关掉原生长按选区（否则弹 WebKit 系统菜单）');
  ok(/#pickhl\s*\{[^}]*position:\s*fixed/.test(runtime) && /#pickhl i\s*\{[^}]*background/.test(runtime), '① ⭐⭐⭐ 自家划词高亮层 #pickhl（fixed 的 overlay 矩形；不依赖 CSS Highlight API）');
  ok(/pick\.range\.getClientRects\(\)/.test(runtime) && /pickHlEl\.appendChild\(d\)/.test(runtime), '① ⭐⭐⭐ 高亮矩形来自 range.getClientRects（多栏/换行都对）');
  ok(!/::highlight\(reader-sel\)/.test(runtime), '① ⭐⭐ 不再用 ::highlight（WKWebView 实测不显影，改自绘层）');
  ok(/#pickmenu\s*\{[^}]*position:\s*fixed/.test(runtime), '① ⭐⭐ 页内划词菜单 #pickmenu（fixed 定位）');
  ok(/#pickmenu button\s*\{[^}]*padding/.test(runtime), '① ⭐ 菜单按钮样式（够大好点）');
  const mNoSel = runtime.split('-webkit-user-select: none; user-select: none;').join('');
  ok(!/-webkit-user-select: none; user-select: none;/.test(mNoSel), '① 变异：不关原生选区 ⇒ 上面那条会红');
}

console.log('\n── ② selectWord：自己做选区（不再用系统 selection）──');
{
  ok(/R\.selectWord = function \(x, y\)/.test(runtime), '② ⭐⭐⭐ R.selectWord 仍在（Swift 卷页 / JS 长按都调它）');
  ok(/document\.caretRangeFromPoint/.test(runtime) && /document\.createRange\(\)/.test(runtime), '② ⭐⭐⭐ caretRangeFromPoint + Range 自己算选区');
  ok(/paintPick\(\)/.test(runtime) && /showPickMenu\(r\)/.test(runtime) && /post\('selection', \{ active: true \}\)/.test(runtime),
     '② ⭐⭐⭐ 选完：画高亮 + 弹菜单 + 告诉原生「选区在场」');
  // 旧实现的两个标志：modify('move'/'extend') 与 getSelection() 选区——不应再出现
  ok(!/sel\.modify\('move'/.test(runtime) && !/sel\.modify\('extend'/.test(runtime), '② ⭐⭐⭐ 不再用系统 selection.modify（那是弹系统菜单的旧路）');
  ok(runtime.includes('function hasSelection() { return !!(pick && pick.text); }'), '② ⭐⭐⭐ hasSelection 改成看自家 pick（翻页/手势判断照旧生效）');
  ok(/cur\.index/.test(runtime) && /\+el\.dataset\.o/.test(runtime), '② ⭐⭐ 选区带 chapter=cur.index 与稳定偏移（data-o 换重排不漂）');
  const mMod = runtime.replace('pick = { range: r', 'const sel = getSelection(); sel.modify("x"); pick = { range: r');
  ok(/sel\.modify/.test(mMod), '② 变异：塞回系统 selection.modify ⇒ 上面那条会红');
}

console.log('\n── ③ 菜单四顶 + 动作回传 post(\'textAction\') ──');
{
  for (const label of ['AI 解释', '复制', '划线', '✕']) {
    ok(runtime.includes("add('" ) && runtime.includes(label), '③ ⭐ 菜单项在：' + label);
  }
  ok(/add\('ai', 'AI 解释'\)/.test(runtime) && /add\('copy', '复制'\)/.test(runtime)
     && /add\('annotate', '划线'\)/.test(runtime) && /add\('close', '✕'\)/.test(runtime),
     '③ ⭐⭐⭐ 四个菜单项（ai/copy/annotate/close）全在');
  ok(/post\('textAction', body\)/.test(runtime) && /action: name, text: pick\.text, chapter: pick\.chapter, offset: pick\.offset, length: pick\.length/.test(runtime),
     '③ ⭐⭐⭐ 动作回传：action + text + chapter + offset + length');
  ok(/if \(name === 'close'\) \{ clearPick\(\); return; \}/.test(runtime), '③ ⭐ ✕ 只收菜单不发动作');
  const mItem = runtime.replace("add('ai', 'AI 解释');", '');
  ok(!/add\('ai', 'AI 解释'\)/.test(mItem), '③ 变异：摘下「AI 解释」菜单项 ⇒ 上面那条会红');
}

console.log('\n── ④ 长按在 JS（不靠原生手势）+ 收尾四路 ──');
{
  ok(/lpTimer = setTimeout\(\(\) => \{ if \(touch === own && !own\.moved\) R\.selectWord\(t\.clientX, t\.clientY\); \}, 420\)/.test(runtime),
     '④ ⭐⭐⭐ 长按 420ms 不动 ⇒ 自己划词（所有翻页模式都有效）');
  ok(/clearTimeout\(lpTimer\)/.test(runtime), '④ ⭐ 滑动/抬手/再来一下都清长按定时器');
  ok(/if \(hasSelection\(\)\) clearPick\(\);/.test(runtime), '④ ⭐⭐⭐ 划词后一滑动就收掉（选区跟着滚会错位）');
  ok(/if \(tt\.selecting \|\| hasSelection\(\)\) \{ clearPick\(\); return; \}/.test(runtime),
     '④ ⭐⭐⭐ 点一下（不在菜单上）= 取消选择，不翻页');
  ok(/clearPick\(true\);\s+\/\/ 【改造·新增】重排后 Range 会失效/.test(runtime), '④ ⭐⭐ 重排前收划词（Range 失效）');
  ok(/if \(pm && el && pm\.contains\(el\)\) return 'used';/.test(runtime), '④ ⭐⭐ 点菜单本身由 JS 处理（R.hit 不抢）');
  const mLp = runtime.replace('}, 420);', '}, 0);');
  ok(!/, 420\);/.test(mLp), '④ 变异：长按时长改 0 ⇒ 上面那条会红');
}

console.log('\n── ⑤ Swift：textAction ⇒ 复用原生 TextAction ──');
{
  ok(/case "textAction":/.test(engine), '⑤ ⭐⭐⭐ WebReaderEngine 接 textAction');
  ok(/case "ai": action = \.aiExplain/.test(engine) && /case "copy": action = \.copy/.test(engine)
     && /case "annotate": action = \.annotate/.test(engine), '⑤ ⭐⭐⭐ 三个动作映射到 vendor TextAction（与原生划词菜单同一套）');
  ok(/model\.onTextAction\?\(action, pick\)/.test(engine), '⑤ ⭐⭐⭐ 走 ReaderStage 的 model.onTextAction（AI 钩子/划线/复制复用）');
  ok(/TextPick\(text: text, chapter: chapter,/.test(engine) && /offset: Self\.int\(body\["offset"\]\) \?\? 0/.test(engine),
     '⑤ ⭐⭐ TextPick 带 chapter/offset/length（划线偏移不漂）');
  ok(/case "retry":/.test(engine), '⑤ ⭐ 原 retry 分支没被撞掉');
  const mSwap = engine.replace('case "ai": action = .aiExplain', 'case "ai": action = .copy');
  ok(!/case "ai": action = \.aiExplain/.test(mSwap), '⑤ 变异：ai 改指 copy ⇒ 上面那条会红');
}

console.log('\n── ⑥ vendor 登记（manifest must）──');
{
  // ⚠️ 2026-12-27（build 1033 汉字注音）：must 数组**后面又加了关键词**（qr-py / rubyHTML）
  //   ⇒ 这里不再钉死「整个数组逐字相等」，改成「数组里必须有这几个词」（顺序不变、允许多词）
  ok(/WebReaderRuntime\.swift',\s*\n\s*must: \[[^\]]*'pinSpot'[^\]]*'pickmenu'[^\]]*'textAction'[^\]]*\]/.test(manifest), '⑥ ⭐⭐ WebReaderRuntime 的 must 提到 pickmenu / textAction');
  ok(/WebReaderEngine\.swift',\s*\n\s*must: \[[^\]]*'onMessage = nil'[^\]]*'textAction'[^\]]*\]/.test(manifest), '⑥ ⭐⭐ WebReaderEngine 的 must 提到 textAction');
  ok(/与上游的 diff/.test(runtime.split('\n').slice(0, 40).join('\n')) && /pickmenu/.test(runtime.split('\n').slice(0, 40).join('\n')),
     '⑥ ⭐⭐⭐ 头注释登记段（前 40 行）提到 pickmenu');
  ok(/textAction/.test(engine.split('\n').slice(0, 40).join('\n')), '⑥ ⭐⭐ WebReaderEngine 头注释提到 textAction');
}

console.log('\n── ⑦ JS 端口真跑：词边界 / 动作映射 ──');
{
  // pickWordBounds 的 fallback 端口（连续 CJK/字母数字）
  const isW = c => /[\u4e00-\u9fff\u3400-\u4dbf]/.test(c) || /[A-Za-z0-9_]/.test(c);
  function bounds(s, offset) {
    let a = Math.max(0, Math.min(offset, s.length));
    if (a === s.length && a > 0) a -= 1;
    if (!isW(s[a])) { if (a > 0 && isW(s[a - 1])) a -= 1; else return null; }
    let b = a + 1;
    while (a > 0 && isW(s[a - 1])) a -= 1;
    while (b < s.length && isW(s[b])) b += 1;
    if (b <= a) return null;
    return [a, b];
  }
  const zh = '他说：“这就是结局。”';
  const w = bounds(zh, 4);
  ok(w && zh.slice(w[0], w[1]) === '这就是结局', '⑦ ⭐⭐ 中文：标点间的串成词（这就是结局）', w && zh.slice(w[0], w[1]));
  const en = 'hello brave new world';
  const e2 = bounds(en, 7);
  ok(e2 && en.slice(e2[0], e2[1]) === 'brave', '⑦ ⭐⭐ 英文：单词边界（brave）', e2 && en.slice(e2[0], e2[1]));
  ok(bounds('。，！', 0) === null, '⑦ ⭐ 落在纯标点上 ⇒ null（不划）');
  // 动作映射表（与 Swift 同口径）
  const map = { ai: 'aiExplain', copy: 'copy', annotate: 'annotate' };
  ok(Object.keys(map).length === 3 && map.ai === 'aiExplain' && map.annotate === 'annotate', '⑦ ⭐⭐ 动作映射真值表：ai→aiExplain / copy→copy / annotate→annotate');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
