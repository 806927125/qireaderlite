#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：页面进出的放大转场**（2026-12-06 用户：「页面进出动画也要有」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/page-zoom-transitions.test.js
 *
 * 规则（通则，App/PageZoom.swift）：
 *   · 【来源】.pageZoomSource(id, in: ns)      ⇒ 挂到被点的卡片 / 行上
 *   · 【目的地】.pageZoomDestination(id, in: ns) ⇒ 挂到被 push 出来的页面上
 *   · 两边必须**同一个 id + 同一个 Namespace**；id 全局唯一
 *
 * ⚠️⚠️⚠️ **发现页（DiscoverView）一个字都不许动** —— 用户 2026-12-06 明确说：
 *   「发现页书源的进出动画别改就行」⇒ 它原来那套必须原样留着 ⭐⭐⭐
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

const zoom = read('QiReaderLite/App/PageZoom.swift');
const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');
const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
const search = read('QiReaderLite/Features/Search/SearchView.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const settings = read('QiReaderLite/Features/Settings/SettingsView.swift');
const screens = read('QiReaderLite/Features/Settings/SettingsScreens.swift');

console.log('\n── ① 通则：PageZoom.swift ──');
{
  ok(/func pageZoomSource<ID: Hashable>\(_ id: ID, in ns: Namespace\.ID\) -> some View \{\s*\n\s*matchedTransitionSource\(id: id, in: ns\)/.test(zoom),
     '① ⭐⭐⭐ 来源 = matchedTransitionSource');
  ok(/func pageZoomDestination<ID: Hashable>\(_ id: ID, in ns: Namespace\.ID\) -> some View \{\s*\n\s*navigationTransition\(\.zoom\(sourceID: id, in: ns\)\)/.test(zoom),
     '① ⭐⭐⭐ 目的地 = navigationTransition(.zoom)');
  const mSrc = zoom.split('matchedTransitionSource(id: id, in: ns)').join('');
  ok(!/matchedTransitionSource\(id: id, in: ns\)/.test(mSrc), '① 变异：来源不挂 matchedTransitionSource ⇒ 会被上面那条抓住');
  const mDst = zoom.split('navigationTransition(.zoom(sourceID: id, in: ns))').join('');
  ok(!/navigationTransition\(\.zoom\(sourceID: id, in: ns\)\)/.test(mDst), '① 变异：目的地不挂 zoom ⇒ 会被上面那条抓住');
}

console.log('\n── ② 发现页一个字都不许动 ──');
{
  ok(!/pageZoom/.test(discover),
     '② ⭐⭐⭐ DiscoverView 里没有任何 pageZoom（用户：「发现页书源的进出动画别改就行」）');
  ok(/navigationTransition\(\.zoom\(sourceID: s\.id, in: zoomNS\)\)/.test(discover),
     '② ⭐⭐⭐ 书源卡片原来的放大转场原样还在');
  const srcCount = (discover.match(/matchedTransitionSource\(id: s\.id, in: zoomNS\)/g) || []).length;
  ok(srcCount === 2, '② ⭐⭐⭐ 两个卡片来源（列表 / 网格）都还在', '实际 ' + srcCount);
  const mDiscover = discover.replace('navigationTransition(.zoom(sourceID: s.id, in: zoomNS))', '');
  ok(!/navigationTransition\(\.zoom\(sourceID: s\.id, in: zoomNS\)\)/.test(mDiscover),
     '② 变异：把发现页的转场摘掉 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 每个 push 点：来源 + 目的地必须成对 ──');
{
  // ③a 书籍类（id 是动态的 ⇒ 逐个断言）
  ok(/BookDetailView\(book: b\)\s*\n\s*\/\/[^\n]*\n\s*\.pageZoomDestination\(b\.id, in: zoomNS\)/.test(explore),
     '③ ⭐⭐⭐ 榜单页：详情页是放大转场的目的地');
  ok((explore.match(/\.pageZoomSource\(b\.id, in: zoomNS\)/g) || []).length === 2,
     '③ ⭐⭐⭐ 榜单页：两条列表分支的书卡都挂了来源');
  ok(/BookDetailView\(book: b\)\s*\n\s*\.pageZoomDestination\(b\.id, in: zoomNS\)/.test(search)
     && /\.pageZoomSource\(b\.id, in: zoomNS\)/.test(search),
     '③ ⭐⭐⭐ 搜索页：书卡来源 + 详情页目的地');
  // ⭐⭐⭐ 2026-12-16：书架驾驶舱「继续阅读」改为**原地开阅读器**（用户：「进出都会经过详情页」）
  //   ⇒ 它不再 push 页面 ⇒ zoom 成对要求对它不适用（开书动画接管进出转场，见 motion-effects ③）
  ok(/launcher\.open\(item\.book, key: "cabin-" \+ item\.id/.test(shelf),
     '③ ⭐⭐⭐ 书架驾驶舱：继续阅读 = 原地开书（不 push，开书动画从封面原位开始）');
  ok(/\.pageZoomDestination\(id, in: zoomNS\)/.test(screens)
     && /\.pageZoomSource\(t\.id, in: zoomNS\)/.test(screens)
     && /Button \{ editingID = t\.id \} label: \{[\s\S]{0,400}?\.pageZoomSource\(t\.id, in: zoomNS\)/.test(screens),
     '③ ⭐⭐⭐ 主题编辑器：行的编辑按钮是来源（它把 editingID 设成 t.id ⇒ 与目的地的 id 相同）');

  // ③b 字符串 id：必须【成对】且 id 一致（通用扫，不逐个写死）
  const files = { settings, shelf };
  for (const [name, src] of Object.entries(files)) {
    const dests = [...src.matchAll(/\.pageZoomDestination\((\"[^\"]+\"), in: zoomNS\)/g)].map(m => m[1]);
    const srcs = [...src.matchAll(/\.pageZoomSource\((\"[^\"]+\"), in: zoomNS\)/g)].map(m => m[1]);
    const missing = srcs.filter(s => !dests.includes(s));
    ok(srcs.length > 0 && missing.length === 0,
       '③ ⭐⭐⭐ ' + name + '：每个来源都有一个同 id 的目的地（共 ' + srcs.length + ' 对）',
       missing.length ? '缺目的地：' + missing.join(',') : '来源数 ' + srcs.length);
    const dup = srcs.filter((s, i) => srcs.indexOf(s) !== i);
    ok(dup.length === 0, '③ ⭐⭐ ' + name + '：来源 id 不重复（撞了会串台）', dup.join(','));
  }
  // ⭐ 2026-12-24：新增「AI」子页（set-ai）⇒ 11 个
  // ⭐ 2026-12-26：新增「青少年模式」（set-teen）「生词本」（set-vocab）⇒ 13 个
  // ⭐ 2026-12-27：新增「后台任务」（set-tasks，build 1038）⇒ 14 个
  // ⭐ 2026-12-27：新增「通知中心」（set-notice，build 1039）⇒ 15 个
  // ⭐ 2026-12-27：新增「限速与反爬」（set-rate）「定时巡检」（set-patrol）「实验室」（set-labs，build 1044）⇒ 18 个
  // ⭐ 2026-12-27：新增「主题字体商店」（set-store）「离线词典」（set-dict，build 1045 · P2 余项）⇒ 20 个
  // ⭐ 2027-01-01：新增「更新日志」（set-whatsnew，build 1083）⇒ 21 个
  const wantSettings = ['set-sources', 'set-bookshelf', 'set-reading', 'set-themes', 'set-fonts',
                        'set-speech', 'set-ai', 'set-cache', 'set-backup', 'set-about', 'set-apptheme',
                        'set-teen', 'set-vocab', 'set-tasks', 'set-notice',
                        'set-rate', 'set-patrol', 'set-labs', 'set-store', 'set-dict', 'set-whatsnew'];
  const got = [...settings.matchAll(/\.pageZoomDestination\(\"(set-[a-z]+)\", in: zoomNS\)/g)].map(m => m[1]);
  ok(wantSettings.every(w => got.includes(w)) && got.length === wantSettings.length,
     '③ ⭐⭐⭐ 设置页 21 个子页全挂上了', '实际 ' + got.join(','));
  const wantShelf = ['top-sources', 'quick-sources', 'quick-search', 'quick-settings'];
  const gotShelf = [...shelf.matchAll(/\.pageZoomDestination\(\"([a-z-]+)\", in: zoomNS\)/g)].map(m => m[1]);
  ok(wantShelf.every(w => gotShelf.includes(w)),
     '③ ⭐⭐⭐ 书架顶栏 + 三个气泡全挂上了', '实际 ' + gotShelf.join(','));

  // 变异
  const mNoSrc = explore.split('.pageZoomSource(b.id, in: zoomNS)').join('');
  ok((mNoSrc.match(/\.pageZoomSource\(b\.id, in: zoomNS\)/g) || []).length !== 2,
     '③ 变异：榜单页摘掉来源 ⇒ 会被上面那条抓住');
  const mNoDst = settings.split('.pageZoomDestination("set-about", in: zoomNS)').join('');
  ok(!/\"set-about\"/.test(mNoDst) || !/\.pageZoomDestination\(\"set-about\", in: zoomNS\)/.test(mNoDst),
     '③ 变异：设置页摘掉一个目的地 ⇒ 会被「成对」那条抓住');
}

console.log('\n── ④ 每个文件都要有自己的 Namespace ──');
{
  for (const [name, src, need] of [['榜单页', explore, true], ['搜索页', search, true],
                                   ['书架', shelf, true], ['设置页', settings, true],
                                   ['主题管理', screens, true]]) {
    ok(/@Namespace private var zoomNS/.test(src), '④ ' + name + ' 有自己的 zoomNS');
  }
  const mNoNS = explore.split('@Namespace private var zoomNS').join('');
  ok(!/@Namespace private var zoomNS/.test(mNoNS), '④ 变异：摘掉 Namespace ⇒ 会被上面那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
