#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：翻页必须由柴阅提供**（2026-11-25 改写）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **为什么整条改写**（不是放宽）⭐⭐⭐：
 *   旧版这条门禁钉的是「**我们自己写的**翻页器」
 *   （`PagedChapterPager` / `PagedReaderUI` / `ReaderPageVC` / `useNativePaging` / `onTapZone`）
 *   ⇒ 2026-11-25 那套**整套删掉** ⇒ 翻页由**柴阅的 `ReaderKit` + `PagerView`**负责 ⭐⭐⭐
 *   ⇒ 判据从「我们翻得对」变成「**翻页是柴阅的**」⭐⭐⭐
 *
 * ⭐⭐⭐⭐⭐ **柴阅的翻页方式**（`ChaiyueReaderKit/ReaderStyle.swift` 的 `PageTurnStyle`）⭐⭐⭐⭐⭐：
 *   仿真 curl / 平移 scroll / 滑动 slide / 无动画 none / 上下滚动 vertical ⭐⭐⭐
 *   ⇒ 与我们老的那五种**一一对应** ⇒ 用户的手感不变，但**实现换成柴阅的** ⭐⭐⭐
 *
 * ⭐⭐⭐ 每条断言都要问「把它改坏，它会不会红」⇒ 都能被变异对照证伪 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', 'QiReaderLite');
const PKG = path.join(__dirname, '..', 'LegadoEngine/Sources');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

// ⚠️ 断言前必须剥注释：注释里写一句「不要 xxx」会被当成「有 xxx」⇒ 假绿
const stripComments = (s) => {
  let out = '', i = 0;
  const NL = String.fromCharCode(10);
  while (i < s.length) {
    if (s[i] === '/' && s[i + 1] === '/') { while (i < s.length && s[i] !== NL) i++; continue; }
    if (s[i] === '/' && s[i + 1] === '*') { i += 2; while (i < s.length && !(s[i] === '*' && s[i + 1] === '/')) i++; i += 2; continue; }
    out += s[i++];
  }
  return out;
};

// ── ① ⭐⭐⭐⭐⭐ **我们自研的翻页器必须整套删掉** ⭐⭐⭐⭐⭐
{
  ok(!fs.existsSync(path.join(ROOT, 'Features/Reader/Paging')),
     '① 我们自研的原生分页目录已删');
  ok(!fs.existsSync(path.join(ROOT, 'Features/Reader/ReaderWebView.swift')),
     '① 我们自研的 WebView 阅读页已删');
  // 全 App 不许再有「我们自己翻页」的痕迹
  const leftovers = [];
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      const p = path.join(d, e.name);
      if (e.isDirectory()) { walk(p); continue; }
      if (!e.name.endsWith('.swift')) continue;
      const src = fs.readFileSync(p, 'utf8');
      for (const sym of ['useNativePaging', 'onTapZone', 'chapterTextArrived',
                         'makeContainer(mode:', 'UIPageViewController']) {
        if (src.includes(sym)) leftovers.push(`${sym} @ ${path.relative(ROOT, p)}`);
      }
    }
  };
  walk(ROOT);
  ok(leftovers.length === 0, '① App 侧不再有自研翻页的痕迹',
     leftovers.slice(0, 6).join(' / '));
}

// ── ② ⭐⭐⭐⭐⭐ **柴阅的五种翻页方式都还在**（规格没被改坏）⭐⭐⭐⭐⭐
{
  const style = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReaderKit/ReaderStyle.swift'), 'utf8'));
  for (const [raw, title] of [['curl', '仿真'], ['wave', '水波'], ['scroll', '平移'], ['slide', '滑动'],
                              ['none', '无动画'], ['vertical', '上下滚动']]) {
    ok(new RegExp(`case ${raw}\\b`).test(style), `② 柴阅有翻页方式 ${raw}（${title}）`);
    ok(style.includes(`"${title}"`), `② 翻页方式 ${raw} 的中文名「${title}」在`);
  }
  ok(/public enum PageTurnStyle/.test(style), '② `PageTurnStyle` 是 public（宿主能用）');
}

// ── ③ ⭐⭐⭐⭐⭐ **我们的设置页用柴阅的翻页方式**（不再是那个布尔开关）⭐⭐⭐⭐⭐
{
  const screens = read('Features/Settings/SettingsScreens.swift');
  ok(/PageTurnStyle\.allCases/.test(screens), '③ 设置页列的是柴阅的 `PageTurnStyle.allCases`');
  ok(screens.includes('"reader.pageStyle"'), '③ 设置页写柴阅的键 `reader.pageStyle`');
  ok(!screens.includes('@AppStorage("reader.pageTurn")'), '③ 老的布尔开关 `reader.pageTurn` 已清');
}

// ── ④ ⭐⭐⭐⭐⭐ **柴阅的翻页实现还在包侧**（我们只是接上，不是重写）⭐⭐⭐⭐⭐
{
  for (const f of ['ChaiyueReader/PagerController.swift', 'ChaiyueReader/PageView.swift',
                   'ChaiyueReader/VerticalController.swift']) {
    ok(fs.existsSync(path.join(PKG, f)), `④ 柴阅的 ${path.basename(f)} 在`);
  }
  const kit = fs.readFileSync(path.join(PKG, 'ChaiyueReaderKit/ChapterPaginator.swift'), 'utf8');
  ok(/public/.test(kit), '④ 柴阅的排版内核（ReaderKit）在且是 public');
}

// ── ⑤ ⭐⭐⭐⭐⭐ **阅读界面用的是柴阅的翻页视图** ⭐⭐⭐⭐⭐
{
  const screen = read('Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
  ok(/ReaderContainer\(launch:/.test(screen), '⑤ 宿主打开的是柴阅的 `ReaderContainer`');
  ok(!/UIPageViewController|PageViewController/.test(screen),
     '⑤ 宿主侧不再自己造翻页容器');
}

// ── ⑥ ⭐⭐⭐ **水波不是只加一个 case**：实现、接线、选项顺序都得在 ⭐⭐⭐
{
  const wavePath = path.join(PKG, 'ChaiyueReader/WaveTurnView.swift');
  ok(fs.existsSync(wavePath), '⑥ 水波翻页的实现文件在');
  const wave = fs.existsSync(wavePath) ? stripComments(fs.readFileSync(wavePath, 'utf8')) : '';
  ok(wave.includes('displacementDistortion()'), '⑥ 水波有「波前推挤」（位移滤镜）');
  ok(wave.includes('blendWithMask()'), '⑥ 水波有「波前混合」（遮罩）');
  ok(wave.includes('CADisplayLink(target: self'), '⑥ 水波是逐帧动画（不是一次性的淡入淡出）');
  ok(wave.includes('renderQueue.async'), '⑥ 渲染在后台线程（整屏 3x 每帧回读要几十毫秒，放主线程就只剩 6~7 帧）');
  // ⭐ 下面的断言盯的是「照参考视频量出来的观感」，用压掉空白的源码比对 ⇒ 换行/缩进改了也不会假绿
  const flat = wave.replace(/\s+/g, '');
  ok(flat.includes('letnext=max(shown+1,min(want,producedIndex()))'),
     '⑥ 下一帧 = max(已显示+1, min(时间目标, 已渲染)) ⇒ 渲染快按时间播满，渲染慢播最新一帧，尾巴不丢');
  ok(wave.includes('shown = next'), '⑥ 显示完必须推进已显示帧号（否则永远停在第 1 帧）');
  ok(wave.includes('private let frameCount = 40'), '⑥ 一共 40 帧');
  ok(wave.includes('private let duration: Double = 1.2'), '⑥ 目标时长 1.2 秒（参考视频实测一次 1.1~1.35 秒，不是 0.4 秒）');
  ok(wave.includes('pixelBudget'), '⑥ 渲染像素有预算（不把整屏 3x 全量回读）');
  // ⭐⭐⭐ 方向：参考视频里前进时新页是从**右边**被揭开的（我前三版都做反了）
  ok(flat.includes('forward?0.92-0.54*progress-0.55*rush*rush:0.08+0.54*progress+0.55*rush*rush'),
     '⑥ 前进波前从右侧 0.92 起步往左扫、后退从左侧 0.08 起步往右扫');
  ok(flat.includes('letsgn=forward?1.0:-1.0'), '⑥ 新页露在波前哪一侧由方向决定');
  // ⭐⭐⭐ 位移：波前两侧内容都被吸向波前（旧页、新页各一张位移图，方向相反）
  ok(wave.includes('mapOld') && wave.includes('mapNew'), '⑥ 旧页、新页各一张位移图');
  ok(flat.includes('letshiftOld=-sgn*pullOld*w*nearOld'), '⑥ 旧页内容被吸向波前');
  ok(flat.includes('letshiftNew=sgn*pullNew*w*nearNew'), '⑥ 新页内容被吸向波前（与旧页方向相反）');
  ok(flat.includes('letsettle=1-waveSmoothstep'), '⑥ 末段位移幅度收到 0 ⇒ 末帧就是新页原图');
  const pager = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/PagerController.swift'), 'utf8'));
  ok(pager.split('style == .wave').length - 1 >= 2, '⑥ 点按与拖动两条路都走水波');
  ok(pager.includes('runWave(target:'), '⑥ 翻页控制器真的调水波');
  const settings = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/ReaderSettings.swift'), 'utf8'));
  ok(settings.includes('static let ordered: [PageTurnStyle] = [.curl, .wave, .slide, .scroll, .none, .vertical]'),
     '⑥ 选项顺序 = 仿真 / 水波 / 覆盖 / 平移 / 无 / 滚动');
  const panel = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/StylePanel.swift'), 'utf8'));
  ok(panel.includes('case .wave:'), '⑥ 缩略图预览也认水波（switch 不漏）');
}

// ── ⑦ ⭐⭐⭐ **网页主题（柴阅预设主题）也要有水波**，不能退化成平移 ⭐⭐⭐
{
  const runtime = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderRuntime.swift'), 'utf8'));
  ok(runtime.includes("if (cfg.turn === 'wave') return post('wave'"), '⑦ 网页运行时认「水波」这一档（点按翻页交给原生）');
  ok(runtime.includes("post('wave', { forward: !!forward, to: target })"), '⑦ 水波请求带上目标页号（原生据此让网页滚过去）');
  ok(runtime.includes('.wave.paged #viewport'), '⑦ 水波时正文不被手指拖走');
  ok(runtime.includes('tt.dx'), '⑦ 横向一划也走水波');
  const engine = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderEngine.swift'), 'utf8'));
  ok(engine.includes('settings.pageStyle == .wave ? "wave"'), '⑦ 网页阅读器把水波这一档告诉网页');
  ok(engine.includes('case "wave":'), '⑦ 原生接住网页的水波请求');
  ok(engine.includes('runWave(forward:'), '⑦ 原生真的放水波（旧页盖住 → 网页滚到目标页 → 截新页 → 动画）');
  ok(engine.includes('call("hold", to,'), '⑦ 走仿真那条截图协议：等网页连画两帧回话再截');
  ok(engine.includes('waveCaptured(token:'), '⑦ 收到网页「画好了」才截新页放水波');
  ok(engine.includes('call("land", to)'), '⑦ 水波放完才让网页落地（截图期间是 quiet）');
  ok(engine.includes('WaveTurnView('), '⑦ 网页路径复用同一个水波动画');
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}\n`);
process.exit(fail === 0 ? 0 : 1);
