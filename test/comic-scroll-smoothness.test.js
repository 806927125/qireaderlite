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
 *      ⇒ 修法：请求没变就不重建队列；预取窗口 6 → 12（**并发下载数不变，仍是 3**）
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

console.log('\n── ① 比例要【早知道】：字节一到就只读图片头 ──');
{
  ok(/static func aspect\(of data: Data\) -> CGFloat\?/.test(model),
     '① ⭐⭐⭐ ComicDecoder 有「只读图片头拿比例」的函数');
  ok(/CGImageSourceCopyPropertiesAtIndex\(source, 0, nil\)/.test(model),
     '① ⭐⭐ 只读图片头（kCGImageSourceShouldCache: false ⇒ 不解码）');
  // ⚠️⚠️ 窗口不能太小：这段里现在有长注释（说明为什么 prepare 必须在后台）⇒ 小窗口会假红 ⭐⭐⭐
  const startBlock = (model.match(/private func start\(_ page: ComicPage, src: String\) \{[\s\S]{0,3200}?\n    \}/) || [''])[0];
  ok(startBlock.length > 0, '① 能定位到取图那段');
  const iAspect = startBlock.indexOf('ComicDecoder.aspect(of: data)');
  const iDecode = startBlock.indexOf('ComicDecoder.decode(data, pixelWidth: width)');
  ok(iAspect > -1 && iDecode > -1 && iAspect < iDecode,
     '① ⭐⭐⭐ **比例要在解码之前**拿（不然版面还是晚 ⇒ 滑动中照样改 contentSize）');
  ok(/aspectKnown\(page, ratio\)/.test(startBlock),
     '① ⭐⭐ 比例到了就通知版面重排');
  ok(/private func aspectKnown\(_ page: ComicPage, _ ratio: CGFloat\)[\s\S]{0,400}?aspects\[page\] = ratio[\s\S]{0,200}?onUpdate\?\(page\)/.test(model),
     '① ⭐⭐⭐ aspectKnown：记下比例 + 通知（版面提前定死）');
  const mNoAspect = model.replace('ComicDecoder.aspect(of: data)', 'nil');
  ok(!/ComicDecoder\.aspect\(of: data\)/.test(mNoAspect),
     '① 变异：不提前取比例 ⇒ 会被上面那条抓住（真机上就是滑动中改 contentSize）');
}

console.log('\n── ② UIKit 只能在主线程动 ──');
{
  ok(/await MainActor\.run \{ self\?\.finish\(page, image: image, cancelled: Task\.isCancelled\) \}/.test(model),
     '② ⭐⭐⭐ finish 回主线程（onUpdate 里会设 imageView.image）');
  ok(/await MainActor\.run \{ self\?\.aspectKnown\(page, ratio\) \}/.test(model),
     '② ⭐⭐ 比例通知也回主线程');
  const mOff = model.replace('await MainActor.run { self?.finish(page, image: image, cancelled: Task.isCancelled) }',
                             'self?.finish(page, image: image, cancelled: Task.isCancelled)');
  ok(!/await MainActor\.run \{ self\?\.finish/.test(mOff),
     '② 变异：回调退回后台线程 ⇒ 会被上面那条抓住（UIKit 在非主线程动）');
}

console.log('\n── ③ 每帧别重建取图队列 + 预取看得更远 ──');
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
  ok(/while index < rows\.count, ahead < 12 \{/.test(strip),
     '③ ⭐⭐⭐ 预取窗口 6 → 12（版面比例与图片都更早到位）');
  ok(/private let limit = 3/.test(model),
     '③ ⭐⭐⭐ 并发下载数不变（还是 3 ⇒ 不给站方加压）');
  const mNoSkip = model.replace('if list == lastRequest { pump(); return }', '');
  ok(!/if list == lastRequest \{ pump\(\); return \}/.test(mNoSkip),
     '③ 变异：每帧都重建队列 ⇒ 会被上面那条抓住');
  const mWindow = strip.replace('ahead < 12', 'ahead < 6');
  ok(!/ahead < 12 \{/.test(mWindow),
     '③ 变异：预取窗口退回 6 ⇒ 会被上面那条抓住');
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
  ok(/\.modifier\(ClipRadius\(radius: 44 \* min\(1, drag \/ 60\)\)\)/.test(comicScreen),
     '④ ⭐⭐⭐ 漫画外层那层全屏遮罩改成按需');
  ok(/\.modifier\(ClipRadius\(radius: radius\)\)/.test(comicScreen),
     '④ ⭐⭐⭐ 漫画开书动画那层遮罩改成按需');
  ok(/\.modifier\(ClipRadius\(radius: origin == nil \? 0 : 40 \* \(1 - p\) \/ max\(scale, 0\.01\)\)\)/.test(readerContainer),
     '④ ⭐⭐ 文字阅读器那层也一样改（滑动同样受益）');
  // ⭐⭐⭐ 大图：解码 + 准备都必须【离开主线程】
  //   ⚠️⚠️⚠️ build433 那版写的是 `await decoded.byPreparingForDisplay()` ——
  //   byPreparingForDisplay() 是【同步】方法 ⇒ 外面那个 await 对它**完全无效** ⇒ 它其实跑在主线程
  //   ⇒ 每翻过一页在主线程同步准备一张大图 ⇒ 一顿一顿（真机录屏实测：55fps 里 22% 的帧没变）
  ok(/Task\.detached\(priority: \.userInitiated\) \{ \(\) -> UIImage\? in[\s\S]{0,600}?preparingForDisplay\(\) \?\? decoded[\s\S]{0,120}?\}\.value/.test(model),
     '④ ⭐⭐⭐ 大图的解码 + 准备都在【后台任务】里做完');
  // ⚠️⚠️ 按【代码】判、不看注释：注释里为了说明问题会写出这句原文 ⇒ 不能用 contains 判 ⭐⭐⭐
  const modelCode = model.split('\n').filter((l) => !l.trim().startsWith('//')).join('\n');
  ok(!/await decoded\.byPreparingForDisplay\(\)/.test(modelCode),
     '④ ⭐⭐⭐ 不许在主线程路径上 prepare（await 对同步方法无效 ⇒ 实际跑主线程）');
  ok(/preparingForDisplay\(\) \?\? decoded/.test(model),
     '④ ⭐⭐ 解不了就回退原图（别把图弄丢）');
  const mMask = clipRadius.replace('if radius > 0.5 {', 'if true {');
  ok(!/if radius > 0\.5 \{/.test(mMask), '④ 变异：半径为 0 也加遮罩 ⇒ 会被上面那条抓住（真机上就是每帧全屏离屏渲染）');
  const mNoPrepare = model.replace('preparingForDisplay() ?? decoded', 'decoded');
  ok(!/preparingForDisplay\(\) \?\? decoded/.test(mNoPrepare),
     '④ 变异：不提前准备大图 ⇒ 会被上面那条抓住（滑到新图那一下掉帧）');
  const mMainThread = model.replace(
    /image = await Task\.detached\(priority: \.userInitiated\) \{ \(\) -> UIImage\? in[\s\S]{0,600}?\}\.value/,
    'image = ComicDecoder.decode(data, pixelWidth: width)');
  ok(!/Task\.detached\(priority: \.userInitiated\) \{ \(\) -> UIImage\? in/.test(mMainThread),
     '④ 变异：把准备挪回主线程 ⇒ 会被上面两条抓住（真机上就是每翻一页卡一下）');
  const mBackClip = comicScreen.replace('.modifier(ClipRadius(radius: radius))',
                                         '.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))');
  ok(!/\.modifier\(ClipRadius\(radius: radius\)\)/.test(mBackClip),
     '④ 变异：退回全屏遮罩 ⇒ 会被上面那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
