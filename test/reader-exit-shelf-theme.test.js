#!/usr/bin/env node
/**
 * ===== 门禁：① 引擎叫「流光引擎」 ② 日夜切换两个方向都有动画 ③ 退出问是否加入书架 =====
 *
 * ① 引擎名（2026-12-10 用户：「把 app 里关于柴阅和别的引擎的字样去掉，引擎名称改成流光引擎」）
 *   ⇒ 扫全 App 的【字符串字面量】：不许再出现 柴阅 / Chaiyue / Legado / 六阅
 *   ⇒ **唯一例外**：设置页「开源许可」那一行 —— GPL-3.0 §5 要求派生物标注原作（删了就是违反许可证）
 *
 * ② 日夜切换动画（用户：「现在只有日间切到夜间有，夜间切到日间没有动画」）
 *   ⇒ 根因：AppearanceStore 拿【窗口】的 trait 比 before/after，
 *     而阅读器的深浅是 SwiftUI `.preferredColorScheme` 施加在阅读器那一层 ⇒ 窗口永远不变
 *     ⇒ 一个方向 before == after ⇒ 直接跳过动画
 *   ⇒ 正解：before/after 按【阅读器自己那一层】的外观算 ⇒ 两个方向都动
 *
 * ③ 退出阅读弹「是否加入书架」（用户：「退出阅读要弹出是否加入书架，加入书架后要保存阅读进度」）
 *   ⇒ 文字页 + 漫画页都要有；加入后写回进度
 *
 * 跑法：node test/reader-exit-shelf-theme.test.js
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

const NAMES = ['柴阅', 'Chaiyue', 'Legado', '六阅'];

/** 扫目录下的 .swift：找【字符串字面量】里出现引擎名的地方（注释不算） */
function scanStrings(dir, out = []) {
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name);
    const st = fs.statSync(full);
    if (st.isDirectory()) { scanStrings(full, out); continue; }
    if (!name.endsWith('.swift')) continue;
    const lines = fs.readFileSync(full, 'utf8').split('\n');
    lines.forEach((line, i) => {
      const quoted = line.match(/"[^"]*"/g) || [];
      quoted.forEach((seg) => {
        for (const n of NAMES) {
          if (seg.includes(n)) out.push({ file: path.relative(ROOT, full), line: i + 1, name: n, seg });
        }
      });
    });
  }
  return out;
}

console.log('\n── ① 引擎名统一叫「流光引擎」──');
{
  const hits = scanStrings(path.join(ROOT, 'QiReaderLite'));
  // ★ 例外 1：GPL-3.0 §5 要求的署名（设置页「开源许可」那一行）
  // ★ 例外 2：AppPaths 里的 "ChaiyueReader" 是【磁盘目录名】⇒ 改名会让用户已有的书架/书源找不到 ⇒ 不动
  const allowed = hits.filter((h) => h.seg.includes('GPL-3.0') || (h.file.endsWith('AppPaths.swift') && h.seg === '"ChaiyueReader"'));
  const bad = hits.filter((h) => !allowed.includes(h));
  ok(bad.length === 0, '① 用户可见字符串里没有别的引擎名（留了 ' + allowed.length + ' 处：GPL 署名/磁盘目录名）',
     bad.slice(0, 4).map((h) => h.file + ':' + h.line + ' ' + h.seg).join(' | '));
  ok(/流光引擎/.test(read('QiReaderLite/Core/EngineBackend.swift')), '① 引擎的显示名是「流光引擎」');
  ok(/流光引擎/.test(read('QiReaderLite/Features/Settings/SettingsView.swift')), '① 设置页的引擎信息写的是「流光引擎」');
  ok(/\[流光阅读器\]/.test(read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift')),
     '① 阅读器日志前缀是「[流光阅读器]」');
}

console.log('\n── ② 日夜切换：两个方向都要有动画 ──');
{
  const app = read('LegadoEngine/Sources/ChaiyueReader/Shims/AppearanceStore.swift');
  ok(/let before = Self\.readerStyle\(oldMode\)/.test(app), '② before 按阅读器自身的外观算');
  ok(/let after = Self\.readerStyle\(newMode\)/.test(app), '② after 按阅读器自身的外观算');
  ok(!/let before = window\.traitCollection\.userInterfaceStyle/.test(app),
     '② 不许再拿【窗口】的 trait 当 before（窗口永远不变 ⇒ 一个方向没动画）');
  ok(/mode == \.light \? \.light : \.dark/.test(app), '② 判定口径与宿主的 .preferredColorScheme 一致（自动按深色）');
}

console.log('\n── ③ 退出阅读弹「是否加入书架」──');
{
  for (const f of ['QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift',
                   'QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift']) {
    const src = read(f);
    const name = path.basename(f);
    ok(/\.alert\("加入书架"/.test(src), '③ ' + name + ' 退出时弹「加入书架」');
    ok(/library\.add\(book\)/.test(src), '③ ' + name + ' 选「加入」会真的加进书架');
    ok(/writeBackProgress\(to: library\)/.test(src), '③ ' + name + ' 退出时写回阅读进度');
    ok(/library\.contains\(book\)/.test(src), '③ ' + name + ' 已经在书架上的不打扰');
  }
}

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail === 0 ? 0 : 1);
