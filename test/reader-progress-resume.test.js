#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：书架的阅读进度要续得上**（2026-12-12 用户：「书架的书不会保存阅读进度」）⭐⭐⭐⭐⭐
 *
 * 用户原话：「我要的是**上次退出来是哪里，下次进去就在哪里**」。
 *
 * 真凶（三个叠在一起）：
 *  ① **覆盖柴阅书架仓时把【章内位置】抹成 0** ⭐⭐⭐⭐⭐
 *     · 柴阅的阅读器就是从 `book.durChapterIndex` + `book.durChapterPos` 恢复位置的
 *       （`ReaderSession.init` / `MediaSession.init` 都读这两个）
 *     · 而宿主覆盖书架条目用的是**新建**的 book 对象 ⇒ `durChapterPos` = 0
 *       ⇒ **章对了、位置没了** ⇒ 漫画每次回到那一话第 1 张图、文字每次回到章首
 *     · 柴阅自己的 `BookshelfRepository.add` 本来有保护（新条目 index/pos 都是 0 才继承旧的）
 *       ⇒ 但我们把 `durChapterIndex` 设成了非 0 ⇒ 保护条件不成立 ⇒ 位置被清零 ⭐⭐⭐
 *  ② **宿主自己的 `saveProgress` 用 `max()`** ⇒ 只增不减
 *     ⇒ 用户**重读前面的章节** ⇒ 指针还停在最远那章 ⇒ 「不在我退出的地方」⭐⭐⭐
 *  ③ **章内位置根本没进我们自己的书库** ⇒ App 侧的数据不完整（书架卡也只知道章号）
 *
 * 跑法：node test/reader-progress-resume.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const HOST = 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift';
const STORE = 'QiReaderLite/Core/Store.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const host = strip(read(HOST)), store = strip(read(STORE));

// ── ① 覆盖柴阅书架仓时，章内位置不许被抹掉 ────────────────────────
console.log('── ① 覆盖书架仓不许抹掉章内位置 ──');
{
  const iCover = host.indexOf('library.shelf.add(chaiyueBook)');
  ok(iCover > 0, '① 能定位到覆盖书架仓那一行');
  const before = host.slice(Math.max(0, iCover - 1200), iCover);
  ok(/stored\.durChapterIndex == startIndex/.test(before),
     '① ⭐⭐⭐⭐⭐ 只有**同一章**才沿用旧的章内位置（换了章 ⇒ 位置本就没意义）');
  ok(/chaiyueBook\.durChapterPos = restoredPos/.test(before)
     || /chaiyueBook\.durChapterPos = stored\.durChapterPos/.test(before),
     '① ⭐⭐⭐⭐⭐ 章内位置（漫画=图片序号 / 文字=章内偏移）要带过来');
  // 柴阅自己的恢复口径（别把量纲搞错）
  const media = read('LegadoEngine/Sources/ChaiyueReaderServices/MediaSession.swift');
  const reader = read('LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift');
  ok(/position = max\(0, book\.durChapterPos\)/.test(media),
     '① 柴阅的漫画阅读器确实从 durChapterPos 恢复（图序号）');
  ok(/offset: max\(0, book\.durChapterPos\)/.test(reader),
     '① 柴阅的文字阅读器确实从 durChapterPos 恢复（章内偏移）');

  const mutated = host.replace('if restoredPos > 0 { chaiyueBook.durChapterPos = restoredPos }', '// 被抹掉');
  ok(!/chaiyueBook\.durChapterPos = restoredPos/.test(mutated), '① 变异：抹掉位置 ⇒ 上面那条会红');
}

// ── ② 进度不许只增不减（重读旧章要能回位）───────────────────────
console.log('── ② 进度不许只增不减 ──');
{
  const iFn = store.indexOf('func saveProgress(');
  ok(iFn > 0, '② 能定位到 saveProgress');
  const body = store.slice(iFn, iFn + 1400);
  ok(!/lastChapterIndex = max\(/.test(body),
     '② ⭐⭐⭐⭐⭐ 不许用 max()（只增不减 ⇒ 重读旧章就不在退出的地方）');
  ok(/if chapterIndex >= 0 \{ item\.lastChapterIndex = chapterIndex \}/.test(body),
     '② ⭐⭐⭐ 存真实章号（0=第1章也是真实位置；唯一调用方退出回写恒 ≥0，退回第1章也要存）');

  const mutated = store.replace('if chapterIndex >= 0 { item.lastChapterIndex = chapterIndex }',
                                'item.lastChapterIndex = max(item.lastChapterIndex, chapterIndex)');
  ok(/lastChapterIndex = max\(/.test(mutated), '② 变异：退回 max() ⇒ 上面那条会红');
}

// ── ③ 章内位置要进我们自己的书库 ────────────────────────────────
console.log('── ③ 章内位置要进我们自己的书库 ──');
{
  ok(/chapterPos: Int = 0, chapterURL: String = ""/.test(store),
     '③ ⭐⭐⭐ saveProgress 能带章内位置（漫画=图片序号 / 文字=章内偏移）');
  ok(/item\.readChapters\[chapterURL\] = chapterPos/.test(store),
     '③ ⭐⭐⭐ 章内位置写进 readChapters（chapter.url -> 位置；不改数据格式 ⇒ 老书库照样能解）');
  ok(!/if chapterPos > 0/.test(store),
     '③ ⭐⭐⭐ 位置 0（章首）也要写（2026-12-13「保存的位置不对」：不写 ⇒ 旧偏移留在表里 ⇒ 重进跳到旧页）');
  ok(/chapterPos: pos, chapterURL: url/.test(host),
     '③ ⭐⭐⭐ 退出回写时把章内位置一起搬回轻阅书库');
}

// ── ③之二 ⭐⭐⭐⭐⭐ **文字侧：位置要用【会话里的实时偏移】**（2026-12-13 真机）⭐⭐⭐⭐⭐
console.log('\n── ③之二 文字侧：位置来源要对 ──');
{
  ok(/case \.text: pos = session\?\.position\.offset/.test(host),
     '③之二 ⭐⭐⭐⭐⭐ 文字写回用**会话里的实时偏移**（柴阅那份可能在 App 被杀时没写回 ⇒ 章号对不上 ⇒ 位置被丢）');
  ok(/case \.comic: pos = stored\?\.durChapterPos/.test(host),
     '③之二 ⭐⭐⭐ 漫画写回用柴阅的图序号（它自己实时写 ⇒ 用户实测已能续上）');
  ok(host.includes('let mine = libraryItems.first')
     && host.includes('.readChapters[startURL]'),
     '③之二 ⭐⭐⭐⭐⭐ 恢复时**优先用我们自己书库**存的那份位置（章号与位置一起写 ⇒ 一定对得上）');
  const iRestore = host.indexOf('var restoredPos = 0');
  const restoreBlock = iRestore > 0 ? host.slice(iRestore, iRestore + 1200) : '';
  ok(restoreBlock.includes('if !haveOwnPos, restoredPos <= 0,')
     && restoreBlock.includes('stored.durChapterIndex == startIndex')
     && restoreBlock.includes('stored.durChapterPos'),
     '③之二 我们【没记录】才退回柴阅那份（且章号要一致；显式 0 不许被旧值盖回去）');
  const mNoOurs = host.replace(/let mine = libraryItems[\s\S]{0,160}?readChapters\[startURL\]/, 'let mine: Int? = nil');
  ok(!/let mine = libraryItems/.test(mNoOurs), '③之二 变异：不读自己书库的位置 ⇒ 上面那条会红');
}

// ── ④ 柴阅的书架仓也别被我们自己写坏 ────────────────────────────
console.log('── ④ 柴阅书架仓的进度优先 ──');
{
  ok(/mirrored\.durChapterPos = stored\.durChapterPos/.test(host),
     '④ 镜像时保留柴阅书架仓里的章内位置（它可能是上次没写回 App 的新位置）');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
