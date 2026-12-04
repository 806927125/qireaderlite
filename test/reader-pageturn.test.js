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
  const WS = new RegExp('[' + String.fromCharCode(32, 9, 13, 10) + ']+', 'g');
  const flat = wave.replace(WS, '');
  // ⭐⭐⭐ 位移必须走 CPU 逐像素：build382 用 CIDisplacementDistortion，真机录屏逐帧量出来位移全是 0
  //         （旧页在波前左侧 70/130/200/300px 的块匹配位移都是 0）⇒ 画面只剩一道软边擦除，没有波纹
  ok(!wave.includes('displacementDistortion'), '⑥ 不再依赖 CIDisplacementDistortion（真机上它根本没产生位移）');
  ok(wave.includes('tabDxOld') && wave.includes('tabDxNew') && wave.includes('tabDy'),
     '⑥ 横向推挤 + 纵向水波都在（按「离波前多远」查表，逐像素取样）');
  ok(flat.includes('tabDxOld[i]=Int32((-sgn*pullOld*Double(w)*nearOld*amp).rounded())'),
     '⑥ 旧页内容被吸向波前');
  ok(flat.includes('tabDxNew[i]=Int32((sgn*pullNew*Double(w)*nearNew*amp).rounded())'),
     '⑥ 新页内容被吸向波前（与旧页方向相反）');
  ok(flat.includes('sin(2*Double.pi*u/rippleLen-phase)'),
     '⑥ 纵向水波跟着波前走（文字和页脚进度条会真的荡起来）');
  ok(flat.includes('tabShade[i]=Int32(min(max(shade*256,0),256))'), '⑥ 波前压一道很淡的暗线（像水面的波峰）');
  ok(flat.includes('letshadeEnv=0.010'),
     '⑥ 暗线宽度钉在 0.010（build386 真机：0.06 时整条压暗带 16.7% 屏宽，太宽）');
  ok(wave.includes('CADisplayLink(target: self'), '⑥ 水波是逐帧动画（不是一次性的淡入淡出）');
  const flatLink = wave.replace(WS, '');
  ok(flatLink.includes('funcensureLink()') &&
     flatLink.includes('guard!done,link==nilelse{return}') &&
     flatLink.split('ensureLink()').length - 1 >= 4,
     '⑥ 点按 / 拖动 / 松手三条路都要建逐帧驱动（build383 真机：拖动路径没建 ⇒ 盖层永远留在屏幕上）');
  ok(wave.includes('renderQueue.async'), '⑥ 渲染在后台线程（逐像素取样每帧十几毫秒，放主线程就只剩 6~7 帧）');
  ok(wave.includes('1_400_000'), '⑥ 渲染像素有预算（不把整屏 3x 全量取样）');
  ok(wave.includes('fullDuration: Double = 1.2'), '⑥ 整段时长 1.2 秒（参考视频实测一次 1.1~1.35 秒，不是 0.4 秒）');
  // ⭐⭐⭐ 方向：参考视频里前进时新页是从**右边**被揭开的（前三版做反了）
  ok(flat.includes('startFront=forward?1.0:0.0') && flat.includes('endFront=forward?-0.22:1.22'),
     '⑥ 前进波前从右边缘起步往左扫、后退从左边缘起步往右扫');
  ok(flat.includes('letamp=smooth(dir*(front-endFront)/0.35)'),
     '⑥ 末段位移幅度收到 0 ⇒ 末帧就是新页原图');
  // ⭐⭐⭐ 跟手：点按整段播，拖动时波前跟手指，松手才补完或退回
  ok(wave.includes('func drag(to front: Double)') && wave.includes('func release(commit: Bool)') && wave.includes('func start()'),
     '⑥ 三个入口都在：start() 整段播 / drag(to:) 跟手 / release(commit:) 松手');
  const pager = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/PagerController.swift'), 'utf8'));
  const pagerFlat = pager.replace(WS, '');
  ok(pagerFlat.includes('ifstyle==.wave{runWave(target:target,forward:forward)'),
     '⑥ 点按翻页真的调水波（turn() 里那一档）');
  ok(pager.includes('makeWave(target:'), '⑥ 拖动先摆好两张快照');
  ok(pager.includes('waveView?.drag(to: waveFront)'), '⑥ 拖动时波前跟着手指走');
  ok(pager.includes('waveView.release(commit:'), '⑥ 松手才决定补完还是退回');
  ok(pagerFlat.includes('waveView=nilifcommitted{topPage.configure(target,model:model)') &&
     pagerFlat.includes('staggerView=nilifcommitted{topPage.configure(target,model:model)'),
     '⑥ 拖回起点就是取消：页码不能动（只有补完才 didShow）');
  const settings = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/ReaderSettings.swift'), 'utf8'));
  ok(settings.includes('static let ordered: [PageTurnStyle] = [.curl, .wave, .stagger, .slide, .scroll, .none, .vertical]'),
     '⑥ 选项顺序 = 仿真 / 水波 / 错位 / 覆盖 / 平移 / 无 / 滚动');
  const panel = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/StylePanel.swift'), 'utf8'));
  ok(panel.includes('case .wave:'), '⑥ 缩略图预览也认水波（switch 不漏）');
}

// ── ⑦ ⭐⭐⭐ **网页主题（柴阅预设主题）也要有水波**，不能退化成平移 ⭐⭐⭐
{
  const runtime = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderRuntime.swift'), 'utf8'));
  ok(runtime.includes("if (cfg.turn === 'wave') return post('wave'"), '⑦ 网页运行时认「水波」这一档（点按翻页交给原生）');
  ok(runtime.includes("post('wave', { forward: !!forward, to: target })"), '⑦ 水波请求带上目标页号（原生据此让网页滚过去）');
  ok(runtime.includes('.wave.paged #viewport'), '⑦ 水波时正文不被手指拖走');
  ok(runtime.includes("post('wave', { forward: forward, to: target, phase: 'drag' })"),
     '⑦ 拖动时告诉原生「这是跟手」（水波那条）');
  ok(runtime.includes("post('waveDrag'"), '⑦ 拖动过程把波前位置报给原生（跟手）');
  ok(runtime.includes("post('waveEnd'"), '⑦ 松手才报补完还是退回');
  const engine = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderEngine.swift'), 'utf8'));
  ok(engine.includes('settings.pageStyle == .wave ? "wave"'), '⑦ 网页阅读器把水波这一档告诉网页');
  ok(engine.includes('case "wave":'), '⑦ 原生接住网页的水波请求');
  ok(engine.includes('case "waveDrag":') && engine.includes('case "waveEnd":'), '⑦ 原生接住跟手的两条消息');
  ok(engine.includes('runWave(forward:'), '⑦ 原生真的放水波（旧页盖住 → 网页滚到目标页 → 截新页 → 动画）');
  ok(engine.includes('call("hold", to,'), '⑦ 走仿真那条截图协议：等网页连画两帧回话再截');
  ok(engine.includes('waveCaptured(token:'), '⑦ 收到网页「画好了」才截新页放水波');
  ok(engine.includes('call("land", to)'), '⑦ 水波放完才让网页落地（截图期间是 quiet）');
  ok(engine.includes('WaveTurnView('), '⑦ 网页路径复用同一个水波动画');
  ok(engine.includes('waveInteractive'), '⑦ 截图期间手指走过的位置先记下，等新页截好再补上');
  ok(engine.includes('self.waveView == nil else { return }'),
     '⑦ 截图看门狗只管「网页没回话」：慢拖不会被它掐掉');
  ok(engine.includes('waveFrom') && engine.includes('engine.call("land", waveFrom)'),
     '⑦ 取消时网页落回原来那一页（不能停在截图用的邻页）');
}

// ── ⑧ ⭐⭐⭐ **网页主题上「覆盖」和「无」不能退化成平移** ⭐⭐⭐
//   build325 起 `.slide`（覆盖）和 `.scroll`（平移）都映射成 "slide" ⇒ 网页主题上两者看着一样；
//   「无」只让点按瞬时，横向一划照样滚（viewport 是 scroll-snap 容器）⇒ 也是平移。
{
  const runtime = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderRuntime.swift'), 'utf8'));
  const engine = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderEngine.swift'), 'utf8'));
  ok(engine.includes('settings.pageStyle == .slide ? "cover" : "slide"'),
     '⑧ 覆盖单独一档（不再和平移共用 slide）');
  ok(runtime.includes('.cover.paged #viewport { overflow: hidden') &&
     runtime.includes('.still.paged #viewport { overflow: hidden'),
     '⑧ 覆盖与「无」时正文不许被手指拖走');
  ok(runtime.includes("page.classList.toggle('cover'") && runtime.includes("page.classList.toggle('still'"),
     '⑧ 两个类名都挂上');
  ok(runtime.includes("if (cfg.turn === 'cover') return post('cover'"), '⑧ 点按翻页走覆盖');
  ok(runtime.includes("post('coverDrag'") && runtime.includes("post('coverEnd'"), '⑧ 覆盖也跟手');
  ok(engine.includes('case "cover":') && engine.includes('case "coverDrag":') && engine.includes('case "coverEnd":'),
     '⑧ 原生接住覆盖的三条消息');
  ok(engine.includes('runCover(forward:'),
     '⑧ 原生真的放覆盖（旧页盖在网页上面 → 网页瞬间滚到目标页 → 旧页自己滑走）');
  const WS8 = new RegExp('[' + String.fromCharCode(32, 9, 13, 10) + ']+', 'g');
  const engineFlat = engine.replace(WS8, '');
  ok(engineFlat.includes('host.view.addSubview(cover)self.coverView=cover'),
     '⑧ 旧页这一层盖在网页**上面**（底下那页已经是目标页、静止不动）');
  ok(engine.includes('cover.transform = CGAffineTransform(translationX: dx * cover.bounds.width, y: 0)'),
     '⑧ 跟手：旧页这一层的横向偏移跟着手指走');
  ok(engine.includes('commit ? (coverForward ? -width : width) : 0'),
     '⑧ 补完 = 旧页整个滑出屏幕；取消 = 滑回原位');
  ok(runtime.includes("cfg.turn === 'wave' || cfg.turn === 'none'"),
     '⑧ 「无」这一档横向一划直接跳页（viewport 已经不许滚了）');
}

// ── ⑨ ⭐⭐⭐ **「错位」翻页**（2026-12-05 · 照用户给的参考页「横条水波版」加的第七种）⭐⭐⭐
{
  const style = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReaderKit/ReaderStyle.swift'), 'utf8'));
  const settings = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/ReaderSettings.swift'), 'utf8'));
  const turn = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/StaggerTurnView.swift'), 'utf8'));
  const pager = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/PagerController.swift'), 'utf8'));
  const engine = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderEngine.swift'), 'utf8'));
  const runtime = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/WebReaderRuntime.swift'), 'utf8'));
  const panel = stripComments(fs.readFileSync(path.join(PKG, 'ChaiyueReader/StylePanel.swift'), 'utf8'));
  ok(fs.existsSync(path.join(PKG, 'ChaiyueReader/StaggerTurnView.swift')), '⑨ 错位的实现文件在');
  ok(style.includes('case stagger') && settings.includes('case .stagger: "错位"'),
     '⑨ 枚举里有 stagger、界面名称叫「错位」');
  // ⭐⭐⭐ 分带 + 每带自己的延迟 = 「错位」的核心
  ok(turn.includes('private let bandCount = 18') && turn.includes('private let delays: [Double]'),
     '⑨ 整页切 18 条横带、每条带自己的延迟（参考页 N_BANDS = 18）');
  ok(turn.includes('0.03 + y * 0.34 + sin(Double(i) * 1.33) * 0.12 + sin(y * 6.2) * 0.05'),
     '⑨ 延迟公式照参考页（前进自上而下、后退自下而上 + 两条正弦抖动）');
  ok(turn.includes('let lp = min(max((p - s) / max(1 - s, 0.0001), 0), 1)') &&
     turn.includes('let e = lp * lp * (3 - 2 * lp)'),
     '⑨ 每条带按自己的延迟算进度 + smoothstep');
  ok(turn.includes('let aOld = max(0, 1 - lp * 1.55)') && turn.includes('let aNew = min(max((lp - 0.15) * 1.45, 0), 1)'),
     '⑨ 旧带漂走并淡出、新带漂进来并淡入（参考页的 opacity 曲线）');
  ok(turn.includes('let maxX = 0.33 * Double(w)'), '⑨ 最大横漂 ≈ 屏宽 33%（参考页 142px ÷ 432px）');
  ok(turn.includes('sin(Double.pi * p) * 0.85') && turn.includes('private static func sheenAlpha'),
     '⑨ 那道自上而下扫过的水光在');
  ok(turn.includes('func drag(to progress: Double)') && turn.includes('func release(commit: Bool)') &&
     turn.includes('func start()') && turn.split('ensureLink()').length - 1 >= 4,
     '⑨ 三个入口都在 + 三条路都建逐帧驱动（水波那版踩过「拖动路径不建」的坑）');
  ok(pager.includes('makeStagger(target:') && pager.includes('staggerView?.drag(to: staggerProgress)') &&
     pager.includes('staggerView.release(commit:'),
     '⑨ 原生路径：点按 / 拖动 / 松手三条都接上');
  ok(pager.includes('let dist = max(0, abs(dx) - 5)') && pager.includes('Double(dist / (width * 0.52))'),
     '⑨ 拖满屏宽的 52% 算满（参考页 FULL_PX）');
  ok(engine.includes('settings.pageStyle == .stagger ? "stagger"') && engine.includes('case "stagger":'),
     '⑨ 网页路径：配置里认「错位」这一档、原生接住请求');
  ok(engine.includes('runStagger(forward:') && engine.includes('StaggerTurnView('),
     '⑨ 网页路径复用同一套截图协议 + 同一个错位覆盖层');
  ok(runtime.includes("if (cfg.turn === 'stagger') return post('stagger'") &&
     runtime.includes("post('staggerDrag'") && runtime.includes("post('staggerEnd'") &&
     runtime.includes('.stagger.paged #viewport'),
     '⑨ 网页运行时：点按 / 拖动 / 松手三条消息 + 正文不许被手指拖走');
  ok(panel.includes('case .stagger:'), '⑨ 缩略图预览也认错位（switch 不漏）');
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}\n`);
process.exit(fail === 0 ? 0 : 1);
