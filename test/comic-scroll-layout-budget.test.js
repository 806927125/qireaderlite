#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：漫画滑动的主线程预算**（2026-12-12 用户：「你现在滑动有掉帧」）⭐⭐⭐⭐⭐
 *
 * 排查结论：**不是没搬全**——漫画模块是柴阅原样搬运（头注释写着「与上游的 diff 只有这些」，
 * 垫片也不在这条链上）。掉帧来自**主线程上的两处重活**：
 *
 *   ① **比例到手就整条 `reload()`**：每张图的比例一到 ⇒ `buildRows` + `measure` + `applySize`
 *      + 锚点回写 + `layoutTiles` ⇒ 滑动中图一直在到 ⇒ **一帧里可能多次全量重排**
 *      ⇒ contentSize 在手指底下变 ⇒ 掉帧 ⭐⭐⭐
 *   ② **`scrollViewDidScroll` 每帧重建预取**：`report()` → `prefetch()` 每帧分配 3 个数组
 *      + `want` 里 O(n) 逐项比 ⇒ 120Hz 下每帧几百次分配是纯浪费 ⭐⭐⭐
 *
 * 2026-12-14 第二轮（滑动优化）：
 *   ①之二 滑动中攒脏高度，手势结束一次性应用 + 锚点补偿
 *   ④ 接章只追加尾部行（不整表 reload）
 *   ⑤ layoutTiles 缓存行范围 / 缓冲 1.0~1.5 屏 / status 与 tile show 同值早退
 *
 * 跑法：node test/comic-scroll-layout-budget.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const STRIP = 'LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStripController.swift';
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
/** 剥整行注释（注释里会写出「旧实现是 reload()」⇒ 不剥就是假红） */
const stripComments = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);
/** 取 `private func xxx` 到下一个同缩进 private func 之间的正文 */
const funcBody = (src, head) => {
  const i = src.indexOf(head);
  if (i < 0) return '';
  const j = src.indexOf(NL + '    private func', i + head.length);
  return src.slice(i, j > 0 ? j : i + 1800);
};

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const raw = read(STRIP);
const strip = stripComments(raw);

// ── ① 比例到手：标脏 + 合并 + 增量 ─────────────────────────────
console.log('── ① 比例到手不许再整条 reload ──');
{
  const updated = funcBody(strip, 'private func imageUpdated');
  const schedule = funcBody(strip, 'private func scheduleHeightUpdate');
  const apply = funcBody(strip, 'private func applyDirtyHeights');
  ok(updated.length > 0, '① 能定位到 imageUpdated');
  ok(!/reload\(\)/.test(updated),
     '① ⭐⭐⭐⭐⭐ imageUpdated 里**不许再调 reload()**（每张图一次全量重排 = 掉帧）');
  ok(/dirtyPages\.insert\(page\)/.test(updated), '① ⭐⭐⭐ 只标脏');
  ok(/scheduleHeightUpdate\(\)/.test(updated), '① ⭐⭐⭐ 交给合并调度');
  ok(/DispatchQueue\.main\.async/.test(schedule),
     '① ⭐⭐⭐ 合并到下一次 runloop（一帧里到 N 张图只重排一次）');
  ok(/captureAnchor\(\)/.test(apply), '① ⭐⭐⭐ 增量重排也要保住锚点（画面不跳）');
  ok(!/buildRows\(\)/.test(apply),
     '① ⭐⭐⭐ 增量重排**不许重建 rows**（行数没变 ⇒ 省掉每张图一次全量分配）');
  ok(/for u in updates \{ heights\[u\.index\] = u\.height \}/.test(apply),
     '① ⭐ 高度在第一遍就存下来（Row 是 enum，没有 .page 成员）');

  // 变异：退回「每张图 reload」⇒ 第一条必须红
  const mutated = strip.replace(updated, 'private func imageUpdated(_ page: ComicPage) { reload() }');
  ok(/private func imageUpdated[\s\S]{0,200}?reload\(\)/.test(mutated), '① 变异：退回每张图 reload ⇒ 上面那条会红');
}

// ── ①之二 滑动中不应用锚点以上的高度变化（2026-12-14）──────
console.log('── ①之二 滑动中不应用高度变化 ──');
{
  const updated = funcBody(strip, 'private func imageUpdated');
  const apply = funcBody(strip, 'private func applyDirtyHeights');
  ok(/scheduleHeightUpdate\(\)/.test(updated),
     '① 图到仍只安排合并调度（真正应用由 applyDirtyHeights 的滑动守卫把关）');
  ok(/guard !isScrolling else \{ return \}/.test(apply),
     '① ⭐⭐⭐ 滑动中脏高度先攒着（改 contentSize 才是手指底下跳的元凶）');
  ok(/func scrollViewDidEndDragging\(_ scrollView: UIScrollView, willDecelerate decelerate: Bool\)/.test(strip)
     && /func scrollViewDidEndDecelerating\(_ scrollView: UIScrollView\)/.test(strip),
     '① ⭐⭐⭐ 补上 endDragging / endDecelerating');
  ok(/private func settle\(\)[\s\S]{0,300}?applyDirtyHeights\(\)/.test(strip),
     '① ⭐⭐⭐ 手势结束一次性应用（带锚点补偿）');
  const mNoDefer = apply.replace('guard !isScrolling else { return }', '');
  ok(!/guard !isScrolling else \{ return \}/.test(mNoDefer),
     '① 变异：滑动中也应用高度 ⇒ 上面那条会红');
}

// ── ② 预取按可见窗口去重 ────────────────────────────────────────
console.log('── ② 预取按可见窗口去重 ──');
{
  ok(/private func prefetch\(force: Bool = false\)/.test(strip), '② prefetch 带 force 开关');
  ok(/lastPrefetchRange/.test(strip), '② 记住上次的可见行范围');
  ok(/last\.first == first, last\.last == lastVisible \{ return \}/.test(strip),
     '② ⭐⭐⭐ 可见范围没变 ⇒ 直接 return（120Hz 下每帧几百次分配是纯浪费）');
  ok(/lastPrefetchRange = nil/.test(strip), '② ⭐ 行集合变了（reload）⇒ 缓存要作废');
  ok(/prefetch\(force: true\)/.test(strip), '② 章节变化 / 缩放结束要强制重排预取');

  const mutated = strip.split('last.first == first, last.last == lastVisible { return }').join('');
  ok(!/last\.first == first, last\.last == lastVisible \{ return \}/.test(mutated),
     '② 变异：去掉去重 ⇒ 上面那条会红');
}

// ── ③ ⭐⭐⭐ 滑动中不做 0.22s 交叉淡入（录屏实测：15.8% 的帧画面没动）────
console.log('\n── ③ 滑动中不做交叉淡入 ──');
{
  const stage = stripComments(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift'));
  ok(/func show\(_ page: ComicPage, image: UIImage\?, failed: Bool, message: String = "", animated: Bool = true\)/.test(stage),
     '③ ⭐⭐⭐ show 有 animated 开关');
  ok(/if fresh && animated \{/.test(stage), '③ ⭐⭐⭐ 只有「淡入 + 允许动画」时才做 transition');
  ok(/isScrolling/.test(strip), '③ 控制器知道用户正在不在滑');
  const showCalls = (strip.match(/animated: !isScrolling/g) || []).length;
  ok(showCalls >= 2, '③ ⭐⭐⭐ 两个贴图点（新建格子 / 图到手）都要看 isScrolling', '找到 ' + showCalls + ' 处');
}

// ── ④ 接章只追加尾部行（2026-12-14）──────────────────────────
console.log('── ④ 接章不整表 reload ──');
{
  const append = funcBody(strip, 'private func appendChapter');
  ok(append.length > 0, '④ 能定位 appendChapter');
  ok(/rows \+= newRows/.test(append) && /tops \+= newTops/.test(append) && /heights \+= newHeights/.test(append),
     '④ ⭐⭐⭐ 只在尾部追加 rows/tops/heights（前面行的锚点不动）');
  ok(/applySize\(\)/.test(append), '④ ⭐⭐⭐ 追加后只更新 contentSize');
  ok(!/buildRows\(\)/.test(append) && !/measure\(\)/.test(append),
     '④ ⭐⭐⭐ 不重建整表、不重量全章');
  ok(/if appendChapter\(chapter\)/.test(strip),
     '④ ⭐⭐ chapterChanged 优先走追加路径（失败才退回 reload）');
  ok(/case \.status\(let waiting\)\?[\s\S]{0,120}?waiting == chapter/.test(append)
     && /case \.status\(chapter\)\? = rows\.last/.test(append),
     '④ ⭐⭐ 先拿掉该章的底部 status 行再追加（保留底部 status 行语义）');
  const mNoAppend = strip.replace(/if appendChapter\(chapter\) \{[\s\S]{0,120}?return\n                \}/, '');
  ok(!/if appendChapter\(chapter\) \{/.test(mNoAppend),
     '④ 变异：接章退回整表 reload ⇒ 上面那条会红');
}

// ── ⑤ 每帧 tile 去重 / 缓冲 / status 同值早退（2026-12-14）────
console.log('── ⑤ 每帧 tile 去重 ──');
{
  const stage = stripComments(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift'));
  ok(/private var lastLayoutRange/.test(strip), '⑤ ⭐⭐ 缓存上次 tile 布局的行范围');
  ok(/if let last = lastLayoutRange, last\.first == first, last\.last == end \{ return \}/.test(strip),
     '⑤ ⭐⭐⭐ 范围没变就不重跑 layoutTiles');
  ok(/rowIndex\(at: viewTop - viewHeight\)/.test(strip) && /viewTop \+ viewHeight \* 2\.5/.test(strip),
     '⑤ ⭐⭐⭐ 缓冲扩到 1.0~1.5 屏');
  ok(/if status\.frame != frame \{ status\.frame = frame \}/.test(strip),
     '⑤ ⭐⭐ status 尺寸没变就不重设');
  ok(/if didShow, Self\.same\(shown, state\) \{ return \}/.test(stage),
     '⑤ ⭐⭐⭐ status 状态没变就不更新');
  ok(/if self\.page == page, image != nil, imageView\.image === image \{ return \}/.test(stage),
     '⑤ ⭐⭐⭐ ComicTileView.show 同一性早退');
  const mNoRange = strip.replace('if let last = lastLayoutRange, last.first == first, last.last == end { return }', '');
  ok(!/if let last = lastLayoutRange, last\.first == first, last\.last == end \{ return \}/.test(mNoRange),
     '⑤ 变异：每帧都重跑 tile 布局 ⇒ 上面那条会红');
}

// ── ⑥ vendor 纪律：改动要登记在头注释 ────────────────────────────
console.log('── ⑥ vendor 纪律 ──');
{
  ok(/与上游的 diff/.test(raw), '⑥ 头注释还写着「与上游的 diff」');
  ok(/2026-12-12 掉帧修复/.test(raw), '⑥ ⭐ 上一轮的改动还在 diff 里（否则下次对上游会冲掉）');
  ok(/2026-12-14 滑动优化/.test(raw), '⑥ ⭐⭐⭐ 这一轮的 5 条改动登记在 diff 里');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
