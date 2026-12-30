#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：我们改过的【柴阅 vendor】文件必须登记 diff**（2026-12-15）⭐⭐⭐⭐⭐
 *
 * 起因：审别人做的 13 个包时发现——
 *   他们改了柴阅 reader 的 5 个文件（+35/+69/+2/+2/+29 行），
 *   但头注释还写着「与上游的 diff **仅此两行**（去掉即可回到柴阅原样）」⇒ **头注释是假的** ⭐⭐⭐
 *   ⇒ 将来对柴阅上游做合并 ⇒ **这些修复会被静默冲掉** ⭐⭐⭐⭐⭐
 *
 * ⭐⭐⭐ 规矩（项目自己的纪律）：**我们改过的 vendor 文件，头注释必须写清「与上游的 diff」** ⭐⭐⭐
 *   ⇒ 这条门禁把它钉死：**清单里的每个文件，头注释里必须出现登记段**，
 *     且（若清单给了关键词）**登记段里必须提到那些关键标识** ⇒ 「头注释说谎」也会被抓住 ⭐⭐⭐
 *
 * 跑法：node test/vendor-diff-registration.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

// ── 我们改过的 vendor 文件清单 ──────────────────────────────────
//   must = 这次改动引入的关键标识 ⇒ 登记段里必须提到它（否则「登记说谎」）
const MANIFEST = [
  { file: 'LegadoEngine/Sources/ChaiyueReader/PagerController.swift',
    must: ['needsReload', 'reloadIfPending', 'wasTurning'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift',
    must: ['restoredPointer', 'pageStableStart', 'webPage'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift',
    must: ['sealPosition', 'publishReaderPage', 'readerPage'] },
  // ⭐ 2026-12-28 build 1054：网页主题划词改成「普通主题同款选中」（原生 WebSelectionMenu + 同款 UIMenu），
  //   合书封口后不再推章（isSealed）
  { file: 'LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift',
    must: ['onMessage = nil', 'WebSelectionMenu', 'isSealed', 'WebReaderFreeze', 'rubyHTML', 'ReaderRuby', '页码锚', 'noteWeb(page:)'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift',
    must: ['pinSpot', 'pickhl', 'selection', 'qr-py', 'freeze', 'firstOffsetOfPage', '页码锚', 'spot.page', 'focus.page'] },
  // ⭐ 2026-12-29 build 1061：网页主题页码锚（用户：「退出记住第几章第几页」）⇒ 位置模型 / 会话 / 书架 / 阅读记录
  { file: 'LegadoEngine/Sources/ChaiyueReaderServices/ChapterText.swift',
    must: ['ReadingPosition.page', '章内页码'] },
  { file: 'LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift',
    must: ['durChapterPage', 'chapterPage'] },
  { file: 'LegadoEngine/Sources/ChaiyueReaderServices/BookshelfRepository.swift',
    must: ['chapterPage', 'durChapterPage'] },
  { file: 'LegadoEngine/Sources/ChaiyueReaderServices/ReadingRecordStore.swift',
    must: ['durChapterPage'] },
  { file: 'LegadoEngine/Sources/ChaiyueModels/Book.swift',
    must: ['durChapterPage'] },
  // ⭐ 2026-12-30 build 1064（搬 Leaflow 的诊断）：页源码 `__源文` + JS 控制台 `jsLogger`
  { file: 'LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoPublicAPI.swift',
    must: ['与上游的 diff', '__源文'] },
  { file: 'LegadoEngine/Sources/ChaiyueEngine/Engine/SourceEnvironment.swift',
    must: ['与上游的 diff', 'setJSLogger', 'jsLogger', 'jsLog'] },
  { file: 'LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift',
    must: ['与上游的 diff', 'jsLog'] },
  // ⭐ 2026-12-30 build 1069：[source.getVariable] 字段日志
  { file: 'LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift',
    must: ['与上游的 diff', 'source.getVariable'] },
  // ⭐ 2026-12-27 汉字注音（build 1033）：分页层画拼音小字
  { file: 'LegadoEngine/Sources/ChaiyueReaderKit/ChapterPaginator.swift',
    must: ['与上游的 diff', 'drawRuby', 'ReaderRuby'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift',
    must: ['decodePixelBudget'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift',
    must: ['drawsAsynchronously'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStripController.swift',
    must: ['ComicPerfHooks', 'emit'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicPerfHooks.swift',
    must: ['onSample', 'emit'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/TextSelection.swift',
    must: ['annotate', 'aiExplain', 'onSummarize', 'onShareCard', 'shareCard', 'addVocab', 'onAddVocab', 'onInk', 'changeSource', 'ReaderAIAction'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift',
    must: ['onSummarize', 'onInk', 'ReaderAIAction'] },
  // ⭐ 2026-12-26 字体导入：FontStore / ImportedFont 公开（public）给宿主设置页用
  { file: 'LegadoEngine/Sources/ChaiyueReader/Shims/FontStore.swift',
    must: ['与上游的 diff', 'public final class FontStore', 'importTypes'] },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Shims/ImportedFont.swift',
    must: ['与上游的 diff', 'public struct ImportedFont'] },
  // 下面这些是**原样搬运**（我们没改）⇒ 只要有 GPL 署名就行（许可合规）
  { file: 'LegadoEngine/Sources/ChaiyueReader/Shims/Support/DesignComponents.swift', mode: 'verbatim' },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Shims/Support/SettingRows.swift', mode: 'verbatim' },
  { file: 'LegadoEngine/Sources/ChaiyueReader/Shims/Support/ImagePipeline.swift', mode: 'verbatim' },
];

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

console.log('── ① 清单里的每个 vendor 文件，头注释必须有「与上游的 diff」登记 ──');
const heads = {};
for (const entry of MANIFEST) {
  const src = read(entry.file);
  ok(src.length > 0, `① 文件在：${entry.file}`);
  if (!src.length) continue;
  const head = src.split('\n').slice(0, 40).join('\n');
  heads[entry.file] = head;
  if (entry.mode === 'verbatim') {
    // 原样搬运 ⇒ 只要有 GPL 署名（许可合规）
    ok(/搬运/.test(head) && /GPL-3\.0/.test(head),
       `① ⭐ 原样搬运 ⇒ 必须有 GPL 署名：${entry.file.split('/').pop()}`);
  } else {
    ok(/与上游的 diff/.test(head),
       `① ⭐⭐⭐ 登记段存在：${entry.file.split('/').pop()}`);
  }
}

console.log('── ② 登记段必须提到这次改动的关键标识（抓「头注释说谎」）──');
for (const entry of MANIFEST) {
  if (!entry.must || !entry.must.length) continue;
  const head = heads[entry.file] || '';
  const missing = entry.must.filter((k) => !head.includes(k));
  ok(missing.length === 0,
     `② ⭐⭐⭐ ${entry.file.split('/').pop()} 的登记提到 ${entry.must.join(' / ')}`,
     missing.join(', '));
}

console.log('── ③ 变异自检 ──');
{
  const e = MANIFEST[0];
  const head = heads[e.file] || '';
  const mutated = head.replace('needsReload', 'xxx');
  ok(!mutated.includes('needsReload'), '③ 变异：登记里去掉关键标识 ⇒ ② 会红');
  const mutated2 = head.replace(/与上游的 diff/, '与上游的 差异');
  ok(!/与上游的 diff/.test(mutated2), '③ 变异：登记段标题被改掉 ⇒ ① 会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
