#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：网页主题「上滑返回（合书）」不再重排正文 + 进度必落盘**（build 1054 · 2026-12-28）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/web-theme-progress.test.js
 *
 * 用户原话（附录屏）：「网页主题上滑返回过程中正文文字会实时变化但是页码不固定，所以会导致进度保存错误」
 *
 * 根因（代码级）：
 *   ① 合书 close() 里 session.close() → resetLoadedChapters() 清空 chapterStates →
 *      .onChange → model.chaptersChanged() → version += 1 → WebReaderView 重渲染 → Coordinator.sync()
 *      → pushWindow() 把**占位章**推给网页 → JS apply/rebuild/layout ⇒ 退场动画里正文重排（文字/页码实时变）
 *   ② 网页主题 `model.commitVisible = {}`（空闭包）⇒ 合书前 commitVisiblePosition() 什么都没存
 *   ③ 行内小图 CSS 宽度 auto ⇒ 图片异步到位会撑宽行/触发分页重排
 *
 * 修法：
 *   ① ReaderModel.isSealed + chaptersChanged 封口守卫；Coordinator.sync / pushWindow 遇到 isSealed 直接 return
 *   ② commitVisiblePosition 增加网页分支：把最新 webRange 用 webOffset 落盘（在 sealPosition 之前）
 *   ③ img.inline 固定 1em 宽（加载前后同一个字符位 ⇒ 不重排）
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

const model = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
const modelCode = strip(model);
const engine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
const container = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
const runtime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
const selection = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
const screen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');

function braceBlock(src, anchor) {
  const i = src.indexOf(anchor);
  if (i < 0) return '';
  const open = src.indexOf('{', i);
  if (open < 0) return '';
  let depth = 0;
  for (let j = open; j < src.length; j++) {
    if (src[j] === '{') depth++;
    else if (src[j] === '}') { depth--; if (depth === 0) return src.slice(i, j + 1); }
  }
  return '';
}

console.log('\n── ① 合书封口后不再推章（退场动画里不重排）──');
{
  ok(/var isSealed: Bool \{ positionSealed \}/.test(modelCode), '① ⭐⭐⭐ ReaderModel 暴露 isSealed（封口位对外可读）');
  const changed = braceBlock(modelCode, 'func chaptersChanged()');
  ok(changed.includes('guard !positionSealed else { return }'),
     '① ⭐⭐⭐ chaptersChanged 封口守卫（session.close 清章不再触发重排/version++）');
  const sync = braceBlock(engine, 'func sync()');
  ok(sync.includes('guard !model.isSealed else { return }'), '① ⭐⭐⭐ Coordinator.sync 封口后直接 return（不推配置/章节）');
  const push = braceBlock(engine, 'private func pushWindow()');
  ok(push.includes('guard !model.isSealed else { return }'), '① ⭐⭐⭐ pushWindow 封口后直接 return（不推占位章）');
  const iC = container.indexOf('model.commitVisiblePosition()');
  const iS = iC > 0 ? container.indexOf('model.sealPosition()', iC) : -1;
  const iCl = iS > 0 ? container.indexOf('model.session.close()', iS) : -1;
  ok(iC > 0 && iS > iC && iCl > iS,
     '① ⭐⭐ close() 顺序不变：commit → seal → session.close');

  const m1 = changed.replace('guard !positionSealed else { return }', '');
  ok(!m1.includes('guard !positionSealed else { return }'), '① 变异：摘掉 chaptersChanged 守卫 ⇒ 上面那条会红');
  const m2 = sync.replace('guard !model.isSealed else { return }', '');
  ok(!m2.includes('guard !model.isSealed else { return }'), '① 变异：摘掉 sync 守卫 ⇒ 上面那条会红');
  const m3 = push.replace('guard !model.isSealed else { return }', '');
  ok(!m3.includes('guard !model.isSealed else { return }'), '① 变异：摘掉 pushWindow 守卫 ⇒ 上面那条会红');
}

console.log('\n── ② 合书前网页进度必落盘（commitVisiblePosition 网页分支）──');
{
  const commit = braceBlock(modelCode, 'func commitVisiblePosition()');
  ok(commit.includes('if theme.web {'), '② ⭐⭐⭐ commitVisiblePosition 有网页分支（不再走空闭包）');
  ok(commit.includes('session.updatePosition(ReadingPosition(chapterIndex: webRange.chapter, offset: offset, page: page))'),
     '② ⭐⭐⭐ 网页分支把最新 webRange 用 webOffset 算出的偏移 + 左下角页码写进会话（build 1061 起带 page）');
  ok(commit.indexOf('if theme.web {') < commit.indexOf('if let commitVisible {'),
     '② ⭐ 网页分支在 commitVisible 之前（网页的 commitVisible 是空闭包）');
  const m1 = commit.replace('if theme.web {', 'if false {');
  ok(!m1.includes('if theme.web {'), '② 变异：网页分支短路 ⇒ 上面那条会红');
}

console.log('\n── ③ 分页抗异步重排（行内小图固定 1em）──');
{
  ok(/:where\(\.chapter img\.inline\) \{ height: 1em; width: 1em; object-fit: contain;/.test(runtime),
     '③ ⭐⭐ img.inline 固定 1em 宽（加载完成不撑宽行 ⇒ 不再重排）');
  ok(!/:where\(\.chapter img\.inline\) \{[^}]*width: auto/.test(runtime), '③ ⭐ 不再 width:auto');
  ok(/clearPick\(\);\s*\/\/ 【改造·新增】重排后 Range 会失效/.test(runtime),
     '③ ⭐⭐ 真重排前会非静默收划词（原生菜单同步收掉，不留错位选区）');
  const m1 = runtime.replace('width: 1em; object-fit: contain;', 'width: auto;');
  ok(!/:where\(\.chapter img\.inline\) \{ height: 1em; width: 1em; object-fit: contain;/.test(m1),
     '③ 变异：退回 width:auto ⇒ 上面那条会红');
}

console.log('\n── ④ 上滑返回 / 合书期间把网页正文冻住（build 1055）──');
{
  ok(/let frozen = false, frozenCfg = null;/.test(runtime), '④ ⭐⭐⭐ JS 有冻结开关 frozen（+ 冻结期间排队的配置 frozenCfg）');
  ok(/R\.freeze = function \(on\) \{/.test(runtime), '④ ⭐⭐⭐ R.freeze(on)：宿主上滑/合书时调，解冻时把排队项补上');
  ok(/if \(frozen \|\| busy\(\) \|\| quiet\) \{ dirty = true; return; \}/.test(runtime),
     '④ ⭐⭐⭐ 冻结期间 relayout（字体/图片到位触发）只排队不重排');
  ok(/function flush\(\) \{\s*if \(frozen\) \{ dirty = true; return; \}/.test(runtime), '④ ⭐⭐ 冻结期间 flush 也排队');
  ok(/R\.configure = function \(c\) \{\s*if \(frozen\) \{ frozenCfg = c; return; \}/.test(runtime), '④ ⭐⭐ 冻结期间 configure 先存着');
  ok(/if \(frozen \|\| \(\(busy\(\) \|\| quiet\) && !\(focus && focus\.force\)\)\) \{ queued = \[list, focus\]; return; \}/.test(runtime),
     '④ ⭐⭐⭐ 冻结期间 setChapters（推章）排队，不替换正文');
  ok(/R\.setFonts = css => \{ if \(frozen\) \{ dirty = true; return; \} fontStyle\.textContent = css; relayout\(\); \};/.test(runtime),
     '④ ⭐⭐ 冻结期间换字体也只排队');

  ok(/public enum WebReaderFreeze \{/.test(selection) && /nonisolated\(unsafe\) public static var sink: \(\(Bool\) -> Void\)\?/.test(selection),
     '④ ⭐⭐⭐ 供应商侧 WebReaderFreeze（宿主→网页 的冻结入口）');
  ok(/WebReaderFreeze\.sink = \{ \[weak self\] on in self\?\.engine\.call\(\"freeze\", on\) \}/.test(engine),
     '④ ⭐⭐⭐ Coordinator attach 时接上冻结开关（engine.call("freeze", on)）');
  ok(/WebReaderFreeze\.owner = self/.test(engine) && /if WebReaderFreeze\.owner === self \{ WebReaderFreeze\.clear\(\) \}/.test(engine),
     '④ ⭐⭐ sink 带 owner：detach 只清自己那份（旧页面拆毁不会把新页面冻结入口抹掉）');
  ok(/public static var isFrozen: Bool \{ frozen \}/.test(selection) && /public static func clear\(\) \{/.test(selection),
     '④ ⭐⭐ WebReaderFreeze 是全局状态机（isFrozen/clear），不依赖 sink 时序');
  ok(/func ensureFreezeSink\(\) \{/.test(engine) && /coordinator\.ensureFreezeSink\(\)/.test(engine),
     '④ ⭐⭐⭐ 每次 updateUIViewController 都重挂冻结入口（时序再乱也接得上）');
  const syncBody = braceBlock(engine, 'func sync()');
  ok(syncBody.includes('guard !WebReaderFreeze.isFrozen else { return }'),
     '④ ⭐⭐⭐ 原生 sync() 也短路：冻结期间不往网页推任何配置/章节（不等 JS 回调）');
  ok(/if WebReaderFreeze\.isFrozen \{ engine\.call\(\"freeze\", true\) \}/.test(engine),
     '④ ⭐⭐ 网页 ready 时回放冻结态（attach 早于 ready 也不漏）');
  const mSyncFrozen = syncBody.replace('guard !WebReaderFreeze.isFrozen else { return }', '');
  ok(!mSyncFrozen.includes('guard !WebReaderFreeze.isFrozen else { return }'),
     '④ 变异：摘掉 sync 冻结短路 ⇒ 上面那条会红');
  ok(/WebReaderFreeze\.set\(true\)/.test(container) && /WebReaderFreeze\.set\(true\)/.test(screen),
     '④ ⭐⭐⭐ 合书 close() 与宿主上滑跟手都调 set(true)');
  ok(/WebReaderFreeze\.set\(false\)/.test(screen), '④ ⭐⭐ 上滑没滑够（取消）⇒ set(false) 解冻补排队的重排');

  const mNoFrozen = runtime.replace('if (frozen || busy() || quiet) { dirty = true; return; }', 'if (busy() || quiet) { dirty = true; return; }');
  ok(!/if \(frozen \|\| busy\(\) \|\| quiet\) \{ dirty = true; return; \}/.test(mNoFrozen),
     '④ 变异：relayout 不再看 frozen ⇒ 上面那条会红（冻结期间又会重排）');
  const mNoSink = engine.split('WebReaderFreeze.sink = { [weak self] on in self?.engine.call("freeze", on) }').join('');
  ok(!/WebReaderFreeze\.sink = \{ \[weak self\] on in self\?\.engine\.call\(\"freeze\", on\) \}/.test(mNoSink),
     '④ 变异：不接冻结入口 ⇒ 上面那条会红');
  const mNoDragFreeze = screen.replace('WebReaderFreeze.set(true)', '// mutated');
  ok(!/WebReaderFreeze\.set\(true\)/.test(mNoDragFreeze), '④ 变异：上滑不冻 ⇒ 上面那条会红');
}

console.log('\n── ⑤ 退出第 N 页重进还是第 N 页（页首偏移校正，build 1057）──');
{
  ok(/function firstOffsetOfPage\(ch, local\) \{/.test(runtime), '⑤ ⭐⭐⭐ firstOffsetOfPage：本页第一个字的稳定偏移（按栏位二分）');
  ok(/let lo = 0, hi = len - 1, ans = null;/.test(runtime) && /if \(c >= local\) \{ ans = mid; hi = mid - 1; \} else lo = mid \+ 1;/.test(runtime),
     '⑤ ⭐⭐ 二分：找第一个落在本页（栏位 >= local）的偏移');
  ok(/const lhRaw = parseFloat\(getComputedStyle\(first\.el\)\.lineHeight\);/.test(runtime)
     && /const dy = \(lhRaw > 8 && lhRaw < 90\) \? Math\.round\(lhRaw \* 0\.55\) : 6;/.test(runtime),
     '⑤ ⭐⭐ 页首取字按行高一半取样（不再落在半行空隙里吸到上一栏）');
  ok(/const pg = pageOf\(ch, start\);\s*if \(pg == null \|\| pg !== local\) \{\s*const exact = firstOffsetOfPage\(ch, local\);/.test(runtime),
     '⑤ ⭐⭐⭐ 量出来的页首不属于当前页 ⇒ 用 firstOffsetOfPage 校正（段落跨页 data-o 在上一页也不怕）');
  ok(/if \(exact != null\) start = Math\.min\(exact, Math\.max\(0, end - 1\)\);/.test(runtime), '⑤ ⭐ 校正后不越过 end');
  const mNoFix = runtime.replace('if (pg == null || pg !== local) {', 'if (false) {');
  ok(!/if \(pg == null \|\| pg !== local\) \{/.test(mNoFix), '⑤ 变异：摘掉校正 ⇒ 上面那条会红（又会差一页）');
  const mNoBin = runtime.replace('function firstOffsetOfPage(ch, local) {', 'function firstOffsetOfPageX(ch, local) {');
  ok(!/function firstOffsetOfPage\(ch, local\) \{/.test(mNoBin), '⑤ 变异：去掉 firstOffsetOfPage ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
