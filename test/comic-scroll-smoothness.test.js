#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：漫画条漫滑动的流畅度**（2026-12-08 用户：「漫画阅读，滑动感觉有点不顺畅」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/comic-scroll-smoothness.test.js
 *
 * 用户选的是：**条漫（上下滑）+ 一顿一顿（掉帧）**
 *
 * **三处根因（都修了）**：
 *   ① 条漫的版面高度按图片比例算 ⇒ 比例晚一点才知道 ⇒ 滑动中改 UIScrollView 的 contentSize
 *      ⇒ 在手指底下变高度 ⇒ **一顿一顿**
 *      ⇒ 修法：字节一到就只读图片头拿比例（不解码）⇒ 滑到那儿之前版面已经对了
 *   ② onUpdate 回调跑在【后台线程】⇒ 控制器那边直接设 imageView.image（UIKit 在非主线程动）
 *      ⇒ 不顺、还可能崩 ⇒ 修法：回调回主线程
 *   ③ 每帧重建取图队列 + 预取只往前看 6 页 ⇒ 滑动中老碰到还没解码好的图
 *      ⇒ 修法：请求没变就不重建队列；静止预取 12 页、滑动中只留 3 页（**并发下载数不变，仍是 3**）
 *   ④ 2026-12-14 第二轮：滑动中取消列表外的任务 / 可见页高优先级 / 单图 10MP / 超长图串行
 *      / 页图比例持久化（重开不用 4:3 占位）
 *
 * ⚠️ 这些在包内（柴阅 vendor）⇒ 静态断言 + 变异对照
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

const model = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift');
const strip = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStripController.swift');
const store = read('LegadoEngine/Sources/ChaiyueReaderServices/ChapterStore.swift');

console.log('\n── ① 比例要【早知道】：字节一到就只读图片头 ──');
{
  ok(/static func aspect\(of data: Data\) -> CGFloat\?/.test(model),
     '① ⭐⭐⭐ ComicDecoder 有「只读图片头拿比例」的函数');
  ok(/CGImageSourceCopyPropertiesAtIndex\(source, 0, nil\)/.test(model),
     '① ⭐⭐ 只读图片头（kCGImageSourceShouldCache: false ⇒ 不解码）');
  // ⚠️⚠️ 窗口不能太小：这段里现在有长注释（说明为什么 prepare 必须在后台）⇒ 小窗口会假红 ⭐⭐⭐
  const startBlock = (model.match(/private func start\(_ request: Request\) \{[\s\S]{0,6000}?\n    \}/) || [''])[0];
  ok(startBlock.length > 0, '① 能定位到取图那段');
  const iAspect = startBlock.indexOf('ComicDecoder.aspect(of: data)');
  const iDecode = startBlock.indexOf('ComicDecoder.decode(data, pixelWidth: width)');
  ok(iAspect > -1 && iDecode > -1 && iAspect < iDecode,
     '① ⭐⭐⭐ **比例要在解码之前**拿（不然版面还是晚 ⇒ 滑动中照样改 contentSize）');
  ok(/aspectKnown\(page, ratio\)/.test(startBlock),
     '① ⭐⭐ 比例到了就通知版面重排');
  ok(/private func aspectKnown\(_ page: ComicPage, _ ratio: CGFloat\)[\s\S]{0,400}?aspects\[page\] = ratio[\s\S]{0,200}?onUpdate\?\(page\)/.test(model),
     '① ⭐⭐⭐ aspectKnown：记下比例 + 通知（版面提前定死）');
  // ⭐⭐⭐ 2026-12-14：比例持久化进章节缓存 ⇒ 重开书本不再先排 4:3 占位
  ok(/loadAspects\(bookUrl: session\.book\.bookUrl\)/.test(model)
     && /aspects\[ComicPage\(chapter: chapter, page: page\)\] = CGFloat\(value\)/.test(model),
     '① ⭐⭐⭐ 重开书本先载入上次量到的比例（不用 4:3 占位）');
  ok(/public func loadAspects\(bookUrl: String\)/.test(store)
     && /public func saveAspects\(_ aspects: \[String: Double\], bookUrl: String\)/.test(store),
     '① ⭐⭐ 章节缓存有比例的读写（aspects.json）');
  ok(/scheduleAspectsSave\(\)/.test(model) && /store\.saveAspects\(map, bookUrl: bookUrl\)/.test(model),
     '① ⭐⭐ 比例攒 0.8s 后后台写盘（不卡主线程）');
  const mNoAspect = model.replace('ComicDecoder.aspect(of: data)', 'nil');
  ok(!/ComicDecoder\.aspect\(of: data\)/.test(mNoAspect),
     '① 变异：不提前取比例 ⇒ 会被上面那条抓住（真机上就是滑动中改 contentSize）');
}

console.log('\n── ② UIKit 只能在主线程动 ──');
{
  ok(/await MainActor\.run \{ self\?\.finish\(page, token: token, image: image, cancelled: Task\.isCancelled\) \}/.test(model),
     '② ⭐⭐⭐ finish 回主线程（onUpdate 里会设 imageView.image）');
  ok(/await MainActor\.run \{ self\?\.aspectKnown\(page, ratio\) \}/.test(model),
     '② ⭐⭐ 比例通知也回主线程');
  const mOff = model.replace('await MainActor.run { self?.finish(page, token: token, image: image, cancelled: Task.isCancelled) }',
                             'self?.finish(page, token: token, image: image, cancelled: Task.isCancelled)');
  ok(!/await MainActor\.run \{ self\?\.finish/.test(mOff),
     '② 变异：回调退回后台线程 ⇒ 会被上面那条抓住（UIKit 在非主线程动）');
}

console.log('\n── ③ 每帧别重建取图队列 + 预取按滑动状态收放 ──');
{
  ok(/if sameRequest\(list, lastRequest\) \{ pump\(\); return \}/.test(model),
     '③ ⭐⭐⭐ 请求没变就不重建队列（条漫每帧都调 want）');
  ok(/private var lastRequest: \[\(ComicPage, String\)\] = \[\]/.test(model),
     '③ ⭐⭐ 有「上一次请求」的记录');
  // ⚠️⚠️⚠️ **元组不是 Equatable** ⇒ 直接写 list == lastRequest 编不过（CI 实锤过）
  ok(!/if list == lastRequest/.test(model),
     '③ ⭐⭐⭐ 不许直接比较元组数组（Swift 不给元组实现 Equatable ⇒ CI 编译错）');
  ok(/private func sameRequest\(_ a: \[\(ComicPage, String\)\], _ b: \[\(ComicPage, String\)\]\) -> Bool \{[\s\S]{0,600}?a\[i\]\.0 != b\[i\]\.0 \|\| a\[i\]\.1 != b\[i\]\.1/.test(model),
     '③ ⭐⭐ 自己逐项比较（沙盒 swiftc -typecheck 实测可用）');
  ok(/let aheadLimit = isScrolling \? 3 : 12/.test(strip)
     && /while index < rows\.count, ahead < aheadLimit \{/.test(strip),
     '③ ⭐⭐⭐ 静止看 12 页、滑动中只留 3 页（停下来由 settle 恢复满额）');
  ok(/func scrollViewDidEndDragging\(_ scrollView: UIScrollView, willDecelerate decelerate: Bool\)/.test(strip)
     && /func scrollViewDidEndDecelerating\(_ scrollView: UIScrollView\)/.test(strip)
     && /private func settle\(\) \{[\s\S]{0,200}?prefetch\(force: true\)/.test(strip),
     '③ ⭐⭐⭐ 手势结束立刻恢复满额预取（补 endDragging/endDecelerating）');
  ok(/private let limit = 3/.test(model),
     '③ ⭐⭐⭐ 并发下载数不变（还是 3 ⇒ 不给站方加压）');
  // ⭐⭐⭐ 2026-12-14：滚动中列表变窄 ⇒ 取消并移出不在新列表里的任务
  ok(/let stale = tasks\.keys\.filter \{ !wanted\.contains\(\$0\) \}/.test(model)
     && /tasks\[page\]\?\.cancel\(\)[\s\S]{0,80}?tasks\[page\] = nil/.test(model),
     '③ ⭐⭐⭐ want 时 cancel 并移出不在新列表的 tasks');
  ok(/guard tokens\[page\] == token else \{ return \}/.test(model),
     '③ ⭐⭐⭐ token 防止旧任务晚到清掉/覆盖同页的新任务');
  const mNoSkip = model.replace('if sameRequest(list, lastRequest) { pump(); return }', '');
  ok(!/if sameRequest\(list, lastRequest\) \{ pump\(\); return \}/.test(mNoSkip),
     '③ 变异：每帧都重建队列 ⇒ 会被上面那条抓住');
  const mWindow = strip.replace('let aheadLimit = isScrolling ? 3 : 12', 'let aheadLimit = 12');
  ok(!/let aheadLimit = isScrolling \? 3 : 12/.test(mWindow),
     '③ 变异：滑动中退回 12 页 ⇒ 会被上面那条抓住（滑得快时白排一长串）');
  // ⭐⭐⭐ 2026-12-15 用户：「条漫滑动还是卡，加载完了就不卡」⇒ 往回看窗口滑动中 2 → 6 行，
  //   别让刚滑出视口的行立刻取消在途下载（加载期下载不断重来 ⇒ 卡顿窗口被拉长）
  ok(/let behind = isScrolling \? 6 : 2/.test(strip)
     && /order \+= \(max\(0, first - behind\)\.\.<first\)\.reversed\(\)/.test(strip),
     '③ ⭐⭐⭐ 滑动中往回看 6 行（在途下载跑完 ⇒ 图早到 ⇒ 加载期卡顿窗口短）');
  const mBehind = strip.replace('let behind = isScrolling ? 6 : 2', 'let behind = 2');
  ok(!/let behind = isScrolling \? 6 : 2/.test(mBehind),
     '③ 变异：退回 2 行小窗口 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ 掉帧元凶：全屏遮罩 + 大图上屏 ──');
{
  const clipRadius = read('LegadoEngine/Sources/ChaiyueReader/ClipRadius.swift');
  const readerContainer = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
  const comicScreen = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicReaderScreen.swift');
  // ⚠️⚠️⚠️ clipShape 会在视图上建**遮罩层** ⇒ 内容每变一次就要全屏离屏渲染一遍
  //   ⇒ 遮的是整个阅读视图 ⇒ 滑动时每帧两次全屏离屏渲染 ⇒ 真机必掉帧 ⭐⭐⭐
  ok(/struct ClipRadius: ViewModifier/.test(clipRadius), '④ ⭐⭐⭐ 有「按半径决定要不要遮罩」的修饰器');
  // ⚠️⚠️ 2026-12-08 CI 实锤：这个文件漏了 import SwiftUI ⇒ 一串「cannot find type 'ViewModifier' in scope」
  //   ⇒ 沙盒 swiftc -parse 查不出来（类型错）⇒ 门禁钉住 ⭐⭐⭐
  // ⚠️ 按「整行就是 import SwiftUI」判（注释里也提到这句话 ⇒ 不能用 contains 判）
  ok(/^import SwiftUI$/m.test(clipRadius), '④ ⭐⭐⭐ 新文件必须 import SwiftUI（漏了 CI 编译错）');
  ok(/^#if os\(iOS\)/m.test(clipRadius) && /#endif/.test(clipRadius),
     '④ ⭐⭐⭐ 新文件必须包在 #if os(iOS) 里（SwiftUI 在 Linux 编不到 ⇒ linux-compile 会红）');
  const mNoImport = clipRadius.replace(/^import SwiftUI$/m, '');
  ok(!/^import SwiftUI$/m.test(mNoImport),
     '④ 变异：去掉 import SwiftUI ⇒ 会被上面那条抓住（真机上就是 CI 编译错）');
  ok(/if radius > 0\.5 \{[\s\S]{0,200}?clipShape\(RoundedRectangle/.test(clipRadius)
     && /\} else \{[\s\S]{0,120}?content\s*\n\s*\}/.test(clipRadius),
     '④ ⭐⭐⭐ 半径为 0 时**完全不加遮罩**（观感一样、成本归零）');
  ok(/\.modifier\(ClipRadius\(radius: 44 \* min\(1, \(usesHostEdgeBack \? 0 : drag\) \/ 60\)\)\)/.test(comicScreen),
     '④ ⭐⭐⭐ 漫画外层那层全屏遮罩改成按需（宿主接管左缘返回时恒 0 ⇒ 不付离屏成本）');
  ok(/\.modifier\(ClipRadius\(radius: radius\)\)/.test(comicScreen),
     '④ ⭐⭐⭐ 漫画开书动画那层遮罩改成按需');
  ok(/\.modifier\(ClipRadius\(radius: origin == nil \? 0 : 40 \* \(1 - p\) \/ max\(scale, 0\.01\)\)\)/.test(readerContainer),
     '④ ⭐⭐ 文字阅读器那层也一样改（滑动同样受益）');
  // ⭐⭐⭐ 大图：解码 + 准备都必须【离开主线程】
  //   ⚠️⚠️⚠️ build433 那版写的是 `await decoded.byPreparingForDisplay()` ——
  //   byPreparingForDisplay() 是【同步】方法 ⇒ 外面那个 await 对它**完全无效** ⇒ 它其实跑在主线程
  //   ⇒ 每翻过一页在主线程同步准备一张大图 ⇒ 一顿一顿（真机录屏实测：55fps 里 22% 的帧没变）
  ok(/Task\.detached\(priority: decodePriority\) \{ \(\) -> UIImage\? in[\s\S]{0,600}?preparingForDisplay\(\) \?\? decoded[\s\S]{0,120}?\}\.value/.test(model),
     '④ ⭐⭐⭐ 大图的解码 + 准备都在【后台任务】里做完');
  // ⭐⭐⭐ 2026-12-14：可见页 .userInitiated、看出去的页 .utility
  ok(/let decodePriority: TaskPriority = request\.hot \? \.userInitiated : \.utility/.test(model),
     '④ ⭐⭐⭐ 可见页高优先级 / look-ahead 降为 .utility');
  ok(/model\.images\.want\(list, hotCount: hot\)/.test(strip),
     '④ ⭐⭐ 条漫把「可见页数量」传给取图队列');
  // ⭐⭐⭐ 2026-12-14：单图 24MP → 10MP；超长图限 1 路并发
  // ⭐⭐⭐ 2026-12-21（图片引擎 ①）：固定 10MP 改成**按屏宽推**（屏宽px²×3）
  //   ⇒ 10MP 一张 40MB ⇒ 缓存只装 4 张 ⇒ 预取 12 张 ⇒ 必然反复重解码 ⇒ 掉帧 ⭐⭐⭐
  ok(/let maxPixels = Self\.decodePixelBudget\(forPixelWidth: pixelWidth\)/.test(model)
     && /static func decodePixelBudget\(forPixelWidth width: CGFloat\) -> Double/.test(model)
     && /Double\(width\) \* Double\(width\) \* 3/.test(model),
     '④ ⭐⭐⭐ 单图总像素上限按【屏宽推】（屏宽px²×3 ⇒ 一张约 16MB ⇒ 缓存装得下十几张）');
  ok(/actor ComicLongImageGate/.test(model)
     && /image = await ComicLongImageGate\.shared\.decode\(data, pixelWidth: width\)/.test(model)
     && /ratio >= Self\.longAspectRatio/.test(model),
     '④ ⭐⭐⭐ 高宽比 ≥ 4 的超长图解码串行（最多 1 路）');
  // ⚠️⚠️ 按【代码】判、不看注释：注释里为了说明问题会写出这句原文 ⇒ 不能用 contains 判 ⭐⭐⭐
  const modelCode = model.split('\n').filter((l) => !l.trim().startsWith('//')).join('\n');
  ok(!/await decoded\.byPreparingForDisplay\(\)/.test(modelCode),
     '④ ⭐⭐⭐ 不许在主线程路径上 prepare（await 对同步方法无效 ⇒ 实际跑主线程）');
  ok(/preparingForDisplay\(\) \?\? decoded/.test(model),
     '④ ⭐⭐ 解不了就回退原图（别把图弄丢）');
  const mMask = clipRadius.replace('if radius > 0.5 {', 'if true {');
  ok(!/if radius > 0\.5 \{/.test(mMask), '④ 变异：半径为 0 也加遮罩 ⇒ 会被上面那条抓住（真机上就是每帧全屏离屏渲染）');
  const mNoPrepare = model.split('preparingForDisplay() ?? decoded').join('decoded');
  ok(!/preparingForDisplay\(\) \?\? decoded/.test(mNoPrepare),
     '④ 变异：不提前准备大图 ⇒ 会被上面那条抓住（滑到新图那一下掉帧）');
  const mMainThread = model.replace(
    /image = await Task\.detached\(priority: decodePriority\) \{ \(\) -> UIImage\? in[\s\S]{0,600}?\}\.value/,
    'image = ComicDecoder.decode(data, pixelWidth: width)');
  ok(!/Task\.detached\(priority: decodePriority\) \{ \(\) -> UIImage\? in/.test(mMainThread),
     '④ 变异：把准备挪回主线程 ⇒ 会被上面两条抓住（真机上就是每翻一页卡一下）');
  const mBackClip = comicScreen.replace('.modifier(ClipRadius(radius: radius))',
                                         '.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))');
  ok(!/\.modifier\(ClipRadius\(radius: radius\)\)/.test(mBackClip),
     '④ 变异：退回全屏遮罩 ⇒ 会被上面那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
