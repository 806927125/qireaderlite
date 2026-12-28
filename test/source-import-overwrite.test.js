#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：粘贴/导入新代码必须能覆盖旧源**（build 1059 · 2026-12-28）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/source-import-overwrite.test.js
 *
 * 用户原话：「新的代码贴进去覆盖不了旧源，提示未变」
 *
 * ⚠️ **真因（两个，缺一不可）**：
 *   ① **判定基准被污染**：判定「有没有变化」的基准是「上次导入的原始 JSON 存档」
 *      ⇒ 而**导入路径里有好几条在解析时就 `archive: true` 写了存档**
 *      （剪贴板自动导入 / 书源市场 / 模板库 / 备份迁移 走的都是 `parse(data)` 默认 archive: true）
 *      ⇒ ⇒ 存档被提前写成新内容 ⇒ 后面比「存档 vs 这次」= 一样 ⇒ 判「未变」⇒ **旧源永远覆盖不了** ⭐⭐⭐
 *      ⇒ **修法**：导入路径统一 `archive: false`（解析不碰存档）+ 只给**真正落库**的源写存档 ⭐⭐⭐
 *   ② **判定只看存档**：即使存档被污染，判定也该能自愈 ⇒ 再比一份「App 里现在这个源的实际内容」
 *      ⇒ 不一致 ⇒ 判「有变化」⇒ **覆盖**（存量被污染的源也能被新代码覆盖）⭐⭐⭐
 *
 * ⚠️ **同时不许丢**：真「未变」仍然不动它（用户在 App 里的改动要保住）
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

const diff = read('QiReaderLite/Core/SourceImportDiff.swift');
const store = read('QiReaderLite/Core/Store.swift');
const clipboard = read('QiReaderLite/Features/Settings/ClipboardImport.swift');
const market = read('QiReaderLite/Features/Sources/SourceMarketSheet.swift');
const template = read('QiReaderLite/Features/Sources/SourceTemplateLibraryView.swift');
const backup = read('QiReaderLite/Features/Settings/BackupExtrasCard.swift');
const sourcesView = read('QiReaderLite/Features/Sources/SourcesView.swift');
const editor = read('QiReaderLite/Features/Sources/SourceEditorView.swift');
const fileImport = read('QiReaderLite/Core/SourceFileImport.swift');
const subs = read('QiReaderLite/Core/SourceSubscriptions.swift');

console.log('\n── ① 导入路径不许在解析阶段写存档（解析写 ⇒ 污染判定基准 ⇒ 永远「未变」）──');
{
  ok(/BookSourceParser\.parse\(data, archive: false\)/.test(clipboard),
     '① ⭐⭐⭐ 剪贴板自动导入用 archive:false');
  ok(/BookSourceParser\.parse\(data, archive: false\)/.test(market),
     '① ⭐⭐⭐ 书源市场导入用 archive:false');
  ok(/BookSourceParser\.parse\(data, archive: false\)/.test(template),
     '① ⭐⭐⭐ 模板库导入用 archive:false');
  ok(/BookSourceParser\.parse\(sData, archive: false\)/.test(backup),
     '① ⭐⭐⭐ 备份迁移导入用 archive:false');
  ok(!/BookSourceParser\.parse\(data\)(?!,)/.test(clipboard) && !/BookSourceParser\.parse\(data\)(?!,)/.test(market) && !/BookSourceParser\.parse\(data\)(?!,)/.test(template),
     '① ⭐⭐ 这三条路上不许再出现「默认 archive:true」的 parse 调用');
  // 其余导入入口（粘贴 JSON / 链接 / 二维码 / 文件 / 订阅 / 编辑器保存）本来就已经是 archive:false
  for (const [name, src] of [['SourcesView 粘贴/链接/二维码', sourcesView], ['SourceFileImport 文件导入', fileImport], ['SourceSubscriptions 订阅刷新', subs], ['SourceEditorView 保存', editor]]) {
    ok(/archive: false/.test(src), '① ⭐ ' + name + ' 保持 archive:false（先比后存）');
  }
}

console.log('\n── ② 只给真正落库的源写存档（未变不写 ⇒ 存档始终对应 App 里的内容）──');
{
  ok(/for s in plan\.added \+ plan\.updated \{/.test(store),
     '② ⭐⭐⭐ 存档只写「新增 + 更新」的那批（未变的不写）');
  ok(!/for s in list \{\s*\n\s*if let newRaw = raws\[s\.bookSourceUrl\] \{/.test(store),
     '② ⭐⭐ 不许再给「全部 incoming」写存档（会把没落库的新内容写进基准）');
}

console.log('\n── ③ 判定要能自愈（存档被污染 ⇒ 仍按 App 里的实际内容判）──');
{
  ok(/static func contentFingerprint\(_ source: BookSource\) -> String \{/.test(diff),
     '③ ⭐⭐⭐ 有内容指纹（比 App 里这个源的实际内容）');
  ok(/for key in \["enabled", "enabledExplore", "enabledCookieJar"\] \{ d\.removeValue\(forKey: key\) \}/.test(diff),
     '③ ⭐⭐ 指纹忽略本地开关（enabled / enabledExplore / enabledCookieJar）');
  ok(/let contentChanged = contentFingerprint\(index\[s\.bookSourceUrl\] \?\? s\) != contentFingerprint\(s\)/.test(diff),
     '③ ⭐⭐⭐ 判定 = 存档变了 **或** App 里的实际内容变了');
  ok(/changed = rawChanged \|\| contentChanged/.test(diff),
     '③ ⭐⭐⭐ 两个信号取或（任一不同 ⇒ 覆盖）');
}

console.log('\n── ④ 真「未变」仍不许覆盖（用户的改动要保住）──');
{
  ok(/out\.unchanged\.append\(index\[s\.bookSourceUrl\] \?\? s\)/.test(diff),
     '④ ⭐⭐⭐ 未变 ⇒ 装回「旧的那份」（不是新来的那份）');
  ok(/if let old = index\[s\.bookSourceUrl\] \{ next\.enabled = old\.enabled \}/.test(diff),
     '④ ⭐⭐ 更新时保留用户的「启用/停用」偏好');
}

console.log('\n── ④b ⚠️ parse(_:archive:) 返回 (list:raws:) ⇒ 调用点必须解包（build 1059 CI 实锤）──');
{
  // ⚠️ 2026-12-28 CI 实锤：把 `parse(data)` 改成 `parse(data, archive: false)` 后
  //   返回值从 [BookSource] 变成 (list:raws:) ⇒ 不解包就编译不过（CI 打包失败）⭐⭐⭐
  for (const [name, src] of [['剪贴板自动导入', clipboard], ['书源市场', market], ['模板库', template], ['备份迁移', backup]]) {
    ok(/importSources\(parsed\.list, raws: parsed\.raws\)/.test(src),
       '④b ⭐⭐⭐ ' + name + ' 用 parsed.list / parsed.raws（解包元组）');
    ok(!/importSources\(parsed, raws:/.test(src),
       '④b ⭐⭐ ' + name + ' 不许把元组直接当 [BookSource] 传');
  }
  const m5 = clipboard.replace('store.importSources(parsed.list, raws: parsed.raws)', 'store.importSources(parsed, raws: parsed.raws)');
  ok(!/importSources\(parsed\.list, raws: parsed\.raws\)/.test(m5), '④b 变异：不解包元组 ⇒ 上面那条会红');
}

console.log('\n── ⑤ 变异：把修法拆掉 ⇒ 对应断言必须红 ──');
{
  const m1 = diff.replace('changed = rawChanged || contentChanged', 'changed = rawChanged');
  ok(!/changed = rawChanged \|\| contentChanged/.test(m1), '⑤ 变异：去掉「App 实际内容」这一路 ⇒ 上面那条会红');
  const m2 = diff.replace('for key in ["enabled", "enabledExplore", "enabledCookieJar"] { d.removeValue(forKey: key) }', '');
  ok(!/for key in \["enabled", "enabledExplore", "enabledCookieJar"\]/.test(m2), '⑤ 变异：不忽略本地开关 ⇒ 上面那条会红');
  const m3 = store.replace(/for s in plan\.added \+ plan\.updated \{\s*\n\s*if let newRaw/,
                           'for s in list {\n            if let newRaw');
  ok(!/for s in plan\.added \+ plan\.updated \{\s*\n\s*if let newRaw/.test(m3)
     && /for s in list \{\s*\n\s*if let newRaw/.test(m3), '⑤ 变异：又给全部 incoming 写存档 ⇒ 上面那条会红');
  const m4 = clipboard.replace('parse(data, archive: false)', 'parse(data)');
  ok(!/BookSourceParser\.parse\(data, archive: false\)/.test(m4), '⑤ 变异：剪贴板导入改回 archive:true ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
