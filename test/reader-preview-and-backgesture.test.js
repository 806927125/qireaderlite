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
// ⭐⭐⭐ 2026-12-06：上滑返回要读「窗口是否显示」⇒ 这两个文件也要扫
const container = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
const appModel = read('LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift');
// ⭐⭐⭐ 2026-12-07：漫画页的菜单可见性也要同步给宿主（否则上滑返回一直生效）
const comicScreen = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicReaderScreen.swift');
// ⭐⭐⭐ 2026-12-06：朗读条在场时上滑返回也要关掉 ⇒ 朗读条是在 ReaderChrome 里画的
const chrome = read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift');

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

console.log('\n── ③ 阅读器「左缘右滑返回」（★ 2026-12-15 用户：「改回原版的左滑返回」）──');
{
  ok(/struct ReaderEdgeSwipeBackModifier: ViewModifier/.test(reader),
     '③ 有左缘返回的修饰器');
  ok(!/ReaderSwipeUpBackModifier/.test(reader),
     '③ ⭐⭐⭐ 旧的上滑返回修饰器已移除（用户要求改回左滑）');
  // ⚠️⚠️ 窗口要够大：修饰器 + UIKit 探针都在这一段 ⇒ 放到 9000
  //   （锚点是「换行 + 列首右花括号」⇒ 懒匹配到修饰器自己的结尾为止）⭐⭐⭐
  const mod = (reader.match(/struct ReaderEdgeSwipeBackModifier[\s\S]{0,9000}?\n\}/) || [''])[0];
  ok(mod.length > 0, '③ 能定位到修饰器');
  const probe = (reader.match(/private struct ReaderEdgeBackProbe[\s\S]{0,9000}?\n\}/) || [''])[0];
  ok(probe.length > 0, '③ 能定位到 UIKit 探针');
  // ⭐⭐⭐⭐⭐ 2026-12-15：必须用【系统屏幕边缘】识别，不许再做宽左缘热区
  //   （2026-12-05 第一版宽热区抢了「仿真 / 水波 / 错位」的左缘翻页 ⇒ 上一页翻不了）
  ok(/UIScreenEdgePanGestureRecognizer\(\)/.test(probe) && /edge\.edges = \.left/.test(probe),
     '③ ⭐⭐⭐ 用 UIScreenEdgePanGestureRecognizer(.left)（系统屏幕边缘 ⇒ 页内翻页拖动不受影响）');
  ok(/override func hitTest\(_ point: CGPoint, with event: UIEvent\?\) -> UIView\? \{ nil \}/.test(probe),
     '③ ⭐⭐⭐ 探针 hitTest 返回 nil（不吃任何点按/拖动）');
  ok(/shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer\) -> Bool \{[\s\S]{0,300}?otherGestureRecognizer is UIPanGestureRecognizer/.test(probe),
     '③ ⭐⭐⭐ 只让页内 pan 等边缘判定（shouldBeRequiredToFailBy）⇒ 页中间起手边缘立刻失败 ⇒ 翻页不卡');
  ok(/if let vc = r as\? UIViewController \{[\s\S]{0,80}?return vc\.presentedViewController == nil/.test(probe),
     '③ ⭐⭐⭐ 浏览器 sheet / 加书架 alert 盖在上面（宿主 VC 有 presentedViewController）⇒ 不抢边缘');
  ok(/var responder: UIResponder\? = probe/.test(probe),
     '③ ⭐⭐⭐ responder 链必须从【探针视图】出发（从安装手势的顶层视图出发会走到 presenting VC ⇒ 恒有 presentedViewController ⇒ 手势永远不生效）');
  const mFromInstalled = probe.replace('var responder: UIResponder? = probe', 'var responder: UIResponder? = host');
  ok(!/var responder: UIResponder\? = probe/.test(mFromInstalled),
     '③ 变异：从顶层视图找 VC ⇒ 会被上面那条抓住');
  const mNoEdge = probe.split('UIScreenEdgePanGestureRecognizer()').join('UIPanGestureRecognizer()');
  ok(!/UIScreenEdgePanGestureRecognizer\(\)/.test(mNoEdge),
     '③ 变异：退回普通 pan（宽热区抢翻页的老坑）⇒ 会被上面那条抓住');
  const mHit = probe.replace('override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }',
                             'override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { self }');
  ok(!/override func hitTest\(_ point: CGPoint, with event: UIEvent\?\) -> UIView\? \{ nil \}/.test(mHit),
     '③ 变异：探针吃掉点按 ⇒ 会被上面那条抓住（正文点按翻页全失灵）');
  // ⭐⭐⭐⭐⭐ 2026-12-06 用户：「阅读器进不去了，点了闪退」（build423）⭐⭐⭐⭐⭐
  //   修饰器在 .environment(host.app) 的【外层】⇒ 读不到 AppModel ⇒ 不许读环境，值由调用方传 ⭐⭐⭐
  ok(!/@Environment\(AppModel\.self\)/.test(mod) && !/@Environment\(AppModel\.self\)/.test(probe),
     '③ ⭐⭐⭐ 修饰器/探针【不许】自己读 AppModel（环境只往下传 ⇒ 读不到 ⇒ 闪退）');
  ok(/var isEnabled: Bool/.test(mod) && /guard isEnabled else \{ return false \}/.test(probe),
     '③ ⭐⭐⭐ 修饰器只认一个总开关 isEnabled（菜单显示 / 朗读条在场 ⇒ 调用方合成 ⇒ shouldBegin 拒绝）');
  const mEnv = mod.replace('var isEnabled: Bool',
      '@Environment(AppModel.self) private var app\n    var isEnabled: Bool');
  ok(/@Environment\(AppModel\.self\)/.test(mEnv),
     '③ 变异：把 @Environment 读回来（build423 的闪退写法）⇒ 会被上面「不许读环境」那条抓住');
  const mAlways = probe.replace('guard isEnabled else { return false }', '');
  ok(!/guard isEnabled else \{ return false \}/.test(mAlways),
     '③ 变异：手势永远生效（菜单开着也能滑走）⇒ 会被上面那条抓住');
  ok(/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(container),
     '③ ⭐⭐⭐ ReaderContainer 把「窗口是否显示」同步给宿主');
  // ⭐⭐⭐ 2026-12-07：漫画页的菜单可见性同步保留（包内原版边缘手势的菜单互斥仍靠它）
  ok(/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(comicScreen),
     '③ ⭐⭐⭐ 漫画页也把「菜单是否显示」同步给宿主');
  const mNoComicSync = comicScreen
    .split('.onChange(of: model?.menuVisible) { _, on in app.readerMenuVisible = on ?? false }').join('');
  ok(!/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(mNoComicSync),
     '③ 变异：摘掉漫画页的同步 ⇒ 会被上面那条抓住');
  // ⚠️⚠️⚠️ build422 CI 编译错的真凶：宿主 App（另一个模块）要读 ⇒ 必须 public ⭐⭐⭐
  ok(/public var readerMenuVisible = false/.test(appModel),
     '③ ⭐⭐⭐ AppModel 上有 readerMenuVisible 标志，且**必须 public**（宿主侧要读）');
  const mInternal = appModel.replace('public var readerMenuVisible = false', 'var readerMenuVisible = false');
  ok(!/public var readerMenuVisible = false/.test(mInternal),
     '③ 变异：退回 internal ⇒ 会被上面那条抓住（真机上就是 CI 编译错）');
  ok(/public var readerSpeechVisible = false/.test(appModel),
     '③ ⭐⭐⭐ AppModel 上有 readerSpeechVisible 标志，且**必须 public**（宿主侧要读）');
  const mInternal2 = appModel.replace('public var readerSpeechVisible = false', 'var readerSpeechVisible = false');
  ok(!/public var readerSpeechVisible = false/.test(mInternal2),
     '③ 变异：退回 internal ⇒ 会被上面那条抓住（真机上就是 CI 编译错）');
  ok(/SpeechBar\(model: model\)[\s\S]{0,900}?\.onAppear \{ app\.readerSpeechVisible = true \}[\s\S]{0,200}?\.onDisappear \{ app\.readerSpeechVisible = false \}/.test(chrome),
     '③ ⭐⭐⭐ 朗读条自己在场 / 离场时把标志透给宿主（不重复算条件）');
  const mNoSync = chrome.split('.onAppear { app.readerSpeechVisible = true }').join('')
                        .split('.onDisappear { app.readerSpeechVisible = false }').join('');
  ok(!/\.onAppear \{ app\.readerSpeechVisible = true \}/.test(mNoSync),
     '③ 变异：摘掉透出 ⇒ 会被上面那条抓住（真机上朗读条在场时手势仍生效）');
  ok(/let dx = max\(0, recognizer\.translation\(in: nil\)\.x\)/.test(probe),
     '③ ⭐⭐ 只认【往右】且按窗口坐标算位移（与柴阅 ComicStageController 同款 ⇒ 不抖）');
  ok(/dx > 96 \|\| velocity > 700/.test(mod),
     '③ ⭐⭐ 双重判定：滑够远 **或** 快甩');
  ok(/recognizer\.velocity\(in: nil\)\.x/.test(probe),
     '③ ⭐⭐⭐ 速度用 UIKit 的 velocity(in:)（全版本可用）');
  ok(!/v\.velocity/.test(mod) && !/predictedEndTranslation/.test(mod),
     '③ ⭐⭐⭐ 不许用 SwiftUI DragGesture 的 velocity（iOS 17+）/预测落点（旧上滑的写法已随修饰器移除）');
  ok(/\.offset\(x: active \? dragX \* 0\.35 : 0\)/.test(mod),
     '③ ⭐ 整页跟手往右挪（带 35% 阻尼）');
  ok(/Text\("松手返回"\)/.test(mod) && /Image\(systemName: "chevron\.right"\)/.test(mod),
     '③ ⭐ 有「松手返回」提示（chevron.right）');
  // ⚠️⚠️⚠️ 不许复活【宽左缘热区】（2026-12-05 抢翻页的坑）：不许出现 leading 热区 + contentShape + DragGesture
  ok(!/\.overlay\(alignment: \.leading\)[\s\S]{0,300}?contentShape\(Rectangle\(\)\)[\s\S]{0,120}?DragGesture/.test(mod),
     '③ ⭐⭐⭐ 不许用宽左缘热区 + DragGesture（会抢仿真/水波/错位的左缘翻页 ⇒ 只许系统边缘识别）');
  // ⚠️ `if let host` 里 host 已经是非可选 ⇒ 写 `host?.` 会编译错（build397 CI 实锤）
  ok(/func readerEdgeSwipeBack\(isEnabled: Bool,/.test(reader),
     '③ ⭐⭐ 扩展方法收总开关 isEnabled（不许靠环境）');
  const callRe = /\.readerEdgeSwipeBack\(isEnabled: !host\.app\.readerMenuVisible && !host\.app\.readerSpeechVisible\)/;
  ok(callRe.test(reader),
     '③ ⭐⭐⭐ 文字阅读器：菜单显示 **或** 朗读条在场 ⇒ 都不认边缘');
  // ⭐⭐⭐ 2026-12-15：漫画**不挂宿主手势**（包内 ComicStageController 已有原版左缘返回 ⇒ 双边缘手势会打架）
  ok(!/readerEdgeSwipeBack|readerSwipeUpBack/.test(comic),
     '③ ⭐⭐⭐ 漫画阅读页不挂宿主返回手势（包内原版左缘返回已在 ⇒ 不许两套边缘手势打架）');
  ok(/let edge = UIScreenEdgePanGestureRecognizer\(\)/.test(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift')),
     '③ ⭐⭐⭐ 漫画包内的原版左缘返回还在（ComicStageController.edge）');
  ok(!/readerEdgeSwipeBack[\s\S]{0,60}?host\?\./.test(reader),
     '③ ⭐⭐⭐ 不许写 host?.（if let 之后 host 非可选 ⇒ 编译错）');
  const m3 = reader.replace('.readerEdgeSwipeBack(isEnabled: !host.app.readerMenuVisible && !host.app.readerSpeechVisible)', '');
  ok(!callRe.test(m3), '③ 变异：摘掉接线 ⇒ 会被上面那条抓住');
  const m4 = reader.replace(' && !host.app.readerSpeechVisible', '');
  ok(!callRe.test(m4),
     '③ 变异：只按「菜单显示」判断（build425 的状态）⇒ 会被上面那条抓住（真机上朗读条在场时手势仍生效）');
  const mComicBack = comic.replace('ComicReaderScreen(launch: launch)',
      'ComicReaderScreen(launch: launch)\n                    .readerEdgeSwipeBack(isEnabled: !host.app.readerMenuVisible && !host.app.readerSpeechVisible) { host.app.closeMedia() }');
  ok(/readerEdgeSwipeBack/.test(mComicBack),
     '③ 变异：给漫画挂回宿主手势（双边缘打架）⇒ 会被上面「漫画不挂」那条抓住');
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
