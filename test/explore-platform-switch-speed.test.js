#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：发现页【切平台】不许把分类缓存清光（2026-12-09 用户：「平台之间切换太慢了」）⭐⭐⭐⭐⭐
 *
 * 症状：平台 A ⇄ 平台 B 来回切，每次都要重跑站方 exploreUrl（聚合源还有多条线路逐条兜底）
 *   ⇒ 白等 20 秒超时（截图：「加载分类超过 20 秒」）
 *
 * 根因：筛选成功后**按源 URL 把这个源的所有分类缓存删光**（invalidateKindsCache）
 *   ⇒ 明明缓存**本来就按平台分键**（`kindsCacheKey` = 源URL|平台|标签）
 *   ⇒ 切回访问过的平台本该秒开，却被整源清空了 ⇒ 每次都从零开始 ⭐⭐⭐
 *
 * 修法：
 *   ① 缓存键再拼上【用户当前所有筛选选择】⇒ 变量一变键就变 ⇒ 失效自动、且不影响别的平台
 *   ② 不再整源清缓存
 *   ③ 切换时不 force（键已能区分）
 *   ④ 切换时不清空当前列表 ⇒ 不闪空（体感快很多）+ 顶部给一条细提示
 *
 * 跑法：node test/explore-platform-switch-speed.test.js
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
const vars = read('QiReaderLite/Core/SourceVariables.swift');
const view = read('QiReaderLite/Features/Explore/ExploreView.swift');

console.log('── ① 缓存键要能区分「平台 + 标签 + 所有筛选选择」──');
{
  ok(/private static func kindsCacheKey\(source: BookSource\) -> String/.test(svc), '① 有 kindsCacheKey');
  ok(/filterChoiceSignature\(for: source\.bookSourceUrl\)/.test(svc), '① ⭐⭐⭐ 键里拼上了筛选选择签名');
  ok(/return "\\\(source\.bookSourceUrl\)\|\\\(platform\)\|\\\(tab\)\|\\\(choices\)"/.test(svc),
     '① ⭐⭐⭐ 键 = 源URL|平台|标签|筛选选择');
  ok(/static func filterChoiceSignature\(for sourceUrl: String\) -> String/.test(vars), '① 有 filterChoiceSignature');
  ok(/hasPrefix\(prefix\)/.test(vars) && /filterChoicePrefix \+ sourceUrl/.test(vars),
     '① ⭐⭐ 只取宿主记的筛选选择（sourcefilter. 前缀）');
  ok(!/filterChoiceSignature[\s\S]{0,600}SourceVariables\.variable\(/.test(vars),
     '① ⭐⭐⭐ 不许把整个站方变量串塞进签名（站方每次都写临时变量 ⇒ 键永远变 ⇒ 缓存永不命中）');
}

console.log('── ② 不再整源清缓存 ──');
{
  const markerIdx = svc.indexOf('不再整源清掉分类缓存');
  const filterFn = markerIdx >= 0 ? svc.slice(Math.max(0, markerIdx - 900), markerIdx + 900) : '';
  ok(filterFn.length > 0, '② 能定位到 applySourceFilter');
  ok(!/invalidateKindsCache\(source: source\)/.test(filterFn),
     '② ⭐⭐⭐ 筛选后不再把整个源的分类缓存删光（切回访问过的平台要秒开）');
  const DQ = String.fromCharCode(34);
  const marker = 'return dict[' + DQ + 'ok' + DQ + '] as? Bool ?? false';
  const mBack = filterFn.replace(marker,
    'if dict[' + DQ + 'ok' + DQ + '] as? Bool == true { Self.invalidateKindsCache(source: source) }' + String.fromCharCode(10) + '        ' + marker);
  ok(/invalidateKindsCache\(source: source\)/.test(mBack) && !/invalidateKindsCache/.test(filterFn),
     '② 变异：把整源清缓存加回去 ⇒ 上面那条会红');
}

console.log('── ③ 切换时不 force、不清空 ──');
{
  const applyFn = (view.match(/private func applyFilter[\s\S]{0,3000}?\n    \}/) || [''])[0];
  ok(applyFn.length > 0, '③ 能定位到 applyFilter');
  ok(!/loadKinds\(force: true\)/.test(applyFn), '③ ⭐⭐⭐ 切换平台不用 force（键已能区分 ⇒ 命中缓存）');
  ok(/await loadKinds\(\)/.test(applyFn), '③ 用不带 force 的 loadKinds()');
  ok(!/books = \[\]/.test(applyFn), '③ ⭐⭐⭐ 切换时不清空当前列表（不清空 ⇒ 不闪空 ⇒ 体感快很多）');
  const mForce = applyFn.replace(/loadKinds\(\)/g, 'loadKinds(force: true)');
  ok(/loadKinds\(force: true\)/.test(mForce), '③ 变异：退回 force ⇒ 上面那条会红');
  const mAddClear = applyFn.replace('await loadKinds()', 'books = []' + String.fromCharCode(10) + '                await loadKinds()');
  ok(/books = \[\]/.test(mAddClear) && !/books = \[\]/.test(applyFn),
     '③ 变异：把「切换时清空列表」加回去 ⇒ 上面那条会红');
  ok(/正在加载新分类/.test(view), '③ ⭐⭐ 切换时给一条「正在加载新分类…」提示');
  ok(/busy && !books\.isEmpty/.test(view), '③ ⭐⭐ 提示只在「旧列表还在」时出现');
}

console.log('── ④ 失败时要清空列表（否则错误提示被吞）──');
{
  const loadFn = (view.match(/private func loadKinds[\s\S]{0,4000}?\n    \}/) || [''])[0];
  ok(loadFn.length > 0, '④ 能定位到 loadKinds');
  ok(/catch \{[\s\S]{0,400}?books = \[\]/.test(loadFn), '④ ⭐⭐⭐ 失败分支要清空 books（statusText 只在列表为空时显示）');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
