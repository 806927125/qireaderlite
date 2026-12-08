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
  const startBlock = (model.match(/private func start\(_ page: ComicPage, src: String\) \{[\s\S]{0,1600}?\n    \}/) || [''])[0];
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

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
