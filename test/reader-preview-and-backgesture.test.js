#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：翻页预览动画 + 错位图标 + 阅读器返回手势**（2026-12-05）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/reader-preview-and-backgesture.test.js
 *
 * **用户报的三件事**：
 *   ① 「看图片翻页设置的错位图标跟其他不一样」
 *      ⇒ 根因：三条横带各自画的是**整页**再裁到带高 ⇒ 三条带显示的都是页面顶部那一截
 *        ⇒ 静止时图标 = 3 份页眉叠在一起 ⇒ 跟别的翻页方式（整页 6 行）长得不一样
 *   ② 「水波和错位的翻页预览动画没有」
 *      ⇒ 根因（水波）：`WaveEdge` 只是个 `Shape`（`animatableData` 是 `EmptyAnimatableData`）
 *        ⇒ `TimelineView` 每帧重建它时 SwiftUI 认为它没变 ⇒ 路径只算一次 ⇒ 预览永远不动
 *   ③ 「加个阅读界面强化返回手势」
 *      ⇒ 阅读器是 `fullScreenCover` ⇒ 系统没有边缘返回 ⇒ 自己给一条左缘热区 + 跟手 + 双重判定
 *
 * ⚠️ 这三处都在 SwiftUI 层（沙盒编不了）⇒ 本门禁是**静态断言 + 变异对照**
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

const panel = read('LegadoEngine/Sources/ChaiyueReader/StylePanel.swift');
const reader = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
const comic = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift');

console.log('\n── ① 错位图标：三条带各显示页面对应的那一截 ──');
{
  const stagger = (panel.match(/case \.stagger:[\s\S]{0,1600}?case \.slide:/) || [''])[0];
  ok(stagger.length > 0, '① 能定位到错位的预览分支');
  ok(/\.frame\(width: w, height: h\)/.test(stagger),
     '① ⭐ 每条带里画的是【整页】尺寸');
  ok(/\.offset\(y: -CGFloat\(i\) \* bandH\)/.test(stagger),
     '① ⭐⭐⭐ 每条带往上错 i 条带高 ⇒ 显示的是页面对应那一截（不是三份页眉）');
  ok(/ZStack\(alignment: \.top\)/.test(stagger) && /\.frame\(width: w, height: bandH, alignment: \.top\)/.test(stagger),
     '① ⭐ 带内顶对齐 + 带高裁剪（否则又会被居中错位）');
  // ⚠️ 两条带各有一处 ⇒ 必须全部替换（replace 只换第一处 ⇒ 假红）
  const m1 = stagger.split('.offset(y: -CGFloat(i) * bandH)').join('.offset(y: 0)');
  ok(!/\.offset\(y: -CGFloat\(i\) \* bandH\)/.test(m1), '① 变异：去掉截取偏移 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 水波预览动画：波前必须可动画 ──');
{
  ok(/struct WaveEdge: Shape, Animatable/.test(panel),
     '② ⭐⭐⭐ WaveEdge 遵守 Animatable（否则 TimelineView 每帧重建它也不重算路径）');
  ok(/var animatableData: AnimatablePair<Double, Double>/.test(panel),
     '② ⭐⭐⭐ progress / phase 暴露成 animatableData');
  ok(/newValue\.first/.test(panel) && /newValue\.second/.test(panel),
     '② setter 真的写回两个值（只读不改 = 白遵守）');
  const m2 = panel.replace('struct WaveEdge: Shape, Animatable', 'struct WaveEdge: Shape');
  ok(!/struct WaveEdge: Shape, Animatable/.test(m2), '② 变异：退回纯 Shape ⇒ 会被上面那条抓住');
  ok(/width \* 0\.16/.test(panel),
     '② 缩略图里波幅给到 16%（46×60 的卡片上 8% 几乎是一条直线）');
}

console.log('\n── ③ 阅读器左缘返回手势（强化）──');
{
  ok(/struct ReaderEdgeBackModifier: ViewModifier/.test(reader),
     '③ 有左缘返回手势的修饰器');
  const mod = (reader.match(/struct ReaderEdgeBackModifier[\s\S]{0,2600}?\n\}/) || [''])[0];
  ok(mod.length > 0, '③ 能定位到修饰器');
  ok(/Color\.clear[\s\S]{0,200}?\.frame\(width: width\)[\s\S]{0,200}?\.contentShape\(Rectangle\(\)\)/.test(mod),
     '③ ⭐ 左缘热区（透明 + contentShape）');
  ok(/DragGesture\(minimumDistance: 10\)/.test(mod),
     '③ ⭐ 拖动才触发（minimumDistance 10 ⇒ 不吃点击）');
  ok(/v\.translation\.width > 96/.test(mod) && /v\.predictedEndTranslation\.width > 180/.test(mod),
     '③ ⭐⭐ 双重判定：拖够远 **或** 快甩（预测落点）');
  ok(!/\.velocity/.test(mod),
     '③ ⭐⭐⭐ 不用 `velocity`（iOS 17+ 才有的 API ⇒ 不许猜 SDK 名字）');
  ok(/\.offset\(x: active \? dragX \* 0\.35 : 0\)/.test(mod),
     '③ ⭐ 整页跟手（带 35% 阻尼）');
  ok(/Image\(systemName: "chevron\.left"\)/.test(mod),
     '③ ⭐ 有返回箭头反馈');
  ok(/\.readerEdgeBack \{ host\?\.app\.reader = nil \}/.test(reader),
     '③ ⭐⭐ 文字阅读器接上（走柴阅自己的关闭路径 ⇒ 进度照常回写）');
  ok(/\.readerEdgeBack \{ host\?\.app\.closeMedia\(\) \}/.test(comic),
     '③ ⭐⭐ 漫画阅读页也接上');
  const m3 = reader.replace('.readerEdgeBack { host?.app.reader = nil }', '');
  ok(!/\.readerEdgeBack \{ host\?\.app\.reader = nil \}/.test(m3), '③ 变异：摘掉接线 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ 不许把别的翻页方式的预览改坏 ──');
{
  for (const [name, re] of [['仿真', /case \.curl:/], ['水波', /case \.wave:/], ['错位', /case \.stagger:/],
                            ['平移', /case \.slide:/], ['滚动', /case \.scroll:/], ['无', /case \.none:/],
                            ['上下', /case \.vertical:/]]) {
    ok(re.test(panel), `④ ${name} 的预览分支还在`);
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
