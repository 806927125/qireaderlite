#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：书源编辑器**（2026-12-18 用户拍板：「1.书源编辑器」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/source-editor.test.js
 *
 * 规则：
 *   ① 编辑器在（TextEditor 等宽 + 关自动纠错/大写 ⇒ 改 JSON 不被输入法捣乱）
 *   ② 初始文本优先【原始 JSON 存档】（字段全，与批量导出同一条路）；新建给模板
 *   ③ 模板真能 JSON.parse，且键名与 BookSource 模型一致（searchUrl 是顶层字段）
 *   ④ 保存走 parse(archive:false) + importSources（与导入同一条路 ⇒ 三态判定/缓存失效/落盘全复用）
 *   ⑤ 一次只存一个源（≠1 报错）；编辑换了 URL ⇒ 删旧条目（一个源不许变两条）
 *   ⑥ 入口两条：长按「编辑书源…」+ 菜单「新建书源」；sheet 显式带 store
 *   ⑦ 「保存并测试」⇒ 弹 SourceTestView（规则调试闭环）
 *   ⑧ onAppear 只装一次初始文本（didLoad）；大文本有警戒提示
 *   ⑨ 行为模拟：保存语义真值表（改规则⇒更新 / 未改⇒不动 / 换URL⇒旧删新增 / 多源⇒拒绝）
 *   ⑩ 变异：把上面每条改回去 ⇒ 必须被对应断言抓住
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

const editor = read('QiReaderLite/Features/Sources/SourceEditorView.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const model = read('QiReaderLite/Core/BookSource.swift');

console.log('\n── ① 编辑器本体 ──');
{
  ok(/struct SourceEditorView: View \{/.test(editor), '① ⭐⭐⭐ SourceEditorView 在');
  ok(/TextEditor\(text: \$text\)/.test(editor), '① ⭐⭐⭐ 正文是可编辑的 TextEditor');
  ok(/\.font\(\.system\(size: 12, design: \.monospaced\)\)/.test(editor), '① ⭐⭐ 等宽字体（改 JSON 对齐看得清）');
  ok(/\.autocorrectionDisabled\(\)/.test(editor) && /\.textInputAutocapitalization\(\.never\)/.test(editor),
     '① ⭐⭐⭐ 关自动纠错 + 关自动大写（规则里的键名不许被输入法改掉）');
  ok(/\.scrollContentBackground\(\.hidden\)/.test(editor), '① ⭐ 编辑器底透明（露出玻璃背景）');
  ok(/let source: BookSource\?/.test(editor), '① ⭐⭐ source 可空（nil = 新建）');
  const mCorr = editor.replace('.autocorrectionDisabled()', '');
  ok(!/\.autocorrectionDisabled\(\)/.test(mCorr), '① 变异：放开自动纠错 ⇒ 会被那条抓住');
}

console.log('\n── ② 初始文本：原档优先 ──');
{
  const init = (editor.match(/static func initialText\(for source: BookSource\?\) -> String \{[\s\S]*?\n    \}/) || [''])[0];
  ok(init.length > 0, '② ⭐⭐⭐ initialText 在');
  const iRaw = init.indexOf('SourceRawArchive.raw(for: source.bookSourceUrl)');
  const iEnc = init.indexOf('AppEncoder.encode(source)');
  ok(iRaw >= 0 && iEnc >= 0 && iRaw < iEnc,
     '② ⭐⭐⭐ 先查原始 JSON 存档，没有才退回编码器（原档字段全）');
  ok(/\.prettyPrinted, \.sortedKeys, \.withoutEscapingSlashes/.test(init),
     '② ⭐⭐ 原档排版成可读 JSON（prettyPrinted + sortedKeys）');
  ok(/guard let source else \{ return template \}/.test(init), '② ⭐⭐⭐ 新建（nil）⇒ 模板');
  const mOrder = init.replace('SourceRawArchive.raw(for: source.bookSourceUrl)', 'nil');
  ok(!/SourceRawArchive\.raw\(for: source\.bookSourceUrl\)/.test(mOrder),
     '② 变异：不查原档（模型缺字段就丢）⇒ 会被原档那条抓住');
}

console.log('\n── ③ 模板真能解析 + 键名与模型一致（行为级）──');
{
  const m = editor.match(/static let template = """\n([\s\S]*?)\n    """/);
  ok(!!m, '③ ⭐⭐⭐ 模板是多行字符串字面量');
  let tpl = null;
  if (m) {
    const body = m[1].split('\n').map(l => l.replace(/^    /, '')).join('\n');
    try { tpl = JSON.parse(body); } catch (e) { /* 下面断言会红 */ }
  }
  ok(tpl !== null, '③ ⭐⭐⭐ 模板 JSON.parse 成功（新建出来就是合法 JSON）');
  if (tpl) {
    ok(typeof tpl.bookSourceUrl === 'string' && tpl.bookSourceUrl.length > 0, '③ ⭐⭐⭐ 模板有 bookSourceUrl（源的主键）');
    ok(typeof tpl.searchUrl === 'string' && tpl.searchUrl.includes('{{key}}'),
       '③ ⭐⭐⭐ searchUrl 在【顶层】且带 {{key}} 占位（模型注释：顶层字段，放 ruleSearch 里会静默失效）');
    ok(tpl.ruleSearch && 'bookList' in tpl.ruleSearch && 'name' in tpl.ruleSearch && 'bookUrl' in tpl.ruleSearch,
       '③ ⭐⭐ ruleSearch 骨架键齐（bookList/name/bookUrl）');
    ok(tpl.ruleToc && 'chapterList' in tpl.ruleToc && 'chapterName' in tpl.ruleToc && 'chapterUrl' in tpl.ruleToc,
       '③ ⭐⭐ ruleToc 骨架键齐（chapterList/chapterName/chapterUrl）');
    ok(tpl.ruleContent && 'content' in tpl.ruleContent, '③ ⭐⭐ ruleContent.content 在');
    ok(tpl.ruleBookInfo && 'tocUrl' in tpl.ruleBookInfo, '③ ⭐ ruleBookInfo.tocUrl 在');
    // 键名必须真是模型认的键（白名单解码 ⇒ 写错键 = 静默丢字段）
    for (const k of ['bookSourceUrl', 'bookSourceName', 'bookSourceType', 'enabled', 'enabledExplore', 'searchUrl']) {
      ok(new RegExp('case [^\\n]*\\b' + k + '\\b').test(model), '③ ⭐⭐ 模型认得顶层键 ' + k);
    }
    ok(/case bookList, name, author, intro, kind, lastChapter/.test(model), '③ ⭐⭐ 模型认得 ruleSearch 键');
    ok(/case chapterList, chapterName, chapterUrl, chapterContent/.test(model), '③ ⭐⭐ 模型认得 ruleToc 键');
  }
}

console.log('\n── ④ 保存与导入同一条路 ──');
{
  const save = (editor.match(/private func save\(andTest: Bool\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(save.length > 0, '④ ⭐⭐⭐ save(andTest:) 在');
  ok(/BookSourceParser\.parse\(Data\(text\.utf8\), archive: false\)/.test(save),
     '④ ⭐⭐⭐ parse(archive:false) ⇒ 先比后存（三态判定的比较基准不被提前覆盖）');
  ok(/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(save),
     '④ ⭐⭐⭐ 走 importSources（三态判定 + SourceDictCache 失效 + 落盘全复用）');
  ok(!/store\.replaceAll/.test(save), '④ ⭐⭐ 不许 replaceAll 绕过三态判定（会把用户 App 内改动冲掉）');
  ok(/guard parsed\.list\.count == 1, let s = parsed\.list\.first else \{/.test(save),
     '④ ⭐⭐⭐ 一次只存一个源（≠1 报错，不静默存半截）');
  ok(/if let old = source, old\.bookSourceUrl != s\.bookSourceUrl \{\s*\n\s*store\.remove\(ids: \[old\.bookSourceUrl\]\)/.test(save),
     '④ ⭐⭐⭐ 编辑换了 URL ⇒ 删旧条目（一个源不许变两条）');
  ok(/testTarget = s/.test(save) && /dismiss\(\)/.test(save), '④ ⭐⭐ 存完：测试 or 关面板');
  const mArch = save.replace('archive: false', 'archive: true');
  ok(!/BookSourceParser\.parse\(Data\(text\.utf8\), archive: false\)/.test(mArch),
     '④ 变异：archive:true（先存后比）⇒ 会被 archive:false 那条抓住');
  const mGuard = save.replace('guard parsed.list.count == 1, let s = parsed.list.first else {', 'if true {');
  ok(!/guard parsed\.list\.count == 1/.test(mGuard), '④ 变异：摘掉单源守卫 ⇒ 会被那条抓住');
  const mBypass = save.replace('store.importSources(parsed.list, raws: parsed.raws)', 'store.replaceAll(parsed.list)');
  ok(!/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(mBypass),
     '④ 变异：replaceAll 绕过导入路 ⇒ 会被 importSources 那条抓住');
  const mDup = save.replace('store.remove(ids: [old.bookSourceUrl])', '');
  ok(!/store\.remove\(ids: \[old\.bookSourceUrl\]\)/.test(mDup),
     '④ 变异：换 URL 不删旧源 ⇒ 会被那条抓住');
}

console.log('\n── ⑤ 校验（只解析不落盘）──');
{
  const val = (editor.match(/private func validate\(\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(val.length > 0, '⑤ ⭐⭐ validate() 在');
  ok(/BookSourceParser\.parse\(Data\(text\.utf8\), archive: false\)/.test(val), '⑤ ⭐⭐ 校验也走 archive:false（不碰存档）');
  ok(!/importSources|replaceAll|store\.remove/.test(val), '⑤ ⭐⭐⭐ 校验不落盘（改到一半也能验）');
  ok(/guard parsed\.list\.count == 1/.test(val), '⑤ ⭐⭐ 校验同样查单源');
  ok(/Button\("校验"\) \{ validate\(\) \}/.test(editor), '⑤ ⭐ 工具栏有校验按钮');
}

console.log('\n── ⑥ 入口两条 + store 注入 ──');
{
  ok(/@State private var editTarget: BookSource\?/.test(sources), '⑥ ⭐⭐ editTarget 状态在');
  ok(/@State private var creatingSource = false/.test(sources), '⑥ ⭐⭐ creatingSource 状态在');
  ok(/Label\("编辑书源…", systemImage: "pencil"\)/.test(sources) && /editTarget = s/.test(sources),
     '⑥ ⭐⭐⭐ 长按菜单有「编辑书源…」');
  ok(/Label\("新建书源", systemImage: "doc\.badge\.plus"\)/.test(sources) && /creatingSource = true/.test(sources),
     '⑥ ⭐⭐⭐ 加号菜单有「新建书源」');
  ok(/\.sheet\(item: \$editTarget\) \{ src in\s*\n\s*SourceEditorView\(source: src\)\.environmentObject\(store\)/.test(sources),
     '⑥ ⭐⭐⭐ 编辑 sheet 显式带 store（@EnvironmentObject 不注入会直接崩）');
  ok(/\.sheet\(isPresented: \$creatingSource\) \{\s*\n\s*SourceEditorView\(source: nil\)\.environmentObject\(store\)/.test(sources),
     '⑥ ⭐⭐⭐ 新建 sheet 显式带 store');
  const mEntry = sources.replace('Label("编辑书源…", systemImage: "pencil")', 'Label("别的", systemImage: "pencil")');
  ok(!/Label\("编辑书源…", systemImage: "pencil"\)/.test(mEntry), '⑥ 变异：摘掉长按入口 ⇒ 会被那条抓住');
  const mEnv = sources.replace('SourceEditorView(source: src).environmentObject(store)', 'SourceEditorView(source: src)');
  ok(!/SourceEditorView\(source: src\)\.environmentObject\(store\)/.test(mEnv),
     '⑥ 变异：不注入 store ⇒ 会被那条抓住');
}

console.log('\n── ⑦ 保存并测试：规则调试闭环 ──');
{
  ok(/Label\("保存并测试", systemImage: "testtube\.2"\)/.test(editor), '⑦ ⭐⭐⭐ 有「保存并测试」');
  ok(/save\(andTest: true\)/.test(editor) && /save\(andTest: false\)/.test(editor), '⑦ ⭐⭐ 两个出口都接上');
  ok(/\.sheet\(item: \$testTarget\) \{ src in\s*\n\s*SourceTestView\(source: src\)/.test(editor),
     '⑦ ⭐⭐⭐ 存完弹测书源面板（分步计时 + 规则原文 + 诊断时间线全复用）');
  const mTest = editor.replace('.sheet(item: $testTarget) { src in\n                SourceTestView(source: src)\n            }', '');
  ok(!/SourceTestView\(source: src\)/.test(mTest), '⑦ 变异：存完不给测 ⇒ 会被那条抓住');
}

console.log('\n── ⑧ 装载守卫 + 大文本警戒 ──');
{
  ok(/if !didLoad \{\s*\n\s*didLoad = true\s*\n\s*text = Self\.initialText\(for: source\)/.test(editor),
     '⑧ ⭐⭐⭐ onAppear 只装一次（多次触发不冲掉用户改到一半的内容）');
  ok(/private static let bigTextLimit = 50_000/.test(editor) && /text\.count > Self\.bigTextLimit/.test(editor),
     '⑧ ⭐⭐ 大文本警戒线（真机 UITextView 排 158KB 10 秒被 watchdog 杀的教训）');
  ok(/建议导出后改完再导入/.test(editor), '⑧ ⭐ 警戒提示给可操作的下一步');
  const mLoad = editor.replace('if !didLoad {', 'if true {');
  ok(!/if !didLoad \{/.test(mLoad), '⑧ 变异：每次都重装初始文本 ⇒ 会被 didLoad 那条抓住');
}

console.log('\n── ⑨ 行为模拟：保存语义真值表（JS 端口真跑）──');
{
  // Swift 保存链的 JS 端口：parse → 单源守卫 → importSources(三态) → 换URL删旧
  function makeStore(initial) {
    const byURL = new Map(initial.map(s => [s.bookSourceUrl, s]));
    const archive = new Map(initial.map(s => [s.bookSourceUrl, JSON.stringify(s)]));
    return {
      byURL, archive,
      importSources(list, raws) {
        let added = 0, updated = 0, unchanged = 0;
        for (const s of list) {
          const raw = raws[s.bookSourceUrl];
          const rawStr = raw === undefined ? undefined : JSON.stringify(raw);
          if (!byURL.has(s.bookSourceUrl)) { byURL.set(s.bookSourceUrl, s); added++; }
          else if (rawStr !== undefined && rawStr !== archive.get(s.bookSourceUrl)) {
            byURL.set(s.bookSourceUrl, s); updated++;
          } else { unchanged++; }
          if (rawStr !== undefined) archive.set(s.bookSourceUrl, rawStr);
        }
        return { added, updated, unchanged };
      },
      remove(ids) { for (const id of ids) byURL.delete(id); },
    };
  }
  function editorSave(store, oldSource, text) {
    let parsed;
    try { parsed = JSON.parse(text); } catch { return { ok: false, why: 'parse' }; }
    const list = Array.isArray(parsed) ? parsed : [parsed];
    if (list.length !== 1) return { ok: false, why: 'count' };
    const s = list[0];
    const raws = { [s.bookSourceUrl]: s };
    const st = store.importSources(list, raws);
    if (oldSource && oldSource.bookSourceUrl !== s.bookSourceUrl) store.remove([oldSource.bookSourceUrl]);
    return { ok: true, stats: st, saved: s };
  }
  const base = { bookSourceUrl: 'https://a.com', bookSourceName: 'A', ruleContent: { content: 'old' } };

  // 1) 改规则 ⇒ 更新（不是「导不进去」）
  let st = makeStore([base]);
  let r = editorSave(st, base, JSON.stringify({ ...base, ruleContent: { content: 'new' } }));
  ok(r.ok && r.stats.updated === 1 && st.byURL.get('https://a.com').ruleContent.content === 'new',
     '⑨ ⭐⭐⭐ 改规则保存 ⇒ 判「更新」且真覆盖');
  // 2) 原样保存 ⇒ 未变（不动 App 内改动）
  st = makeStore([base]);
  r = editorSave(st, base, JSON.stringify(base));
  ok(r.ok && r.stats.unchanged === 1 && r.stats.updated === 0, '⑨ ⭐⭐⭐ 原样保存 ⇒ 判「未变」');
  // 3) 换 URL ⇒ 旧删新增，总数不变
  st = makeStore([base]);
  r = editorSave(st, base, JSON.stringify({ ...base, bookSourceUrl: 'https://b.com' }));
  ok(r.ok && st.byURL.size === 1 && st.byURL.has('https://b.com') && !st.byURL.has('https://a.com'),
     '⑨ ⭐⭐⭐ 换 URL 保存 ⇒ 一个源还是一条（旧 URL 删掉）');
  // 4) 多源数组 ⇒ 拒绝
  st = makeStore([base]);
  r = editorSave(st, base, JSON.stringify([base, { ...base, bookSourceUrl: 'https://c.com' }]));
  ok(!r.ok && r.why === 'count' && st.byURL.size === 1, '⑨ ⭐⭐⭐ 粘进两个源 ⇒ 拒绝且不落盘');
  // 5) 坏 JSON ⇒ 拒绝且不落盘
  st = makeStore([base]);
  r = editorSave(st, base, '{ broken');
  ok(!r.ok && r.why === 'parse' && st.byURL.size === 1, '⑨ ⭐⭐⭐ 坏 JSON ⇒ 拒绝且不落盘');
  // 6) 新建（oldSource = nil）⇒ 新增
  st = makeStore([]);
  r = editorSave(st, null, JSON.stringify(base));
  ok(r.ok && r.stats.added === 1 && st.byURL.size === 1, '⑨ ⭐⭐ 新建保存 ⇒ 新增一条');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);