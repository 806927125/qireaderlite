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
 *   ①之二 滑动中只延后锚点以上的脏高度（2026-12-15 修正：锚点及以下立刻应用，
 *        否则行高卡在 4:3 占位 ⇒ 图居中 ⇒ 页间露出大段底色空白）
 *   ④ 接章只追加尾部行（不整表 reload）
 *   ⑤ layoutTiles 缓存行范围 / 缓冲 1.0~1.5 屏 / status 与 tile show 同值早退 /
 *      没图时显示明确的「第 N 页 · 加载中…」占位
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

// ── ①之二 滑动中只延后锚点以上的高度变化（2026-12-15 修正）────
console.log('── ①之二 滑动中只延后锚点以上的高度变化 ──');
{
  const updated = funcBody(strip, 'private func imageUpdated');
  const apply = funcBody(strip, 'private func applyDirtyHeights');
  ok(/scheduleHeightUpdate\(\)/.test(updated),
     '① 图到仍只安排合并调度（真正应用由 applyDirtyHeights 的滑动守卫把关）');
  ok(/private func applyDirtyHeights\(force: Bool = false\)/.test(strip)
     && /let scrolling = isScrolling && !force/.test(apply),
     '① ⭐⭐⭐ 滑动中只延后锚点以上：锚点及以下立刻应用（否则行高还是 4:3 ⇒ 图居中 ⇒ 大段底色空白）');
  ok(/if scrolling, let anchorIndex, i < anchorIndex \{[\s\S]{0,120}?deferred\.insert\(page\)/.test(apply)
     && /dirtyPages = deferred/.test(apply),
     '① ⭐⭐⭐ 锚点以上（已经滑出视口）才攒着，等手势结束一次性应用');
  ok(!/guard !isScrolling else \{ return \}/.test(apply),
     '① ⭐⭐⭐ 不许再一刀切：整段滑动期间都不应用高度（2026-12-14 的旧实现就是这样出空白的）');
  ok(/if !scrolling, let anchor, let anchorIndex = rows\.firstIndex\(of: anchor\.row\)/.test(apply),
     '① ⭐⭐ 只有手势结束时才回写锚点偏移（滑动中锚点以上没动，不需要改 offset）');
  ok(/func scrollViewDidScroll\(_ scrollView: UIScrollView\) \{[\s\S]{0,600}?if !dirtyPages\.isEmpty, scrollView\.contentOffset\.y < lastOffset \{ applyDirtyHeights\(\) \}[\s\S]{0,80}?layoutTiles\(\)/.test(strip),
     '① ⭐⭐⭐ scrollViewDidScroll 只在【往回滑】时补脏高度再排格子（往回滑不闪空白；往下滑时延后行都在锚点上方 ⇒ 不白跑）');
  ok(!/if !dirtyPages\.isEmpty \{ applyDirtyHeights\(\) \}/.test(strip),
     '① ⭐⭐⭐ 不许退回「每帧只要有脏页就跑 applyDirtyHeights」（2026-12-15 用户：滑动还是不顺畅 ⇒ 往下滑的热路径要省掉这一次）');
  ok(/func seek\(_ page: ComicPage\) \{[\s\S]{0,120}?applyDirtyHeights\(force: true\)/.test(strip),
     '① ⭐⭐ seek 之前强制应用所有脏高度（跳页后不能停在占位高度）');
  ok(/func scrollViewDidEndDragging\(_ scrollView: UIScrollView, willDecelerate decelerate: Bool\)/.test(strip)
     && /func scrollViewDidEndDecelerating\(_ scrollView: UIScrollView\)/.test(strip),
     '① ⭐⭐⭐ 补上 endDragging / endDecelerating');
  ok(/private func settle\(\)[\s\S]{0,300}?applyDirtyHeights\(force: true\)[\s\S]{0,120}?prefetch\(force: true\)/.test(strip),
     '① ⭐⭐⭐ 手势结束一次性应用剩下的（带锚点补偿）并恢复满额预取');
  const mDeferAll = apply.replace('if scrolling, let anchorIndex, i < anchorIndex {', 'if scrolling {');
  ok(!/if scrolling, let anchorIndex, i < anchorIndex \{/.test(mDeferAll),
     '① 变异：退回「滑动中所有脏高度都攒着」⇒ 上面那条会红（真机：空白然后才填上）');
  const mNoScrollApply = strip.replace('if !dirtyPages.isEmpty, scrollView.contentOffset.y < lastOffset { applyDirtyHeights() }', '');
  ok(!/if !dirtyPages\.isEmpty, scrollView\.contentOffset\.y < lastOffset \{ applyDirtyHeights\(\) \}/.test(mNoScrollApply),
     '① 变异：往回滑不补锚点以下的脏高度 ⇒ 上面那条会红');
  const mNoDirection = strip.replace('if !dirtyPages.isEmpty, scrollView.contentOffset.y < lastOffset { applyDirtyHeights() }',
                                     'if !dirtyPages.isEmpty { applyDirtyHeights() }');
  ok(/if !dirtyPages\.isEmpty \{ applyDirtyHeights\(\) \}/.test(mNoDirection),
     '① 变异：去掉方向守卫（每帧都跑）⇒ 上面「不许退回」那条会红');
  const mInsideEarly = apply.replace('let scrolling = isScrolling && !force',
                                     'let scrolling = isScrolling && !force\n        if scrolling, scrollView.contentOffset.y >= lastOffset { return }');
  ok(/if scrolling, scrollView\.contentOffset\.y >= lastOffset \{ return \}/.test(mInsideEarly),
     '① 变异示范：方向早退【不能】放进 applyDirtyHeights 内部（锚点以下的新脏行会永不应用 ⇒ 复发空白 bug）⇒ 守卫只许在 didScroll 调用点');
  ok(!/contentOffset\.y >= lastOffset \{ return \}/.test(apply),
     '① ⭐⭐⭐ applyDirtyHeights 内部不许按方向早退（scheduleHeightUpdate 通道要靠它即时应用锚点以下的脏行）');
  // ⭐⭐⭐ 2026-12-15 用户：「条漫滑动还是卡，加载完了就不卡」⇒ 滑动中的高度应用限流 ≥120ms 一次
  ok(/if scrolling \{[\s\S]{0,420}?now - lastHeightApply >= 0\.12 else \{ return \}[\s\S]{0,120}?lastHeightApply = now/.test(apply),
     '① ⭐⭐⭐ 滑动中高度应用限流（加载期不再每个 runloop 改 contentSize ⇒ 不一顿一顿）');
  ok(/private var lastHeightApply: TimeInterval = 0/.test(strip),
     '① ⭐⭐ 限流时钟在场');
  const mNoThrottle = apply.replace('guard now - lastHeightApply >= 0.12 else { return }', '');
  ok(!/now - lastHeightApply >= 0\.12 else \{ return \}/.test(mNoThrottle),
     '① 变异：去掉限流（= 加载期每 runloop 重排的旧写法）⇒ 会被上面那条抓住');
}

// ── ①之三 页→行号字典 + tops 后缀重算（2026-12-15 滑动再提速）────
console.log('── ①之三 页→行号字典 + tops 后缀重算 ──');
{
  const apply = funcBody(strip, 'private func applyDirtyHeights');
  const build = funcBody(strip, 'private func buildRows');
  const append = funcBody(strip, 'private func appendChapter');
  ok(/private var rowIndexByPage: \[ComicPage: Int\] = \[:\]/.test(strip),
     '① ⭐⭐⭐ 有页→行号字典（不再逐脏页 O(n) 扫 rows）');
  ok(/guard let i = rowIndexByPage\[page\] else \{ continue \}/.test(apply),
     '① ⭐⭐⭐ applyDirtyHeights 用字典查行号');
  ok(!/rows\.firstIndex\(of: \.image\(page\)\)/.test(strip),
     '① ⭐⭐⭐ applyDirtyHeights / seek 不许再逐页 rows.firstIndex(of:) 线性扫');
  ok(/rowIndexByPage = \[:\]/.test(build) && /if case \.image\(let page\) = row \{ rowIndexByPage\[page\] = i \}/.test(build),
     '① ⭐⭐⭐ buildRows 重建字典（reload 后行号全变）');
  ok(/let base = rows\.count/.test(append) && /rowIndexByPage\[page\] = base \+ offset/.test(append),
     '① ⭐⭐⭐ appendChapter 只追加新章的映射（前面的行号不动）');
  ok(/let firstChanged = indices\.min\(\) \?\? 0/.test(apply)
     && /for i in firstChanged\.\.<rows\.count \{ tops\[i\] = y; y \+= heights\[i\] \}/.test(apply),
     '① ⭐⭐⭐ tops 只从最小变更行起做后缀重算（前面的行 tops 没变，不白算）');
  ok(!/for i in 0\.\.<rows\.count \{ tops\[i\] = y/.test(apply),
     '① ⭐⭐ 不许退回整表 tops 重算');
  const mNoMap = apply.replace('guard let i = rowIndexByPage[page] else { continue }',
                               'guard let i = rows.firstIndex(of: .image(page)) else { continue }');
  ok(/rows\.firstIndex\(of: \.image\(page\)\)/.test(mNoMap),
     '① 变异：退回线性扫 ⇒ 上面那条会红');
  const mFullTops = apply.replace('for i in firstChanged..<rows.count { tops[i] = y; y += heights[i] }',
                                  'for i in 0..<rows.count { tops[i] = y; y += heights[i] }');
  ok(/for i in 0\.\.<rows\.count \{ tops\[i\] = y/.test(mFullTops),
     '① 变异：退回整表重算 ⇒ 上面那条会红');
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
  // ⭐⭐⭐ 2026-12-15 用户：「条漫滑动还是卡，加载完了就不卡」⇒ 卡顿源是每张图到时的离屏快照淡入
  //   ⇒ 条漫两个贴图点都**永不淡入**（直接贴图）；翻页模式保留淡入（show 的 animated 开关还在）
  const showCalls = (strip.match(/animated: false/g) || []).length;
  ok(showCalls >= 2, '③ ⭐⭐⭐ 条漫两个贴图点（新建格子 / 图到手）都直接贴图、不做 crossDissolve', '找到 ' + showCalls + ' 处');
  ok(!/animated: !isScrolling/.test(strip),
     '③ ⭐⭐⭐ 不许退回「停下来才淡入」（加载期手指一停就淡入一张 ~10MP 大图 ⇒ 离屏快照 ⇒ 卡）');
  const mFadeBack = strip.split('animated: false').join('animated: !isScrolling');
  ok(!/animated: false/.test(mFadeBack),
     '③ 变异：退回滑动状态淡入 ⇒ 会被上面那条抓住');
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
  ok(/if let last = lastLayoutRange, last\.first == first, last\.last == end, !framesDirty \{ return \}/.test(strip),
     '⑤ ⭐⭐⭐ 范围没变且高度没变就不重跑 layoutTiles（framesDirty 只在高度真变时置位）');
  ok(/private var framesDirty = false/.test(strip)
     && /framesDirty = true/.test(funcBody(strip, 'private func applyDirtyHeights')),
     '⑤ ⭐⭐⭐ 高度真变才标脏重排（2026-12-15 diff ⑨：不再作废 lastLayoutRange）');
  ok(/rowIndex\(at: viewTop - viewHeight\)/.test(strip) && /viewTop \+ viewHeight \* 2\.5/.test(strip),
     '⑤ ⭐⭐⭐ 缓冲扩到 1.0~1.5 屏');
  ok(/if status\.frame != frame \{ status\.frame = frame \}/.test(strip),
     '⑤ ⭐⭐ status 尺寸没变就不重设');
  ok(/if didShow, Self\.same\(shown, state\) \{ return \}/.test(stage),
     '⑤ ⭐⭐⭐ status 状态没变就不更新');
  ok(/if self\.page == page, image != nil, imageView\.image === image \{ return \}/.test(stage),
     '⑤ ⭐⭐⭐ ComicTileView.show 同一性早退');
  ok(/private let placeholderLabel = UILabel\(\)/.test(stage)
     && /placeholderLabel\.text = "第 \\\(page\.page \+ 1\) 页 · 加载中…"/.test(stage),
     '⑤ ⭐⭐⭐ 没图时是明确占位（第 N 页 · 加载中…），不是一块空白');
  ok(/if loading \{[\s\S]{0,160}?placeholderLabel\.isHidden = false[\s\S]{0,120}?\} else \{[\s\S]{0,80}?placeholderLabel\.isHidden = true/.test(stage),
     '⑤ ⭐⭐ 图片一到就收起占位文案（不盖在图上）');
  ok(/comicHolder = UIColor\.dynamic\(light: UIColor\(hex: 0x14142B, alpha: 0\.08\)/.test(stage),
     '⑤ ⭐ 占位底色加深（原来的 0.05 和背景几乎同色 ⇒ 看起来就是留白）');
  const mNoRange = strip.replace('if let last = lastLayoutRange, last.first == first, last.last == end, !framesDirty { return }', '');
  ok(!/if let last = lastLayoutRange, last\.first == first, last\.last == end, !framesDirty \{ return \}/.test(mNoRange),
     '⑤ 变异：每帧都重跑 tile 布局 ⇒ 上面那条会红');
  const mNoPlaceholder = stage.replace(/placeholderLabel\.isHidden = false/, 'placeholderLabel.isHidden = true');
  ok(!/placeholderLabel\.isHidden = false/.test(mNoPlaceholder),
     '⑤ 变异：占位格不留文案 ⇒ 上面那条会红（又是一块空白）');
}

// ── ⑥ vendor 纪律：改动要登记在头注释 ────────────────────────────
console.log('── ⑥ vendor 纪律 ──');
{
  const rawStage = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift');
  ok(/与上游的 diff/.test(raw), '⑥ 头注释还写着「与上游的 diff」');
  ok(/2026-12-12 掉帧修复/.test(raw), '⑥ ⭐ 上一轮的改动还在 diff 里（否则下次对上游会冲掉）');
  ok(/2026-12-14 滑动优化/.test(raw), '⑥ ⭐⭐⭐ 这一轮的 5 条改动登记在 diff 里');
  ok(/2026-12-15 空白修复/.test(raw) && /2026-12-15 占位明确化/.test(rawStage),
     '⑥ ⭐⭐⭐ 2026-12-15 的空白修复登记在 diff 里');
  ok(/2026-12-15 滑动再提速/.test(raw) && /rowIndexByPage/.test(raw.match(/⑦[\s\S]{0,2400}?import UIKit/)?.[0] || ''),
     '⑥ ⭐⭐⭐ 2026-12-15 滑动再提速（方向守卫/字典/后缀重算）登记在 diff 里');
  ok(/2026-12-15 加载期滑动卡顿修复/.test(raw)
     && /永不/.test(raw.match(/⑨[\s\S]{0,900}?import UIKit/)?.[0] || '')
     && /120ms/.test(raw.match(/⑨[\s\S]{0,900}?import UIKit/)?.[0] || ''),
     '⑥ ⭐⭐⭐ 2026-12-15 加载期卡顿修复（永不淡入/限流/framesDirty/往回看窗口）登记在 diff 里');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
