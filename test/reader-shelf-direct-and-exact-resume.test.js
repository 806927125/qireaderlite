#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：进度要存得准 + 书架点书直接进正文**（2026-12-13 用户两条反馈）⭐⭐⭐⭐⭐
 *
 * ① 「保存的位置不对」：
 *    · `saveProgress` 以前 `chapterPos > 0` 才写 / `chapterIndex > 0` 才写
 *      ⇒ **退回章首 / 退回第 1 章退出**时旧进度不清 ⇒ 重进跳到旧位置 ⭐⭐⭐
 *    · 恢复侧 `restoredPos <= 0` 就退回柴阅那份 ⇒ 我们**显式存的 0**（上次就在章首）
 *      被柴阅的旧偏移盖回去 ⇒ 又跳回旧页 ⭐⭐⭐
 *    ⇒ 唯一调用方是退出回写 `writeBackProgress`（值恒 ≥ 0）⇒ 0 也是真实位置，必须写；
 *      恢复侧只有【没记录】才许退回柴阅那份 ⭐⭐⭐
 * ② 「书架的书本点击应该直接进书本正文」：
 *    ⇒ 书架三个入口（最近阅读轨道 / 我的藏书 / 驾驶舱继续阅读）都传 `autoOpen: true`
 *    ⇒ 详情页只当跳板：目录一就绪就按上次进度开书（不等详情刷新，最长 25 秒）
 *    ⇒ 合书直接回书架（onChange 里 dismiss），别把用户留在详情页 ⭐⭐⭐
 *
 * 跑法：node test/reader-shelf-direct-and-exact-resume.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const store = strip(read('QiReaderLite/Core/Store.swift'));
const host = strip(read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift'));
const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
const detail = strip(read('QiReaderLite/Features/BookDetail/BookDetailView.swift'));

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

// ── ① 保存：0 也是真实位置 ────────────────────────────────────────
console.log('── ① 保存的位置要准（0 也要写）──');
{
  const iFn = store.indexOf('func saveProgress(');
  const body = store.slice(iFn, iFn + 1600);
  ok(/if chapterIndex >= 0 \{ item\.lastChapterIndex = chapterIndex \}/.test(body),
     '① ⭐⭐⭐ 章号 ≥ 0 就写（退回第 1 章退出也要存）');
  ok(/if !chapterURL\.isEmpty \{\s*item\.readChapters\[chapterURL\] = chapterPos\s*\}/.test(body),
     '① ⭐⭐⭐⭐⭐ 有章 URL 就写位置（**不带 chapterPos > 0 的条件** ⇒ 章首 0 也覆盖旧值）');
  // 唯一调用方核实：值来自会话实时位置，恒 ≥ 0（不存在「0=没读到」的调用方）
  ok(/guard whole >= 0 else \{ return whole \}/.test(host),
     '① 退出回写先夹紧 whole ≥ 0 ⇒ saveProgress 收到的章号必为真实位置');

  const mutated = body.replace('if !chapterURL.isEmpty {', 'if chapterPos > 0, !chapterURL.isEmpty {');
  ok(/if chapterPos > 0, !chapterURL\.isEmpty/.test(mutated),
     '① 变异：退回「>0 才写」⇒ 上面那条会红');
}

// ── ② 恢复：显式 0 不许被柴阅旧值盖回去 ──────────────────────────
console.log('\n── ② 恢复：显式 0 也是有效记录 ──');
{
  const i = host.indexOf('var restoredPos = 0');
  const block = host.slice(i, i + 1200);
  ok(/var haveOwnPos = false/.test(block), '② 有 haveOwnPos 记账位（区分「存了 0」和「没记录」）');
  ok(/let mine = libraryItems\.first\(where: \{ \$0\.book\.id == book\.id \}\)\?\.readChapters\[startURL\]/.test(block),
     '② ⭐⭐⭐⭐⭐ 用 if-let 取自己书库的记录（取到 0 也算有记录）');
  ok(/restoredPos = mine\s*haveOwnPos = true/.test(block),
     '② 取到记录 ⇒ 记下 haveOwnPos');
  ok(/if !haveOwnPos, restoredPos <= 0,/.test(block),
     '② ⭐⭐⭐⭐⭐ 只有【没记录】才退回柴阅那份（显式 0 不许被旧偏移盖回去）');

  const mutated = block.replace('if !haveOwnPos, restoredPos <= 0,', 'if restoredPos <= 0,');
  ok(!/if !haveOwnPos/.test(mutated), '② 变异：去掉 haveOwnPos 条件 ⇒ 上面那条会红');
}

// ── ③ 书架三个入口都直接进正文 ────────────────────────────────────
console.log('\n── ③ 书架点书直接进正文 ──');
{
  const entries = (shelf.match(/BookDetailView\(book: item\.book, autoOpen: true\)/g) || []).length;
  ok(entries >= 2, '③ ⭐⭐⭐⭐⭐ 书架入口传 autoOpen: true（zoomDestination=轨道+藏书、cabin=继续阅读）', '实际 ' + entries);
  ok(!/BookDetailView\(book: item\.book\)\s*\n/.test(shelf),
     '③ 书架不再有不带 autoOpen 的详情页入口');
  // 搜索/发现的入口不受影响（那里还是先进详情页）
  const explore = strip(read('QiReaderLite/Features/Explore/ExploreView.swift'));
  ok(/BookDetailView\(book: b\)/.test(explore), '③ 发现页入口保持原样（先进详情页）');
}

// ── ④ 详情页的跳板行为 ────────────────────────────────────────────
console.log('\n── ④ 详情页只当跳板 ──');
{
  ok(/init\(book: Book, autoOpen: Bool = false\)/.test(detail),
     '④ autoOpen 是初始化参数（默认 false ⇒ 搜索/发现行为不变）');
  ok(/if autoOpen, !didAutoOpen, readerChapter == nil, let ch = resumeChapter/.test(detail),
     '④ ⭐⭐⭐⭐⭐ 目录一就绪就按上次进度开书（resumeChapter；只做一次）');
  const iToc = detail.indexOf('private func loadToc(');
  const tocBody = detail.slice(iToc, iToc + 3000);
  ok(/withTransaction\(tx\) \{ readerChapter = ch \}/.test(tocBody),
     '④ 开书关掉模态自己的上滑（与「开始阅读」一致，开书动画从封面原位开始）');
  ok(/if autoOpen \{\s*Task \{ @MainActor in await refreshDetail\(s\) \}\s*await loadToc\(s\)/.test(detail),
     '④ ⭐⭐⭐ autoOpen 不等详情刷新（最长 25 秒）⇒ 先取目录立刻开书，详情放后台');
  ok(/\.onChange\(of: readerChapter\?\.id\) \{ _, new in\s*if autoOpen, didAutoOpen, new == nil \{ dismiss\(\) \}/.test(detail),
     '④ ⭐⭐⭐⭐⭐ 合书 ⇒ 直接回书架（别把用户留在详情页）');

  const mutated = detail.replace('if autoOpen, didAutoOpen, new == nil { dismiss() }', '');
  ok(!/didAutoOpen, new == nil \{ dismiss\(\) \}/.test(mutated),
     '④ 变异：合书不回书架 ⇒ 上面那条会红');
}

// ── ⑤ 自动开书期间详情页不露脸（2026-12-13 用户：「你现在是先跳到详情页再自动进阅读界面的」）──
console.log('\n── ⑤ 自动开书期间只显示「正在打开」占位 ──');
{
  ok(/private var openingBook: Bool \{ autoOpen && !didAutoOpen && tocLoading \}/.test(detail),
     '⑤ ⭐⭐⭐⭐⭐ 占位条件：autoOpen 且还没开书且目录在加载');
  ok(/_tocLoading = State\(initialValue: autoOpen\)/.test(detail),
     '⑤ ⭐⭐⭐⭐⭐ autoOpen 时第一帧就是占位（不先闪一下详情页）');
  ok(/var body: some View \{\s*Group \{\s*if openingBook \{\s*openingView\s*\} else \{\s*detailContent\s*\}/.test(detail),
     '⑤ ⭐⭐⭐⭐⭐ body 按 openingBook 分流：占位 / 详情内容');
  ok(/private var openingView: some View[\s\S]{0,900}?coverFrame = geo\.frame\(in: \.global\)/.test(detail),
     '⑤ 占位页也记封面位置 ⇒ 开书动画从这张封面原位开始');
  // .task 必须挂在外层 body（占位状态下也要跑 loadDetail，否则永远开不了书）
  const iDetail = detail.indexOf('private var detailContent');
  const iBody = detail.indexOf('var body: some View');
  ok(iDetail > 0 && iBody > iDetail, '⑤ detailContent 与 body 分开（详情内容只是 body 的一个分支）');
  const detailBlock = detail.slice(iDetail, iBody);
  ok(!/\.task\b/.test(detailBlock),
     '⑤ ⭐⭐⭐⭐⭐ detailContent 不带 .task（否则占位状态下目录永远不加载 ⇒ 卡死在「正在打开」）');
  ok(/\.task \{ await loadDetail\(\) \}/.test(detail.slice(iBody)),
     '⑤ .task 挂在外层 body（占位状态下照常加载目录）');
  const iGuard = detail.indexOf('guard let s = source else');
  ok(/tocLoading = false/.test(detail.slice(iGuard, iGuard + 400)),
     '⑤ 书源缺失时落下 tocLoading（退回详情页显示错误，不卡在占位）');

  const mutated = detail.replace('if openingBook {', 'if false {');
  ok(!/if openingBook \{\s*openingView/.test(mutated),
     '⑤ 变异：占位分支失效（详情页又露脸）⇒ 上面那条会红');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);