#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批2 四功能**（2026-12-16 用户「都要」）⭐⭐⭐⭐⭐
 *   ① 划线批注  ② 繁简转换  ③ 书架批量管理  ④ 搜索历史
 *
 * 跑法：node test/annotate-convert-batch-history.test.js
 * ⭐⭐⭐ 每条关键断言配变异 ⭐⭐⭐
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

const store = strip(read('LegadoEngine/Sources/ChaiyueReader/AnnotationStore.swift'));
const selection = strip(read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift'));
const model = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift'));
const container = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift'));
const chrome = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift'));
const panel = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderAnnotationsPanel.swift'));
const session = strip(read('LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift'));
const host = strip(read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift'));
const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
const search = strip(read('QiReaderLite/Features/Search/SearchView.swift'));

console.log('\n── ① 划线批注 ──');
{
  ok(/struct ReaderAnnotation: Codable, Identifiable, Hashable/.test(store)
     && /var offset: Int/.test(store) && /var length: Int/.test(store) && /var note: String/.test(store),
     '① ⭐⭐⭐ 批注 = 章 + 稳定偏移 + 长度 + 原文 + 想法（稳定偏移与书签/朗读同一套 ⇒ 重排版不漂）');
  ok(/static let key = "reader\.annotations"/.test(store)
     && /JSONEncoder\(\)\.encode\(byBook\)/.test(store),
     '① ⭐⭐⭐ 按书分组持久化（reader.annotations，JSON）');
  ok(/case copy, bookmark, speak, lookUp, share, annotate/.test(selection)
     && /item\("划线", "highlighter", \.annotate\)/.test(selection),
     '① ⭐⭐⭐⭐⭐ 长按选字菜单有「划线」');
  ok(!/item\("划线", "highlighter", \.annotate\)/.test(selection.replace('item("划线", "highlighter", .annotate),', '')),
     '① 变异：摘掉划线菜单项 ⇒ 上面那条会红');
  ok(/var length: Int = 0/.test(selection)
     && /length: layout\.offsets\.stableOffset\(forLayout: NSMaxRange\(range\)\) - layout\.offsets\.stableOffset\(forLayout: range\.location\)/.test(selection),
     '① ⭐⭐⭐ 选区长度按稳定偏移差算（不是 UTF16 长度 ⇒ 附件/图片字符不吃偏移）');
  ok(/case \.annotate:/.test(selection)
     && /AnnotationStore\.shared\.add\(mark, for: model\.book\.bookUrl\)/.test(selection)
     && /model\.onSpokenChange\?\(\)/.test(selection),
     '① ⭐⭐⭐ 划线立刻入库 + 借朗读高亮通道刷新当前页');
  ok(/for mark in AnnotationStore\.shared\.marks\(for: book\.bookUrl, chapter: chapter\)/.test(model)
     && /private func lineRects\(range: NSRange, chapter: Int, page: Int\)/.test(model),
     '① ⭐⭐⭐⭐⭐ 批注矩形并进 spokenRects 同一条绘制通道（翻页/滚动两模式零改动就有线）');
  ok(!/AnnotationStore\.shared\.marks/.test(model.replace('for mark in AnnotationStore.shared.marks(for: book.bookUrl, chapter: chapter) {', 'for mark in [] {')),
     '① 变异：不画批注 ⇒ 上面那条会红（划了线看不见）');
  ok(/case toc, style, notes/.test(model) && /case \.notes:/.test(container)
     && /ReaderAnnotationsPanel\(model: model\)/.test(container)
     && /Label\("批注", icon: "highlighter"\)/.test(chrome),
     '① ⭐⭐⭐ 菜单「批注」⇒ 批注面板（ReaderPanel.notes）');
  ok(/model\.jump\(chapter: mark\.chapter, offset: mark\.offset\)/.test(panel),
     '① ⭐⭐⭐⭐⭐ 点批注直接跳到那一页（稳定偏移定位）');
  ok(!/model\.jump\(chapter: mark\.chapter, offset: mark\.offset\)/.test(panel.replace('model.jump(chapter: mark.chapter, offset: mark.offset)', 'model.jump(chapter: mark.chapter)')),
     '① 变异：只跳章不跳偏移 ⇒ 上面那条会红（长章里要自己翻半天）');
  ok(/AnnotationStore\.shared\.remove\(id: mark\.id, for: model\.book\.bookUrl\)/.test(panel)
     && /AnnotationStore\.shared\.updateNote\(id: mark\.id, note: noteText, for: model\.book\.bookUrl\)/.test(panel),
     '① ⭐⭐ 批注可删（长按/左滑）、可写想法');
}

console.log('\n── ② 繁简转换 ──');
{
  ok(/let conversion = ChineseConversion\(rawValue: UserDefaults\.standard\.integer\(forKey: "reader\.conversion"\)\) \?\? \.none/.test(host)
     && /ContentProcessor\(rules: replaceRules, conversion: conversion\)/.test(host),
     '② ⭐⭐⭐⭐⭐ 文字会话吃持久化的简繁选择（以前写死 .none ⇒ 设置存了也白存）');
  ok(!/ContentProcessor\(rules: replaceRules, conversion: conversion\)/.test(
       host.replace('ContentProcessor(rules: replaceRules, conversion: conversion)', 'ContentProcessor(rules: replaceRules, conversion: .none)')),
     '② 变异：退回写死 .none ⇒ 上面那条会红');
  ok(/public func updateConversion\(_ conversion: ChineseConversion\) \{\s*processor\.conversion = conversion\s*resetLoadedChapters\(\)\s*activate\(\)/.test(session),
     '② ⭐⭐⭐ 只切转换：复用现有 processor 的规则，从缓存重新处理（不重新下载）');
  ok(/let next: ChineseConversion = current == \.none \? \.toSimplified/.test(chrome)
     && /current == \.toSimplified \? \.toTraditional : \.none/.test(chrome)
     && /model\.session\.updateConversion\(next\)/.test(chrome),
     '② ⭐⭐⭐ 菜单「繁简」三态循环（不转换→繁转简→简转繁），切完当前章立刻变字');
  ok(!/model\.session\.updateConversion\(next\)/.test(chrome.replace('model.session.updateConversion(next)', '')),
     '② 变异：只改设置不重处理 ⇒ 上面那条会红（要重开书才生效）');
}

console.log('\n── ③ 书架批量管理 ──');
{
  ok(/if editing \{\s*if selectedIds\.contains\(item\.id\) \{ selectedIds\.remove\(item\.id\) \}/.test(shelf)
     && /launcher\.open\(item\.book, key: "lib-" \+ item\.id/.test(shelf),
     '③ ⭐⭐⭐⭐⭐ 编辑模式点卡 = 勾选；非编辑仍是原地开书（直开正文不许被砍）');
  ok(/private func editBar\(_ shown: \[LibraryItem\]\)/.test(shelf)
     && /selectedIds = Set\(shown\.map\(\\\.id\)\)/.test(shelf),
     '③ ⭐⭐⭐ 操作栏：全选/取消全选（按当前筛选结果全选，不是全库）');
  ok(/for id in selectedIds \{ library\.update\(id\) \{ \$0\.shelfGroup = g \} \}/.test(shelf)
     && /for id in selectedIds \{ library\.update\(id\) \{ \$0\.isPrivate = true \} \}/.test(shelf)
     && /for id in selectedIds \{ library\.update\(id\) \{ \$0\.finished = true \} \}/.test(shelf),
     '③ ⭐⭐⭐ 批量：移入分组 / 移入私密 / 标记读完');
  ok(/\.confirmationDialog\("移出 \\\(selectedIds\.count\) 本书/.test(shelf)
     && /for id in selectedIds \{ library\.remove\(id\) \}/.test(shelf),
     '③ ⭐⭐⭐⭐⭐ 批量删除必须过确认（不可逆操作）');
  ok(!/\.confirmationDialog/.test(shelf.replace(/\.confirmationDialog\("移出 \\\(selectedIds\.count\) 本书？（阅读进度会一并删除）",\s*isPresented: \$confirmingDelete, titleVisibility: \.visible\)/, '.disabled(false)')),
     '③ 变异：删书不确认 ⇒ 上面那条会红');
  ok(/\.disabled\(selectedIds\.isEmpty\)/.test(shelf)
     && /if !editing \{ selectedIds = \[\] \}/.test(shelf),
     '③ ⭐⭐ 没选书时操作禁用；退出编辑清空勾选');
}

console.log('\n── ④ 搜索历史 ──');
{
  ok(/private let historyKey = "search\.history"/.test(search)
     && /history = UserDefaults\.standard\.stringArray\(forKey: historyKey\) \?\? \[\]/.test(search),
     '④ ⭐⭐⭐ 历史持久化（search.history），进页加载');
  ok(/history\.removeAll \{ \$0 == kw \}\s*history\.insert\(kw, at: 0\)\s*history = Array\(history\.prefix\(12\)\)\s*UserDefaults\.standard\.set\(history, forKey: historyKey\)/.test(search),
     '④ ⭐⭐⭐⭐⭐ 去重置顶 + 封顶 12 条 + 立刻落盘');
  ok(!/history\.prefix\(12\)/.test(search.replace('Array(history.prefix(12))', 'history')),
     '④ 变异：不封顶 ⇒ 上面那条会红（历史无限长）');
  ok(!/history\.removeAll \{ \$0 == kw \}/.test(search.replace('history.removeAll { $0 == kw }', '')),
     '④ 变异：不去重 ⇒ 上面那条会红（同一个词刷屏）');
  ok(/private var historyPanel: some View/.test(search)
     && /keyword = h\s*Task \{ await run\(\) \}/.test(search)
     && /Label\("清空", systemImage: "trash"\)/.test(search),
     '④ ⭐⭐⭐ 历史胶囊：点击即搜、可清空');
  ok(/if !history\.isEmpty \{\s*historyPanel/.test(search),
     '④ ⭐⭐ 只在没搜过且有历史时显示（不挤占结果区）');
}

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail > 0 ? 1 : 0);