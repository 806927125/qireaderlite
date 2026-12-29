#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：进度要存得准 + 书架点书直接进正文**（2026-12-13 用户两条反馈）⭐⭐⭐⭐⭐
 *
 * ① 「保存的位置不对」：
 *    · `saveProgress` 以前 `chapterPos > 0` 才写 / `chapterIndex > 0` 才写
 *      ⇒ **退回章首 / 退回第 1 章退出**时旧进度不清 ⇒ 重进跳到旧位置 ⭐⭐⭐
 *    · 恢复侧 `restoredPos <= 0` 就退回柴阅那份 ⇒ 我们**显式存的 0**（上次就在章首）
 *      被柴阅的旧偏移盖回去 ⇒ 又跳回旧页 ⭐⭐⭐
 *    ⇒ 唯一调用方是退出回写 `writeBackProgress`（值恒 ≥ 0）⇒ 0 也是真实位置，必须写；
 *      恢复侧只有【没记录】才许退回柴阅那份 ⭐⭐⭐
 * ② 「书架的书本点击应该直接进书本正文」（2026-12-13）→ 升级（2026-12-16 用户：
 *    「书架上的书进出都会经过详情页，之前让你改还是经过详情页」）：
 *    ⇒ autoOpen 跳板废弃（详情页垫在透明阅读器底下，进出都露脸）
 *    ⇒ 改为 ShelfReaderLauncher：书架**原地**开阅读器（fullScreenCover 透明底盖在书架上）
 *    ⇒ 三个入口（驾驶舱/最近阅读/我的藏书）+ 私密书架都走 launcher.open，一个页面都不 push
 *    ⇒ 失败才退回详情页（错误要看得见、能诊断）⭐⭐⭐
 *
 * 跑法：node test/reader-shelf-direct-and-exact-resume.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const store = strip(read('QiReaderLite/Core/Store.swift'));
const host = strip(read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift'));
const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
const detail = strip(read('QiReaderLite/Features/BookDetail/BookDetailView.swift'));

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

// ── ① 保存：0 也是真实位置 ────────────────────────────────────────
console.log('── ① 保存的位置要准（0 也要写）──');
{
  const iFn = store.indexOf('func saveProgress(');
  const body = store.slice(iFn, iFn + 1600);
  ok(/if chapterIndex >= 0 \{ item\.lastChapterIndex = chapterIndex \}/.test(body),
     '① ⭐⭐⭐ 章号 ≥ 0 就写（退回第 1 章退出也要存）');
  ok(/if !chapterURL\.isEmpty \{\s*item\.readChapters\[chapterURL\] = chapterPos/.test(body),
     '① ⭐⭐⭐⭐⭐ 有章 URL 就写位置（**不带 chapterPos > 0 的条件** ⇒ 章首 0 也覆盖旧值；build 1061 起后面还跟 readPages）');
  // 唯一调用方核实：值来自会话实时位置，恒 ≥ 0（不存在「0=没读到」的调用方）
  ok(/guard whole >= 0 else \{ return whole \}/.test(host),
     '① 退出回写先夹紧 whole ≥ 0 ⇒ saveProgress 收到的章号必为真实位置');

  const mutated = body.replace('if !chapterURL.isEmpty {', 'if chapterPos > 0, !chapterURL.isEmpty {');
  ok(/if chapterPos > 0, !chapterURL\.isEmpty/.test(mutated),
     '① 变异：退回「>0 才写」⇒ 上面那条会红');
}

// ── ② 恢复：显式 0 不许被柴阅旧值盖回去 ──────────────────────────
console.log('\n── ② 恢复：显式 0 也是有效记录 ──');
{
  const i = host.indexOf('var restoredPos = 0');
  const block = host.slice(i, i + 1200);
  ok(/var haveOwnPos = false/.test(block), '② 有 haveOwnPos 记账位（区分「存了 0」和「没记录」）');
  ok(/let mine = libraryItems\.first\(where: \{ \$0\.book\.id == book\.id \}\)\?\.readChapters\[startURL\]/.test(block),
     '② ⭐⭐⭐⭐⭐ 用 if-let 取自己书库的记录（取到 0 也算有记录）');
  ok(/restoredPos = mine\s*haveOwnPos = true/.test(block),
     '② 取到记录 ⇒ 记下 haveOwnPos');
  ok(/if !haveOwnPos, restoredPos <= 0,/.test(block),
     '② ⭐⭐⭐⭐⭐ 只有【没记录】才退回柴阅那份（显式 0 不许被旧偏移盖回去）');

  const mutated = block.replace('if !haveOwnPos, restoredPos <= 0,', 'if restoredPos <= 0,');
  ok(!/if !haveOwnPos/.test(mutated), '② 变异：去掉 haveOwnPos 条件 ⇒ 上面那条会红');
}

// ── ③ 书架三个入口都【原地开书】（2026-12-16 用户：「进出都会经过详情页，之前让你改还是经过详情页」）──
//   ⚠️ 上一版 autoOpen 跳板已废弃：详情页 push 出来垫在透明阅读器底下 ⇒ 进出都露详情页。
//   本版 = ShelfReaderLauncher：点书 ⇒ 书架上小 HUD 取目录 ⇒ fullScreenCover 直接开阅读器
//   ⇒ 透明底下面是书架本身 ⇒ 合书飞回书架卡片 ⇒ 一个页面都不 push ⭐⭐⭐
console.log('\n── ③ 书架点书原地开正文（不经过详情页）──');
{
  const launcher = strip(read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift'));
  ok(launcher.length > 0, '③ ⭐⭐⭐ ShelfReaderLauncher 存在');
  const entries = (shelf.match(/launcher\.open\(item\.book, key: "(cabin|rail|lib)-" \+ item\.id/g) || []).length;
  // ⭐ build 1047（深链/Spotlight/Hanoff 开书）：多了一个 openPendingBook 里的 launcher.open ⇒ 至少 3 个
  ok(entries >= 3, '③ ⭐⭐⭐⭐⭐ 三个入口（驾驶舱/最近阅读/我的藏书）都走 launcher.open', '实际 ' + entries);
  ok(!/BookDetailView\(book: item\.book/.test(shelf),
     '③ ⭐⭐⭐⭐⭐ 书架不再 push 详情页当跳板（autoOpen 那套已删）');
  ok(!/autoOpen/.test(shelf) && !/autoOpen/.test(detail),
     '③ ⭐⭐⭐ autoOpen 跳板整套删除（书架和详情页都不留残骸）');
  // 失败回退：详情页只服务「错误要看得见」的回退 + 搜索/发现入口
  ok(/navigationDestination\(item: Binding\(\s*get: \{ launcher\.fallbackBook \}/.test(launcher),
     '③ ⭐⭐⭐ 开书失败 ⇒ 退回详情页（错误看得见、能诊断）');
  const explore = strip(read('QiReaderLite/Features/Explore/ExploreView.swift'));
  ok(/BookDetailView\(book: b\)/.test(explore), '③ 发现页入口保持原样（先进详情页）');

  // ⭐ build 1047 起有 2 处 lib-（我的藏书 + 深链开书）⇒ 两处一起改掉
  const mutated = shelf.split('launcher.open(item.book, key: "lib-" + item.id').join('fake.open(item.book, key: "lib-" + item.id');
  ok((mutated.match(/launcher\.open\(item\.book, key: "(cabin|rail|lib)-" \+ item\.id/g) || []).length === 2,
     '③ 变异：摘掉一个入口 ⇒ 上面那条会红');
}

// ── ④ 启动器：取目录 ⇒ 续读章 ⇒ 漫画分流 ⇒ 开书 ────────────────────
console.log('\n── ④ 启动器的关键接线 ──');
{
  const launcher = strip(read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift'));
  ok(/try await SourceService\.shared\.tocDetailed\(/.test(launcher)
     && /Self\.withTimeout\(seconds: 60\)/.test(launcher),
     '④ ⭐⭐⭐ 取目录带 60 秒 UI 级超时（HUD 不许一直转）');
  ok(/let last = library\.item\(for: book\.id\)\?\.lastChapterIndex \?\? 0\s*let start = \(last > 0 && last < plain\.count\) \? plain\[last\] : first/.test(launcher),
     '④ ⭐⭐⭐⭐⭐ 接着上次读的章（正章下标口径；没有记录从第一章开始）');
  // ⚠️ 2026-12-26 章节整理：plain 现在是**整理后的目录**（合并后章数更少）⇒ 追更徽章仍按原始目录章数清零
  ok(/ShelfUpdateCenter\.shared\.markSeen\(bookId: book\.id,\s*plainCount: res\.chapters\.filter \{ !\$0\.isVolume \}\.count\)/.test(launcher),
     '④ 目录到手 ⇒ 追更徽章清零（与详情页同一套；用原始目录章数，整理过的目录不会减出假新章）');
  ok(/model\.mediaKind\(sourceType: source\.bookSourceType\) == \.comic/.test(launcher),
     '④ ⭐⭐⭐ 漫画分流只用柴阅那一份真相（mediaKind）');
  ok(/ChaiyueComicScreen\(book: r\.book, chapters: r\.chapters,\s*start: r\.start, origin: r\.origin\)/.test(launcher)
     && /ChaiyueReaderScreen\(book: r\.book, chapters: r\.chapters,\s*start: r\.start, origin: r\.origin\)/.test(launcher),
     '④ ⭐⭐⭐⭐⭐ 开书动画起点 = 被点那张封面（origin 一路传进阅读器，动画不许砍）');
  ok(/\.presentationBackground\(\.clear\)/.test(launcher),
     '④ ⭐⭐⭐ 透明底 ⇒ 阅读器底下是书架本身（合书飞回书架卡片，不是详情页）');
  ok(/func cancel\(\) \{\s*work\?\.cancel\(\)/.test(launcher) && /Button\("取消"\) \{ launcher\.cancel\(\) \}/.test(launcher),
     '④ HUD 可取消（取目录中途反悔能留在书架）');
  ok(/final class CoverFrameBox \{\s*var frame: CGRect\?\s*\}/.test(launcher)
     && !/@Published[^\n]*frame/.test(launcher),
     '④ ⭐⭐⭐ 封面位置盒不是 @Published（滚动帧帧写也不触发重算 ⇒ 性能不吃回来）');

  const mutated = launcher.split('start: r.start, origin: r.origin)').join('start: r.start, origin: nil)');
  ok(!/ChaiyueReaderScreen\(book: r\.book, chapters: r\.chapters,\s*start: r\.start, origin: r\.origin\)/.test(mutated),
     '④ 变异：origin 丢掉（开书动画退化成淡入）⇒ 上面那条会红');
}

// ── ⑤ 私密书架同样原地开书 ────────────────────────────────────────
console.log('\n── ⑤ 私密书架共用同一套直开 ──');
{
  const priv = strip(read('QiReaderLite/Features/Bookshelf/PrivateShelfView.swift'));
  ok(/launcher\.open\(item\.book, key: "priv-" \+ item\.id/.test(priv)
     && /\.shelfDirectReader\(launcher\)/.test(priv),
     '⑤ ⭐⭐⭐ 私密书架点书也原地开（不经过详情页）');
  ok(!/BookDetailView\(book: item\.book/.test(priv), '⑤ 私密书架不 push 详情页');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);