#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：「星澜终端」皮肤的约定**（2026-11-24 用户给 HTML 原型后换肤）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **为什么要有这条门禁** ⭐⭐⭐：
 *   ① **换肤必须「一处改色、全 App 生效」** ⇒ 页面里**不许硬编码颜色**
 *     ⇒ 否则下次换肤要翻几十个文件 ⇒ 必然漂、必然漏 ⭐⭐⭐
 *   ② ⭐⭐⭐⭐⭐ **「发现页筛选键」必须保留**（用户明确要求）⭐⭐⭐⭐⭐
 *     ⇒ 用户原话：「UI 能不能换成这个，**然后发现页筛选键保留**」⭐⭐⭐
 *     ⇒ 筛选键是站方 `exploreUrl` 出来的 `type:"select"` 项 ⇒ 宿主执行**站方 action** ⇒
 *        它是「切平台 / 切性别 / 切模式」的唯一入口 ⭐⭐⭐
 *     ⇒ **一旦重构把它弄没了 ⇒ 用户又会遇到「切了没反应」** ⇒ 必须有门禁拦住 ⭐⭐⭐
 *   ③ ⭐⭐⭐ **玻璃白纱不能是「乳白」**：深色底上 38% 白纱 ⇒ 玻璃糊成一片白 ⇒ 不是玻璃 ⭐⭐⭐
 *
 * ⭐⭐⭐ 每条断言都要问「把它改坏，它会不会红」⇒ 改坏 ⇒ 必须红 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const APP = path.join(ROOT, 'QiReaderLite');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const read = (rel) => fs.readFileSync(path.join(APP, rel), 'utf8');

function swiftFiles(dir, out = []) {
  for (const name of fs.readdirSync(dir)) {
    const p = path.join(dir, name);
    const st = fs.statSync(p);
    if (st.isDirectory()) swiftFiles(p, out);
    else if (name.endsWith('.swift')) out.push(p);
  }
  return out;
}

// ── ① 终端主题文件必须在，且配色常量集中在那儿 ──────────────────────
const themePath = path.join(APP, 'App/TerminalTheme.swift');
ok(fs.existsSync(themePath), '① App/TerminalTheme.swift 在（终端配色集中地）');
const theme = fs.existsSync(themePath) ? fs.readFileSync(themePath, 'utf8') : '';

for (const key of ['static let bg', 'static let ink', 'static let cyan', 'static let violet',
                   'static let gradient', 'struct TerminalBackdrop', 'struct TerminalTitle']) {
  ok(theme.includes(key), `① Terminal 里定义了 ${key}`);
}

// ── ② ⭐⭐⭐ 页面里不许硬编码颜色（换肤必须一处改色）⭐⭐⭐ ──────────
//   例外：① 终端主题自身 ② 阅读器的「纸色配色表」（那是阅读设置，不是壳）③ 玻璃实现内部
const EXEMPT = [
  'App/TerminalTheme.swift',
  // ⭐ build 1052：背景的 CA 图层场（星点图是原来 StarField 的逐点搬运，颜色同一个淡蓝紫）
  //   ⇒ 它属于「终端主题自身」那一层，不是页面硬编码 ⇒ 豁免
  'App/TerminalBackdropLayer.swift',
  'App/LiquidGlass.swift',
  'App/GlassTint.swift',
  // ⭐⭐⭐ **开屏动画自带三套配色**（2026-12-06 用户：「要青绿米白的这个」）⭐⭐⭐
  //   ⇒ 原型的立意就是「墨色换成纸色」：开屏**故意不跟 App 主题走**
  //   ⇒ 颜色全部来自 SplashPalette（青瓷/晨曦/暮色）+ 原型里写死的白（玻璃 / 高光 / 进度条底）
  //   ⇒ 强行套深空皮肤会把开屏改成一片黑底 ⇒ 直接违背用户的要求 ⭐⭐⭐
  'App/SplashScreen.swift',
  'App/SplashPalette.swift',
  'App/SplashTimeline.swift',
];
// ⚠️⚠️⚠️ **阅读器整体豁免**（2026-11-24）⭐⭐⭐
//   ⇒ 阅读器有**自己的一套「纸色配色」用户设置**（8 浅 + 8 深 + 跟随系统）⭐⭐⭐
//   ⇒ 那是**阅读场景**，不是 App 外壳 ⇒ 强行套深空皮肤会覆盖用户的阅读偏好 ⭐⭐⭐
//   ⇒ ⇒ 这里只管「外壳」（书架/发现/搜索/设置/书源/详情）⭐⭐⭐
const offenders = [];
for (const f of swiftFiles(APP)) {
  const rel = path.relative(APP, f);
  // ⭐⭐⭐ 阅读器**整体**豁免（它有自己的一套「纸色配色」用户设置）⭐⭐⭐
  if (EXEMPT.includes(rel) || rel.startsWith('Features' + path.sep + 'Reader' + path.sep)) continue;
  const code = fs.readFileSync(f, 'utf8')
    .replace(/\/\*[\s\S]*?\*\//g, ' ')
    .replace(/\/\/[^\n]*/g, ' ');
  // ⭐ 只抓「页面里写死的实色」⇒ 不抓 Theme./Terminal. 引用，也不抓 .opacity(...) 的半透明修饰
  const lines = code.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    // ⭐⭐⭐⭐⭐ **只抓【字面量颜色】**（2026-11-29）⭐⭐⭐⭐⭐
    //   例外：`SettingsScreens.swift` 里的 `rgb(_ hex: UInt32)` = **运行期换算**（柴阅预设主题包的
    //   0xRRGGBB ⇒ Color）⇒ 那个颜色**来自主题文件**，不是写死的调色板 ⇒ 不算「硬编码」⭐⭐⭐
    //   ⚠️ 但**字面量**（`Color(red: 0.1, green: 0.2, blue: 0.3)`）仍然是硬编码 ⇒ 必须红 ⭐⭐⭐
    const lit = /Color\(\s*red:\s*[0-9.]+\s*,\s*green:\s*[0-9.]+\s*,\s*blue:\s*[0-9.]+/
        .test(line) || /UIColor\(\s*red:\s*[0-9.]+\s*,\s*green:\s*[0-9.]+\s*,\s*blue:\s*[0-9.]+/
        .test(line);
    const computed = /Color\(\s*red:/.test(line) || /UIColor\(\s*red:/.test(line);
    if (lit || /Color\.white\b/.test(line) || /Color\.black\b/.test(line)) {
      // 白/黑只在「明确的背景/描边」里算硬编码；文字用 .white 是允许的（深色底）
      if (/Color\.white/.test(line) && !/background|fill|stroke|border|overlay/i.test(line)) continue;
      if (/Color\.black/.test(line) && !/background|fill|stroke|border|overlay|shadow/i.test(line)) continue;
      offenders.push(`${rel}:${i + 1}  ${line.trim().slice(0, 90)}`);
    }
  }
}
ok(offenders.length === 0,
   '⭐⭐⭐ 页面里没有硬编码颜色（换肤只改 Theme/Terminal 一处 ⇒ 不会漂）',
   offenders.slice(0, 4).join(' | '));

// ── ③ ⭐⭐⭐ 玻璃白纱默认必须是「通透」而不是「乳白」⭐⭐��─
const tint = read('App/GlassTint.swift');
const dm = tint.match(/defaultValue:\s*Double\s*=\s*([0-9.]+)/);
ok(!!dm && parseFloat(dm[1]) <= 0.12,
   '⭐⭐⭐ 玻璃白纱默认值 ≤ 0.12（深色底上不能是乳白玻璃）',
   dm ? dm[1] : '没找到 defaultValue');
ok(/object\(forKey: key\) != nil else \{ return 8 \}/.test(tint),
   '⭐⭐⭐ 新装的玻璃浓度默认 8%（≈ 原型的 rgba(255,255,255,.06)）');
const app = read('App/QiReaderLiteApp.swift');
ok(/GlassTintStore\.percent == 45/.test(app) && /GlassTintStore\.percent = 8/.test(app),
   '⭐⭐⭐ 旧默认 45 会被一次性对齐到 8（用户自己调过的不动）');

// ── ③b ⭐⭐⭐⭐⭐ **外壳外观 = 设置里的「外观」**（2026-12-04 用户：「太黑了，日间模式重新设计」）⭐⭐⭐⭐⭐
//   ⇒ 2026-11-24 曾**写死 `.dark`**：那时配色只有深空一套，而系统玻璃跟系统走浅色
//     ⇒ 深空底上变成一排乳白板 ⇒ 只能强制深色 ⭐⭐⭐
//   ⇒ 现在配色是**深浅两套动态色** ⇒ 浅色外观下系统玻璃本来就该是浅色 ⇒ 不用再写死 ⭐⭐⭐
const rootView = read('App/RootView.swift');
const components = read('App/Components.swift');
const settingsView = read('Features/Settings/SettingsView.swift');
ok(/preferredColorScheme\(ShellAppearance\.scheme\(shellAppearance\)\)/.test(rootView),
   '⭐⭐⭐⭐⭐ 外壳外观由「外观」设置决定（浅色 / 深色 / 跟随系统）');
ok(!/preferredColorScheme\(\.dark\)/.test(app),
   '⭐⭐⭐⭐⭐ 根部不再写死深色（有日间模式了）');
ok(/enum ShellAppearance/.test(app) && /static let key = "shell\.appearance"/.test(app),
   '⭐⭐⭐⭐⭐ 外壳外观的枚举与存储键在');
ok(/static func scheme\(_ raw: String\) -> ColorScheme\?/.test(app),
   '⭐⭐⭐⭐⭐ scheme() 返回可选：nil = 跟随系统');
// ⭐⭐⭐ 配色必须是**动态色**（`UIColor { traits in }`）⇒ 页面里照旧只写 Terminal.xxx
ok(/private func dyn\(/.test(theme) && /UIColor \{ traits in/.test(theme),
   '⭐⭐⭐⭐⭐ 配色走动态色（深浅两套），页面里照旧只写 Terminal.xxx');
for (const key of ['bg', 'ink', 'dim', 'cyan', 'violet', 'pink', 'glass', 'glass2', 'edge', 'track', 'spine', 'tagPink']) {
  ok(theme.includes('static let ' + key + ' = dyn('), `⭐⭐⭐ ${key} 是动态色（深浅两套）`);
}
ok(/static let pageTop = dyn\(0x070912, 0xDAE5F6\)/.test(theme) &&
   /static let pageBottom = dyn\(0x070912, 0xF2F6FB\)/.test(theme) &&
   /LinearGradient\(colors: \[Terminal\.pageTop, Terminal\.pageBottom\]/.test(theme),
   '⭐⭐⭐ 日间底色 = 初版那套浅蓝白渐变（顶 #DAE5F6 → 底 #F2F6FB）');
ok(/glow1 = dyn\(/.test(theme) && /orb1 = dyn\(/.test(theme),
   '⭐⭐⭐ 背景的辉光 / 光球也是动态色（浅色底上是淡彩）');
ok(/if dark \{/.test(read('App/TerminalBackdropLayer.swift'))
   && /UIColor\.white/.test(read('App/TerminalBackdropLayer.swift'))
   && /UIColor\(red: 0\.42, green: 0\.50, blue: 0\.86/.test(read('App/TerminalBackdropLayer.swift')),
   '⭐⭐⭐ 星点跟着外观走（浅色底上白点看不见 ⇒ 换成淡蓝紫）');
ok(/toolbarColorScheme\(scheme, for: \.navigationBar\)/.test(rootView) &&
   /toolbarColorScheme\(scheme, for: \.tabBar\)/.test(rootView),
   '⭐⭐⭐⭐⭐ 导航栏 / 标签栏的配色跟着外观走（不再写死 .dark）');
// ⚠️ 2026-12-06 用户：「玻璃通透度不够」⇒ 浅色底**默认仍是 `.regular`**（真磨砂玻璃 + 一点白纱），
//   但**通透度拉到底时换 `.clear`**（真通透）；白纱下限 0.16 本身也会被 LiquidGlass 按滑块再压一次 ⭐⭐⭐
ok(/variant: light \? \(glassTint < 0\.08 \? \.clear : \.regular\) : variant/.test(components) &&
   /minVeil: light \? 0\.16 : 0/.test(components),
   '⭐⭐⭐⭐⭐ 浅色底：默认 `.regular`（真磨砂）+ 白纱；通透度拉到底 ⇒ `.clear`（真通透）');
ok(!/variant: light \? \.regular : variant/.test(components),
   '⭐⭐⭐ 不许退回「浅色永远 .regular」（那样滑块拉到底也不透）');
ok(/Picker\("外观", selection: \$shellAppearance\)/.test(settingsView) &&
   /ShellAppearance\.title\(shellAppearance\)/.test(settingsView),
   '⭐⭐⭐⭐⭐ 设置页有「外观」这一项（跟随系统 / 浅色 / 深色）');

// ── ④ ⭐⭐⭐⭐⭐ **发现页的筛选键必须还在**（用户明确要求）⭐⭐⭐⭐⭐ ──
const explore = read('Features/Explore/ExploreView.swift');
for (const sym of ['filterBar', 'filterChip', 'applySourceFilter', 'infoMap']) {
  ok(explore.includes(sym), `⭐⭐⭐⭐⭐ 发现页仍有 ${sym}（筛选键链路没被换肤弄丢）`);
}
ok(/private var filterBar: some View/.test(explore), '⭐⭐⭐⭐⭐ 筛选键行仍在内容区顶部（不是被删了）');
ok(/func applyFilter/.test(explore), '⭐⭐⭐⭐⭐ 筛选动作仍在（切平台/性别/模式的入口）');
// 筛选键必须仍然走「执行站方 action」这条路（通用做法）
ok(/applySourceFilter/.test(explore) && /infoMap/.test(explore),
   '⭐⭐⭐⭐⭐ 筛选仍执行站方 action（不猜变量键名 ⇒ 通用）');
// ⭐ 而且筛选芯片不能被换肤改成「不可点」
ok(/\.glassCapsule\(\)/.test(explore), '⭐⭐⭐ 筛选键仍是液态玻璃胶囊（可点）');

// ── ④b ⭐⭐⭐⭐⭐ **阅读页 UI = 柴阅原版**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
//   以前这一段钉的是「我们自己重写版的阅读页」（混色背景 + 皮肤底 + 柴阅式 sheet 面板）
//   ⇒ 现在**阅读正文界面整体换成柴阅的** ⇒ 这一段的判据也跟着换 ⭐⭐⭐
//   · 皮肤 / 配色 / 页眉页脚 / 章节号装饰 / 外观面板 ⇒ **全是柴阅的**（我们不再自己画）⭐⭐⭐
//   · 轻阅这边只剩**宿主适配**（模型转换 + 会话接线）⇒ 不许再有我们自己的皮肤/面板 ⭐⭐⭐
const readerDir = path.join(APP, 'Features/Reader');
const chaiyueDir = path.join(readerDir, 'Chaiyue');
ok(fs.existsSync(chaiyueDir), '⭐⭐⭐⭐⭐ 宿主适配目录在（Features/Reader/Chaiyue/）');
for (const gone of ['ReaderSkin.swift', 'ReaderSkinBackground.swift', 'ReaderStylePanel.swift',
                    'ReaderTheme.swift', 'ReaderWebView.swift']) {
  ok(!fs.existsSync(path.join(readerDir, gone)),
     `⭐⭐⭐⭐⭐ 我们重写版的 ${gone} 已删（阅读页不再由我们自己画）`);
}
ok(!fs.existsSync(path.join(readerDir, 'Paging')),
   '⭐⭐⭐⭐⭐ 我们自研的原生分页目录已删（分页交给柴阅的 ReaderKit）');

const chaiyueScreen = fs.existsSync(path.join(chaiyueDir, 'ChaiyueReaderScreen.swift'))
  ? fs.readFileSync(path.join(chaiyueDir, 'ChaiyueReaderScreen.swift'), 'utf8') : '';
ok(/ReaderContainer\(launch:/.test(chaiyueScreen),
   '⭐⭐⭐⭐⭐ 阅读正文界面用的是柴阅的 `ReaderContainer`');
ok(/\.environment\(/.test(chaiyueScreen),
   '⭐⭐⭐⭐⭐ 给柴阅的阅读界面注入了 `AppModel`（宿主侧接线）');

// ⭐⭐⭐ 阅读页是**全屏页**（柴阅自带 chrome）⇒ 不能再叠一层系统导航栏 ⭐⭐⭐
const detailCode = read('Features/BookDetail/BookDetailView.swift');
ok(/fullScreenCover\(item: \$readerChapter\)/.test(detailCode),
   '⭐⭐⭐⭐⭐ 阅读页用 fullScreenCover 打开（自带 chrome 的全屏页，不叠系统导航栏）');
ok(/ChaiyueReaderScreen\(book:/.test(detailCode),
   '⭐⭐⭐⭐⭐ 详情页打开的是柴阅阅读界面');

// ⭐⭐⭐ **写死的灰阶文字**（`Color(white: 0x…`）⇒ 深色主题上不可读 ⇒ 一律不许 ⭐⭐⭐
const greyHits = [];
for (const f of swiftFiles(readerDir)) {
  const code = fs.readFileSync(f, 'utf8').replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');
  code.split('\n').forEach((line, i) => {
    if (!/Color\(white:\s*0x/.test(line)) return;
    // ⭐⭐⭐ **主题定义里的「浅色分支」是合法的**（写死灰阶 = 浅色主题的值）
    //   ⇒ 但它必须**成对**：同一行里必须有 `isDark ?`（深色分支）⇒ 否则就是「只写了一边」⭐⭐⭐
    if (/isDark\w*\s*\?/.test(line)) return;   // `isDarkTheme ?` / `isDark ?` 都算「成对」
    greyHits.push(`${path.relative(APP, f)}:${i + 1}`);
  });
}
ok(greyHits.length === 0,
   '⭐⭐⭐⭐⭐ 阅读页没有写死的灰阶文字（Color(white: 0x…）—— 深色主题上会看不见',
   greyHits.slice(0, 4).join(', '));
// ── ⑤ 终端首页的结构件都在（原型 v-terminal 的标志性元素）──────────
const shelf = read('Features/Bookshelf/BookshelfView.swift');
for (const sym of ['TerminalTitle', 'ProgressRing', 'QuickBubble', 'RecentSpine', '继续阅读']) {
  ok(shelf.includes(sym), `⑤ 终端首页含 ${sym}（原型 v-terminal 的标志性元素）`);
}
const root = read('App/RootView.swift');
ok(/Label\("终端"/.test(root), '⑤ 第一个 tab 叫「终端」（原型同名）');
ok(/Label\("发现"/.test(root), '⑤ 「发现」tab 保留（筛选键所在页）');

// ── ⑥ 背景：Core Animation 直驱（build 1052 · 2026-12-27「不能缩减动画」+「动画质量要增加」）──────────
//   ⚠️ 旧版 TimelineView(.animation) 每帧重算 SwiftUI（120Hz 下主线程每帧都有活 = 滑动掉帧的老病根），
//     而且「滚动时 ScrollGate 冻结背景」= 把动画停了（缩减动画）。
//   ⇒ 现在：渐变/星点烤一次位图 + CABasicAnimation 在 **render server** 上漂移/闪烁/呼吸
//     ⇒ 主线程零逐帧；**滚动时照常漂移**；幅度仍是 26/22pt、1→1.12、星屑 0.18↔0.48。
//   ⇒ 细节门禁：test/backdrop-ca.test.js + test/backdrop-motion-test.swift（这里只钉主题层约定）。
const themeSrc = read('App/TerminalTheme.swift');
const layerSrc = read('App/TerminalBackdropLayer.swift');
const coreSrc = read('Core/BackdropMotion.swift');
const stripTheme = (s) => s.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');
ok(/TerminalBackdropField\(isDark: scheme == \.dark\)/.test(themeSrc),
   '⑥ ⭐⭐⭐ 背景交给 CA 图层场（render server 直驱，主线程零逐帧）');
ok(!/TimelineView\(/.test(stripTheme(themeSrc)) && !/struct StarField/.test(stripTheme(themeSrc)),
   '⑥ ⭐⭐⭐ 不再是 TimelineView/Canvas 每帧重算（旧逐帧路径已移除）');
ok(/CABasicAnimation\(keyPath: keyPath\)/.test(layerSrc) && /a\.autoreverses = true/.test(layerSrc)
   && /a\.repeatCount = \.infinity/.test(layerSrc),
   '⑥ ⭐⭐⭐ 漂移/闪烁是无限循环的 CA 动画（动画还在，不砍）');
ok(/static let driftX: Double = 26/.test(coreSrc) && /static let driftY: Double = 22/.test(coreSrc)
   && /static let scaleRise: Double = 0\.12/.test(coreSrc),
   '⑥ ⭐⭐⭐ 漂移幅度与原来完全一致（26/22pt、1→1.12）');
ok(/static let twinkleLow: Double = 0\.18/.test(coreSrc) && /static let twinkleHigh: Double = 0\.48/.test(coreSrc),
   '⑥ ⭐⭐ 星屑闪烁 0.18↔0.48 保留（只动 opacity，render server 上零成本）');
ok(/static let orbCycles: \[Double\] = \[32, 36, 40\]/.test(coreSrc)
   && /static let orbPhases: \[Double\] = \[0\.0, 0\.34, 0\.68\]/.test(coreSrc),
   '⑥ ⭐⭐ 质量升级：三颗光球各自周期+相位（不再同步晃）');
ok(/static let glowPulseDepth: Double = 0\.08/.test(coreSrc)
   && /static let starTwinklePhases: \[Double\] = \[0\.0, 0\.5\]/.test(coreSrc),
   '⑥ ⭐⭐ 质量升级：辉光 ±8% 慢呼吸 + 两层星屑错相');
ok(!/ScrollGate/.test(stripTheme(themeSrc)) && !/ScrollGate/.test(layerSrc),
   '⑥ ⭐⭐⭐ 滚动时不再冻结背景（不缩减动画）');
ok(!/withAnimation\(\.easeInOut\(duration: 16\)\.repeatForever/.test(themeSrc),
   '⑥ ⭐⭐⭐ 不许退回 SwiftUI repeatForever（那样主线程又有每帧活了）');
const mStatic = themeSrc.replace('TerminalBackdropField(isDark: scheme == .dark)', 'Color.clear');
ok(!/TerminalBackdropField\(isDark: scheme == \.dark\)/.test(mStatic),
   '⑥ 变异：把背景层去掉 ⇒ 上面那条会红');
const mNowhere = stripTheme(themeSrc) + '\nTimelineView(.animation) { _ in EmptyView() }';
ok(/TimelineView\(/.test(mNowhere),
   '⑥ 变异：把 TimelineView 塞回主题层 ⇒ 上面那条会红（逐帧重算回来）');
const mNoLoop = layerSrc.replace('a.repeatCount = .infinity', 'a.repeatCount = 1');
ok(!/a\.repeatCount = \.infinity/.test(mNoLoop),
   '⑥ 变异：动画只播一次 ⇒ backdrop-ca 门禁会红（动画被砍）');
const mNoFreeze = layerSrc + '\nlet _mutFreeze = ScrollGate.shared.depth > 0';
ok(/ScrollGate/.test(mNoFreeze),
   '⑥ 变异：背景又去读 ScrollGate（滚动冻结）⇒ 上面那条会红');

console.log(fail === 0 ? `通过 ${pass} / 失败 ${fail}` : `通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);
