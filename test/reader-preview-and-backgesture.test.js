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

console.log('\n── ③ 阅读器「上滑返回」（★ 用户：「我说的是上滑返回」）──');
{
  ok(/struct ReaderSwipeUpBackModifier: ViewModifier/.test(reader),
     '③ 有上滑返回的修饰器');
  // ⚠️⚠️ 窗口要够大（踩过两次）：
  //   · 2026-12-06 加了 bottomInset + 「只在窗口隐藏时生效」⇒ 变长
  //   · 2026-12-06 又加了「合书时位移跟着收」+ 一堆注释 ⇒ 4200 不够 ⇒ 门禁假红 10 条
  //   ⇒ 放到 9000（锚点是「换行 + 列首右花括号」⇒ 懒匹配到修饰器自己的结尾为止，不会吃到后面的 extension）⭐⭐⭐
  const mod = (reader.match(/struct ReaderSwipeUpBackModifier[\s\S]{0,9000}?\n\}/) || [''])[0];
  ok(mod.length > 0, '③ 能定位到修饰器');
  ok(/\.overlay\(alignment: \.bottom\)[\s\S]{0,1200}?Color\.clear[\s\S]{0,900}?\.frame\(height: height \+ bottomInset\)[\s\S]{0,200}?\.contentShape\(Rectangle\(\)\)/.test(mod),
     '③ ⭐ 底部热区（通栏 + 透明 + contentShape，贴底 0~height+bottomInset）');
  // ⭐⭐⭐ 2026-12-16 用户：「文字阅读的上滑返回没有了」
  //   893 把热区缩成「底边上方 96~132pt 窄带」⇒ 用户从屏幕最底边起手够不着 ⇒ 手势起不来
  //   ⇒ 现在热区贴底 0~(height+bottomInset)=132pt（恢复底边起手）；不盖控制条由 isEnabled 保证 ⭐⭐⭐
  ok(/var bottomInset: CGFloat = 96/.test(mod) && /\.frame\(height: height \+ bottomInset\)/.test(mod),
     '③ ⭐⭐⭐ 热区贴底 0~(height+bottomInset)=132pt（够得着底边起手 ⇒ 上滑返回可用）');
  // ⭐⭐⭐⭐⭐ 2026-12-06 用户：「阅读器进不去了，点了闪退」（点「立即阅读」之后）⭐⭐⭐⭐⭐
  //   根因：修饰器里写 @Environment(AppModel.self) ⇒ 修饰器是 .environment(host.app) 的【外层】
  //     ⇒ SwiftUI 的环境**只往下传、不往上传** ⇒ 它读不到 AppModel ⇒ 首次渲染就 fatal error ⇒ 闪退
  //   ⚠️⚠️⚠️ 上一版这条门禁**断言了错的东西**（把「调用点都在 .environment 之后」当成能读到）
  //     ⇒ 门禁一直绿、App 一直崩 ⇒ 现在反过来钉：**修饰器不许读环境，值由调用方传进来** ⭐⭐⭐
  ok(!/@Environment\(AppModel\.self\)/.test(mod),
     '③ ⭐⭐⭐ 修饰器【不许】自己读 AppModel（环境只往下传 ⇒ 修饰器在 .environment 外层 ⇒ 读不到 ⇒ 闪退）');
  // ⭐⭐⭐ 2026-12-06 用户：「朗读窗口显示的话，上滑返回手势也不要生效」
  //   ⇒ 修饰器只认一个【总开关】isEnabled；「菜单显示」「朗读条在场」都由调用方合成后传进来 ⭐⭐⭐
  ok(/var isEnabled: Bool/.test(mod) && /if isEnabled \{/.test(mod),
     '③ ⭐⭐⭐ 修饰器只认一个总开关 isEnabled（菜单显示 / 朗读条在场 ⇒ 调用方合成）');
  const mEnv = mod.replace('var isEnabled: Bool',
      '@Environment(AppModel.self) private var app\n    var isEnabled: Bool');
  ok(/@Environment\(AppModel\.self\)/.test(mEnv),
     '③ 变异：把 @Environment 读回来（build423 的闪退写法）⇒ 会被上面「不许读环境」那条抓住');
  const mBack = mod.replace('if isEnabled {', 'if !app.readerMenuVisible {');
  ok(!/if isEnabled \{/.test(mBack),
     '③ 变异：退回修饰器自己判断 ⇒ 会被上面那条抓住');
  ok(/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(container),
     '③ ⭐⭐⭐ ReaderContainer 把「窗口是否显示」同步给宿主');
  // ⭐⭐⭐⭐⭐ 2026-12-07 用户：「漫画阅读器里上滑返回手势也要改成在隐藏状态下生效，反之不生效」⭐⭐⭐⭐⭐
  //   ⚠️ 漫画这条链以前**没有**同步 ⇒ app.readerMenuVisible 恒为 false ⇒ 手势一直生效（菜单开着也会滑走）
  ok(/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(comicScreen),
     '③ ⭐⭐⭐ 漫画页也把「菜单是否显示」同步给宿主（否则手势一直生效）');
  const mNoComicSync = comicScreen
    .split('.onChange(of: model?.menuVisible) { _, on in app.readerMenuVisible = on ?? false }').join('');
  ok(!/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(mNoComicSync),
     '③ 变异：摘掉漫画页的同步（= 改动前）⇒ 会被上面那条抓住（真机上就是菜单开着也能滑走）');
  // ⚠️⚠️⚠️ build422 CI 编译错的真凶：手势修饰器在**宿主 App**（另一个模块）读它 ⇒ 必须 public
  //   internal 会报 'readerMenuVisible' is inaccessible due to 'internal' protection level ⭐⭐⭐
  ok(/public var readerMenuVisible = false/.test(appModel),
     '③ ⭐⭐⭐ AppModel 上有 readerMenuVisible 标志，且**必须 public**（宿主侧要读）');
  const mInternal = appModel.replace('public var readerMenuVisible = false', 'var readerMenuVisible = false');
  ok(!/public var readerMenuVisible = false/.test(mInternal),
     '③ 变异：退回 internal ⇒ 会被上面那条抓住（真机上就是 CI 编译错）');
  // ⭐⭐⭐⭐⭐ 2026-12-06 用户：「朗读窗口显示的话，上滑返回手势也不要生效」⭐⭐⭐⭐⭐
  //   朗读条 = ReaderChrome 里 speakingHere && !model.menuVisible 才画
  //   ⇒ 标志由【朗读条自己】在 onAppear / onDisappear 时透出来（不自己再算一遍条件 ⇒ 不会跟它漂）⭐⭐⭐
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
  const mInset = mod.split('.frame(height: height + bottomInset)').join('.frame(height: height)');
  ok(!/\.frame\(height: height \+ bottomInset\)/.test(mInset),
     '③ 变异：热区缩回窄带（够不着底边）⇒ 会被上面那条抓住（真机上就是上滑返回没有了）');
  const mMenu = mod.split('if isEnabled {').join('if true {');
  ok(!/if isEnabled \{/.test(mMenu),
     '③ 变异：退回「什么都挂热区」⇒ 会被上面那条抓住');
  ok(/DragGesture\(minimumDistance: 10\)/.test(mod),
     '③ ⭐ 拖动才触发（minimumDistance 10 ⇒ 不吃点击）');
  ok(/let up = -v\.translation\.height/.test(mod) && /guard up > 0 else \{ return \}/.test(mod),
     '③ ⭐⭐ 只认【往上】⇒ 往下拖不触发、也不误弹提示');
  ok(/up > 96 \|\| predictedUp > 180/.test(mod),
     '③ ⭐⭐ 双重判定：滑够远 **或** 快甩（预测落点）');
  ok(!/\.velocity/.test(mod),
     '③ ⭐⭐⭐ 不用 `velocity`（iOS 17+ 才有的 API ⇒ 不许猜 SDK 名字）');
  // ⭐⭐⭐ 2026-12-28（build 1058 用户：「上滑的时候下面的页面不要一起拖上来啊」）：
  //   栖阅参考视频逐帧测量：整段上滑期间**页面本体零位移**，只在屏幕下方浮出砖红圆形 ✕，
  //   松手才播「缩回封面」动画 ⇒ 底下那页不会被一路带着上来 ⭐⭐⭐
  ok(!/\.offset\(y: active \? -dragUp/.test(mod),
     '③ ⭐⭐⭐ 上滑时页面本体**零位移**（不许整页跟手上挪 ⇒ 底下那页不会被一起拖上来）');
  ok(!/dragUp \* 0\.35/.test(mod),
     '③ ⭐⭐ 不许再按手指位移给页面加偏移（35% 阻尼那套已删）');
  const mDrag = mod.replace('.overlay {', '.offset(y: active ? -dragUp * 0.35 : 0).overlay {');
  ok(/\.offset\(y: active \? -dragUp/.test(mDrag), '③ 变异：把整页跟手位移加回来 ⇒ 上面那条会红');
  // ⭐ 2026-12-28（build 1056 用户：「改成我发你视频的样式，上滑出现一个圆圈的叉叉」）：
  //   栖阅同款 = 砖红圆形 ✕（直径 56pt，中心在屏高 77%）；不再是「松手返回」胶囊
  ok(/Image\(systemName: "xmark"\)/.test(mod)
     && /\.frame\(width: 56, height: 56\)/.test(mod)
     && /Color\(red: 0\.631, green: 0\.243, blue: 0\.196\), in: Circle\(\)/.test(mod),
     '③ ⭐⭐⭐ 上滑提示 = 砖红圆形 ✕（56pt，栖阅同款）');
  ok(/\.position\(x: geo\.size\.width \/ 2, y: geo\.size\.height \* 0\.77\)/.test(mod),
     '③ ⭐⭐ 圆形 ✕ 在屏幕下方居中（屏高 77%，与参考视频同位置）');
  ok(/\.transition\(\.scale\(scale: 0\.72\)\.combined\(with: \.opacity\)\)/.test(mod)
     && /\.animation\(\.spring\(response: 0\.3, dampingFraction: 0\.78\), value: active\)/.test(mod),
     '③ ⭐ 跟手弹出／松手收回（spring 缩放 + 淡入）');
  ok(/private func finishExit\(\)/.test(mod) && /finishExit\(\)/.test(mod.slice(mod.indexOf('onEnded'))),
     '③ ⭐⭐ 点 ✕ 与上滑够远走同一条退出路径（先收位移再 onBack）');
  ok(!/松手返回/.test(mod) && !/chevron\.up/.test(mod), '③ 旧「松手返回」胶囊已移除（换成圆形 ✕）');
  const mNoX = mod.replace('Image(systemName: "xmark")', 'Image(systemName: "chevron.up")');
  ok(!/Image\(systemName: "xmark"\)/.test(mNoX), '③ 变异：把 ✕ 换回箭头 ⇒ 上面那条会红');
  // ⚠️⚠️⚠️ 第一版做的是【左缘】热区 ⇒ 会抢「仿真 / 水波 / 错位」的左缘翻页 ⇒ 不许复活
  ok(!/\.overlay\(alignment: \.leading\)[\s\S]{0,200}?\.frame\(width: width\)/.test(mod),
     '③ ⭐⭐⭐ 不许用左缘热区（左缘是仿真/水波/错位翻页的起点 ⇒ 抢了上一页就翻不了）');
  // ⚠️ `if let host` 里 host 已经是非可选 ⇒ 写 `host?.` 会编译错（build397 CI 实锤）
  ok(/func readerSwipeUpBack\(isEnabled: Bool,/.test(reader),
     '③ ⭐⭐ 扩展方法收总开关 isEnabled（不许靠环境）');
  // ⚠️ 2026-12-27（build 1034 手写批注）：条件尾巴上又加了一项 `&& !inkEdit.editing`（手写时不挂热区）
  //   ⇒ 这里改成「允许尾巴多一项」，前三项（菜单/朗读条/自动翻页条）仍然必须在
  const callRe = /\.readerSwipeUpBack\(isEnabled: !host\.app\.readerMenuVisible && !host\.app\.readerSpeechVisible && !host\.app\.readerAutoTurnVisible(?: && !inkEdit\.editing)?\)/;
  ok(callRe.test(reader),
     '③ ⭐⭐⭐ 文字阅读器：菜单显示 **或** 朗读条在场 **或** 自动翻页条在场 ⇒ 都不挂热区（2026-12-16 用户：自动翻页按钮点不了）');
  // ⭐⭐⭐ 2026-12-15：漫画**不挂文字那套上滑**（用户确认文字要上滑、漫画要左缘右滑）
  ok(!callRe.test(comic) && !/readerSwipeUpBack/.test(comic),
     '③ ⭐⭐⭐ 漫画阅读页不挂文字阅读器的上滑返回（漫画要左缘右滑）');
  ok(/let edge = UIScreenEdgePanGestureRecognizer\(\)/.test(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift')),
     '③ ⭐⭐⭐ 漫画包内的原版左缘手势代码还在（ComicStageController.edge，只是可被宿主关掉）');
  // ⭐⭐⭐ 2026-12-15 用户：「漫画左滑返回白屏闪一下，返回不了」
  //   录屏逐帧取证：包内 edge 装在跟手位移的内容视图上 ⇒ ~35pt 即被取消 ⇒ 到不了阈值 ⇒ 退不出去
  //   ⇒ 包内 edge 关掉 + 宿主把边缘手势装在不动的祖先视图上 + 松手走已验证的 closeMedia 收摊
  ok(/\.hostEdgeBack\(\)/.test(comic) && /\.comicEdgeSwipeBack \{ host\.app\.closeMedia\(\) \}/.test(comic),
     '③ ⭐⭐⭐ 漫画左缘返回 = 包内 edge 关掉 + 宿主边缘手势接管 + 松手走 closeMedia 已验证收摊');
  ok(/\.hostEdgeBack\(\)\s*\n\s*\.environment\(host\.app\)/.test(comic),
     '③ ⭐⭐⭐ hostEdgeBack() 串在 .environment 之前（之后类型已是 some View ⇒ 没有该成员，build876 实锤）');
  ok(/public func hostEdgeBack\(_ enabled: Bool = true\) -> ComicReaderScreen/.test(comicScreen)
     && /edgeEnabled: !usesHostEdgeBack/.test(comicScreen),
     '③ ⭐⭐⭐ 包内提供 hostEdgeBack() 开关并把 edgeEnabled 传进阅读区（init 签名不变）');
  const stageSrc = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift');
  ok(/controller\.edge\.isEnabled = edgeEnabled/.test(stageSrc),
     '③ ⭐⭐⭐ ComicStage 在 viewDidLoad 前落 edge.isEnabled（页内 pan 不挂在禁用 gesture 的失败依赖上）');
  ok(/if edge\.isEnabled \{ scroll\.panGestureRecognizer\.require\(toFail: edge\) \}/.test(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStripController.swift'))
     && /if edge\.isEnabled \{ pan\.require\(toFail: edge\) \}/.test(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicPagerController.swift')),
     '③ ⭐⭐⭐ 条漫/翻页的 pan 失败依赖只在包内 edge 启用时挂');
  ok(/while let next = host\.superview, next !== window \{ host = next \}/.test(comic)
     && /edge\.edges = \.left/.test(comic),
     '③ ⭐⭐⭐ 宿主边缘手势装在窗口之下最顶层祖先视图（不跟手移动 ⇒ 位移不再取消手势）');
  ok(/if dx > 96 \|\| velocity > 700 \{/.test(comic),
     '③ ⭐⭐⭐ 松手双重判定：右滑够远 **或** 快甩（包内 32% 屏宽的阈值太苛 ⇒ 短甩退不出去）');
  ok(/override func hitTest\(_ point: CGPoint, with event: UIEvent\?\) -> UIView\? \{ nil \}/.test(comic),
     '③ ⭐⭐⭐ 探针不吃点按（hitTest nil ⇒ 不抢翻页/点按呼出菜单）');
  const mNoHostEdge = comic.split('.hostEdgeBack()').join('');
  ok(!/\.hostEdgeBack\(\)/.test(mNoHostEdge),
     '③ 变异：不关包内 edge（= 手势被位移取消的旧写法）⇒ 会被上面那条抓住');
  const mNoEdgeRoute = comic.split('.comicEdgeSwipeBack { host.app.closeMedia() }').join('');
  ok(!/\.comicEdgeSwipeBack \{ host\.app\.closeMedia\(\) \}/.test(mNoEdgeRoute),
     '③ 变异：摘掉宿主边缘手势接线（= 退不出去的旧写法）⇒ 会被上面那条抓住');
  const mReq = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStripController.swift')
      .replace('if edge.isEnabled { scroll.panGestureRecognizer.require(toFail: edge) }',
               'scroll.panGestureRecognizer.require(toFail: edge)');
  ok(!/if edge\.isEnabled \{ scroll\.panGestureRecognizer\.require\(toFail: edge\) \}/.test(mReq),
     '③ 变异：把失败依赖挂回禁用 gesture ⇒ 会被上面那条抓住');
  const mComicBack = comic.replace('ComicReaderScreen(launch: launch)',
      'ComicReaderScreen(launch: launch)\n                    .readerSwipeUpBack(isEnabled: !host.app.readerMenuVisible && !host.app.readerSpeechVisible && !host.app.readerAutoTurnVisible) { host.app.closeMedia() }');
  ok(callRe.test(mComicBack),
     '③ 变异：给漫画挂回文字上滑（手势方向错）⇒ 会被上面「漫画不挂上滑」那条抓住');
  ok(!/readerSwipeUpBack[\s\S]{0,60}?host\?\./.test(reader),
     '③ ⭐⭐⭐ 不许写 host?.（if let 之后 host 非可选 ⇒ 编译错）');
  const m3 = reader.replace('.readerSwipeUpBack(isEnabled: !host.app.readerMenuVisible && !host.app.readerSpeechVisible && !host.app.readerAutoTurnVisible && !inkEdit.editing)', '');
  ok(!callRe.test(m3), '③ 变异：摘掉接线 ⇒ 会被上面那条抓住');
  const m4 = reader.replace(' && !host.app.readerSpeechVisible', '');
  ok(!callRe.test(m4),
     '③ 变异：只按「菜单显示」判断（build425 的状态）⇒ 会被上面那条抓住（真机上朗读条在场时手势仍生效）');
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
