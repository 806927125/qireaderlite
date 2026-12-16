#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：私密书架 + 书架真进度**（2026-12-16 用户拍板：
 *   「1.私密书架 2.书架上的书阅读进度不会动」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/private-shelf-and-progress.test.js
 *
 * ① 私密书架：Optional 字段（旧库不炸）+ 普通书架/驾驶舱/最近阅读/搜索全剔掉
 *    + 进门必须过系统验证（Face ID→密码降级）+ 离开重新上锁 + 追更通知不露书名 ⭐⭐⭐
 * ② 真进度：以前书架卡百分比**写死 0** ⇒ 读多久都不动（用户原话「不会动」）
 *    ⇒ 现在 readingProgress = (读到章+1)/总章数（有总章数才算，不编假百分比）
 *    ⇒ 书架卡 / 驾驶舱进度环 / 进度条三处都吃真值 ⭐⭐⭐
 *
 * ⭐⭐⭐ 每条关键断言配变异：把实现改坏 ⇒ 判据必须变红 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const book = read('QiReaderLite/Core/Book.swift');
const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
const priv = strip(read('QiReaderLite/Features/Bookshelf/PrivateShelfView.swift'));
const components = strip(read('QiReaderLite/App/Components.swift'));
const center = strip(read('QiReaderLite/Core/ShelfUpdateCenter.swift'));

console.log('\n── ① 私密书架 ──');
{
  const optRe = /var isPrivate: Bool\? = nil\s*var inPrivateShelf: Bool \{ isPrivate == true \}/;
  ok(optRe.test(book), '① ⭐⭐⭐ isPrivate 是 Optional（非可选新字段 ⇒ 旧 library.json 整库解码失败）');
  ok(!optRe.test(book.replace('var isPrivate: Bool? = nil', 'var isPrivate: Bool = false')),
     '① 变异：改成非可选 ⇒ 上面那条会红（旧用户的书架直接清空）');

  const filterRe = /let sorted = library\.items\s*\.filter \{ !\$0\.inPrivateShelf \}\s*\.sorted/;
  ok(filterRe.test(shelf), '① ⭐⭐⭐⭐⭐ 普通书架排序前先剔掉私密书（驾驶舱/最近阅读/搜索共用这份 ⇒ 全不露脸）');
  ok(!filterRe.test(shelf.replace('.filter { !$0.inPrivateShelf }', '')),
     '① 变异：不剔掉 ⇒ 会红（私密书出现在首页，私密性归零）');
  ok(/RollingNumber\(value: shelf\.visibleCount/.test(shelf)
     && /privateCount: library\.items\.filter \{ \$0\.inPrivateShelf \}\.count/.test(shelf),
     '① 藏书计数只数普通书（私密书不露存在感）；私密本数只给入口行');

  ok(/NavigationLink \{\s*PrivateShelfView\(\)/.test(shelf) && /Text\("私密书架"\)/.test(shelf),
     '① 书架有私密书架入口行');
  ok(/Label\("移入私密书架", systemImage: "lock\.fill"\)/.test(shelf)
     && /library\.update\(item\.book\.id\) \{ \$0\.isPrivate = true \}/.test(shelf),
     '① ⭐⭐⭐ 长按菜单「移入私密书架」真的写 isPrivate');
  ok(/Label\("移出私密书架", systemImage: "lock\.open"\)/.test(priv)
     && /library\.update\(item\.book\.id\) \{ \$0\.isPrivate = false \}/.test(priv),
     '① 私密书架里能移回普通书架');

  ok(/let ok = await AppLockController\.shared\.authenticate\(reason: "解锁私密书架"\)\s*unlocked = ok/.test(priv),
     '① ⭐⭐⭐⭐⭐ 进门必须过系统验证（与 App 锁同一条 Face ID→Touch ID→密码降级链）');
  ok(!/unlocked = ok/.test(priv.replace('unlocked = ok', 'unlocked = true')),
     '① 变异：不验证直接放行 ⇒ 会红（私密书架形同虚设）');
  ok(/if unlocked \{\s*list\s*\} else \{\s*lockPanel\s*\}/.test(priv),
     '① ⭐⭐⭐ 验证没过只渲染锁屏面板（书单一个字节都不渲染）');
  ok(/\.onDisappear \{ unlocked = false \}/.test(priv),
     '① ⭐⭐⭐ 离开这页重新上锁（回来要重新验证）');
  ok(!/\.onDisappear \{ unlocked = false \}/.test(priv.replace('.onDisappear { unlocked = false }', '')),
     '① 变异：离开不上锁 ⇒ 会红（返回再进直接看到书单）');

  ok(/guard !item\.inPrivateShelf, let s = sources\.source\(id: item\.book\.origin\)/.test(center),
     '① ⭐⭐⭐ 追更检查跳过私密书（书名不许出现在通知/Toast 里）');
  ok(!/!item\.inPrivateShelf/.test(center.replace('!item.inPrivateShelf, ', '')),
     '① 变异：追更不跳过 ⇒ 会红（通知把私密书名推上锁屏）');
}

console.log('\n── ② 书架真进度（不再写死 0）──');
{
  const progRe = /var readingProgress: Double \{\s*if finished \{ return 1 \}\s*guard hasStartedReading, let known = knownChapterCount, known > 0 else \{ return 0 \}\s*return min\(1, Double\(lastChapterIndex \+ 1\) \/ Double\(known\)\)/;
  ok(progRe.test(book), '② ⭐⭐⭐⭐⭐ readingProgress = (读到章+1)/总章数，封顶 1；没总章数保持 0（诚实原则）');
  ok(!progRe.test(book.replace('return min(1, Double(lastChapterIndex + 1) / Double(known))', 'return Double(lastChapterIndex + 1) / Double(known)')),
     '② 变异：去掉封顶 ⇒ 会红（换源后目录变短会画出 >100% 的假进度）');
  ok(!progRe.test(book.replace('guard hasStartedReading, let known', 'guard let known')),
     '② 变异：不看「开始读过没有」⇒ 会红（没读过的书也亮 1/总章数）');
  ok(/var hasStartedReading: Bool \{ lastReadAt != nil \|\| lastChapterIndex > 0 \}/.test(book),
     '② 读完第 1 章退出也算读过（lastReadAt 兜底，不能只看章号 > 0）');

  ok(/private var progress: Double \{ item\.readingProgress \}/.test(components),
     '② ⭐⭐⭐⭐⭐ 书架卡吃真进度（以前这里写死 0 ⇒ 用户「进度不会动」的根因）');
  ok(!/private var progress: Double \{ item\.readingProgress \}/.test(components.replace('private var progress: Double { item.readingProgress }', 'private var progress: Double { 0 }')),
     '② 变异：退回写死 0 ⇒ 会红');
  ok(/let ch = "第\\\(item\.lastChapterIndex \+ 1\)章"/.test(components)
     && /return "未开始"/.test(components)
     && /Int\(\(progress \* 100\)\.rounded\(\)\)\)%/.test(components),
     '② 进度文案：第N章（有总章数再加百分比）/ 未开始 / 读完');
  ok(/\.frame\(width: max\(3, geo\.size\.width \* progress\)\)/.test(components),
     '② 书架卡底部进度条吃同一份真进度');

  ok(/ProgressRing\(\s*progress: item\.readingProgress,/.test(shelf),
     '② ⭐⭐⭐ 驾驶舱进度环吃真进度（以前只有读完才满环）');
  ok(/\.frame\(width: geo\.size\.width \* item\.readingProgress, height: 6\)/.test(shelf),
     '② 驾驶舱进度条按真比例画（不是永远铺满）');
  ok(!/ProgressRing\(\s*progress: item\.readingProgress,/.test(shelf.replace('progress: item.readingProgress,', 'progress: item.finished ? 1 : 0,')),
     '② 变异：退回「只有读完才满」⇒ 会红');
}

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail > 0 ? 1 : 0);