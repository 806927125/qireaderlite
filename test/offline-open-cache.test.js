#!/usr/bin/env node
/**
 * 门禁：缓存好的书离线也能开（build 1073 · 2026-12-30）
 *
 * 用户：「缓存好的书籍，没有网络的情况下会跳转到详情页提示详情页目录获取失败」
 * 根因：ShelfReaderLauncher.open 每次先联网 tocDetailed ⇒ 没网失败 ⇒ fail() 退回 BookDetailView
 *       ⇒ 详情页再联网取详情/目录也失败 ⇒ 「目录加载失败：…」
 * 修法：① 整本都已缓存（每一章正文都在盘上）⇒ 直接拿盘上目录缓存开书，不联网
 *       ② 取目录失败（没网/超时）⇒ 盘上有目录缓存就用缓存目录开书（不退回详情页）
 *       ③ 详情页 loadToc 失败也拿缓存目录兜底（不显示「目录加载失败」+ 换源提示）
 *
 * 跑法：node test/offline-open-cache.test.js
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };
const H = (s, t) => s.includes(t);

const adapter = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift');
const center = read('QiReaderLite/Features/BookDetail/OfflineCenter.swift');
const launcher = read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');

console.log('\n── ① 目录缓存 → 宿主目录（ChaiyueReaderAdapter.qiChapters）──');
ok(H(adapter, 'static func qiChapters(_ list: [LegadoEngineHost.ChapterModel]) -> [Chapter]'), '① ⭐⭐⭐ qiChapters：柴阅 ChapterModel → 宿主 Chapter');
ok(H(adapter, 'chapter.isVolume = c.isVolume') && H(adapter, 'chapter.isVip = c.isVip') && H(adapter, 'chapter.isPay = c.isPay') && H(adapter, 'chapter.tag = c.tag ?? ""'), '① ⭐ 字段：isVolume / isVip / isPay / tag');
ok(H(adapter, 'Chapter(url: c.url, title: c.title, index: c.index)'), '① ⭐ index 原样搬回（缓存里就是整表下标）');

console.log('\n── ② OfflineCenter：读目录缓存 / 整本是否缓存齐 / 缓存里的形态 ──');
ok(H(center, 'func cachedChapters(bookUrl: String) -> [QiChapter]?') && H(center, 'chapterStore.loadChapters(bookUrl: bookUrl)') && H(center, 'ChaiyueReaderAdapter.qiChapters(cached)'), '② ⭐⭐⭐ cachedChapters：盘上 chapters.json ⇒ 宿主目录');
ok(H(center, 'func isFullyCached(bookUrl: String, chapters: [QiChapter]) -> Bool') && H(center, 'stats.total > 0 && stats.cached >= stats.total'), '② ⭐⭐⭐ isFullyCached：每章正文都在盘上才算整本缓存好');
ok(H(center, 'func cachedBookType(bookUrl: String) -> Int') && H(center, 'chapterStore.bookType(bookUrl: bookUrl) ?? 0'), '② ⭐⭐ cachedBookType：离线也能分流漫画/视频');

console.log('\n── ③ 书架点书：整本缓存直开 + 取目录失败用缓存目录兜底 ──');
ok(/if let cached = OfflineCenter\.shared\.cachedChapters\(bookUrl: book\.cleanBookUrl\),\s*\n\s*OfflineCenter\.shared\.isFullyCached\(bookUrl: book\.cleanBookUrl, chapters: cached\)/.test(launcher), '③ ⭐⭐⭐ 整本缓存好的书 ⇒ 直接用缓存目录开（不联网取目录）');
ok(H(launcher, 'await self.openFromCache(cached, book: book, source: source, origin: origin, library: library)'), '③ ⭐⭐ 缓存目录开书走 openFromCache');
ok(H(launcher, 'func openFromCache(_ raw: [Chapter], book: Book, source: BookSource,') && H(launcher, 'let layoutChapters = ChapterLayoutStore.apply(saved: savedLayout, to: raw)') && H(launcher, 'self.ready = Ready(id: book.id, book: book, chapters: layoutChapters,'), '③ ⭐⭐⭐ openFromCache：同样套整理/合并章/续读章/形态分流 ⇒ ready');
ok(/catch \{[\s\S]{0,600}?if let cached = OfflineCenter\.shared\.cachedChapters\(bookUrl: book\.cleanBookUrl\) \{/.test(launcher), '③ ⭐⭐⭐ 取目录失败（没网/超时）⇒ 有目录缓存就用它开书');
ok(H(launcher, 'Toast.show("没网：已用缓存的目录打开《\\(book.name)》")'), '③ ⭐⭐ 兜底开书给个提示（没网用缓存目录）');
const iFallback = launcher.indexOf('没网：已用缓存的目录打开');
const iFail = launcher.indexOf('self.fail(book, "打开失败：');
ok(iFallback > 0 && iFail > iFallback, '③ ⭐⭐ 兜底在 fail 之前（有缓存就绝不退回详情页）');
ok(H(launcher, 'self.fail(book, "打开失败：\\(error.localizedDescription)")'), '③ ⭐ 真没缓存才退回详情页（原行为保留）');
ok(H(launcher, 'let contentType = OfflineCenter.shared.cachedBookType(bookUrl: book.cleanBookUrl)') && H(launcher, 'let isComic = model.mediaKind(sourceType: source.bookSourceType) == .comic') && H(launcher, 'let isVideo = ChaiyueReaderAdapter.isVideo(book, sourceType: source.bookSourceType, contentType: contentType)'), '③ ⭐⭐ 离线开书也分流漫画/视频（用缓存里的 bookType）');

console.log('\n── ④ 详情页 loadToc 失败也用缓存目录兜底 ──');
ok(/catch \{[\s\S]{0,500}?if let cached = OfflineCenter\.shared\.cachedChapters\(bookUrl: book\.cleanBookUrl\) \{/.test(detail), '④ ⭐⭐⭐ 详情页取目录失败 ⇒ 用缓存目录（不显示「目录加载失败」）');
ok(H(detail, 'errs.append("没网：用的是已缓存的目录（\\(plainCount) 章）")'), '④ ⭐⭐ 详情页提示「没网：用的是已缓存的目录」');
ok(H(detail, 'errs.append("目录加载失败：\\(error.localizedDescription)")'), '④ ⭐ 真没缓存才报「目录加载失败」（换源提示仍给真失效的源）');
const iDetailFallback = detail.indexOf('OfflineCenter.shared.cachedChapters(bookUrl: book.cleanBookUrl)');
const iDetailErr = detail.indexOf('errs.append("目录加载失败：');
ok(iDetailFallback > 0 && iDetailErr > 0, '④ 详情页两种分支都在');

console.log('\n── ⑤ 变异（源码被改坏 ⇒ 上面断言要红）──');
const m1 = launcher.replace(/if let cached = OfflineCenter\.shared\.cachedChapters\(bookUrl: book\.cleanBookUrl\),/, 'if false,');
ok(!/cachedChapters\(bookUrl: book\.cleanBookUrl\),\s*\n\s*OfflineCenter\.shared\.isFullyCached/.test(m1), '⑤ 变异：整本缓存快路摘掉 ⇒ 上面那条会红');
const m2 = launcher.split('if let cached = OfflineCenter.shared.cachedChapters(bookUrl: book.cleanBookUrl) {').join('if false {');
ok(!/catch \{[\s\S]{0,600}?if let cached = OfflineCenter\.shared\.cachedChapters\(bookUrl: book\.cleanBookUrl\) \{/.test(m2), '⑤ 变异：取目录失败兜底摘掉 ⇒ 上面那条会红');
const m3 = center.replace('chapterStore.loadChapters(bookUrl: bookUrl)', '');
ok(!H(m3, 'chapterStore.loadChapters(bookUrl: bookUrl)'), '⑤ 变异：不读盘上目录缓存 ⇒ 上面那条会红');
const m4 = adapter.split('chapter.isVolume = c.isVolume').join('');
ok(!H(m4, 'chapter.isVolume = c.isVolume'), '⑤ 变异：qiChapters 丢掉卷标记 ⇒ 上面那条会红');
const m5 = detail.split('if let cached = OfflineCenter.shared.cachedChapters(bookUrl: book.cleanBookUrl) {').join('if false {');
ok(!/catch \{[\s\S]{0,500}?if let cached = OfflineCenter\.shared\.cachedChapters\(bookUrl: book\.cleanBookUrl\) \{/.test(m5), '⑤ 变异：详情页兜底摘掉 ⇒ 上面那条会红');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
