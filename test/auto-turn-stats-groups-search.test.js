#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批1 四功能**（2026-12-16 用户「都要」⇒ 18 个功能分 5 批）⭐⭐⭐⭐⭐
 *   ① 自动翻页  ② 阅读时长统计  ③ 书架分组  ④ 聚合搜索按书源分组
 *
 * 跑法：node test/auto-turn-stats-groups-search.test.js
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

const model = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift'));
const container = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift'));
const chrome = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift'));
const stats = strip(read('LegadoEngine/Sources/ChaiyueReader/Shims/ReadingStats.swift'));
const statsView = strip(read('QiReaderLite/Features/Bookshelf/ReadingStatsView.swift'));
const book = read('QiReaderLite/Core/Book.swift');
const groupStore = strip(read('QiReaderLite/Features/Bookshelf/ShelfGroups.swift'));
const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
const search = strip(read('QiReaderLite/Features/Search/SearchView.swift'));

console.log('\n── ① 自动翻页 ──');
{
  ok(/var autoTurnSeconds: Double\? = nil/.test(model),
     '① ⭐⭐⭐ ReaderModel.autoTurnSeconds（nil=关；有值=秒/页）');
  ok(/\.task\(id: model\.autoTurnSeconds\) \{ await runAutoTurn\(\) \}/.test(container),
     '① ⭐⭐⭐⭐⭐ 驱动器是 .task(id:)：开/关/调速自动重启循环，视图离场自动取消');
  ok(!/\.task\(id: model\.autoTurnSeconds\)/.test(container.replace('.task(id: model.autoTurnSeconds)', '.onAppear')),
     '① 变异：换成 onAppear（不随调速重启/不随离场取消）⇒ 上面那条会红');
  const loop = (container.match(/private func runAutoTurn\(\) async \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/guard let interval = model\.autoTurnSeconds, interval > 0 else \{ return \}/.test(loop)
     && /model\.onTurnRequest\?\(true\)/.test(loop),
     '① ⭐⭐⭐ 循环走 onTurnRequest（仿真/滚动/网页三种翻页模式共用的钩子，不另造翻页路径）');
  ok(/if model\.menuVisible \|\| model\.scrubbing != nil \{ continue \}/.test(loop)
     && /if app\.speech\.state != \.idle, app\.speechBook\?\.bookUrl == model\.book\.bookUrl \{ continue \}/.test(loop),
     '① ⭐⭐⭐ 菜单/滑块/朗读在场时跳过这一拍（不跟用户抢页）');
  ok(!/if model\.menuVisible/.test(loop.replace('if model.menuVisible || model.scrubbing != nil { continue }', '')),
     '① 变异：菜单开着也照翻 ⇒ 上面那条会红（用户点菜单被翻页打断）');
  ok(/UIApplication\.shared\.isIdleTimerDisabled = true/.test(loop)
     && /defer \{ UIApplication\.shared\.isIdleTimerDisabled = app\.settings\.keepScreenOn \}/.test(loop),
     '① ⭐⭐ 自动翻页期间屏幕常亮；结束还原用户设置（不许硬置 false 砍掉用户的常亮）');
  ok(/closing = true\s*model\.autoTurnSeconds = nil/.test(container),
     '① ⭐⭐⭐ 合书先停自动翻页');
  ok(/tool\("play\.circle", model\.autoTurnSeconds == nil \? "自动" : "停止", index: 4\) \{ toggleAutoTurn\(\) \}/.test(chrome),
     '① ⭐⭐⭐ 菜单底栏第五个工具位：自动/停止');
  ok(/private struct AutoTurnBar: View/.test(chrome)
     && /model\.autoTurnSeconds != nil && !model\.menuVisible && !speakingHere/.test(chrome),
     '① ⭐⭐⭐ 控制条：开着且菜单收起才显示；朗读条在场让位（不叠两条）');
  ok(/min\(30, seconds \+ 1\)/.test(chrome) && /max\(1, seconds - 1\)/.test(chrome),
     '① ⭐⭐ 调速夹在 1...30 秒（0 秒会把翻页循环打成死循环）');
  ok(!/min\(30, seconds \+ 1\)/.test(chrome.replace('min(30, seconds + 1)', 'seconds + 1')),
     '① 变异：去掉封顶 ⇒ 上面那条会红');
}

console.log('\n── ② 阅读时长统计 ──');
{
  const endSeg = stats.split('func end()')[1]?.split('func flush()')[0] || '';
  ok(/UserDefaults\.standard\.set\(seconds, forKey: Self\.key\)/.test(endSeg),
     '② ⭐⭐⭐⭐⭐ end() 合书立刻落盘（原版 flush 全工程没人调 ⇒ 统计一杀 App 就全丢）');
  ok(!/UserDefaults\.standard\.set/.test(endSeg.replace('UserDefaults.standard.set(seconds, forKey: Self.key)', '')),
     '② 变异：end 不落盘 ⇒ 上面那条会红（统计页永远读到 0）');
  ok(/static let key = "stats\.seconds"/.test(statsView),
     '② ⭐⭐⭐ 宿主账本读同一个键 stats.seconds（两边键不一致 = 数字对不上）');
  ok(!/static let key = "stats\.seconds"/.test(statsView.replace('"stats.seconds"', '"stats.second"')),
     '② 变异：键写错 ⇒ 上面那条会红');
  ok(/f\.calendar = Calendar\(identifier: \.gregorian\)/.test(statsView)
     && /f\.locale = Locale\(identifier: "en_US_POSIX"\)/.test(statsView)
     && /f\.dateFormat = "yyyy-MM-dd"/.test(statsView)
     && /c\.firstWeekday = 2/.test(statsView),
     '② ⭐⭐⭐ 日期口径与柴阅 ReadingStats 完全一致（gregorian + POSIX + 周一为一周之首）');
  ok(/static func streakDays/.test(statsView) && /static func weekMinutes/.test(statsView)
     && /static func lastDays/.test(statsView),
     '② ⭐⭐ 连续打卡 / 本周 / 最近 N 天三套算法都在');
  ok(/RollingNumber\(value: ReadingTimeLedger\.minutes\(seconds, on: Date\(\)\)/.test(statsView)
     && /RollingNumber\(value: ReadingTimeLedger\.streakDays\(seconds\)/.test(statsView),
     '② ⭐⭐ 今日分钟/打卡天数走数字滚动（与书架同一套动效语言）');
  ok(/\.fill\(m == 0 \? Terminal\.track/.test(statsView)
     && /Terminal\.cyan\.opacity\(0\.25 \+ 0\.75 \* Double\(m\) \/ Double\(peak\)\)/.test(statsView),
     '② ⭐⭐ 热力图：没读的日子就是底色（诚实：不编数据），读的按峰值缩放亮度');
  ok(/NavigationLink \{\s*ReadingStatsView\(\)/.test(shelf) && /Text\("阅读统计"\)/.test(shelf)
     && /ReadingTimeLedger\.todayMinutes/.test(shelf),
     '② ⭐⭐⭐ 书架有「阅读统计」入口行（带今日分钟）');
  ok(!/ReadingStatsView\(\)/.test(shelf.replace('ReadingStatsView()', 'EmptyView()')),
     '② 变异：摘掉入口 ⇒ 上面那条会红');
}

console.log('\n── ③ 书架分组 ──');
{
  const optRe = /var shelfGroup: String\? = nil/;
  ok(optRe.test(book), '③ ⭐⭐⭐ shelfGroup 是 Optional（非可选新字段 ⇒ 旧 library.json 整库解码失败）');
  ok(!optRe.test(book.replace('var shelfGroup: String? = nil', 'var shelfGroup: String = ""')),
     '③ 变异：改成非可选 ⇒ 上面那条会红（旧用户的书架直接清空）');
  ok(/final class ShelfGroupStore: ObservableObject/.test(groupStore)
     && /UserDefaults\.standard\.set\(names, forKey: key\)/.test(groupStore),
     '③ ⭐⭐ 分组名单独持久化（shelf.groups）');
  ok(/for item in library\.items where item\.shelfGroup == old \{\s*library\.update\(item\.book\.id\) \{ \$0\.shelfGroup = trimmed \}/.test(groupStore),
     '③ ⭐⭐⭐⭐⭐ 重命名分组同步改所有成员书（不然书就「失踪」了）');
  ok(!/library\.update\(item\.book\.id\) \{ \$0\.shelfGroup = trimmed \}/.test(
       groupStore.replace('library.update(item.book.id) { $0.shelfGroup = trimmed }', '')),
     '③ 变异：重命名不改成员书 ⇒ 上面那条会红');
  ok(/for item in library\.items where item\.shelfGroup == name \{\s*library\.update\(item\.book\.id\) \{ \$0\.shelfGroup = nil \}/.test(groupStore)
     && !/library\.remove\(/.test(groupStore),
     '③ ⭐⭐⭐⭐⭐ 删除分组只清归属，不删书（书回到「全部」）');
  ok(!/\$0\.shelfGroup = nil/.test(groupStore.replace('$0.shelfGroup = nil', '$0.shelfGroup = name')),
     '③ 变异：删组不清归属 ⇒ 上面那条会红（书挂在幽灵分组下再也筛不出来）');
  ok(/\(selectedGroup == nil \|\| item\.shelfGroup == selectedGroup\)/.test(shelf),
     '③ ⭐⭐⭐ 书架列表按选中分组过滤（nil = 全部）');
  ok(!/\(selectedGroup == nil \|\| item\.shelfGroup == selectedGroup\)/.test(
       shelf.replace('(selectedGroup == nil || item.shelfGroup == selectedGroup)', 'true')),
     '③ 变异：不过滤 ⇒ 上面那条会红（点分组没反应）');
  ok((shelf.match(/\.sorted/g) || []).length === 1,
     '③ ⭐⭐⭐ 分组只过滤不排序（全书架仍只有一处 .sorted —— 性能门禁同款铁律）');
  ok(/private var groupChips: some View/.test(shelf) && /groupChip\("全部", group: nil\)/.test(shelf)
     && /Label\("移入分组", systemImage: "folder"\)/.test(shelf)
     && /\.alert\("新建分组", isPresented: \$creatingGroup\)/.test(shelf)
     && /\.alert\("重命名分组"/.test(shelf),
     '③ ⭐⭐⭐ 胶囊行（全部+各组+新建）+ 长按书移入分组 + 新建/重命名弹窗都在');
  ok(/groups\.remove\(g, library: library\)\s*if selectedGroup == g \{ selectedGroup = nil \}/.test(shelf),
     '③ ⭐⭐ 删除选中的分组后回到「全部」（不许停留在幽灵分组上白屏）');
}

console.log('\n── ④ 聚合搜索：同名多源合入一行（build 1045 · P1 收尾）──');
{
  const core = read('QiReaderLite/Core/SearchMerge.swift');
  ok(/enum SearchMerge/.test(core) && /struct SearchSourceHit: Hashable, Identifiable/.test(core), '④ 同名合并逻辑在 Core/SearchMerge.swift（纯 Foundation，沙盒能真测）');
  ok(/static func key\(name: String, author: String\) -> String/.test(core) && /return a\.isEmpty \? n : n \+ "\|" \+ a/.test(core), '④ 同名判定键 = 书名（+ 作者），都归一化');
  ok(/static func group\(_ books: \[Book\], latency: \[String: Int\] = \[:\]\) -> \[String: \[SearchSourceHit\]\]/.test(core), '④ group：按书名归并、同一个源重复只留第一条');
  ok(/static func sorted\(_ hits: \[SearchSourceHit\]\) -> \[SearchSourceHit\]/.test(core) && /case let \(x\?, y\?\): return x < y/.test(core), '④ sorted：按耗时升序（快的在前）');
  ok(/static func summary\(_ hits: \[SearchSourceHit\]\) -> String/.test(core) && /个源/.test(core) && /最快/.test(core), '④ summary：「N 个源 · 最快 xx ms」');
  ok(/static func line\(_ hit: SearchSourceHit\) -> String/.test(core) && /unknownWordCount/.test(core) && /unknownLatency/.test(core), '④ line：源名 · 字数 · 耗时（缺了就写未知）');
  ok(/let unique = BookDedup\.unique\(results\)/.test(search),
     '④ ⭐⭐⭐ 去重仍是全局的（同一本书不会在两个源里重复出现）');
  const foldStart = search.indexOf('if sourceId == nil {');
  ok(foldStart >= 0 && search.indexOf('foldedRow(b, index: i)', foldStart) >= 0
     && search.indexOf('foldedRow(b, index: i)', foldStart) - foldStart < 600,
     '④ ⭐⭐⭐⭐⭐ 全部书源 ⇒ 同名多源只占一行（foldedRow）；单源保持平铺');
  ok(/@State private var hitsByKey: \[String: \[SearchSourceHit\]\] = \[:\]/.test(search)
     && /@State private var expandedKeys: Set<String> = \[\]/.test(search)
     && /@State private var latencyBySource: \[String: Int\] = \[:\]/.test(search),
     '④ ⭐⭐ 状态：归并表 / 各源耗时 / 展开集合');
  ok(/private func foldedRow\(_ b: Book, index i: Int\) -> some View/.test(search)
     && /let hits = hitsByKey\[key\] \?\? \[SearchMerge\.hit\(b, latency: latencyBySource\)\]/.test(search),
     '④ ⭐⭐⭐ foldedRow：拿归并表里这一行的所有源（没有就退化成自己一条）');
  ok(/SearchMerge\.summary\(hits\)/.test(search) && /expandedKeys\.insert\(key\)/.test(search) && /expandedKeys\.remove\(key\)/.test(search),
     '④ ⭐⭐ 行下摘要 + 点开展开收起');
  ok(/ForEach\(SearchMerge\.sorted\(hits\)\) \{ hit in/.test(search) && /Text\(SearchMerge\.line\(hit\)\)/.test(search),
     '④ ⭐⭐⭐ 展开后每个源一行：源名 · 字数 · 耗时（最快的排最前）');
  ok(!/ForEach\(SearchMerge\.sorted\(hits\)\)/.test(search.replace('ForEach(SearchMerge.sorted(hits))', 'ForEach(hits)')),
     '④ 变异：展开不按耗时排 ⇒ 上面那条会红');
  ok(/hitsByKey = SearchMerge\.group\(collected, latency: latency\)/.test(search)
     && /latencyBySource = latency/.test(search),
     '④ ⭐⭐⭐ publish：边搜边上屏时同步重建归并表与耗时');
  ok(/latency\[url\] = ms/.test(search) && /withTaskGroup\(of: \(String, Result<\[Book\], Error>, Int\)\.self\)/.test(search),
     '④ ⭐⭐ 每个源搜完记一笔耗时（ms）');
  ok(/private func resultRow\(_ b: Book, index i: Int\)/.test(search)
     && /\.cardAppear\(i\)/.test(search) && /\.pageZoomSource\(b\.id, in: zoomNS\)/.test(search),
     '④ ⭐⭐⭐ 两种布局共用同一结果行（入场动画/放大转场只写一处，一个都不丢）');
}
console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail > 0 ? 1 : 0);