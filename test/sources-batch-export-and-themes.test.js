#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批量选中导出 + 两套内置主题包 + 筛选条不再跳中间**（2026-12-05）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/sources-batch-export-and-themes.test.js
 *
 * **用户报的三件事**：
 *   ① 「平台切换的时候筛选按钮跳中间去了」
 *      ⇒ 加载中那个分支是 `Spacer().overlay(转圈)` ⇒ ZStack 里没撑开高度 ⇒ 外层把它垂直居中
 *      ⇒ 修法：list 加 `maxHeight: .infinity`
 *   ② 「书源设置里加个批量选中导出功能」
 *   ③ 「阅读主题完善一下，蜡笔小新和海贼王没内置进去」
 *      ⇒ 柴阅的 onepiece / shinchan 两个预设**仓库里从来没放包** ⇒ 现在按柴阅的包格式现做两份
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const presets = read('LegadoEngine/Sources/ChaiyueReader/ReaderThemePresets.swift');

console.log('\n── ① 筛选条不许再跳到中间 ──');
{
  ok(/list\s*\n\s*\.frame\(maxWidth: \.infinity, maxHeight: \.infinity\)/.test(explore),
     '① ⭐⭐⭐ list 必须把高度撑满（否则加载中那个 Spacer 分支会让 ZStack 塌成胶囊高 ⇒ 被外层居中）');
  const m1 = explore.replace('.frame(maxWidth: .infinity, maxHeight: .infinity)', '');
  ok(!/list\s*\n\s*\.frame\(maxWidth: \.infinity, maxHeight: \.infinity\)/.test(m1),
     '① 变异：摘掉撑满 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 书源「批量选中导出」──');
{
  ok(/@State private var selecting = false/.test(sources) && /@State private var selectedURLs: Set<String> = \[\]/.test(sources),
     '② 有选择模式状态');
  ok(/Label\("批量选择导出", systemImage: "checklist"\)/.test(sources),
     '② ⭐ 菜单里有入口');
  ok(/Image\(systemName: selectedURLs\.contains\(s\.bookSourceUrl\)\s*\n\s*\? "checkmark\.circle\.fill" : "circle"\)/.test(sources),
     '② ⭐ 行左侧有勾选圈');
  ok(/if selecting \{[\s\S]{0,260}?selectedURLs\.insert\(s\.bookSourceUrl\)/.test(sources),
     '② ⭐ 选择模式下点行 = 勾选（不再进详情面板）');
  ok(/\.safeAreaInset\(edge: \.bottom\) \{[\s\S]{0,80}?if selecting \{ selectionBar \}/.test(sources),
     '② ⭐ 底栏（只在选择模式出现）');
  ok(/Text\("导出 \\\(selectedURLs\.count\) 个"\)/.test(sources),
     '② ⭐ 导出按钮带已选个数');
  ok(/private func exportSelected\(\)/.test(sources)
     && /SourceRawArchive\.raw\(for: s\.bookSourceUrl\)/.test(sources)
     && /AppEncoder\.encode\(picked\)/.test(sources)
     && /ShareSheet\(items: \[u\]\)/.test(sources),
     '② ⭐⭐ 导出：优先原始 JSON（字段全）→ 退回编码器 → 系统分享面板');
  ok(/\.disabled\(selectedURLs\.isEmpty\)/.test(sources),
     '② 没选时不能导出');
  const m2 = sources.replace('private func exportSelected() {', 'private func exportSelected_disabled() {');
  ok(!/private func exportSelected\(\) \{/.test(m2), '② 变异：摘掉导出 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 蜡笔小新 / 海贼王 两套主题包必须内置 ──');
{
  const dir = path.join(ROOT, 'QiReaderLite/Resources/ChaiyueThemes.bundle/Themes');
  for (const [id, name, paper, ink, accent] of [
    ['onepiece', '海贼王', 'FAF3E6', '3A3028', 'A84534'],
    ['shinchan', '蜡笔小新', 'FFF8E9', '35323A', 'B84539'],
  ]) {
    const p = path.join(dir, id + '.chaiyuetheme');
    ok(fs.existsSync(p), `③ ⭐⭐⭐ ${name} 的包在（${id}.chaiyuetheme）`);
    if (!fs.existsSync(p)) continue;
    const py = `import zipfile,json,sys
z=zipfile.ZipFile(sys.argv[1])
names=z.namelist()
m=json.loads(z.read('theme.json'))
css=z.read('style.css').decode()
print('|'.join(names))
print(m.get('id'), m.get('mode'))
print(css.upper())`;
    let out = '';
    try { out = execFileSync('python3', ['-c', py, p], { encoding: 'utf8' }); } catch (e) { out = ''; }
    const lines = out.split('\n');
    ok(/theme\.json/.test(lines[0]) && /style\.css/.test(lines[0])
       && /page\.html/.test(lines[0]) && /script\.js/.test(lines[0]),
       `③ ⭐ ${name} 包里四个文件齐全（theme.json / style.css / page.html / script.js）`);
    ok(new RegExp('^' + id + ' web$').test((lines[1] || '').trim()),
       `③ ⭐ ${name} 的 theme.json：id = ${id}、mode = web`);
    ok(lines.slice(2).join('\n').includes(paper) && lines.slice(2).join('\n').includes(ink)
       && lines.slice(2).join('\n').includes(accent),
       `③ ⭐⭐ ${name} 的纸色/字色/点缀色与预设一致（#${paper} / #${ink} / #${accent}）`);
  }
  // 预设清单里这两个 id 必须还在（包是靠它被认出来的）
  ok(/id: "onepiece"/.test(presets) && /id: "shinchan"/.test(presets),
     '③ 预设清单里 onepiece / shinchan 都在');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
