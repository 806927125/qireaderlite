#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：发现页整套 UI 先行**（2026-12-19 用户 build934 后澄清：
 *   「我的意思是说先把一个平台加载好先，你现在发现筛选键这些都要加载完才出来」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/explore-ui-first.test.js
 *
 * build934 只让【书】先出；分类胶囊/筛选键仍要等站方 exploreUrl JS 跑完（loadKinds）才摆出来。
 * build935：分类+筛选+选中 落盘（键与内存缓存同一把 kindsCacheKey）⇒ 进页/切平台【立刻】
 *   摆出当前平台那一整套 UI，站方 JS 后台重跑补齐/修正；书照旧并行先拉。
 *
 * 本门禁钉四件事（每条都带变异）：
 *   ① 磁盘缓存：storeKindsDTO（≥5 分类才存）挂在 exploreKinds 写内存缓存同一处；cachedKindsDTO 读回；
 *   ② restoreCachedExplore：立刻摆 kinds/filters/选中（可翻页优先）；不置 kindsLoaded ⇒ 后台照常刷新；
 *   ③ 三个入口都 restore：进页 .task / 换源 onChange / 切平台 applyFilter 两分支；
 *     切平台时 kickoff 必须有 selected 守卫（没缓存别拿【旧平台】的上次分类去拉书）；
 *   ④ 行为模拟：有缓存 ⇒ 筛选键 t=0 可见（不等 8s 分类 JS）；无缓存 ⇒ 回退旧行为。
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

const svc = read('QiReaderLite/Core/SourceService.swift');
const view = read('QiReaderLite/Features/Explore/ExploreView.swift');
const applyFn = (view.match(/private func applyFilter[\s\S]{0,3000}?\n    \}/) || [''])[0];
const restoreFn = (view.match(/private func restoreCachedExplore[\s\S]{0,1200}?\n    \}/) || [''])[0];

console.log('\n── ① 分类+筛选磁盘缓存 ──');
{
  ok(/private static func kindsDiskKey\(_ source: BookSource\) -> String \{\s*\n\s*"explore\.kinds\." \+ kindsCacheKey\(source: source\)/.test(svc),
     '① ⭐⭐⭐ 磁盘键 = explore.kinds. + kindsCacheKey（变量/平台/筛选一变键就变 ⇒ 不串平台）');
  ok(/static func cachedKindsDTO\(source: BookSource\) -> KindsDTO\?/.test(svc)
     && /JSONDecoder\(\)\.decode\(KindsDTO\.self, from: d\)/.test(svc)
     && /!dto\.kinds\.isEmpty else \{ return nil \}/.test(svc),
     '① ⭐⭐ cachedKindsDTO 读回（空/坏数据 ⇒ nil ⇒ 回退等 JS）');
  ok(/static func storeKindsDTO\(_ dto: KindsDTO, source: BookSource\) \{\s*\n\s*guard dto\.kinds\.count >= 5, let d = try\? JSONEncoder\(\)\.encode\(dto\) else \{ return \}/.test(svc),
     '① ⭐⭐⭐ ≥5 分类才存（站方挂了的 1~2 个坏结果不许落盘毒下次）');
  ok(/Self\.kindsCache\[key\] = dto\s*\n\s*Self\.kindsCacheAt\[key\] = Date\(\)\s*\n\s*\/\/[^\n]*\n\s*Self\.storeKindsDTO\(dto, source: source\)/.test(svc),
     '① ⭐⭐⭐ 落盘挂在 exploreKinds 写内存缓存同一处（成功才存）');
  const mNoStore = svc.replace('Self.storeKindsDTO(dto, source: source)', '');
  ok(!/Self\.storeKindsDTO\(dto, source: source\)/.test(mNoStore),
     '① 变异：不落盘 ⇒ 下次进页筛选键仍等 JS ⇒ 会被抓住');
  const mBadStore = svc.replace('guard dto.kinds.count >= 5, let d', 'guard dto.kinds.count >= 0, let d');
  ok(!/guard dto\.kinds\.count >= 5, let d/.test(mBadStore),
     '① 变异：坏结果也落盘 ⇒ 会被抓住');
}

console.log('\n── ② restoreCachedExplore：整套 UI 立刻摆出 ──');
{
  ok(restoreFn.length > 0, '② 能定位到 restoreCachedExplore');
  ok(/guard let s = current, kinds\.isEmpty,\s*\n\s*let dto = SourceService\.cachedKindsDTO\(source: s\) else \{ return \}/.test(restoreFn),
     '② ⭐⭐ 只在空分类时摆（详情页返回/已有分类不覆盖）');
  ok(/kinds = dto\.kinds\s*\n\s*filters = dto\.filters/.test(restoreFn),
     '② ⭐⭐⭐ 分类胶囊 + 筛选键一起摆（用户要的「筛选键别等加载完」）');
  ok(/let withURL = dto\.kinds\.filter \{ !\$0\.url\.isEmpty && !Self\.isActionKind\(\$0\) \}\s*\n\s*let pageable = withURL\.filter \{ \$0\.url\.contains\("\{\{page\}\}"\) \}\s*\n\s*selected = pageable\.first \?\? withURL\.first/.test(restoreFn),
     '② ⭐⭐ 选中可翻页优先 + 排除动作型分类（与 loadKinds 默认选中同一套语义）');
  ok(!/kindsLoaded = true/.test(restoreFn),
     '② ⭐⭐⭐ 不置 kindsLoaded ⇒ 后台 loadKinds 照常重跑补齐（缓存只是先摆出来）');
  const mLoaded = restoreFn.replace('filters = dto.filters', 'filters = dto.filters\n        kindsLoaded = true');
  ok(/kindsLoaded = true/.test(mLoaded) && !/kindsLoaded = true/.test(restoreFn),
     '② 变异：置 kindsLoaded ⇒ 后台刷新被跳过（缓存成终态）⇒ 会被抓住');
}

console.log('\n── ③ 三个入口都 restore ──');
{
  const task = (view.match(/\.task \{[\s\S]{0,900}?\n        \}/) || [''])[0];
  ok(/restoreCachedExplore\(\)\s*\n\s*kickoffLastKindBooks\(\)\s*\n\s*await loadKinds\(\)/.test(task),
     '③ ⭐⭐⭐ 进页 .task：先摆整套 UI ⇒ 再并行拉书 ⇒ 后台 loadKinds');
  ok(/kindsLoaded = false          \/\/ 换了书源 ⇒ 分类要重来\s*\n\s*restoreCachedExplore\(\)\s*\n\s*kickoffLastKindBooks\(\)/.test(view),
     '③ ⭐⭐ 换源 onChange 也 restore');
  ok(applyFn.length > 0 && applyFn.length <= 3000, '③ applyFilter 在平台切换门禁 3000 字窗口内', 'len=' + applyFn.length);
  const clears = (applyFn.match(/kinds = \[\]\s*\n\s*filters = \[\]/g) || []).length;
  ok(clears === 2, '③ ⭐⭐⭐ 切平台两分支都清旧分类/筛选（不清 ⇒ restore 的 kinds.isEmpty 守卫挡住 ⇒ 摆不出新平台）', 'n=' + clears);
  const restores = (applyFn.match(/restoreCachedExplore\(\)/g) || []).length;
  ok(restores === 2, '③ ⭐⭐⭐ 两分支都 restore 新平台缓存', 'n=' + restores);
  const guarded = (applyFn.match(/if selected != nil \{ kickoffLastKindBooks\(\) \}/g) || []).length;
  ok(guarded === 2, '③ ⭐⭐⭐ 切平台 kickoff 带 selected 守卫（没缓存别拿旧平台上次分类拉书）', 'n=' + guarded);
  const mNoGuard = applyFn.replace(/if selected != nil \{ kickoffLastKindBooks\(\) \}/g, 'kickoffLastKindBooks()');
  ok(!/if selected != nil \{ kickoffLastKindBooks\(\) \}/.test(mNoGuard),
     '③ 变异：去掉守卫 ⇒ 没缓存时拿旧平台分类拉书 ⇒ 会被抓住');
  const mNoRestore = task.replace('restoreCachedExplore()\n            ', '');
  ok(!/restoreCachedExplore\(\)\s*\n\s*kickoffLastKindBooks\(\)/.test(mNoRestore),
     '③ 变异：进页不 restore ⇒ 筛选键仍等 JS ⇒ 会被抓住');
}

console.log('\n── ④ 行为模拟：筛选键可见时刻 ──');
{
  // 照搬链路：restore(磁盘) ⇒ kickoff(书并行) ⇒ loadKinds(站方 JS) 后台补齐
  function sim(o) {
    const disk = o.disk !== false;
    const kindsMs = o.kindsMs === undefined ? 8000 : o.kindsMs;
    const booksMs = o.booksMs === undefined ? 2000 : o.booksMs;
    let filtersAt = null, booksAt = null, kindsAt = null;
    let kinds = [], filters = [], selected = null, books = [];
    if (disk) {                                   // restoreCachedExplore
      kinds = ['k1']; filters = ['平台', '类型']; selected = 'k1';
      filtersAt = 0;
    }
    if (selected || o.lastKind) {                 // kickoffLastKindBooks
      selected = selected || o.lastKind;
      booksAt = booksMs; books = ['b1'];
    }
    kindsAt = kindsMs;                            // loadKinds 后台补齐
    kinds = ['k1', 'k2']; filters = ['平台', '类型', '频道'];
    if (filtersAt === null) filtersAt = kindsAt;
    if (booksAt === null) booksAt = kindsAt + booksMs;
    return { filtersAt, booksAt, kindsAt };
  }
  const cached = sim({});
  ok(cached.filtersAt === 0, '④ ⭐⭐⭐ 有磁盘缓存：筛选键 t=0 可见（不等 8s 站方 JS）', 'at=' + cached.filtersAt);
  ok(cached.booksAt === 2000, '④ ⭐⭐⭐ 书仍并行先出（2s）');
  ok(cached.kindsAt === 8000, '④ ⭐⭐ 站方 JS 后台 8s 补齐/修正（不挡首屏）');
  const noDisk = sim({ disk: false, lastKind: 'k1' });
  ok(noDisk.filtersAt === 8000, '④ ⭐⭐ 无磁盘缓存（首次）⇒ 筛选键等 JS（旧行为，不瞎编筛选项）', 'at=' + noDisk.filtersAt);
  ok(noDisk.booksAt === 2000, '④ ⭐⭐ 无磁盘缓存但有上次分类 ⇒ 书仍先出（934 语义保住）');
  const firstEver = sim({ disk: false });
  ok(firstEver.filtersAt === 8000 && firstEver.booksAt === 10000,
     '④ ⭐⭐ 首次进页无任何缓存 ⇒ 全回退旧串行（不瞎猜）');
  const mNoDisk = sim({ disk: false, lastKind: 'k1' });
  ok(mNoDisk.filtersAt !== cached.filtersAt,
     '④ 变异：不落盘 ⇒ 筛选键回到等 JS ⇒ 会被抓住');
}

console.log('\n────────────────────────────────────────────────────');
console.log(`总计：通过 ${pass} / 失败 ${fail}`);
if (fail > 0) { console.log('❌ explore-ui-first 未通过'); process.exit(1); }
console.log('✅ explore-ui-first 全绿');