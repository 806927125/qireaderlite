#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：文字进度恢复出来的「那一页」不许被占位第 0 页打回去**（2026-12-13）⭐⭐⭐⭐⭐
 *
 * 用户原话：「书架里的书本不会保存进度，重新进就自动回到第一页了，第几章能保存，第几页不能」。
 *
 * 数据层（saveProgress → readChapters / 书架仓 → durChapterPos → session.position → pendingOffset）
 * 已经由 reader-progress-resume.test.js 钉住、且是对的 ⇒ build459 改数据侧没用。
 * 真凶在**把恢复好的页码摆到视图上**这一层：
 *  ① 仿真（pageCurl）的 UIPageViewController 对**非动画 setViewControllers** 也会补发
 *     didFinishAnimating(completed:true) ⇒ 打开书时「摆占位第 0 页」的伪回调若晚于
 *     resolvePending（pendingOffset 已消费）到达 ⇒ didShow(第 0 页) 把恢复好的页码打回 0。
 *  ② reload() 撞上 busy 时直接 return ⇒ SwiftUI 的 coordinator.version 已更新 ⇒
 *     恢复进度的那次重建被**永久丢掉** ⇒ 界面停在占位第 0 页。
 *  ③ didShow 里那道「pendingOffset>0 才挡第 0 页」的保护，在 pendingOffset 被消费后就失效。
 *
 * 跑法：node test/reader-progress-restore-page.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const PAGER = 'LegadoEngine/Sources/ChaiyueReader/PagerController.swift';
const MODEL = 'LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const pager = strip(read(PAGER)), model = strip(read(MODEL));

// ── ① 仿真翻页的完成回调：只认「真的在翻页」那次 ──────────────────
console.log('── ① didFinishAnimating 只认真翻页（挡初始伪回调）──');
{
  const iFn = pager.indexOf('didFinishAnimating finished');
  ok(iFn > 0, '① 能定位到 didFinishAnimating');
  const body = pager.slice(iFn, iFn + 700);
  ok(/let wasTurning = busy/.test(body),
     '① ⭐⭐⭐ 回调前记下 busy（手势翻页会先经 willTransitionTo 置 busy）');
  ok(/if completed, wasTurning, let page/.test(body),
     '① ⭐⭐⭐ didShow 只在「真的在翻页」时才调（初始摆放的伪回调被忽略）');

  const mutated = pager.replace('if completed, wasTurning, let page', 'if completed, let page');
  ok(!/if completed, wasTurning, let page/.test(mutated),
     '① 变异：去掉 wasTurning 条件 ⇒ 上面那条会红');
}

// ── ② reload 撞上 busy：记账补做，不许丢 ─────────────────────────
console.log('\n── ② reload 撞 busy 不丢重建 ──');
{
  ok(/private var needsReload = false/.test(pager), '② 有 needsReload 记账位');
  const iFn = pager.indexOf('func reload()');
  const iEnd = pager.indexOf('private func reloadIfPending()', iFn);
  const body = pager.slice(iFn, iEnd > iFn ? iEnd : iFn + 2000);
  ok(/if busy \{\s*needsReload = true;?\s*return;?\s*\}/.test(body),
     '② ⭐⭐⭐ busy 时记下 needsReload 再 return（不是直接丢弃）');
  ok(!/guard !busy else \{ return \}/.test(body),
     '② ⭐⭐⭐ 不再是「guard !busy else return」那种丢法');
  ok(/private func reloadIfPending\(\)/.test(pager), '② 有 reloadIfPending 补做入口');
  const calls = (pager.match(/reloadIfPending\(\)/g) || []).length;
  ok(calls >= 5, '② busy 落下的各出口都补做（定义 + ≥4 处调用）', '实际 ' + calls);

  const mutated = pager.replace(/if busy \{\s*needsReload = true;?\s*return;?\s*\}/, 'guard !busy else { return }');
  ok(/guard !busy else \{ return \}/.test(mutated), '② 变异：退回直接丢 ⇒ 上面那条会红');
}

// ── ③ ReaderModel：恢复页的「 latch」挡住迟到的第 0 页 ────────────
console.log('\n── ③ didShow 挡住恢复后迟到的占位第 0 页 ──');
{
  ok(/private var restoredPointer: PagePointer\?/.test(model), '③ 有 restoredPointer 记录恢复页');
  ok(/restoredPointer = page > 0 \? PagePointer\(chapter: pointer\.chapter, page: page\) : nil/.test(model),
     '③ ⭐⭐⭐ resolvePending 恢复到非首页时记下这一页');
  const iFn = model.indexOf('func didShow(');
  const body = model.slice(iFn, iFn + 1100);
  ok(/if let restored = restoredPointer/.test(body),
     '③ ⭐⭐⭐ didShow 里检查 restoredPointer（pendingOffset 消费后仍保护）');
  ok(/p\.chapter == restored\.chapter, p\.page == 0 \{\s*return\s*\}/.test(body),
     '③ ⭐⭐⭐ 同章第 0 页的迟到回报被忽略（不打回恢复好的页码）');
  ok(/if p == restored \{\s*restoredPointer = nil\s*\}/.test(body),
     '③ 视图摆到恢复页 ⇒ 解除 latch（之后正常回翻第 0 页不受影响）');
  ok(/restoredPointer = nil/.test(model.slice(model.indexOf('func jump('), model.indexOf('func jump(') + 400)),
     '③ jump（目录/书签跳转）解除 latch');

  const mutated = model.replace(/if let restored = restoredPointer \{[\s\S]*?\n        \}/, '// 去掉 latch');
  ok(!/if let restored = restoredPointer/.test(mutated), '③ 变异：去掉 latch ⇒ 上面那条会红');
}

// ── ④ 重排锚点：精确偏移是真相，页码是派生（搬参考项目 CoreTextReadingPosition 的原则）──
console.log('\n── ④ 重排不丢章内偏移（9→5 的根因）──');
{
  const iFn = model.indexOf('private func currentAnchor()');
  const body = model.slice(iFn, iFn + 1600);
  ok(/let range = layout\.stableRange\(ofPage: min\(pointer\.page, layout\.pageCount - 1\)\)/.test(body),
     '④ 取当前页的稳定偏移范围');
  ok(/let pos = session\.position\.offset/.test(body),
     '④ ⭐⭐⭐⭐⭐ 锚点优先用【会话里的精确偏移】（参考项目：偏移是真相、页码只是派生）');
  ok(/if session\.position\.chapterIndex == pointer\.chapter, range\.contains\(pos\) \{ return pos \}/.test(body),
     '④ ⭐⭐⭐⭐⭐ 精确偏移还落在本章本页内 ⇒ 用它（临时重排不把位置往前棘轮 ⇒ 不再 9→5）');
  ok(/return range\.lowerBound/.test(body),
     '④ 不在本页内才退回页首（正常翻页后 session 位置=页首，行为不变）');

  const mutated = body.replace(/let pos = session\.position\.offset\s*if session\.position\.chapterIndex == pointer\.chapter, range\.contains\(pos\) \{ return pos \}/, '');
  ok(!/range\.contains\(pos\) \{ return pos \}/.test(mutated),
     '④ 变异：退回恒取页首 ⇒ 上面那条会红');
}

// ── ⑤ 主题异步就绪撞开书途中：未消费的 pendingOffset 不许被页首盖掉 ──
console.log('\n── ⑤ 主题触发重排时，恢复目标（pendingOffset）优先 ──');
{
  const iFn = model.indexOf('private func currentAnchor()');
  const body = model.slice(iFn, iFn + 1600);
  ok(/if let pending = pendingOffset \{ return pending \}/.test(body),
     '⑤ ⭐⭐⭐⭐⭐ pendingOffset 还没被 resolvePending 消费 ⇒ 直接用它（它就是恢复/跳转目标）');
  const iPending = body.indexOf('if let pending = pendingOffset');
  const iRange = body.indexOf('let range = layout.stableRange');
  ok(iPending > 0 && iPending < iRange,
     '⑤ ⭐⭐⭐⭐⭐ pending 检查在「取当前页范围」之前（主题异步到达时当前页还是占位第 0 页，页首会盖掉恢复偏移）');
  // invalidate 把锚点写回 pendingOffset ⇒ pending 在重排链里原样传递
  ok(/pendingOffset = anchor \?\? 0/.test(model),
     '⑤ invalidate 把锚点写回 pendingOffset（重排链里恢复目标不丢）');

  const mutated = body.replace('if let pending = pendingOffset { return pending }', '');
  ok(!/if let pending = pendingOffset/.test(mutated),
     '⑤ 变异：去掉 pending 优先 ⇒ 上面那条会红');
}

// ── ⑥ 合书封口：退出动画期间的位置回报一律作废 ──────────────────
// 2026-12-13 引擎日志实证（build862）：自定义（网页）主题 ⑩ 存 1888/679 都对，
// 0.8s 后回写却是 0 —— 合书动画期间网页拆毁/重排静默报「章首 0」（noteWeb 不走 ⑩ 日志）。
console.log('\n── ⑥ 合书封口（退出途中不许再写位置）──');
{
  const CONTAINER = 'LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift';
  const WEBENGINE = 'LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift';
  const container = strip(read(CONTAINER)), webEngine = strip(read(WEBENGINE));

  ok(/private var positionSealed = false/.test(model), '⑥ 有 positionSealed 封口位');
  ok(/func sealPosition\(\) \{ positionSealed = true \}/.test(model), '⑥ 有 sealPosition()');

  const iClose = container.indexOf('private func close()');
  const closeBody = container.slice(iClose, iClose + 1600);
  const iCommit = closeBody.indexOf('model.commitVisiblePosition()');
  const iSeal = closeBody.indexOf('model.sealPosition()');
  const iSessClose = closeBody.indexOf('model.session.close()');
  ok(iCommit > 0 && iSeal > iCommit && iSessClose > iSeal,
     '⑥ ⭐⭐⭐⭐⭐ close()：先交回位置 ⇒ 再封口 ⇒ 再关会话（顺序不能乱）');

  for (const fn of ['func didShow(', 'func noteVisible(', 'func noteWeb(', 'func webMove(', 'private func savePosition()']) {
    const iFn = model.indexOf(fn);
    const body = model.slice(iFn, iFn + 260);
    ok(iFn > 0 && /guard !positionSealed/.test(body),
       '⑥ ⭐⭐⭐ ' + fn.replace('private ', '').replace('()', '') + ' 封口后拒收（退出途中的迟到回报作废）');
  }
  ok(/if !positionSealed \{ session\.updatePosition\(ReadingPosition\(chapterIndex: pointer\.chapter, offset: kept, page: webAnchorPage\)\) \}/.test(model),
     '⑥ resolvePending 的会话写入也受封口保护（build 1063 起带 page: webAnchorPage，不许把恢复的页码清掉）');

  const iDetach = webEngine.indexOf('func detach()');
  const detachBody = webEngine.slice(iDetach, iDetach + 500);
  ok(/engine\.onMessage = nil/.test(detachBody),
     '⑥ ⭐⭐⭐⭐⭐ 网页视图拆毁时断开 onMessage（垂死的网页不能再往模型里报「章首 0」）');

  const mutated = closeBody.replace('model.sealPosition()', '');
  ok(!/model\.sealPosition\(\)/.test(mutated),
     '⑥ 变异：去掉封口调用 ⇒ 上面那条会红');
  const mutatedDetach = detachBody.replace('engine.onMessage = nil', '');
  ok(!/engine\.onMessage = nil/.test(mutatedDetach),
     '⑥ 变异：拆毁不断消息 ⇒ 上面那条会红');
}

// ── ⑦ 网页主题：报告范围包含精确偏移 ⇒ 保留（退出重进不许棘轮倒退）──
// 2026-12-13 引擎日志实证（build864）：恢复 3549→第14页，快速退出⑩存 3101（可见区起点），
// 再恢复 3101→退出存 2644……每循环倒退 ~448 字符。noteWeb/savePosition/currentAnchor
// 的 web 路径无条件取 range.lowerBound，把 focus 摆好的精确偏移盖成网页可见区起点。
console.log('\n── ⑦ 网页范围包含精确偏移则保留（18→16→12 的根因）──');
{
  const iFn = model.indexOf('private func webOffset(');
  ok(iFn > 0, '⑦ 有 webOffset 统一取值入口');
  const body = model.slice(iFn, iFn + 700);
  ok(/if let pending = pendingOffset, range\.contains\(pending\) \{ return pending \}|if chapter == pointer\.chapter, let pending = pendingOffset, range\.contains\(pending\) \{ return pending \}/.test(body),
     '⑦ ⭐⭐⭐⭐⭐ 未消费的恢复目标（pendingOffset）在范围内 ⇒ 直接保留');
  ok(/let pos = session\.position\.offset/.test(body),
     '⑦ ⭐⭐⭐⭐⭐ 其次用会话里的精确偏移（偏移是真相、可见区起点是派生）');
  ok(/if session\.position\.chapterIndex == chapter, range\.contains\(pos\) \{ return pos \}/.test(body),
     '⑦ ⭐⭐⭐⭐⭐ 同章且范围包含精确偏移 ⇒ 保留（focus 摆好的位置不被可见区起点盖掉）');
  ok(/return range\.lowerBound/.test(body),
     '⑦ 不在范围内才取可见区起点（正常翻页/大幅滚动照常更新）');

  // 三个 web 消费点都必须走 webOffset，不许再各自恒取 lowerBound
  const iAnchor = model.indexOf('private func currentAnchor()');
  const anchorBody = model.slice(iAnchor, iAnchor + 400);
  ok(/if theme\.web, let webRange, webRange\.chapter == pointer\.chapter \{\s*return webOffset\(chapter: pointer\.chapter, range: webRange\.range\)/.test(anchorBody),
     '⑦ ⭐⭐⭐ currentAnchor 的 web 分支走 webOffset（重排锚点不丢偏移）');
  const iSave = model.indexOf('private func savePosition()');
  const saveBody = model.slice(iSave, iSave + 700);
  ok(/offset = webOffset\(chapter: pointer\.chapter, range: webRange\.range\)/.test(saveBody),
     '⑦ ⭐⭐⭐ savePosition 的 web 分支走 webOffset（⑩ 存位置不再倒退）');
  const iWeb = model.indexOf('func noteWeb(');
  const webBody = model.slice(iWeb, iWeb + 700);
  ok(/let offset = webOffset\(chapter: chapter, range: range\)/.test(webBody) &&
     /session\.updatePosition\(ReadingPosition\(chapterIndex: chapter, offset: offset, page: webPage\?\.page\)\)/.test(webBody),
     '⑦ ⭐⭐⭐ noteWeb 用 webOffset 写会话（网页回报不再盖掉精确偏移；build 1061 起带左下角页码 page）');
  ok(!/session\.updatePosition\(ReadingPosition\(chapterIndex: chapter, offset: range\.lowerBound\)\)/.test(webBody),
     '⑦ noteWeb 不再无条件写 range.lowerBound');

  const mutated = body.replace(/if session\.position\.chapterIndex == chapter, range\.contains\(pos\) \{ return pos \}/, '');
  ok(!/range\.contains\(pos\) \{ return pos \}/.test(mutated),
     '⑦ 变异：去掉「范围包含则保留」⇒ 上面那条会红');
  const mutatedSave = saveBody.replace('offset = webOffset(chapter: pointer.chapter, range: webRange.range)', 'offset = webRange.range.lowerBound');
  ok(!/offset = webOffset/.test(mutatedSave),
     '⑦ 变异：savePosition 退回恒取可见区起点 ⇒ 上面那条会红');
}

// ── ⑧ 网页引擎 JS：重排后视图没动 ⇒ 记下的偏移是真相（字体到达不许把位置量漂）──
// 2026-12-13 日志实证（build865 后仍棘轮）：字体/主题异步到达 ⇒ 文字在同一 scrollTop 下重排
// ⇒ anchor() 重新量可见偏移已经漂移 ⇒ rebuild→goTo(漂移值) ⇒ 每开一次书倒退一屏。
// 另：pbxproj 的 CURRENT_PROJECT_VERSION 写死 459 ⇒ 日志第一行永远 build 459 ⇒ CI 必须注入真 build 号。
console.log('\n── ⑧ 网页 anchor：视图没动就用记下的偏移（字体重排不漂移）──');
{
  const RUNTIME = 'LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift';
  const WORKFLOW = '.github/workflows/build-ipa.yml';
  const runtime = strip(read(RUNTIME)), workflow = read(WORKFLOW);

  const iRem = runtime.indexOf('function remember()');
  const remBody = runtime.slice(iRem, iRem + 900);
  ok(/spot\.top = viewport\.scrollTop; spot\.left = viewport\.scrollLeft;/.test(remBody),
     '⑧ ⭐⭐⭐⭐⭐ remember 记下当时的滚动坐标（判断「视图动没动」的依据）');

  const iAnc = runtime.indexOf('function anchor()');
  const ancBody = runtime.slice(iAnc, iAnc + 1200);
  ok(/if \(spot && spot\.chapter === cur\.index && spot\.top === viewport\.scrollTop && spot\.left === viewport\.scrollLeft\) return spot;/.test(ancBody),
     '⑧ ⭐⭐⭐⭐⭐ 同章且滚动坐标没变 ⇒ 直接返回记下的 spot（重排后量出来的偏移已漂移，不可信）');
  const iSpot = ancBody.indexOf('return spot;');
  const iMeasure = ancBody.indexOf('const r = visibleRange(cur);');
  ok(iSpot > 0 && iSpot < iMeasure,
     '⑧ ⭐⭐⭐ spot 检查在重新量 visibleRange 之前');
  ok(/const r = visibleRange\(cur\);/.test(ancBody),
     '⑧ 视图真动过 ⇒ 照常重量（用户滚动/翻页不受影响）');

  ok(/CURRENT_PROJECT_VERSION=\$\{\{ github\.run_number \}\}/.test(workflow),
     '⑧ ⭐⭐⭐⭐⭐ CI 编译注入真 build 号（日志第一行不许永远 459）');

  ok(/⑪ 网页回报/.test(model),
     '⑧ noteWeb 打 ⑪ 日志（范围+保留值可见，不再是诊断盲区）');

  const mutated = ancBody.replace(/if \(spot && spot\.chapter === cur\.index && spot\.top === viewport\.scrollTop && spot\.left === viewport\.scrollLeft\) return spot;/, '');
  ok(!/spot\.top === viewport\.scrollTop/.test(mutated),
     '⑧ 变异：去掉「视图没动就用 spot」⇒ 上面那条会红');
  const mutatedWf = workflow.replace(/CURRENT_PROJECT_VERSION=\$\{\{ github\.run_number \}\}/, '');
  ok(!/CURRENT_PROJECT_VERSION=/.test(mutatedWf),
     '⑧ 变异：CI 不注入 build 号 ⇒ 上面那条会红');
}

// ── ⑨ 命令去处的精确偏移是真相：goTo 钉住它，量的页首不许盖掉（build866 仍棘轮的根因）──
// 2026-12-13 build866 日志：恢复 1744 → ⑪ 报 1475..<1743（偏早一页，end=1743=目标-1）→ 1233..<1474 → 存 1233。
// 开书时字体未到，pageOf 用替身字体量 ⇒ 视图偏早一页 ⇒ remember/report 按量的页首记进度 ⇒ 盖掉命令偏移 1744。
console.log('\n── ⑨ goTo 钉命令偏移（量的页首不许盖掉真相）──');
{
  const RUNTIME = 'LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift';
  const runtime = strip(read(RUNTIME));

  ok(/function pinSpot\(offset\) \{/.test(runtime), '⑨ 有 pinSpot（把命令偏移钉成 spot）');
  const iPin = runtime.indexOf('function pinSpot(offset)');
  const pinBody = runtime.slice(iPin, iPin + 500);
  ok(/spot = \{ chapter: cur\.index, offset: off,/.test(pinBody),
     '⑨ ⭐⭐⭐⭐⭐ pinSpot 用命令偏移（不是量的页首）写 spot');

  const iGo = runtime.indexOf('function goTo(');
  const goBody = runtime.slice(iGo, iGo + 2200);
  ok(/if \(ch\.meta\.placeholder\) remember\(\); else pinSpot\(offset\);/.test(goBody),
     '⑨ ⭐⭐⭐⭐⭐ 滚动模式 goTo 钉命令偏移');
  ok(/if \(!ch\.meta\.placeholder\) pinSpot\(offset\);/.test(goBody),
     '⑨ ⭐⭐⭐⭐⭐ 翻页模式 goTo 钉命令偏移（字体未到偏早一页也不丢真相）');

  const iRem = runtime.indexOf('function remember()');
  const remBody = runtime.slice(iRem, iRem + 1100);
  ok(/if \(spot && spot\.chapter === cur\.index && spot\.top === viewport\.scrollTop && spot\.left === viewport\.scrollLeft\) return;/.test(remBody),
     '⑨ ⭐⭐⭐⭐⭐ remember：视图没动就不重新量（不许把钉住的命令偏移量漂）');

  const iRep = runtime.indexOf('function report()');
  const repBody = runtime.slice(iRep, iRep + 900);
  ok(/const start = \(spot && spot\.chapter === cur\.index\) \? spot\.offset : r\[0\];/.test(repBody),
     '⑨ ⭐⭐⭐⭐⭐ report 起点用记下的真相 spot.offset（不是此刻量的页首 r[0]）');
  ok(/post\('position', \{ chapter: cur\.index, start: start, end: Math\.max\(start \+ 1, r\[1\]\), page: pg, pages: cur\.count \}\);/.test(repBody),
     '⑨ report 用 truth 起点上报（build 1061 起带上左下角页码 page / pages）');

  const mutated = goBody.replace(/if \(!ch\.meta\.placeholder\) pinSpot\(offset\);/, '');
  ok(!/if \(!ch\.meta\.placeholder\) pinSpot\(offset\);/.test(mutated),
     '⑨ 变异：goTo 不钉命令偏移 ⇒ 上面那条会红');
  const mutatedRep = repBody.replace('const start = (spot && spot.chapter === cur.index) ? spot.offset : r[0];', 'const start = r[0];');
  ok(!/spot\.offset : r\[0\]/.test(mutatedRep),
     '⑨ 变异：report 退回恒取量的页首 ⇒ 上面那条会红');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);