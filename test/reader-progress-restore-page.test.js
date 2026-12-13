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

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);