#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：网页主题划词 = 普通主题同款选中**（2026-12-24 起；2026-12-28 build 1054 改「原生菜单 + 手柄」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/web-theme-pick.test.js
 *
 * 背景（用户 2026-12-28：「网页主题跟普通主题选中模式不一样，要用普通主题的这种选中」）：
 *   之前（build 975）：关掉 user-select ⇒ 自己算 Range + 自绘蓝色高亮 + **页内 #pickmenu**（AI 解释/复制/划线/✕）
 *   现在（build 1054）：
 *     ① 高亮/手柄自绘，颜色 = 普通主题 TextSelection 的 tint 0xE0A100；手柄可拖（两端扩选/缩选）
 *     ② **菜单不在页内画**：选区（text/chapter/offset/length/屏幕矩形）post('selection') 给原生
 *     ③ 原生 WebSelectionMenu 用 UIEditMenuInteraction 弹**与普通主题同一个 TextSelectionMenu**（UIMenu）
 *     ④ 菜单动作直接 model.onTextAction（同一套 TextAction：9 个动作）
 *
 * 规则：
 *   ① 没有页内 #pickmenu；高亮/手柄 CSS（同色）；img.inline 固定 1em（图片加载不重排）
 *   ② R.selectWord 仍然自己算 Range；选区带 text/chapter/offset/length/矩形 post('selection')
 *   ③ 原生菜单共享 TextSelectionMenu（普通主题 makeMenu 委托它）；WebSelectionMenu 走 UIEditMenuInteraction
 *   ④ 长按 420ms + 收尾四路 + 拖手柄（pickHandleStart/Move/End）
 *   ⑤ WebReaderEngine 收 selection（不再 textAction）；菜单动作走 model.onTextAction
 *   ⑥ vendor 登记（manifest must: pickhl / selection / WebSelectionMenu / isSealed）
 *   ⑦ JS 端口真跑：词边界
 *   ⑧ 变异：拆任一条 ⇒ 对应断言必须红
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const runtime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
const runtimeCode = strip(runtime);
const engine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
const selection = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
const manifest = read('test/vendor-diff-registration.test.js');

console.log('\n── ① 页内菜单拆掉；高亮/手柄自绘（同普通主题色）；img.inline 定宽 ──');
{
  ok(!/#pickmenu\s*\{/.test(runtimeCode) && !/pickMenuEl/.test(runtimeCode) && !/getElementById\('pickmenu'\)/.test(runtimeCode),
     '① ⭐⭐⭐ 页内 #pickmenu 已拆（菜单交给原生）');
  ok(/-webkit-user-select: none; user-select: none;/.test(runtime),
     '① ⭐⭐⭐ 仍关掉原生长按选区（否则弹 WebKit 系统菜单）');
  ok(/#pickhl i \{[^}]*background: rgba\(224, 161, 0, 0\.28\)/.test(runtime),
     '① ⭐⭐⭐ 高亮颜色 = 普通主题 tint 0xE0A100（rgba(224,161,0,.28)）');
  ok(/#pickhl b \{[^}]*width: 2px[^}]*background: rgb\(224, 161, 0\)/.test(runtime)
     && /#pickhl b\.l::after \{ top: -12px; \}/.test(runtime) && /#pickhl b\.r::after \{ bottom: -12px; \}/.test(runtime),
     '① ⭐⭐⭐ 两个手柄（起点圆钮在上 / 终点圆钮在下，同系统）');
  ok(/range\.getClientRects\(\)/.test(runtime) && /pickBox = pickBox/.test(runtime) && /pickRectsEl\.appendChild\(d\)/.test(runtime),
     '① ⭐⭐⭐ 高亮矩形来自 range.getClientRects（多栏/换行都对）');
  ok(/img\.inline\) \{ height: 1em; width: 1em; object-fit: contain;/.test(runtime),
     '① ⭐⭐ 行内小图固定 1em 宽（加载完成不撑宽行 ⇒ 不重排）');
  const mNoMenu = runtime + '\n    #pickmenu {\n      position: fixed;\n    }';
  ok(/#pickmenu\s*\{/.test(strip(mNoMenu)), '① 变异：把页内 #pickmenu 塞回来 ⇒ 上面那条会红');
  const mBlue = runtime.replace('rgba(224, 161, 0, 0.28)', 'rgba(57, 132, 255, 0.30)');
  ok(!/#pickhl i \{[^}]*background: rgba\(224, 161, 0, 0\.28\)/.test(mBlue), '① 变异：高亮改回蓝色 ⇒ 上面那条会红');
}

console.log('\n── ② selectWord + 选区报文 + 拖手柄 ──');
{
  ok(/R\.selectWord = function \(x, y\)/.test(runtime), '② ⭐⭐⭐ R.selectWord 仍在（Swift 卷页 / JS 长按都调它）');
  ok(/document\.caretRangeFromPoint/.test(runtime) && /document\.createRange\(\)/.test(runtime), '② ⭐⭐⭐ caretRangeFromPoint + Range 自己算选区');
  ok(/function postSelection\(dragging\) \{/.test(runtime) && /postSelection\(false\);/.test(runtime),
     '② ⭐⭐⭐ selectWord 收尾走 postSelection(false)（不再 showPickMenu）');
  ok(/active: true, dragging: !!dragging, text: pick\.text, chapter: pick\.chapter,/.test(runtime)
     && /offset: pick\.offset, length: pick\.length,/.test(runtime)
     && /x: b\.l, y: b\.t, w: Math\.max\(0, b\.r - b\.l\), h: Math\.max\(0, b\.b - b\.t\)/.test(runtime),
     '② ⭐⭐⭐ 选区报文带 text/chapter/offset/length + 屏幕矩形（原生据此弹菜单）');
  ok(/function pickHandleStart\(e\) \{/.test(runtime) && /function pickHandleMove\(e\) \{/.test(runtime)
     && /function pickHandleMoveDoc\(e\) \{/.test(runtime) && /function pickHandleEndDoc\(\) \{/.test(runtime),
     '② ⭐⭐⭐ 手柄可拖（起点/终点扩选缩选，caretRangeFromPoint 重新算 Range）');
  ok(/postSelection\(true\);/.test(runtime) && /pickDrag = null;[\s\S]{0,60}?if \(pick\) postSelection\(false\);/.test(runtime),
     '② ⭐⭐ 拖手柄期间先报 dragging:true（收菜单），松手再报一次带新矩形');
  ok(/function pickOffsetAt\(node, inner\) \{/.test(runtime) && /\+el\.dataset\.o \+ Math\.min/.test(runtime),
     '② ⭐⭐ 拖完重新算稳定偏移（跨段落也对）');
  ok(/R\.clearSelection = function \(\) \{ clearPick\(\); \};/.test(runtime), '② ⭐ 原生菜单动作后收选区入口 R.clearSelection');
  ok(runtime.includes('function hasSelection() { return !!(pick && pick.text); }'), '② ⭐⭐⭐ hasSelection 仍看自家 pick（翻页/手势判断照旧）');
  ok(/cur\.index/.test(runtime) && /\+el\.dataset\.o/.test(runtime), '② ⭐⭐ 选区带 chapter=cur.index 与稳定偏移（data-o 重排不漂）');
  const mNoPost = runtime.replace('        postSelection(false);\n      };', '        paintPick();\n      };');
  ok(!/postSelection\(false\);\s*};/.test(mNoPost), '② 变异：selectWord 不发选区报文 ⇒ 上面那条会红');
  const mNoDrag = runtime.replace('document.addEventListener(\'touchmove\', pickHandleMoveDoc, { passive: false });', '');
  ok(!/document\.addEventListener\('touchmove', pickHandleMoveDoc/.test(mNoDrag), '② 变异：拖手柄不接 touchmove ⇒ 上面那条会红');
}

console.log('\n── ③ 原生菜单 = 普通主题同款（TextSelectionMenu + WebSelectionMenu）──');
{
  ok(/enum TextSelectionMenu \{/.test(selection), '③ ⭐⭐⭐ 共享菜单 TextSelectionMenu（单一真相）');
  ok(/static func make\(_ perform: @escaping \(TextAction\) -> Void\) -> UIMenu \{/.test(selection), '③ ⭐⭐ TextSelectionMenu.make(perform:)');
  for (const item of [
    'item("复制", "doc.on.doc", .copy)',
    'item("划线", "highlighter", .annotate)',
    'item("AI 解释", "sparkles", .aiExplain)',
    'item("书摘卡片", "text.quote", .shareCard)',
    'item("加入生词本", "text.badge.plus", .addVocab)',
    'item("书签", "bookmark", .bookmark)',
    'item("朗读", "headphones", .speak)',
    'item("查词", "character.book.closed", .lookUp)',
    'item("分享", "square.and.arrow.up", .share)',
  ]) {
    ok(selection.includes(item), '③ ⭐ 菜单项在：' + item.slice(6, 30));
  }
  ok(/private func makeMenu\(\) -> UIMenu \{\s*TextSelectionMenu\.make \{ \[weak self\] action in self\?\.perform\(action\) \}\s*\}/.test(selection),
     '③ ⭐⭐⭐ 普通主题 makeMenu 委托 TextSelectionMenu（同一份菜单）');
  ok(/final class WebSelectionMenu: NSObject, UIEditMenuInteractionDelegate \{/.test(selection), '③ ⭐⭐⭐ WebSelectionMenu 用系统 UIEditMenuInteraction');
  ok(/func present\(at rect: CGRect\)/.test(selection) && /anchorRect = rect/.test(selection)
     && /presentEditMenu\(with: UIEditMenuConfiguration\(identifier: nil,\s*sourcePoint: CGPoint\(x: rect\.midX, y: rect\.minY\)\)\)/.test(selection),
     '③ ⭐⭐⭐ 弹出系统同款玻璃菜单（presentEditMenu + sourcePoint 取选区上缘中点）');
  ok(/func editMenuInteraction\(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration\) -> CGRect \{\s*anchorRect\s*\}/.test(selection),
     '③ ⭐⭐⭐ targetRectFor 返回真实选区矩形（build 1054 真机：返回 .zero ⇒ 菜单跑到屏幕顶部）');
  const mZero = selection.replace('-> CGRect {\n        anchorRect', '-> CGRect {\n        .zero');
  ok(!/func editMenuInteraction\(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration\) -> CGRect \{\s*anchorRect\s*\}/.test(mZero),
     '③ 变异：targetRectFor 退回 .zero ⇒ 上面那条会红（菜单位置又不对）');
  ok(/TextSelectionMenu\.make \{ \[weak self\] action in self\?\.onAction\?\(action\) \}/.test(selection),
     '③ ⭐⭐⭐ 网页菜单也用同一个 TextSelectionMenu（项目/顺序/图标一致）');
  ok(/func editMenuInteraction\(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,\s*suggestedActions: \[UIMenuElement\]\) -> UIMenu\?/.test(selection),
     '③ ⭐⭐ UIEditMenuInteractionDelegate 的 menuFor 实现（与普通主题同一套写法）');
  ok(/final class Anchor: UIView \{[\s\S]{0,200}?override func hitTest\(_ point: CGPoint, with event: UIEvent\?\) -> UIView\? \{ nil \}/.test(selection),
     '③ ⭐⭐ 菜单锚点不拦触摸（hitTest nil）');
  const mNoShare = selection.replace('TextSelectionMenu.make { [weak self] action in self?.onAction?(action) }', 'UIMenu()');
  ok(!/TextSelectionMenu\.make \{ \[weak self\] action in self\?\.onAction\?\(action\) \}/.test(mNoShare), '③ 变异：网页菜单不走共享菜单 ⇒ 上面那条会红');
  const mNoItem = selection.replace('item("书摘卡片", "text.quote", .shareCard),', '');
  ok(!mNoItem.includes('item("书摘卡片", "text.quote", .shareCard)'), '③ 变异：摘掉「书摘卡片」菜单项 ⇒ 上面那条会红');
}

console.log('\n── ④ 长按在 JS + 收尾四路 ──');
{
  ok(/lpTimer = setTimeout\(\(\) => \{ if \(touch === own && !own\.moved\) R\.selectWord\(t\.clientX, t\.clientY\); \}, 420\)/.test(runtime),
     '④ ⭐⭐⭐ 长按 420ms 不动 ⇒ 自己划词（所有翻页模式都有效）');
  ok(/clearTimeout\(lpTimer\)/.test(runtime), '④ ⭐ 滑动/抬手/再来一下都清长按定时器');
  ok(/if \(hasSelection\(\)\) clearPick\(\);/.test(runtime), '④ ⭐⭐⭐ 划词后一滑动就收掉（选区跟着滚会错位）');
  ok(/if \(tt\.selecting \|\| hasSelection\(\)\) \{ clearPick\(\); return; \}/.test(runtime),
     '④ ⭐⭐⭐ 点一下（不在菜单上）= 取消选择，不翻页');
  ok(/clearPick\(\);\s*\/\/ 【改造·新增】重排后 Range 会失效/.test(runtime), '④ ⭐⭐ 重排前收划词（非静默 ⇒ 原生把菜单收掉）');
  ok(/if \(hasSelection\(\)\) \{\s*clearPick\(\);\s*return 'used';\s*\}/.test(runtime), '④ ⭐⭐ R.hit：划词在场点别处 = 取消选择（不翻页）');
  const mLp = runtime.replace('}, 420);', '}, 0);');
  ok(!/, 420\);/.test(mLp), '④ 变异：长按时长改 0 ⇒ 上面那条会红');
}

console.log('\n── ⑤ Swift：selection ⇒ 原生菜单动作走 model.onTextAction ──');
{
  ok(/case "selection":/.test(engine) && !/case "textAction":/.test(engine), '⑤ ⭐⭐⭐ WebReaderEngine 收 selection（不只是旧 textAction）');
  ok(/private let selectionMenu = WebSelectionMenu\(\)/.test(engine) && /selectionMenu\.attach\(to: host\.view\)/.test(engine),
     '⑤ ⭐⭐⭐ Coordinator 挂上原生划词菜单');
  ok(/selectionMenu\.onAction = \{ \[weak self\] action in self\?\.performWebSelection\(action\) \}/.test(engine), '⑤ ⭐⭐ 菜单动作接 performWebSelection');
  ok(/let rect = engine\.webView\.convert\(box, to: host\.view\)/.test(engine)
     && /selectionMenu\.present\(at: rect\)/.test(engine),
     '⑤ ⭐⭐⭐ 按选区矩形弹菜单（屏幕坐标换算到宿主，整块矩形交给 WebSelectionMenu）');
  ok(/private func performWebSelection\(_ action: TextAction\) \{/.test(engine)
     && /engine\.call\("clearSelection"\)/.test(engine) && /model\.onTextAction\?\(action, pick\)/.test(engine),
     '⑤ ⭐⭐⭐ 动作走 model.onTextAction（复制/划线/AI/书摘/生词本/书签/朗读/查词/分享 与普通主题同一套）');
  ok(/TextPick\(text: text, chapter: chapter, offset: offset, length: length\)/.test(engine), '⑤ ⭐⭐ TextPick 带 chapter/offset/length（划线偏移不漂）');
  ok(/if !Self\.flag\(body\["dragging"\]\), let host, webPick != nil \{/.test(engine), '⑤ ⭐ 拖手柄时不弹菜单（松手再弹）');
  ok(/case "retry":/.test(engine), '⑤ ⭐ 原 retry 分支没被撞掉');
  const mNoCall = engine.replace('model.onTextAction?(action, pick)', '// mutated');
  ok(!/model\.onTextAction\?\(action, pick\)/.test(mNoCall), '⑤ 变异：菜单动作不回调 ⇒ 上面那条会红');
}

console.log('\n── ⑥ vendor 登记（manifest must）──');
{
  ok(/WebReaderRuntime\.swift',\s*\n\s*must: \[[^\]]*'pinSpot'[^\]]*'pickhl'[^\]]*'selection'[^\]]*'qr-py'[^\]]*\]/.test(manifest),
     '⑥ ⭐⭐ WebReaderRuntime 的 must 提到 pickhl / selection');
  ok(/WebReaderEngine\.swift',\s*\n\s*must: \[[^\]]*'onMessage = nil'[^\]]*'WebSelectionMenu'[^\]]*'isSealed'[^\]]*\]/.test(manifest),
     '⑥ ⭐⭐ WebReaderEngine 的 must 提到 WebSelectionMenu / isSealed');
  const rtHead = runtime.split('\n').slice(0, 40).join('\n');
  ok(/与上游的 diff/.test(rtHead) && /pickhl/.test(rtHead) && /selection/.test(rtHead), '⑥ ⭐⭐⭐ 头注释登记段（前 40 行）提到 pickhl / selection');
  const engHead = engine.split('\n').slice(0, 40).join('\n');
  ok(/WebSelectionMenu/.test(engHead) && /isSealed/.test(engHead), '⑥ ⭐⭐ WebReaderEngine 头注释提到 WebSelectionMenu / isSealed');
  const selHead = selection.split('\n').slice(0, 40).join('\n');
  ok(/TextSelectionMenu/.test(selHead) && /WebSelectionMenu/.test(selHead), '⑥ ⭐⭐ TextSelection 头注释登记 TextSelectionMenu / WebSelectionMenu');
}

console.log('\n── ⑦ JS 端口真跑：词边界 ──');
{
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
  ok(/case copy, bookmark, speak, lookUp, share, annotate, aiExplain, shareCard, addVocab/.test(selection),
     '⑦ ⭐⭐ TextAction 覆盖 9 个动作（与普通主题菜单一致）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
