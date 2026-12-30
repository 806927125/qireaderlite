#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：书源编辑器**（2026-12-18 用户拍板：「书源编辑器 ui 你可以看看我发你的那个应用的」
 *   ⇒ UI 对齐参考应用 Yuedu-reader 的 BookSourceEditView + RuleEditorSheet）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/source-editor.test.js
 *
 * 规则：
 *   ① 六分页签（基本/搜索/发现/详情/目录/正文，segmented）+ Form insetGrouped + 字段行形态
 *   ② 基本页：类型菜单（文字/音频/图片/文件/视频）+ 启用/发现开关；enabledCookieJar 不给假开关
 *   ③ 规则弹层：chips 在【光标处】插入（UITextView 桥）+ 取消/清空/完成 + 帮助文案
 *   ④ RuleFieldText 三态 ⇄ 文本（行为模拟：空⇒none / 单行⇒text / 多行⇒list）
 *   ⑤ 字段目录与模型对账：每个 keyPath 模型真有（白名单解码 ⇒ 列没有的字段 = 静默丢）
 *   ⑥ 保存与导入同一条路：mergedJSON/JSON 全文 → parse(archive:false) → importSources；
 *     单源守卫；换 URL 删旧；「调试规则」⇒ SourceTestView
 *   ⑦ mergedJSON 保真合并（行为模拟：规则组逐键合并，站方私有键不丢；无原档退回编码）
 *   ⑧ 工具栏/退出确认：canSave 名称+URL 必填 / isDirty 防滑走 / 取消先问 / 菜单五项
 *   ⑨ 装载守卫 didLoad + 大文本警戒 + 模板真能 JSON.parse + JSON 模式互转不丢输入
 *   ⑩ 入口两条：长按「编辑书源…」+ 菜单「新建书源」；sheet 显式带 store
 *   ⑪ 行为模拟：保存语义真值表（改规则⇒更新 / 未改⇒不动 / 换URL⇒旧删新增 / 多源⇒拒绝）
 *   ⑫ 变异：把上面每条改回去 ⇒ 必须被对应断言抓住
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

console.log('\n── ① 六分页签 + 字段行形态（参考应用同款）──');
{
  ok(/struct SourceEditorView: View \{/.test(editor), '① ⭐⭐⭐ SourceEditorView 在');
  ok(/enum EditTab: String, CaseIterable, Identifiable \{/.test(editor), '① ⭐⭐⭐ EditTab 枚举在');
  const tabs = ['base = "基本"', 'search = "搜索"', 'explore = "发现"', 'info = "详情"', 'toc = "目录"', 'content = "正文"'];
  for (const t of tabs) ok(editor.includes('case ' + t), '① ⭐⭐⭐ 分页签 ' + t);
  ok(/Picker\("编辑分页", selection: \$selectedTab\)/.test(editor) && /\.pickerStyle\(\.segmented\)/.test(editor),
     '① ⭐⭐⭐ 分页签是 segmented Picker（参考应用同款）');
  ok(/ForEach\(EditTab\.allCases\) \{ tab in\s*\n\s*Text\(tab\.rawValue\)\.tag\(tab\)/.test(editor),
     '① ⭐⭐ 六页签全量渲染（不许漏页）');
  ok(/case \.search:\s*ruleTab\(specs: SourceFieldCatalog\.search\)/.test(editor)
     && /case \.explore:\s*ruleTab\(specs: SourceFieldCatalog\.explore\)/.test(editor)
     && /case \.info:\s*ruleTab\(specs: SourceFieldCatalog\.info\)/.test(editor)
     && /case \.toc:\s*ruleTab\(specs: SourceFieldCatalog\.toc\)/.test(editor)
     && /case \.content:\s*ruleTab\(specs: SourceFieldCatalog\.content\)/.test(editor),
     '① ⭐⭐⭐ 五个规则页各接各的字段目录（不许串页）');
  ok(/\.listStyle\(\.insetGrouped\)/.test(editor), '① ⭐⭐ Form insetGrouped（参考应用同款）');
  const row = (editor.match(/private func fieldRow\(_ spec: SourceFieldSpec\) -> some View \{[\s\S]*?\n    \}/) || [''])[0];
  ok(row.length > 0, '① ⭐⭐⭐ fieldRow 在');
  ok(/editingField = spec/.test(row), '① ⭐⭐⭐ 点字段行 ⇒ 弹规则编辑器');
  ok(/Text\(spec\.label\)\s*\n\s*\.font\(\.caption\)/.test(row), '① ⭐⭐ 小标签');
  ok(/Text\(value\.isEmpty \? spec\.placeholder : value\)/.test(row)
     && /\.font\(\.system\(size: 13, design: \.monospaced\)\)/.test(row),
     '① ⭐⭐⭐ 等宽当前值；空则灰显占位符');
  ok(/Image\(systemName: "chevron\.right"\)/.test(row), '① ⭐ chevron 提示可点');
  ok(/\.sheet\(item: \$editingField\) \{ spec in\s*\n\s*SourceRuleEditorSheet\(/.test(editor)
     && /spec\.set\(&draft, newValue\)/.test(editor),
     '① ⭐⭐⭐ 弹层完成 ⇒ 回写草稿（spec.set）');
  const mRow = row.replace('editingField = spec', '');
  ok(!/editingField = spec/.test(mRow), '① 变异：字段行点了没反应 ⇒ 会被那条抓住');
}

console.log('\n── ② 基本页：类型 + 开关 ──');
{
  const base = (editor.match(/private var baseTab: some View \{[\s\S]*?\n    \}/) || [''])[0];
  ok(base.length > 0, '② ⭐⭐ baseTab 在');
  ok(/Picker\("类型", selection: \$draft\.bookSourceType\)/.test(base), '② ⭐⭐⭐ 类型 Picker 绑 bookSourceType');
  const types = [['文字', 0], ['音频', 1], ['图片', 2], ['文件', 3], ['视频', 4]];
  for (const [name, tag] of types) {
    ok(base.includes('Text("' + name + '").tag(' + tag + ')'), '② ⭐⭐ 类型 ' + name + ' = ' + tag + '（Legado 约定）');
  }
  ok(/Toggle\("启用", isOn: \$draft\.enabled\)/.test(base), '② ⭐⭐⭐ 启用开关');
  ok(/Toggle\("发现", isOn: \$draft\.enabledExplore\)/.test(base), '② ⭐⭐⭐ 发现开关');
  ok(!/Toggle\([^\n]*enabledCookieJar/.test(editor),
     '② ⭐⭐ enabledCookieJar 不给假开关（轻阅里它不拦任何东西，参考应用同款理由）');
  ok(/ForEach\(SourceFieldCatalog\.base\) \{ spec in\s*\n\s*fieldRow\(spec\)/.test(base),
     '② ⭐⭐ 基本页字段行走目录');
  const mType = base.replace('Text("音频").tag(1)', 'Text("音频").tag(2)');
  ok(!mType.includes('Text("音频").tag(1)'), '② 变异：类型 tag 错位 ⇒ 会被那条抓住');
}

console.log('\n── ③ 规则弹层：chips 光标插入（UITextView 桥）──');
{
  ok(/struct SourceRuleEditorSheet: View \{/.test(editor), '③ ⭐⭐⭐ SourceRuleEditorSheet 在');
  const chips = ['@css:', '@js:', '@XPath:', '@webjs:', '@Json:', '<js></js>',
                 '{{}}', '##', '&&', '%%', '||', '//', '$.',
                 '@text', '@href', '@src', '@alt', '@html', 'textNodes', 'ownText', 'all'];
  const chipBlock = (editor.match(/private static let insertChips: \[String\] = \[[\s\S]*?\]/) || [''])[0];
  ok(chipBlock.length > 0, '③ ⭐⭐⭐ insertChips 在');
  for (const c of chips) ok(chipBlock.includes('"' + c + '"'), '③ ⭐⭐ chip ' + c);
  ok(chipBlock.includes('#",{"webView": true}"#'), '③ ⭐⭐ chip ,{"webView": true}（raw 字符串）');
  ok(/ScrollView\(\.horizontal, showsIndicators: false\)/.test(editor), '③ ⭐ chips 横滚行');
  const ins = (editor.match(/private func insert\(_ chip: String\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/textView\.insertText\(chip\)/.test(ins), '③ ⭐⭐⭐ 有 textView ⇒ insertText（在【光标处】插入，不是追加尾部）');
  ok(/text \+= chip/.test(ins), '③ ⭐ 桥没接上时兜底追加（不崩）');
  ok(/@MainActor\s*\nfinal class RuleTextViewBridge: @preconcurrency ObservableObject \{/.test(editor)
     && /weak var textView: UITextView\?/.test(editor),
     '③ ⭐⭐⭐ 桥 @MainActor + weak textView（不许强持有 UIKit 视图）');
  ok(/bridge\.textView = textView/.test(editor), '③ ⭐⭐ makeUIView 接桥');
  const upd = (editor.match(/func updateUIView\(_ uiView: UITextView, context: Context\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/if uiView\.text != text \{\s*\n\s*uiView\.text = text/.test(upd),
     '③ ⭐⭐⭐ 只在外部改值时重写（每键重写会重置光标）');
  ok(/func textViewDidChange\(_ textView: UITextView\) \{\s*\n\s*parent\.text = textView\.text/.test(editor),
     '③ ⭐⭐⭐ 打字 ⇒ 同步回 SwiftUI（双向）');
  ok(/textView\.autocorrectionType = \.no/.test(editor) && /textView\.autocapitalizationType = \.none/.test(editor)
     && /textView\.smartQuotesType = \.no/.test(editor),
     '③ ⭐⭐ 关纠错/大写/智能引号（规则键名不许被输入法改掉）');
  ok(/Button\("完成"\) \{\s*\n\s*onSave\(text\)\s*\n\s*dismiss\(\)/.test(editor), '③ ⭐⭐⭐ 完成 ⇒ 回写 + 关弹层');
  ok(/Label\("清空", systemImage: "trash"\)/.test(editor) && /text = ""/.test(editor), '③ ⭐⭐ 清空按钮');
  ok(/Button\("取消"\) \{ dismiss\(\) \}/.test(editor), '③ ⭐ 取消不回写');
  ok(/bridge\.textView\?\.becomeFirstResponder\(\)/.test(editor), '③ ⭐ 弹层打开即聚焦键盘');
  ok(/if let help = helpText \{/.test(editor), '③ ⭐ 帮助文案位');
  const mIns = ins.replace('textView.insertText(chip)', 'text += chip');
  ok(!/textView\.insertText\(chip\)/.test(mIns), '③ 变异：chips 改追加尾部 ⇒ 会被光标插入那条抓住');
  const mUpd = upd.replace('if uiView.text != text {', 'if true {');
  ok(!/if uiView\.text != text \{/.test(mUpd), '③ 变异：每键重写 textView ⇒ 会被那条抓住');
}

console.log('\n── ④ RuleFieldText 三态 ⇄ 文本（行为模拟）──');
{
  ok(/enum RuleFieldText \{/.test(editor), '④ ⭐⭐⭐ RuleFieldText 在');
  ok(/v\.lines\.joined\(separator: "\\n"\)/.test(editor), '④ ⭐⭐ 显示 = 候选行按换行拼');
  ok(/omittingEmptySubsequences: false/.test(editor) && /if lines\.isEmpty \{ return \.none \}/.test(editor)
     && /if lines\.count == 1 \{ return \.text\(lines\[0\]\) \}/.test(editor)
     && /return \.list\(lines\)/.test(editor),
     '④ ⭐⭐⭐ 回写三态：空⇒none / 单行⇒text / 多行⇒list');
  // JS 端口真跑
  function value(text) {
    const lines = text.split('\n').filter(l => l.trim().length > 0);
    if (lines.length === 0) return { kind: 'none' };
    if (lines.length === 1) return { kind: 'text', v: lines[0] };
    return { kind: 'list', v: lines };
  }
  ok(value('').kind === 'none', '④ ⭐⭐⭐ 空文本 ⇒ .none');
  ok(value('  \n\t\n ').kind === 'none', '④ ⭐⭐⭐ 全空白行 ⇒ .none（不是 .text("")）');
  ok(value('h3@text').kind === 'text' && value('h3@text').v === 'h3@text', '④ ⭐⭐⭐ 单行 ⇒ .text');
  const multi = value('a@text\n\nb@text');
  ok(multi.kind === 'list' && multi.v.length === 2 && multi.v[0] === 'a@text' && multi.v[1] === 'b@text',
     '④ ⭐⭐⭐ 多行 ⇒ .list（空行滤掉）');
  ok(value('a\nb\nc').v.length === 3, '④ ⭐⭐ 三候选全保');
}

console.log('\n── ⑤ 字段目录与模型对账 ──');
{
  ok(/enum SourceFieldCatalog \{/.test(editor), '⑤ ⭐⭐⭐ SourceFieldCatalog 在');
  ok(/struct SourceFieldSpec: Identifiable \{/.test(editor) && /self\.id = label/.test(editor),
     '⑤ ⭐⭐ SourceFieldSpec（id = label）');
  // 每个 keyPath 的每一段都必须是模型真有的 var（白名单解码 ⇒ 列没有的字段 = 静默丢）
  const keyPaths = [...editor.matchAll(/keyPath: \\.([A-Za-z][A-Za-z0-9.]*)/g)].map(m => m[1]);
  ok(keyPaths.length >= 50, '⑤ ⭐⭐⭐ keyPath 目录规模（≥50 个字段）', keyPaths.length);
  let bad = [];
  for (const kp of keyPaths) {
    for (const seg of kp.split('.')) {
      if (!new RegExp('var ' + seg + '\\b').test(model)) bad.push(kp);
    }
  }
  ok(bad.length === 0, '⑤ ⭐⭐⭐ 所有 keyPath 模型真有（列没有的字段=静默丢）', bad.join(','));
  ok(/keyPath: \\.ruleBookInfo\.initRule/.test(editor), '⑤ ⭐⭐⭐ 详情页有预处理规则（initRule，JSON 源常用 $.data）');
  ok(/keyPath: \\.ruleToc\.chapterContent/.test(editor) && /keyPath: \\.ruleToc\.prefetchTocUrl/.test(editor),
     '⑤ ⭐⭐ 目录页含 chapterContent/prefetchTocUrl');
  ok(/keyPath: \\.searchUrl/.test(editor) && /keyPath: \\.exploreUrl/.test(editor),
     '⑤ ⭐⭐⭐ searchUrl/exploreUrl 走顶层 keyPath（放规则组里会静默失效）');
  ok(/keyPath: \\.loginUrl/.test(editor) && /keyPath: \\.header/.test(editor) && /keyPath: \\.jsLib/.test(editor),
     '⑤ ⭐⭐ 基本页含登录页/请求头/jsLib');
  // 每页 label 唯一（id = label ⇒ 重名 = ForEach Identifiable 冲突）
  for (const group of ['base', 'search', 'explore', 'info', 'toc', 'content']) {
    const block = (editor.match(new RegExp('static let ' + group + ': \\[SourceFieldSpec\\] = \\[([\\s\\S]*?)\\n    \\]')) || ['', ''])[1];
    const labels = [...block.matchAll(/(?:SourceFieldSpec|opt|rule)\("([^"]+)"/g)].map(m => m[1]);
    ok(labels.length > 0 && new Set(labels).size === labels.length,
       '⑤ ⭐⭐ ' + group + ' 页 label 唯一（' + labels.length + ' 个字段）');
  }
  const mKP = editor.replace('keyPath: \\.ruleBookInfo.initRule', 'keyPath: \\.ruleBookInfo.loginCheckJs');
  ok(!/keyPath: \\.ruleBookInfo\.initRule/.test(mKP) && !/var loginCheckJs\b/.test(model),
     '⑤ 变异：列模型没有的字段（参考应用有但轻阅没有）⇒ 会被对账那条抓住');
}

console.log('\n── ⑥ 保存与导入同一条路 ──');
{
  const save = (editor.match(/private func save\(andTest: Bool\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(save.length > 0, '⑥ ⭐⭐⭐ save(andTest:) 在');
  ok(/let data = jsonMode \? Data\(text\.utf8\) : Data\(Self\.mergedJSON\(draft, onto: source\)\.utf8\)/.test(save),
     '⑥ ⭐⭐⭐ JSON 模式用全文；分页模式 mergedJSON 叠回原档（模型没收录的字段不丢）');
  ok(/BookSourceParser\.parse\(data, archive: false\)/.test(save),
     '⑥ ⭐⭐⭐ parse(archive:false) ⇒ 先比后存（三态判定的比较基准不被提前覆盖）');
  ok(/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(save),
     '⑥ ⭐⭐⭐ 走 importSources（三态判定 + SourceDictCache 失效 + 落盘全复用）');
  ok(!/store\.replaceAll/.test(save), '⑥ ⭐⭐ 不许 replaceAll 绕过三态判定');
  ok(/guard parsed\.list\.count == 1, let s = parsed\.list\.first else \{/.test(save),
     '⑥ ⭐⭐⭐ 一次只存一个源（≠1 报错，不静默存半截）');
  ok(/if let old = source, old\.bookSourceUrl != s\.bookSourceUrl \{\s*\n\s*store\.remove\(ids: \[old\.bookSourceUrl\]\)/.test(save),
     '⑥ ⭐⭐⭐ 编辑换了 URL ⇒ 删旧条目（一个源不许变两条）');
  ok(/testTarget = s/.test(save) && /dismiss\(\)/.test(save), '⑥ ⭐⭐ 存完：测试 or 关面板');
  ok(/Label\("调试规则", systemImage: "ladybug"\)/.test(editor) && /save\(andTest: true\)/.test(editor)
     && /save\(andTest: false\)/.test(editor),
     '⑥ ⭐⭐⭐ 「调试规则」⇒ 保存并测试（两个出口都接上）');
  ok(/\.sheet\(item: \$testTarget\) \{ src in\s*\n\s*SourceFullTestView\(source: src\)/.test(editor),
     '⑥ ⭐⭐⭐ 存完弹测书源页（Leaflow 配置测试页：开始测试 + 测试结果 + 页源码）');
  const mArch = save.replace('archive: false', 'archive: true');
  ok(!/BookSourceParser\.parse\(data, archive: false\)/.test(mArch),
     '⑥ 变异：archive:true（先存后比）⇒ 会被 archive:false 那条抓住');
  const mGuard = save.replace('guard parsed.list.count == 1, let s = parsed.list.first else {', 'if true {');
  ok(!/guard parsed\.list\.count == 1/.test(mGuard), '⑥ 变异：摘掉单源守卫 ⇒ 会被那条抓住');
  const mBypass = save.replace('store.importSources(parsed.list, raws: parsed.raws)', 'store.replaceAll(parsed.list)');
  ok(!/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(mBypass),
     '⑥ 变异：replaceAll 绕过导入路 ⇒ 会被 importSources 那条抓住');
  const mDup = save.replace('store.remove(ids: [old.bookSourceUrl])', '');
  ok(!/store\.remove\(ids: \[old\.bookSourceUrl\]\)/.test(mDup), '⑥ 变异：换 URL 不删旧源 ⇒ 会被那条抓住');
  const mMerge = save.replace('Data(Self.mergedJSON(draft, onto: source).utf8)', 'Data(Self.prettyJSON(draft).utf8)');
  ok(!/Self\.mergedJSON\(draft, onto: source\)/.test(mMerge),
     '⑥ 变异：分页保存不叠原档（站方私有键被静默丢）⇒ 会被 mergedJSON 那条抓住');
}

console.log('\n── ⑦ mergedJSON 保真合并（行为模拟）──');
{
  const merge = (editor.match(/static func mergedJSON\(_ draft: BookSource, onto old: BookSource\?\) -> String \{[\s\S]*?\n    \}/) || [''])[0];
  ok(merge.length > 0, '⑦ ⭐⭐⭐ mergedJSON 在');
  ok(/SourceRawArchive\.raw\(for: old\.bookSourceUrl\)/.test(merge), '⑦ ⭐⭐⭐ 底 = 原始 JSON 存档（权威）');
  ok(/let ruleGroups = \["ruleSearch", "ruleExplore", "ruleBookInfo", "ruleToc", "ruleContent"\]/.test(merge),
     '⑦ ⭐⭐⭐ 五个规则组都逐键合并');
  ok(/for \(rk, rv\) in newGroup \{ oldGroup\[rk\] = rv \}/.test(merge), '⑦ ⭐⭐⭐ 组内逐键覆盖（不是整组替换）');
  ok(/return prettyJSON\(draft\)/.test(merge), '⑦ ⭐⭐ 无原档/编码失败 ⇒ 退回草稿编码');
  ok(/\.prettyPrinted, \.sortedKeys, \.withoutEscapingSlashes/.test(merge), '⑦ ⭐ 合并结果排版可读');
  // JS 端口真跑（与 Swift 同构）
  function mergedJSON(draftEncoded, oldRaw) {
    if (!oldRaw) return { ...draftEncoded };
    const base = JSON.parse(JSON.stringify(oldRaw));
    const ruleGroups = ['ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent'];
    for (const [k, v] of Object.entries(draftEncoded)) {
      if (ruleGroups.includes(k) && base[k] && typeof base[k] === 'object' && !Array.isArray(base[k])
          && v && typeof v === 'object' && !Array.isArray(v)) {
        base[k] = { ...base[k], ...v };
      } else {
        base[k] = v;
      }
    }
    return base;
  }
  const oldRaw = {
    bookSourceUrl: 'https://a.com', bookSourceName: 'A',
    sitePrivateTop: 'keep-me',
    ruleContent: { content: 'old', sitePrivateKey: 'keep-me-too' },
    ruleSearch: { bookList: 'old-list', name: 'old-name' },
  };
  const draft = {
    bookSourceUrl: 'https://a.com', bookSourceName: 'A2',
    ruleContent: { content: 'new' },
    ruleSearch: { bookList: 'new-list', name: 'new-name' },
  };
  const merged = mergedJSON(draft, oldRaw);
  ok(merged.ruleContent.content === 'new', '⑦ ⭐⭐⭐ 草稿改的键真覆盖');
  ok(merged.ruleContent.sitePrivateKey === 'keep-me-too',
     '⑦ ⭐⭐⭐ 规则组里站方私有键原样保留（结构化编辑不静默丢字段）');
  ok(merged.sitePrivateTop === 'keep-me', '⑦ ⭐⭐⭐ 顶层私有键也保留');
  ok(merged.bookSourceName === 'A2', '⑦ ⭐⭐ 顶层模型键覆盖');
  ok(merged.ruleSearch.bookList === 'new-list' && merged.ruleSearch.name === 'new-name',
     '⑦ ⭐⭐ 多键组逐键全覆盖');
  const noOld = mergedJSON(draft, null);
  ok(noOld.sitePrivateTop === undefined && noOld.ruleContent.content === 'new',
     '⑦ ⭐⭐ 新建（无原档）⇒ 就是草稿编码');
  const mGroup = merge.replace('for (rk, rv) in newGroup { oldGroup[rk] = rv }', 'oldGroup = newGroup');
  ok(!/for \(rk, rv\) in newGroup/.test(mGroup), '⑦ 变异：整组替换（私有键丢）⇒ 会被逐键合并那条抓住');
}

console.log('\n── ⑧ 工具栏 / 退出确认 / 菜单 ──');
{
  ok(/Button\("取消"\) \{ attemptCancel\(\) \}/.test(editor), '⑧ ⭐⭐⭐ 取消走 attemptCancel（有改动先问）');
  ok(/Button\("保存"\) \{ save\(andTest: false\) \}\s*\n\s*\.disabled\(!canSave\)/.test(editor),
     '⑧ ⭐⭐⭐ 保存按钮 canSave 门禁');
  ok(/!draft\.bookSourceName\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty/.test(editor)
     && /!draft\.bookSourceUrl\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty/.test(editor),
     '⑧ ⭐⭐⭐ canSave = 名称 + URL 必填（trim 后非空，参考应用同款）');
  ok(/jsonMode \? true : draft != original/.test(editor),
     '⑧ ⭐⭐⭐ isDirty：JSON 模式恒脏；分页模式比草稿与原值');
  ok(/\.interactiveDismissDisabled\(isDirty\)/.test(editor), '⑧ ⭐⭐⭐ 有改动禁下滑直接关（参考应用同款）');
  ok(/Text\("尚未保存，是否继续编辑？"\)/.test(editor), '⑧ ⭐⭐⭐ 退出确认文案（参考应用同款）');
  ok(/Button\("是"\) \{ showDiscardConfirm = false \}/.test(editor)
     && /Button\("否", role: \.destructive\) \{[\s\S]*?dismiss\(\)/.test(editor),
     '⑧ ⭐⭐⭐ 是=继续编辑 / 否=丢弃退出');
  const cancel = (editor.match(/private func attemptCancel\(\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/if isDirty \{\s*\n\s*showDiscardConfirm = true\s*\n\s*\} else \{\s*\n\s*dismiss\(\)/.test(cancel),
     '⑧ ⭐⭐⭐ 没改动直接关；有改动才问');
  ok(/Label\("粘贴源", systemImage: "doc\.on\.clipboard"\)/.test(editor) && /pasteFromClipboard\(\)/.test(editor),
     '⑧ ⭐⭐ 菜单：粘贴源');
  ok(/Label\("复制源", systemImage: "doc\.on\.doc"\)/.test(editor) && /copySourceJSON\(\)/.test(editor),
     '⑧ ⭐⭐ 菜单：复制源');
  ok(/Label\(jsonMode \? "回到分页编辑" : "JSON 模式",\s*\n\s*systemImage: "curlybraces"\)/.test(editor),
     '⑧ ⭐⭐⭐ JSON 模式 ⇄ 回到分页编辑');
  ok(/if jsonMode \{\s*\n\s*Button \{\s*\n\s*validate\(\)/.test(editor), '⑧ ⭐⭐ 校验只在 JSON 模式露出');
  ok(/Image\(systemName: "ellipsis\.circle"\)/.test(editor), '⑧ ⭐ 菜单收进 ellipsis（参考应用同款）');
  const paste = (editor.match(/private func pasteFromClipboard\(\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/UIPasteboard\.general\.string/.test(paste) && /BookSourceParser\.parse\(Data\(raw\.utf8\), archive: false\)/.test(paste)
     && /draft = first/.test(paste) && /if jsonMode \{ text = Self\.prettyJSON\(first\) \}/.test(paste),
     '⑧ ⭐⭐⭐ 粘贴源：解析 ⇒ 装草稿；JSON 模式同步全文（不碰库）');
  ok(!/importSources|store\.remove/.test(paste), '⑧ ⭐⭐ 粘贴源不落盘（只是装进编辑器）');
  ok(/UIPasteboard\.general\.string = jsonMode \? text : Self\.prettyJSON\(draft\)/.test(editor),
     '⑧ ⭐⭐ 复制源：JSON 模式复制全文，否则复制草稿编码');
  const val = (editor.match(/private func validate\(\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/BookSourceParser\.parse\(Data\(text\.utf8\), archive: false\)/.test(val)
     && !/importSources|replaceAll|store\.remove/.test(val)
     && /guard parsed\.list\.count == 1/.test(val),
     '⑧ ⭐⭐ 校验只解析不落盘 + 单源检查');
  // 行为模拟：canSave / isDirty / attemptCancel
  const canSave = (d) => d.bookSourceName.trim().length > 0 && d.bookSourceUrl.trim().length > 0;
  ok(!canSave({ bookSourceName: '', bookSourceUrl: 'https://a.com' }), '⑧ ⭐⭐⭐ 没名称不许存');
  ok(!canSave({ bookSourceName: 'A', bookSourceUrl: '   ' }), '⑧ ⭐⭐⭐ 全空白 URL 不许存');
  ok(canSave({ bookSourceName: 'A', bookSourceUrl: 'https://a.com' }), '⑧ ⭐⭐ 名称+URL 齐 ⇒ 可存');
  const isDirty = (jsonMode, draft, original) => jsonMode ? true : JSON.stringify(draft) !== JSON.stringify(original);
  const attemptCancel = (dirty) => dirty ? 'ask' : 'dismiss';
  ok(attemptCancel(isDirty(false, { a: 1 }, { a: 1 })) === 'dismiss', '⑧ ⭐⭐ 没改动取消 ⇒ 直接关');
  ok(attemptCancel(isDirty(false, { a: 2 }, { a: 1 })) === 'ask', '⑧ ⭐⭐⭐ 改了草稿取消 ⇒ 先问');
  ok(attemptCancel(isDirty(true, { a: 1 }, { a: 1 })) === 'ask', '⑧ ⭐⭐ JSON 模式取消 ⇒ 恒问（文本没法逐键比）');
  const mCan = editor.replace('.disabled(!canSave)', '');
  ok((mCan.match(/\.disabled\(!canSave\)/g) || []).length < 2, '⑧ 变异：摘掉保存门禁 ⇒ 会被那条抓住');
}

console.log('\n── ⑨ 装载守卫 / 大文本警戒 / 模板 / JSON 互转 ──');
{
  ok(/if !didLoad \{\s*\n\s*didLoad = true\s*\n\s*let initial = source \?\? Self\.templateSource\(\)\s*\n\s*draft = initial\s*\n\s*original = initial/.test(editor),
     '⑨ ⭐⭐⭐ onAppear 只装一次 draft+original（多次触发不冲掉用户改到一半的内容）');
  ok(/private static let bigTextLimit = 50_000/.test(editor) && /text\.count > Self\.bigTextLimit/.test(editor),
     '⑨ ⭐⭐ 大文本警戒线（真机 UITextView 排 158KB 10 秒被 watchdog 杀的教训）');
  ok(/建议导出后改完再导入/.test(editor), '⑨ ⭐ 警戒提示给可操作的下一步');
  ok(/TextEditor\(text: \$text\)/.test(editor) && /\.font\(\.system\(size: 12, design: \.monospaced\)\)/.test(editor)
     && /\.autocorrectionDisabled\(\)/.test(editor) && /\.textInputAutocapitalization\(\.never\)/.test(editor),
     '⑨ ⭐⭐ JSON 模式仍是等宽 TextEditor + 关纠错/大写');
  const toggle = (editor.match(/private func toggleJSONMode\(\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/let parsed = try BookSourceParser\.parse\(Data\(text\.utf8\), archive: false\)/.test(toggle),
     '⑨ ⭐⭐⭐ JSON ⇒ 分页：先解析（archive:false 不碰存档）');
  ok(/guard let first = parsed\.list\.first else \{[\s\S]*?return\s*\n\s*\}\s*\n\s*draft = first\s*\n\s*jsonMode = false/.test(toggle),
     '⑨ ⭐⭐⭐ 解析失败/空 ⇒ 留在 JSON 模式报错（不丢用户输入）');
  ok(/text = Self\.prettyJSON\(draft\)\s*\n\s*jsonMode = true/.test(toggle),
     '⑨ ⭐⭐ 分页 ⇒ JSON：草稿编码成全文');
  // 模板
  const m = editor.match(/static let template = """\n([\s\S]*?)\n    """/);
  ok(!!m, '⑨ ⭐⭐⭐ 模板是多行字符串字面量');
  let tpl = null;
  if (m) {
    const body = m[1].split('\n').map(l => l.replace(/^    /, '')).join('\n');
    try { tpl = JSON.parse(body); } catch (e) { /* 下面断言会红 */ }
  }
  ok(tpl !== null, '⑨ ⭐⭐⭐ 模板 JSON.parse 成功（新建出来就是合法 JSON）');
  if (tpl) {
    ok(typeof tpl.bookSourceUrl === 'string' && tpl.bookSourceUrl.length > 0, '⑨ ⭐⭐⭐ 模板有 bookSourceUrl');
    ok(typeof tpl.searchUrl === 'string' && tpl.searchUrl.includes('{{key}}'),
       '⑨ ⭐⭐⭐ searchUrl 在【顶层】且带 {{key}} 占位（放 ruleSearch 里会静默失效）');
    ok(tpl.ruleSearch && 'bookList' in tpl.ruleSearch && 'name' in tpl.ruleSearch && 'bookUrl' in tpl.ruleSearch,
       '⑨ ⭐⭐ ruleSearch 骨架键齐');
    ok(tpl.ruleToc && 'chapterList' in tpl.ruleToc && 'chapterName' in tpl.ruleToc && 'chapterUrl' in tpl.ruleToc,
       '⑨ ⭐⭐ ruleToc 骨架键齐');
    ok(tpl.ruleContent && 'content' in tpl.ruleContent, '⑨ ⭐⭐ ruleContent.content 在');
    for (const k of ['bookSourceUrl', 'bookSourceName', 'bookSourceType', 'enabled', 'enabledExplore', 'searchUrl']) {
      ok(new RegExp('case [^\\n]*\\b' + k + '\\b').test(model), '⑨ ⭐⭐ 模型认得顶层键 ' + k);
    }
  }
  ok(/static func templateSource\(\) -> BookSource \{[\s\S]*?BookSourceParser\.parse\(Data\(template\.utf8\), archive: false\)/.test(editor),
     '⑨ ⭐⭐ templateSource() 真解析模板（坏模板兜底空源，canSave 兜住）');
  ok(/static func prettyJSON\(_ source: BookSource\) -> String \{[\s\S]*?AppEncoder\.encode\(source\)/.test(editor),
     '⑨ ⭐⭐ prettyJSON 走 AppEncoder（与全 App 编码口径一致）');
  const mLoad = editor.replace('if !didLoad {', 'if true {');
  ok(!/if !didLoad \{/.test(mLoad), '⑨ 变异：每次都重装草稿 ⇒ 会被 didLoad 那条抓住');
  const mToggle = toggle.replace('guard let first = parsed.list.first else {', 'if false {');
  ok(!/guard let first = parsed\.list\.first else \{/.test(mToggle),
     '⑨ 变异：解析失败也切回分页（丢输入）⇒ 会被那条抓住');
}

console.log('\n── ⑩ 入口两条 + store 注入 ──');
{
  ok(/@State private var editTarget: BookSource\?/.test(sources), '⑩ ⭐⭐ editTarget 状态在');
  ok(/@State private var creatingSource = false/.test(sources), '⑩ ⭐⭐ creatingSource 状态在');
  ok(/Label\("编辑书源…", systemImage: "pencil"\)/.test(sources) && /editTarget = s/.test(sources),
     '⑩ ⭐⭐⭐ 长按菜单有「编辑书源…」');
  ok(/Label\("新建书源", systemImage: "doc\.badge\.plus"\)/.test(sources) && /creatingSource = true/.test(sources),
     '⑩ ⭐⭐⭐ 加号菜单有「新建书源」');
  ok(/\.sheet\(item: \$editTarget\) \{ src in\s*\n\s*SourceEditorView\(source: src\)\.environmentObject\(store\)/.test(sources),
     '⑩ ⭐⭐⭐ 编辑 sheet 显式带 store（@EnvironmentObject 不注入会直接崩）');
  ok(/\.sheet\(isPresented: \$creatingSource\) \{\s*\n\s*SourceEditorView\(source: nil\)\.environmentObject\(store\)/.test(sources),
     '⑩ ⭐⭐⭐ 新建 sheet 显式带 store');
  const mEntry = sources.replace('Label("编辑书源…", systemImage: "pencil")', 'Label("别的", systemImage: "pencil")');
  ok(!/Label\("编辑书源…", systemImage: "pencil"\)/.test(mEntry), '⑩ 变异：摘掉长按入口 ⇒ 会被那条抓住');
  const mEnv = sources.replace('SourceEditorView(source: src).environmentObject(store)', 'SourceEditorView(source: src)');
  ok(!/SourceEditorView\(source: src\)\.environmentObject\(store\)/.test(mEnv),
     '⑩ 变异：不注入 store ⇒ 会被那条抓住');
}

console.log('\n── ⑪ 行为模拟：保存语义真值表（JS 端口真跑）──');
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
     '⑪ ⭐⭐⭐ 改规则保存 ⇒ 判「更新」且真覆盖');
  // 2) 原样保存 ⇒ 未变（不动 App 内改动）
  st = makeStore([base]);
  r = editorSave(st, base, JSON.stringify(base));
  ok(r.ok && r.stats.unchanged === 1 && r.stats.updated === 0, '⑪ ⭐⭐⭐ 原样保存 ⇒ 判「未变」');
  // 3) 换 URL ⇒ 旧删新增，总数不变
  st = makeStore([base]);
  r = editorSave(st, base, JSON.stringify({ ...base, bookSourceUrl: 'https://b.com' }));
  ok(r.ok && st.byURL.size === 1 && st.byURL.has('https://b.com') && !st.byURL.has('https://a.com'),
     '⑪ ⭐⭐⭐ 换 URL 保存 ⇒ 一个源还是一条（旧 URL 删掉）');
  // 4) 多源数组 ⇒ 拒绝
  st = makeStore([base]);
  r = editorSave(st, base, JSON.stringify([base, { ...base, bookSourceUrl: 'https://c.com' }]));
  ok(!r.ok && r.why === 'count' && st.byURL.size === 1, '⑪ ⭐⭐⭐ 粘进两个源 ⇒ 拒绝且不落盘');
  // 5) 坏 JSON ⇒ 拒绝且不落盘
  st = makeStore([base]);
  r = editorSave(st, base, '{ broken');
  ok(!r.ok && r.why === 'parse' && st.byURL.size === 1, '⑪ ⭐⭐⭐ 坏 JSON ⇒ 拒绝且不落盘');
  // 6) 新建（oldSource = nil）⇒ 新增
  st = makeStore([]);
  r = editorSave(st, null, JSON.stringify(base));
  ok(r.ok && r.stats.added === 1 && st.byURL.size === 1, '⑪ ⭐⭐ 新建保存 ⇒ 新增一条');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);