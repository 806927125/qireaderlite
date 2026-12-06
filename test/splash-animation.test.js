#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：开屏动画必须照原型逐字还原** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/splash-animation.test.js
 *
 * 原型：https://4mmm1akxu4j0h.doubao.link/app/app_17kefcrpubr
 * 用户 2026-12-06：「按照这个做个开屏动画，要青绿米白的这个」
 *   → 每次冷启动都播 · 三套配色都做（默认青瓷）· 书页线稿照搬原型的橙→绿渐变
 *
 * ⚠️ 本门禁钉三件最容易走样的事：
 *   ① **时间线表**（delay / duration / 曲线）—— 差 0.1s 观感就变
 *   ② **驱动方式必须是 TimelineView(.animation)** —— 用 withAnimation 驱动一个时钟
 *      只会得到「两端点插值」，中间关键帧全丢（水波「先扬后抑」直接没了）
 *   ③ **三套配色的数值** —— 一个字都不许改（对着原型的 CSS 变量核）
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};
const strip = (t) => t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const palette = read('QiReaderLite/App/SplashPalette.swift');
const timeline = read('QiReaderLite/App/SplashTimeline.swift');
const screen = read('QiReaderLite/App/SplashScreen.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const settings = read('QiReaderLite/Features/Settings/SettingsView.swift');
const launch = read('QiReaderLite/Resources/Assets.xcassets/LaunchBackground.colorset/Contents.json');

const tl = strip(timeline);
const sc = strip(screen);

console.log('\n── ① 时间线表（照原型 CSS 的 animation-delay / duration）──');
{
  const table = [
    ['rippleDelay', 'static let rippleDelay: [Double] = [0.10, 0.45, 0.80]'],
    ['rippleDuration', 'static let rippleDuration = 2.6'],
    ['card', 'static let cardDelay = 0.42', 'static let cardDuration = 1.05'],
    ['orb', 'static let orbDelay = 0.55', 'static let orbDuration = 0.9'],
    ['bookDelay', 'static let bookDelay: [Double] = [0.78, 0.92, 1.02, 1.10]'],
    ['bookDuration', 'static let bookDuration = 1.0'],
    ['titleDelay', 'static let titleDelay: [Double] = [1.06, 1.18]'],
    ['titleDuration', 'static let titleDuration = 0.9'],
    ['sheen', 'static let sheenDelay = 1.35', 'static let sheenDuration = 1.6'],
    ['tag', 'static let tagDelay = 1.62', 'static let tagDuration = 1.0'],
    ['rule', 'static let ruleDelay = 1.80', 'static let ruleDuration = 0.9'],
    ['barFade', 'static let barFadeDelay = 1.95', 'static let barFadeDuration = 0.4'],
    ['barFill', 'static let barFillDelay = 2.00', 'static let barFillDuration = 1.1'],
    ['veil', 'static let veilDelay = 3.30', 'static let veilDuration = 0.55'],
    ['total', 'static let total = 4.05'],
  ];
  for (const [name, ...needles] of table) {
    ok(needles.every(n => tl.includes(n)), '① ⭐⭐⭐ ' + name + ' 与原型一致', needles.join(' / '));
  }
  const m1 = tl.replace('static let total = 4.05', 'static let total = 3.0');
  ok(!m1.includes('static let total = 4.05'), '① 变异：总时长改成 3s ⇒ 会被上面那条抓住');
}

console.log('\n── ② 曲线 + 关键帧语义 ──');
{
  ok(/curveRipple: \(Double, Double, Double, Double\) = \(0\.2, 0\.6, 0\.2, 1\.0\)/.test(tl), '② ⭐⭐ curveRipple = cubic-bezier(.2,.6,.2,1)');
  ok(/curveOut: \(Double, Double, Double, Double\) = \(0\.16, 1\.0, 0\.3, 1\.0\)/.test(tl), '② ⭐⭐ curveOut = cubic-bezier(.16,1,.3,1)');
  ok(/curveDraw: \(Double, Double, Double, Double\) = \(0\.5, 0\.0, 0\.3, 1\.0\)/.test(tl), '② ⭐⭐ curveDraw = cubic-bezier(.5,0,.3,1)');
  ok(/curveFill: \(Double, Double, Double, Double\) = \(0\.4, 0\.0, 0\.2, 1\.0\)/.test(tl), '② ⭐⭐ curveFill = cubic-bezier(.4,0,.2,1)');
  // ⚠️ CSS 的 timing-function 是**逐关键帧段**生效的，不是整条
  ok(/return a\.1 \+ \(b\.1 - a\.1\) \* bezier\(c, \(p - a\.0\) \/ span\)/.test(tl),
     '② ⭐⭐⭐ keyframes 每一段各过一次曲线（CSS 语义；整条过一次会把形状弄歪）');
  ok(/\[\(0, 0\), \(0\.18, 0\.85\), \(0\.70, 0\.22\), \(1, 0\)\]/.test(tl), '② ⭐⭐⭐ 水波 opacity 0→.85(18%)→.22(70%)→0（先扬后抑）');
  ok(/0\.32 \+ \(2\.35 - 0\.32\)/.test(tl), '② ⭐⭐ 水波 scale .32 → 2.35');
  ok(/offsetFrac: 0\.04 \* \(1 - e\)/.test(tl) && /scale: 0\.93 \+ 0\.07 \* e/.test(tl) && /blur: 10 \* \(1 - e\)/.test(tl),
     '② ⭐⭐⭐ 玻璃卡片：位移 4% + scale .93→1 + blur 10→0');
  ok(/\[\(0, 0\), \(0\.60, 1\), \(1, 1\)\]/.test(tl) && /0\.6 \+ 0\.4 \* bezier/.test(tl),
     '② ⭐⭐ 玻璃球：opacity 60% 处到 1，scale .6→1');
  ok(/offsetFrac: 0\.18 \* \(1 - e\)/.test(tl) && /scale: 0\.96 \+ 0\.04 \* e/.test(tl) && /blur: 6 \* \(1 - e\)/.test(tl),
     '② ⭐⭐⭐ 标题逐字：上移 18% + scale .96→1 + blur 6→0');
  ok(/\[\(0, 0\), \(0\.30, 1\), \(1, 0\)\]/.test(tl) && /\[\(0, -0\.40\), \(1, 1\.20\)\]/.test(tl),
     '② ⭐⭐ 扫光：opacity 30% 处到 1，left -40% → 120%');
  ok(/trackingEm: 0\.62 \+ \(0\.42 - 0\.62\) \* e/.test(tl) && /blur: 4 \* \(1 - e\)/.test(tl),
     '② ⭐⭐ 副标：字距 .62em → .42em + blur 4→0');
  ok(/widthFrac: 0\.56 \* e/.test(tl), '② ⭐⭐ 分隔线 width 0 → 56%');
}

console.log('\n── ③ 驱动方式（这是最容易做错的一处）──');
{
  ok(/TimelineView\(\.animation\)/.test(sc), '③ ⭐⭐⭐ 必须用 TimelineView(.animation) 逐帧驱动');
  ok(/tl\.date\.timeIntervalSince/.test(sc), '③ ⭐⭐⭐ t 由 timeline.date 算出来');
  ok(!/withAnimation\([^)]*SplashTimeline\.total/.test(sc),
     '③ ⭐⭐⭐ 不许用 withAnimation 驱动时钟（只会两端点插值 ⇒ 中间关键帧全丢）');
  ok(/guard !Motion\.reduceMotion else \{ finish\(fade: false\); return \}/.test(sc),
     '③ ⭐⭐ 减弱动态效果开着 ⇒ 不播（无障碍）');
  ok(/onTapGesture \{ finish\(fade: true\) \}/.test(sc), '③ ⭐⭐ 点一下跳过');
}

console.log('\n── ④ 三套配色（数值对着原型的 CSS 变量，一个字不许改）──');
{
  const need = {
    celadon: ['0xE2ECE4', '0xF5FAF0', '0xD6EADD', '0xC9DCE8', '0x58A88C', '0x78ACCD',
              '0x1E2B26', '0.58', '0x2B7C64', '0x5C9FBE', '0.70', '0.36', '0.54', '0.82',
              '0x325C4E', '0.40', '0xF4FAF4', '0.14'],
    paper: ['0xEDE4D4', '0xFFF9EE', '0xFBE2C7', '0xD9EADF', '0xFF9E5E', '0x6EBAA2',
            '0x2E241C', '0.60', '0xE0703F', '0x3E9078', '0.72', '0.38', '0.56', '0.85',
            '0x784E30', '0.45', '0xFDF6E7', '0.16'],
    dusk: ['0x12132B', '0x312A5C', '0x5A3F72', '0x1D2B4A', '0xFF8FB1', '0x8FB4FF',
           '0xF6F1FF', '0.62', '0xFF8FB1', '0x8FB4FF', '0.16', '0.04', '0.09', '0.24',
           '0x000000', '0.75', '0x0D0E1F', '0.20'],
  };
  for (const [name, list] of Object.entries(need)) {
    const miss = list.filter(v => !palette.includes(v));
    ok(miss.length === 0, '④ ⭐⭐⭐ ' + name + ' 的 18 个变量都对', miss.join(','));
  }
  ok(/guard let raw = UserDefaults\.standard\.string\(forKey: paletteKey\),\s*let p = SplashPalette\(rawValue: raw\) else \{ return \.celadon \}/.test(palette),
     '④ ⭐⭐⭐ 默认青瓷（用户点名要的那个）');
  ok(/case celadon\s*\n\s*\/\/\/ 晨曦/.test(palette) && /case paper/.test(palette) && /case dusk/.test(palette),
     '④ ⭐⭐ 三套都在');
}

console.log('\n── ⑤ 书页线稿（照搬原型的橙→绿渐变，用户明确要「照搬」）──');
{
  ok(/0xF7A96B/.test(sc) && /0xE0703F/.test(sc) && /0x3E9078/.test(sc),
     '⑤ ⭐⭐⭐ 描线渐变 #F7A96B → #E0703F(55%) → #3E9078（不跟配色走）');
  ok(/location: 0\.55/.test(sc), '⑤ ⭐⭐ 中间色标在 55%');
  ok(/p\.addCurve\(to: pt\(5, 5\), control1: pt\(19, 5\.5\), control2: pt\(12, 4\.5\)\)/.test(sc)
     && /p\.addCurve\(to: pt\(43, 5\), control1: pt\(29, 5\.5\), control2: pt\(36, 4\.5\)\)/.test(sc)
     && /p\.move\(to: pt\(24, 9\)\)\s*\n\s*p\.addLine\(to: pt\(24, 34\)\)/.test(sc)
     && /p\.addCurve\(to: pt\(22\.5, 13\.5\), control1: pt\(15, 11\), control2: pt\(20, 12\)\)/.test(sc),
     '⑤ ⭐⭐⭐ 四笔的贝塞尔控制点与原型 SVG 逐字一致');
  ok(/p\.trimmedPath\(from: 0, to: min\(max\(trim, 0\), 1\)\)/.test(sc), '⑤ ⭐⭐ 描线用 trimmedPath（对应 stroke-dashoffset）');
  ok(/lineWidth: 2\.4 \* bookW \/ 48/.test(sc) && /lineCap: \.round, lineJoin: \.round/.test(sc),
     '⑤ ⭐⭐ 线宽 2.4（按 48 宽的 viewBox 等比）+ 圆头圆角');
}

console.log('\n── ⑥ 接线：App 入口 / 设置页 / 启动屏底色 ──');
{
  ok(/@StateObject private var splash = SplashPresenter\.shared/.test(app)
     && /SplashScreen\(palette: SplashSettings\.palette\)/.test(app)
     && /splash\.dismiss\(\)/.test(app),
     '⑥ ⭐⭐⭐ App 入口用 overlay 盖开屏，播完 dismiss');
  ok(/@Published var showing = true/.test(palette),
     '⑥ ⭐⭐⭐ 每次冷启动都播（用户定的）');
  ok(/Picker\(\"开屏配色\", selection: \$splashPaletteRaw\)/.test(settings)
     && /ForEach\(SplashPalette\.allCases\)/.test(settings),
     '⑥ ⭐⭐ 设置页能切三套配色');
  ok(/SplashPresenter\.shared\.play\(\)/.test(settings) && /重播开屏/.test(settings),
     '⑥ ⭐⭐ 设置页有「重播开屏」（不用冷启动就能看效果）');
  ok(/\"red\" : \"0\.961\"/.test(launch) && /\"green\" : \"0\.980\"/.test(launch) && /\"blue\" : \"0\.941\"/.test(launch),
     '⑥ ⭐⭐⭐ 启动屏底色 = #F5FAF0（与开屏底同色 ⇒ 系统启动屏 → 开屏 交接不跳色）');
  ok(/Color\.splash\(0xF5FAF0\)/.test(sc), '⑥ ⭐⭐ 开屏最底层也是 #F5FAF0（交接处不跳）');
  const m2 = sc.split('TimelineView(.animation)').join('Color.clear');
  ok(!/TimelineView\(\.animation\)/.test(m2), '⑥ 变异：去掉 TimelineView ⇒ 会被 ③ 那条抓住');
}

console.log('\n── ⑦ 布局：任何子视图都不许把舞台撑宽（2026-12-06 真机实证）──');
{
  // ⚠️⚠️⚠️ 症状：进度条跑到屏幕最左、三圈水波圈心偏到左边
  //   根因：纸纹 scaledToFill 没给 frame ⇒ 布局尺寸被撑到 852 宽 ⇒ 舞台 ZStack 变宽
  //         ⇒ 被外层 .frame(width: m.w) 居中裁回 ⇒ 坐标原点左移半个溢出量
  //         ⇒ 所有 .position(x: m.w * 0.5) 全错位（卡片「撑满后居中」反而歪打正着）⭐⭐⭐
  ok(/\.scaledToFill\(\)\s*\n\s*\.frame\(width: m\.w, height: m\.h\)\s*\n\s*\.clipped\(\)/.test(sc),
     '⑦ ⭐⭐⭐ 纸纹 scaledToFill 后必须紧跟 frame + clipped');
  ok((sc.match(/\.scaledToFill\(\)/g) || []).length === 1,
     '⑦ ⭐⭐ 整个开屏只有纸纹一处 scaledToFill（别再引入新的）');
  // 呼吸光是 1.48 倍屏宽的圆（故意溢出）⇒ 必须放进 overlay，否则同样会把背景层撑宽
  ok(/Color\.clear\s*\n\s*\.frame\(width: m\.w, height: m\.h\)\s*\n\s*\.overlay \{[\s\S]{0,420}?\.frame\(width: m\.w \* 1\.48, height: m\.w \* 1\.48\)/.test(sc),
     '⑦ ⭐⭐⭐ 呼吸光必须放进 overlay（overlay 不参与父视图布局尺寸）');
  ok(/m\.w \* 1\.48/.test(sc), '⑦ ⭐⭐ 呼吸光仍是 1.48 倍屏宽（不许为了不撑宽把它改小）');
  ok(/\.position\(x: m\.w \* 0\.5, y: m\.h \* 0\.38\)/.test(sc), '⑦ ⭐⭐ 水波圈心在 (50%, 38%)');
  ok(/\.position\(x: m\.w \* 0\.5, y: m\.h - m\.cqh \* 9\)/.test(sc), '⑦ ⭐⭐ 进度条居中、离底 9cqh');
  const m3 = sc.replace('.scaledToFill()\n                    .frame(width: m.w, height: m.h)\n                    .clipped()', '.scaledToFill()');
  ok(!/\.scaledToFill\(\)\s*\n\s*\.frame\(width: m\.w, height: m\.h\)\s*\n\s*\.clipped\(\)/.test(m3),
     '⑦ 变异：摘掉纸纹的 frame ⇒ 会被上面那条抓住（真机上就是进度条/波纹错位）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
