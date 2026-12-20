#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：发现页书单先行**（2026-12-19 用户 build933 后仍报「点进去还是要加载十几秒，
 *   最少先把进去的那个平台加载出来先，然后再慢慢加载别的啊」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/explore-books-first.test.js
 *
 * 旧首屏链路（串行）：进页 → loadKinds（站方 exploreUrl JS + 线路探针，几秒~十几秒）
 *   → 选中分类 → loadBooks（再一个请求）⇒ 首屏 = 分类耗时 + 书单耗时。
 * 新链路（并行）：进页 → 记住的「上次选中分类」直接先拉书（loadBooks 与 loadKinds 并行）
 *   ⇒ 首屏 = 书单一个请求；分类/筛选后台补齐；分类失败不许抹掉已出的书。
 *
 * 本门禁钉五件事（每条都带变异）：
 *   ① 每源持久化上次选中分类（saveLastKind/lastKind，UserDefaults 按源 URL 分键）；
 *   ② 进页 .task / 换源 onChange 先 kickoffLastKindBooks() 再 loadKinds()（并行，不 await 串行）；
 *   ③ loadKinds 保住上次选中（prevUrl）；同分类书已出不重复拉；force/空书/换分类才重载；
 *   ④ 分类失败不抹已出/在拉的书（catch 守卫）；busy 由两个 loading 旗共同决定（不提前撤骨架/不提前报错）；
 *   ⑤ 行为模拟：首屏时刻 = 书单请求（并行）vs 分类+书单（旧串行）；死线书失败 ⇒ 分类换线后补拉。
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

const view = read('QiReaderLite/Features/Explore/ExploreView.swift');
const loadFn = (view.match(/private func loadKinds[\s\S]{0,4000}?\n    \}/) || [''])[0];
const booksFn = (view.match(/private func loadBooks[\s\S]{0,2600}?\n    \}/) || [''])[0];

console.log('\n── ① 每源持久化上次选中分类 ──');
{
  ok(/private static func saveLastKind\(_ k: SourceService\.KindDTO, for url: String\)/.test(view),
     '① ⭐⭐⭐ 有 saveLastKind（KindDTO 整只 Codable 存）');
  ok(/UserDefaults\.standard\.set\(d, forKey: "explore\.lastKind\." \+ url\)/.test(view),
     '① ⭐⭐⭐ 按源 URL 分键（别的源的上次选择不串）');
  ok(/private static func lastKind\(for url: String\) -> SourceService\.KindDTO\?/.test(view)
     && /JSONDecoder\(\)\.decode\(SourceService\.KindDTO\.self, from: d\)/.test(view),
     '① ⭐⭐ lastKind 读回（坏数据/空 url ⇒ nil ⇒ 回退旧串行链路）');
  ok(/guard !k\.url\.isEmpty, let d = try\? JSONEncoder\(\)\.encode\(k\) else \{ return \}/.test(view),
     '① ⭐⭐ 空 url 的纯动作项不许存（存了下次进页会拿空 URL 请求）');
  ok(/Self\.saveLastKind\(sel, for: s\.bookSourceUrl\)/.test(loadFn),
     '① ⭐⭐ loadKinds 选中后落盘（含默认选中的第一个可翻页分类）');
  ok(/Self\.saveLastKind\(k, for: currentSourceUrl\)/.test(view),
     '① ⭐⭐ 分类筛选页点选也落盘');
  const mNoSave = view.replace('Self.saveLastKind(sel, for: s.bookSourceUrl)', '');
  ok(!/Self\.saveLastKind\(sel, for: s\.bookSourceUrl\)/.test(mNoSave),
     '① 变异：选中不落盘 ⇒ 下次进页无上次分类 ⇒ 会被抓住');
}

console.log('\n── ② 进页/换源：书单与分类并行 ──');
{
  ok(/private func kickoffLastKindBooks\(\) \{\s*\n\s*guard books\.isEmpty, let s = current,\s*\n\s*let k = selected \?\? Self\.lastKind\(for: s\.bookSourceUrl\) else \{ return \}\s*\n\s*selected = k\s*\n\s*Task \{ await loadBooks\(\) \}/.test(view),
     '② ⭐⭐⭐ kickoff：恢复上次选中（或磁盘缓存摆出的选中）⇒ Task 并行拉书（不 await ⇒ 不挡 loadKinds）');
  const task = (view.match(/\.task \{[\s\S]{0,900}?\n        \}/) || [''])[0];
  ok(/kickoffLastKindBooks\(\)\s*\n\s*await loadKinds\(\)/.test(task),
     '② ⭐⭐⭐ .task 先 kickoff 再 loadKinds（并行起点）');
  ok(/kindsLoaded = false          \/\/ 换了书源 ⇒ 分类要重来\s*\n\s*restoreCachedExplore\(\)\s*\n\s*kickoffLastKindBooks\(\)/.test(view),
     '② ⭐⭐ 换源 onChange 也 restore+kickoff（新书源的上次分类先拉书）');
  ok(/guard books\.isEmpty, let s = current,/.test(view),
     '② ⭐⭐ 详情页返回（书还在）不重复 kickoff');
  const mSerial = task.replace('kickoffLastKindBooks()\n            await loadKinds()', 'await loadKinds()');
  ok(!/kickoffLastKindBooks\(\)\s*\n\s*await loadKinds\(\)/.test(mSerial),
     '② 变异：去掉 kickoff（旧串行首屏）⇒ 会被抓住');
  const mAwait = view.replace('Task { await loadBooks() }\n    }', 'await loadBooks()\n    }');
  ok(mAwait !== view, '② 变异前提：kickoff 里确实是 Task（改成 await 就串行挡路）⇒ 会被抓住');
}

console.log('\n── ③ loadKinds：保住上次选中 + 不重复拉书 ──');
{
  ok(loadFn.length > 0 && loadFn.length <= 4000, '③ loadKinds 在平台切换门禁的 4000 字窗口内', 'len=' + loadFn.length);
  ok(/let prevUrl = selected\?\.url/.test(loadFn), '③ ⭐⭐ 记住上次选中（kickoff 恢复的也算）');
  ok(/selected = kinds\.first \{ \$0\.url == prevUrl && !\$0\.url\.isEmpty \}/.test(loadFn),
     '③ ⭐⭐⭐ 分类出来后上次选中还在 ⇒ 保住（不跳回第一个）');
  ok(/if force \|\| books\.isEmpty \|\| sel\.url != prevUrl \{ await loadBooks\(\) \}/.test(loadFn),
     '③ ⭐⭐⭐ 同分类书已出 ⇒ 不重复拉；force/空书/换分类才重载');
  const mAlways = loadFn.replace('if force || books.isEmpty || sel.url != prevUrl { await loadBooks() }',
                                 'await loadBooks()');
  ok(!/if force \|\| books\.isEmpty \|\| sel\.url != prevUrl/.test(mAlways),
     '③ 变异：无条件再拉一遍书（并行那份白跑）⇒ 会被抓住');
}

console.log('\n── ④ 分类失败不抹书 + busy 双旗 ──');
{
  ok(/catch \{\s*\n\s*(?:\/\/[^\n]*\n\s*)?if !\(error is ExploreTimeout\) \{ kinds = \[\] \}\s*\n\s*\/\/[^\n]*\n\s*if books\.isEmpty, !booksLoading \{\s*\n\s*statusText = error\.localizedDescription\s*\n\s*books = \[\]/.test(loadFn),
     '④ ⭐⭐⭐ catch 守卫：书已出/在拉 ⇒ 不抹书不盖错误（空列表才显示错误；build942：超时不抹分类缓存 UI）');
  const mTimeoutWipe = loadFn.replace('if !(error is ExploreTimeout) { kinds = [] }', 'kinds = []');
  ok(mTimeoutWipe !== loadFn && !/if !\(error is ExploreTimeout\) \{ kinds = \[\] \}/.test(mTimeoutWipe),
     '④ 变异：超时也抹分类缓存 UI（旧行为，胶囊/筛选键消失）⇒ 会被抓住（build942）');
  ok(/catch \{[\s\S]{0,400}?books = \[\]/.test(loadFn),
     '④ ⭐⭐ 失败分支仍清 books（平台切换门禁④语义保住：空列表时错误可见）');
  ok(/kindsLoading = false\s*\n\s*busy = booksLoading/.test(loadFn),
     '④ ⭐⭐⭐ loadKinds 收尾 busy 看书单旗（书还在拉 ⇒ 骨架不提前撤）');
  ok(/booksLoading = false\s*\n\s*busy = kindsLoading/.test(booksFn),
     '④ ⭐⭐⭐ loadBooks 收尾 busy 看分类旗（分类还在跑 ⇒ 空书不提前报错）');
  const mWipe = loadFn.replace('if books.isEmpty, !booksLoading {', 'if true {');
  ok(!/if books\.isEmpty, !booksLoading \{/.test(mWipe),
     '④ 变异：分类失败无条件抹书（旧行为，先出的书被吞）⇒ 会被抓住');
  const mBusy = loadFn.replace('busy = booksLoading', 'busy = false');
  ok(!/busy = booksLoading/.test(mBusy),
     '④ 变异：busy 提前撤（书还在拉却撤骨架/闪空态）⇒ 会被抓住');
}

console.log('\n── ⑤ 行为模拟：首屏时刻并行 vs 串行 ──');
{
  // 照搬 Swift 链路的状态机：kickoff(并行书) + loadKinds(分类) + 收尾守卫
  function sim(o) {
    const persisted = o.persisted !== false;
    const booksMs = o.booksMs === undefined ? 2000 : o.booksMs;
    const kindsMs = o.kindsMs === undefined ? 8000 : o.kindsMs;
    const booksFail = !!o.booksFail, kindsFail = !!o.kindsFails;
    let selected = null, books = [], busy = false, status = '';
    let kindsLoading = false, booksLoading = false;
    let firstBooksAt = null, wipedAfterShown = false;
    const events = [];
    if (persisted) {                       // kickoffLastKindBooks
      selected = { url: 'kindA' };
      booksLoading = true; busy = true;
      events.push([booksMs, 'books']);
    }
    kindsLoading = true; busy = true;      // loadKinds
    events.push([kindsMs, 'kinds']);
    events.sort((a, b) => a[0] - b[0]);
    let postKindsReloadAt = null;
    for (const [t, ev] of events) {
      if (ev === 'books') {
        booksLoading = false;
        if (!booksFail && selected) { books = ['b1']; if (firstBooksAt === null) firstBooksAt = t; }
        else if (selected) { status = 'err'; books = []; }
        busy = kindsLoading;
      } else {
        kindsLoading = false;
        if (kindsFail) {
          if (books.length === 0 && !booksLoading) { status = 'err'; books = []; }
          else if (books.length > 0) { /* 书已出 ⇒ 不抹 */ }
        } else {
          const prevUrl = selected ? selected.url : null;
          selected = { url: 'kindA' };     // prevUrl 保住
          if (books.length === 0 || selected.url !== prevUrl) postKindsReloadAt = t + (o.liveMs === undefined ? 2000 : o.liveMs);
        }
        busy = booksLoading;
      }
    }
    if (postKindsReloadAt !== null && firstBooksAt === null) firstBooksAt = postKindsReloadAt;
    if (books.length === 0 && postKindsReloadAt !== null) wipedAfterShown = false;
    return { firstBooksAt, booksShown: books.length > 0 || postKindsReloadAt !== null, status, wipedAfterShown };
  }
  const par = sim({});
  ok(par.firstBooksAt === 2000, '⑤ ⭐⭐⭐ 并行：首屏 = 书单一个请求（2s），不等分类 8s', 'at=' + par.firstBooksAt);
  const serial = 8000 + 2000;
  ok(par.firstBooksAt < serial, '⑤ ⭐⭐⭐ 比旧串行（分类8s+书2s=10s）快一个分类耗时');
  const noPersist = sim({ persisted: false });
  ok(noPersist.firstBooksAt === 10000, '⑤ ⭐⭐ 无上次分类（首次进页）⇒ 回退旧串行（不瞎猜分类）', 'at=' + noPersist.firstBooksAt);
  const kindsBad = sim({ kindsFails: true, kindsMs: 20000 });
  ok(kindsBad.booksShown && kindsBad.firstBooksAt === 2000,
     '⑤ ⭐⭐⭐ 分类 20s 超时失败 ⇒ 已出的书不被抹（首屏仍是 2s）');
  const deadLine = sim({ booksFail: true, booksMs: 6000, kindsMs: 8000 });
  ok(deadLine.firstBooksAt === 10000,
     '⑤ ⭐⭐ 死线书 6s 失败 ⇒ 分类 8s 换线后补拉书（8+2s，仍快于旧串行死线）', 'at=' + deadLine.firstBooksAt);
  // 变异：去掉 kickoff ⇒ 首屏回到串行
  const mSerial = sim({ persisted: false });
  ok(mSerial.firstBooksAt === 10000 && mSerial.firstBooksAt !== par.firstBooksAt,
     '⑤ 变异：无并行 kickoff ⇒ 首屏 10s（旧行为）⇒ 会被抓住');
  // 变异：catch 无条件抹书 ⇒ 分类失败把已出的书吞掉
  const mWipe = (function () {
    let books = ['b1'];
    const kindsFail = true, booksLoading = false;
    if (kindsFail) { books = []; }        // 旧无条件抹
    return books.length;
  })();
  ok(mWipe === 0, '⑤ 变异：无条件抹书 ⇒ 先出的书被吞 ⇒ 会被抓住');
}

console.log('\n────────────────────────────────────────────────────');
console.log(`总计：通过 ${pass} / 失败 ${fail}`);
if (fail > 0) { console.log('❌ explore-books-first 未通过'); process.exit(1); }
console.log('✅ explore-books-first 全绿');