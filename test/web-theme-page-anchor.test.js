#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：网页主题「退出记住第几章第几页，重进直接翻到那一页」**（build 1061 · 2026-12-29）⭐⭐⭐⭐⭐
 *
 * 用户原话：「1060 的版本也是一样，参照物可以改成左下角的页码啊，退出的时候记住在第几章第几页不就行了」
 *
 * 为什么以前「字符偏移」不行：
 *   网页主题存的是字符偏移；重进 goTo(offset) → pageOf(offset) 反推页码
 *   ⇒ 只要量出来的偏移落在上一页（段落跨页 / 行距 / 字体未到）⇒ 就差一页（1057 / 1060 都没根治）
 *   ⇒ 用户要的参照物是**左下角那个页码**（页脚 `page / pages` 的 page）
 *
 * 修法（整条链）：
 *   ① JS report：把左下角页码（与页脚 context() 同一个口径）随 position 报给原生
 *   ② 原生 handle("position") 读 page ⇒ noteWeb(chapter:range:page:) ⇒ ReadingPosition.page
 *   ③ 落盘：Book.durChapterPage（柴阅书架仓）+ LibraryItem.readPages（轻阅书库，chapter.url -> 页号）
 *   ④ 恢复：宿主读 readPages（没有就退回书架仓 durChapterPage）⇒ chaiyueBook.durChapterPage
 *   ⑤ 重进：pushWindow 的 focus 带 page ⇒ JS apply / pendingFocus → rebuild → goTo(…, page) 直接翻到这一页
 *   ⑥ 字体 / 图片到位重排：spot.page 钉住 ⇒ anchor() 带回 goTo ⇒ 还是这一页（用户自己翻页后 remember 释放）
 *
 * 跑法：node test/web-theme-page-anchor.test.js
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

const runtime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
const engine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
const model = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
const chapterText = read('LegadoEngine/Sources/ChaiyueReaderServices/ChapterText.swift');
const session = read('LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift');
const bookModel = read('LegadoEngine/Sources/ChaiyueModels/Book.swift');
const shelf = read('LegadoEngine/Sources/ChaiyueReaderServices/BookshelfRepository.swift');
const record = read('LegadoEngine/Sources/ChaiyueReaderServices/ReadingRecordStore.swift');
const host = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift');
const qiBook = read('QiReaderLite/Core/Book.swift');
const store = read('QiReaderLite/Core/Store.swift');

console.log('\n── ① JS：report 把左下角页码报给原生 ──');
{
  ok(/const pg = paged\(\) \? clamp\(pageNow\(\) - cur\.start \+ 1, 1, Math\.max\(1, cur\.count\)\) : 0;/.test(runtime),
     '① ⭐⭐⭐ report 算左下角页码：paged ⇒ clamp(pageNow() - cur.start + 1, 1, pages)，滚动模式 0');
  ok(/pageNo = clamp\(g - ch\.start \+ 1, 1, pages\);/.test(runtime),
     '① ⭐⭐ 与页脚 context() 的 page 同一个口径（clamp(g - ch.start + 1, 1, pages)）');
  ok(/post\('position', \{ chapter: cur\.index, start: start, end: Math\.max\(start \+ 1, r\[1\]\), page: pg, pages: cur\.count \}\);/.test(runtime),
     '① ⭐⭐⭐ position 上报带 page / pages（原生才知道第几页）');
  ok(/post\('position', \{ chapter: cur\.index, start: o, end: o \+ 1, page: 1, pages: 1 \}\);/.test(runtime),
     '① ⭐ 占位章也报 page=1 / pages=1（不乱报页码）');
  const m1 = runtime.replace('page: pg, pages: cur.count', 'x: 0');
  ok(!/page: pg, pages: cur\.count/.test(m1), '① 变异：上报不带 page ⇒ 上面那条会红');
  const m2 = runtime.replace('const pg = paged() ? clamp(pageNow() - cur.start + 1, 1, Math.max(1, cur.count)) : 0;', 'const pg = 0;');
  ok(!/const pg = paged\(\) \? clamp/.test(m2), '① 变异：pg 恒 0 ⇒ 上面那条会红');
}

console.log('\n── ② JS：goTo 认页码（不再靠偏移反推）──');
{
  ok(/function goTo\(ch, offset, localHint, tries, page\) \{/.test(runtime), '② ⭐⭐⭐ goTo 收 page（1 起，章内页码）');
  ok(/if \(page > 0 && !ch\.meta\.placeholder\) local = clamp\(page - 1, 0, Math\.max\(0, ch\.count - 1\)\);/.test(runtime),
     '② ⭐⭐⭐ 有页码 ⇒ local = page - 1 直接翻到这一页（不再 pageOf(offset) 反推 ⇒ 不差一页）');
  ok(/if \(page > 0 && spot && !ch\.meta\.placeholder\) spot\.page = local \+ 1;/.test(runtime),
     '② ⭐⭐⭐ 页码钉进 spot（1 起 ⇒ 与 goTo 同口径）⇒ 字体 / 图片到位重排后 anchor() 还带着 page 回来');
  ok(/function laterGo\(token, ch, offset, localHint, tries, waits, page\) \{/.test(runtime)
     && /laterGo\(token, ch, offset, localHint, tries, waits \+ 1, page\);/.test(runtime)
     && /goTo\(ch, offset, localHint, tries \+ 1, page\);/.test(runtime),
     '② ⭐⭐ 字体没排好晚一帧重试时 page 不丢');
  const m1 = runtime.replace('if (page > 0 && !ch.meta.placeholder) local = clamp(page - 1, 0, Math.max(0, ch.count - 1));', '');
  ok(!/local = clamp\(page - 1/.test(m1), '② 变异：goTo 不看 page ⇒ 上面那条会红');
  const m2 = runtime.replace('if (page > 0 && spot && !ch.meta.placeholder) spot.page = local + 1;', '');
  ok(!/spot\.page = local/.test(m2), '② 变异：不把页码钉进 spot ⇒ 上面那条会红（重排后又会差一页）');
}

console.log('\n── ③ JS：page 从 focus 一路传下来；用户自己翻页后释放 ──');
{
  ok(/if \(focus\.force\) pendingFocus = \{ chapter: focus\.chapter, offset: focus\.offset, page: focus\.page \|\| 0 \};/.test(runtime),
     '③ ⭐⭐⭐ apply：focus.page 带进 pendingFocus（宿主 focus 的页码）');
  ok(/let a = focus\.force \? pendingFocus : \(anchor\(\) \|\| \{ chapter: focus\.chapter, offset: focus\.offset, page: focus\.page \|\| 0 \}\);/.test(runtime),
     '③ ⭐⭐ 非 force 兜底也带 page');
  ok(/if \(ch\) goTo\(ch, a && a\.chapter === ch\.index \? a\.offset : 0, a && a\.chapter === ch\.index \? a\.local : null, 0, a && a\.chapter === ch\.index \? a\.page : 0\);/.test(runtime),
     '③ ⭐⭐⭐ rebuild(anchor()) 把 spot.page 传给 goTo（重排仍回这一页）');
  ok(/spot = \{ chapter: cur\.index, offset: r\[0\], local: clamp\(pageNow\(\) - cur\.start, 0, Math\.max\(0, cur\.count - 1\)\) \};/.test(runtime),
     '③ ⭐⭐ remember() 重量出来的 spot 不带 page（用户自己翻页 / 滚动后释放页码锚）');
  const m1 = runtime.replace('a && a.chapter === ch.index ? a.page : 0', '0');
  ok(!/a && a\.chapter === ch\.index \? a\.page : 0/.test(m1), '③ 变异：rebuild 不传 page ⇒ 上面那条会红');
  const m2 = runtime.replace('page: focus.page || 0 };', 'x: 0 };');
  ok(!/page: focus\.page \|\| 0 \};/.test(m2), '③ 变异：apply 丢掉 focus.page ⇒ 上面那条会红');
}

console.log('\n── ④ 原生：position 读 page ⇒ noteWeb ⇒ 退出落盘带页码 ──');
{
  ok(/let page = Self\.int\(body\["page"\]\)/.test(engine), '④ ⭐⭐⭐ WebReaderEngine 读 position 的 page');
  ok(/model\.noteWeb\(chapter: chapter, range: start\.\.<max\(start \+ 1, end\), page: \(page \?\? 0\) > 0 \? page : nil\)/.test(engine),
     '④ ⭐⭐⭐ page 传给 noteWeb（0 / 缺当不知道）');
  ok(/@ObservationIgnored private\(set\) var webPage: \(chapter: Int, page: Int\)\?/.test(model),
     '④ ⭐⭐⭐ ReaderModel 记 webPage（章 + 页码）');
  ok(/webPage = \(page \?\? 0\) > 0 \? \(chapter, page \?\? 0\) : nil/.test(model), '④ ⭐⭐ noteWeb 记页码');
  ok(/session\.updatePosition\(ReadingPosition\(chapterIndex: chapter, offset: offset, page: webPage\?\.page\)\)/.test(model),
     '④ ⭐⭐⭐ noteWeb 把页码写进会话位置');
  ok(/let page = webAnchorPage/.test(model),
     '④ ⭐⭐ commitVisiblePosition 的网页分支带上页码（webAnchorPage）');
  ok(/session\.updatePosition\(ReadingPosition\(chapterIndex: webRange\.chapter, offset: offset, page: page\)\)/.test(model),
     '④ ⭐⭐⭐ 退出前最后一份进度带页码');
  ok(/let page: Int\? = webAnchorPage/.test(model)
     && /session\.updatePosition\(ReadingPosition\(chapterIndex: pointer\.chapter, offset: offset, page: page\)\)/.test(model),
     '④ ⭐⭐ savePosition 网页分支也带页码');
  ok(/private var webAnchorPage: Int\? \{/.test(model)
     && /if let webPage, webPage\.chapter == pointer\.chapter \{ return webPage\.page \}/.test(model)
     && /if session\.position\.chapterIndex == pointer\.chapter \{ return session\.position\.page \}/.test(model),
     '④ ⭐⭐⭐ webAnchorPage：JS 回报的页码优先，还没回报时用会话里恢复的 position.page');
  ok(/if !positionSealed \{ session\.updatePosition\(ReadingPosition\(chapterIndex: pointer\.chapter, offset: kept, page: webAnchorPage\)\) \}/.test(model),
     '④ ⭐⭐⭐⭐ resolvePending 的 updatePosition 也带 page（不带 ⇒ 恢复的页码被清成 nil ⇒ 重进又差一页）');
  ok(/if !newTheme\.web, session\.position\.page != nil \{/.test(model),
     '④ ⭐⭐ 换到普通主题 ⇒ 页码锚作废（普通主题只认 offset）');
  ok((model.match(/webPage = nil/g) || []).length >= 2, '④ ⭐ 目录跳转 / 跨章移动清掉旧页码');
  const m1 = engine.replace(', page: (page ?? 0) > 0 ? page : nil', '');
  ok(!/page: \(page \?\? 0\) > 0 \? page : nil/.test(m1), '④ 变异：position 不传 page ⇒ 上面那条会红');
  const m2 = model.replace('webPage = (page ?? 0) > 0 ? (chapter, page ?? 0) : nil', '');
  ok(!/webPage = \(page \?\? 0\) > 0 \?/.test(m2), '④ 变异：noteWeb 不记页码 ⇒ 上面那条会红');
  const m3 = model.replace('page: webPage?.page))', '))');
  ok(!/page: webPage\?\.page\)\)/.test(m3), '④ 变异：noteWeb 写会话不带 page ⇒ 上面那条会红');
  const m4 = model.replace(', page: webAnchorPage)) }', ')) }');
  ok(!/offset: kept, page: webAnchorPage\)\) \}/.test(m4), '④ 变异：resolvePending 不带 page ⇒ 上面那条会红（build 1062 真机「还是一样」的根因）');
}

console.log('\n── ⑤ 持久化：ReadingPosition.page → Book.durChapterPage / LibraryItem.readPages ──');
{
  ok(/public var page: Int\?/.test(chapterText) && /public init\(chapterIndex: Int, offset: Int = 0, page: Int\? = nil\)/.test(chapterText),
     '⑤ ⭐⭐⭐ ReadingPosition 增 page（可选 ⇒ 旧记录 / 普通主题 nil）');
  ok(/page: book\.durChapterPage > 0 \? book\.durChapterPage : nil/.test(session), '⑤ ⭐⭐⭐ 会话开局从书架记录恢复页码');
  ok(/page: newPosition\.page\)/.test(session), '⑤ ⭐⭐ updatePosition 带着 page 走');
  ok(/book\.durChapterPage = position\.page \?\? 0/.test(session), '⑤ ⭐⭐⭐ 存进度时写 durChapterPage');
  ok((session.match(/book\.durChapterPage = position\.page \?\? 0/g) || []).length >= 3, '⑤ ⭐⭐ saveProgress / addToShelf / remember 三处都写 durChapterPage');
  ok(/chapterPage: position\.page \?\? 0/.test(session), '⑤ ⭐⭐⭐ shelf.saveProgress 也带页码');

  ok(/public var durChapterPage: Int = 0/.test(bookModel), '⑤ ⭐⭐⭐ Book 增 durChapterPage 字段');
  ok(/"durChapterPage"/.test(bookModel) && /durChapterPage = c\.int\("durChapterPage"\) \?\? 0/.test(bookModel)
     && /if durChapterPage > 0 \{ try c\.encode\(durChapterPage, "durChapterPage"\) \}/.test(bookModel),
     '⑤ ⭐⭐⭐ Book Codable：decode / encode（>0 才写，旧 JSON 兼容）');
  ok(/chapterLength: Int\? = nil, chapterPage: Int = 0\)/.test(shelf) && /books\[index\]\.durChapterPage = chapterPage/.test(shelf),
     '⑤ ⭐⭐⭐ BookshelfRepository.saveProgress 收 chapterPage');
  ok(/book\.durChapterPage = saved\.durChapterPage/.test(record), '⑤ ⭐⭐ 阅读记录（不在书架）也恢复页码');

  ok(/var readPages: \[String: Int\]\? = nil/.test(qiBook), '⑤ ⭐⭐⭐ LibraryItem.readPages（可选 ⇒ 旧 library.json 解码不炸）');
  ok(/chapterPos: Int = 0, chapterURL: String = "", chapterPage: Int = 0\)/.test(store), '⑤ ⭐⭐⭐ LibraryStore.saveProgress 收 chapterPage');
  ok(/if chapterPage > 0 \{/.test(store) && /pages\[chapterURL\] = chapterPage/.test(store) && /item\.readPages = pages/.test(store),
     '⑤ ⭐⭐⭐ chapterPage > 0 写进 readPages（0 = 清掉旧页号）');
  ok(/item\.readPages\?\[chapterURL\] = nil/.test(store), '⑤ ⭐⭐ 普通主题 / 不知道页码 ⇒ 清掉旧页号（别拿上一轮的页去锚）');

  ok(/libraryItems\.first\(where: \{ \$0\.book\.id == book\.id \}\)\?\.readPages\?\[pageURL\]/.test(host),
     '⑤ ⭐⭐⭐ 宿主恢复：优先读我们自己书库的 readPages');
  ok(/stored\.durChapterPage > 0/.test(host) && /chaiyueBook\.durChapterPage = restoredPage/.test(host),
     '⑤ ⭐⭐⭐ 没有自己的记录就退回柴阅书架仓的 durChapterPage');
  ok(/page = session\?\.position\.page \?\? 0/.test(host) && /chapterPage: page\)/.test(host),
     '⑤ ⭐⭐⭐ 退出回写：把会话页码写进轻阅书库');

  const m1 = store.replace('pages[chapterURL] = chapterPage', '');
  ok(!/pages\[chapterURL\] = chapterPage/.test(m1), '⑤ 变异：不写 readPages ⇒ 上面那条会红');
  const m2 = host.replace('chaiyueBook.durChapterPage = restoredPage', '');
  ok(!/chaiyueBook\.durChapterPage = restoredPage/.test(m2), '⑤ 变异：恢复不设 durChapterPage ⇒ 上面那条会红');
  const m3 = session.replace('book.durChapterPage = position.page ?? 0', 'book.durChapterPage = 0');
  ok((m3.match(/book\.durChapterPage = position\.page \?\? 0/g) || []).length < 3, '⑤ 变异：存进度不写 durChapterPage ⇒ 上面那条会红');
}

console.log('\n── ⑥ 重进：pushWindow 的 focus 带 page ──');
{
  ok(/"page": session\.position\.page \?\? 0/.test(engine), '⑥ ⭐⭐⭐ focus 带 page（重进直接翻到这一页）');
  ok(/let focus: \[String: Any\] = \["chapter": current, "offset": min\(session\.position\.offset, Int\(Int32\.max\)\), "page": session\.position\.page \?\? 0, "force": forceFocus\]/.test(engine),
     '⑥ ⭐⭐⭐ focus 构造：chapter + offset + page + force');
  const m1 = engine.replace('"page": session.position.page ?? 0, ', '');
  ok(!/"page": session\.position\.page \?\? 0/.test(m1), '⑥ 变异：focus 不带 page ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
