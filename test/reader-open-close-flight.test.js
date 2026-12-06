#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：阅读器「翻开书」入场 + 「缩回封面」退出**（2026-12-06）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/reader-open-close-flight.test.js
 *
 * **用户两条要求**：
 *   ① 「详情页进阅读界面加个转场动画」+ 追问「打开书本一样的动画这种」
 *      ⇒ 柴阅的开书动画（封面绕左边缘翻开 + 正文页从封面放大到全屏）**本来就有**，
 *        但宿主没把封面位置传进去（ReaderLaunch.origin 恒为 nil）⇒ 一直只播 0.38 秒淡入
 *      ⇒ 现在：详情页量封面在窗口里的位置 → 传给阅读页 → 宿主塞进 ReaderLaunch.origin
 *   ② 「阅读页上滑返回退出动画也要有」+ 选了「缩小飞回封面」
 *      ⇒ 以前上滑是直接把 app.reader 置 nil ⇒ 阅读器被硬撤掉 ⇒ **没有任何合书动画**
 *      ⇒ 现在：readerCloseRequest += 1 ⇒ 柴阅自己的 close()（页面缩回封面 + 封面翻回去）
 *        + 手势松手**不再把页面弹回原位** + 收摊时关掉模态下滑动画（否则封面飞回去又跟着滑走）
 *
 * ⚠️ 这些都在 SwiftUI 层（沙盒编不了）⇒ 静态断言 + 变异对照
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

const appModel = read('LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift');
const container = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
const host = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift');
const reader = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
const comic = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');

console.log('\n── ① 开书：封面位置必须真的传到柴阅的 launch.origin ──');
{
  ok(/@State private var coverFrame: CGRect\?/.test(detail),
     '① 详情页记住封面位置');
  ok(/coverFrame = geo\.frame\(in: \.global\)/.test(detail),
     '① ⭐⭐⭐ 用窗口坐标（.global）量 —— 开书动画的起点要跟屏幕对齐');
  ok(/ChaiyueReaderScreen\(book: book, chapters: chapters, start: ch, origin: coverFrame\)/.test(detail),
     '① ⭐⭐⭐ 文字阅读器拿到 origin');
  ok(/ChaiyueComicScreen\(book: book, chapters: chapters, start: ch, origin: coverFrame\)/.test(detail),
     '① ⭐⭐ 漫画阅读页也拿到 origin');
  ok(/origin: CGRect\? = nil,\n\s*mode: Mode = \.text\) \{/.test(host),
     '① ⭐⭐ 宿主的 init 收 origin');
  ok(/app\.reader = ReaderLaunch\(book: app\.reader\?\.book \?\? chaiyueBook, origin: origin, coverKey: nil\)/.test(host),
     '① ⭐⭐⭐ origin 真的塞进 ReaderLaunch（否则柴阅只播 0.38 秒淡入）');
  ok(/app\.media = MediaLaunch\(book: chaiyueBook, kind: \.comic, origin: origin\)/.test(host),
     '① ⭐⭐ 漫画的 MediaLaunch 也带 origin');
  // ⚠️⚠️⚠️ **必须是 var**：let + 默认值**不进 memberwise init**（沙盒 swiftc 实测：
  //   「extra argument 'origin' in call」）⇒ 详情页就传不了位置了 ⭐⭐⭐
  ok(/var origin: CGRect\? = nil/.test(reader) && /progressIndex: progress,\n\s*origin: origin\)/.test(reader),
     '① ⭐⭐ 阅读页把 origin 转交给宿主（且必须是 var ⇒ 才能被 memberwise init 传参）');
  ok(/var origin: CGRect\? = nil/.test(comic) && /origin: origin,\n\s*mode: \.comic\)/.test(comic),
     '① ⭐⭐ 漫画页同上');
  const mLet = reader.replace('var origin: CGRect? = nil', 'let origin: CGRect? = nil');
  ok(!/var origin: CGRect\? = nil/.test(mLet),
     '① 变异：退回 let（= 第一版）⇒ 会被上面那条抓住（真机上就是 CI 编译错）');
  // 准备阶段不要黑屏：把封面摆在原位，跟开书动画第一帧对齐
  ok(/CoverImage\(url: book\.cleanCover, width: origin\.width, height: origin\.height\)\s*\n\s*\.position\(x: origin\.midX, y: origin\.midY\)/.test(reader),
     '① ⭐⭐⭐ 准备阶段把封面摆在原位（不要黑屏闪一下）');
  const mNoOrigin = host.split('origin: origin, coverKey: nil').join('origin: nil, coverKey: nil');
  ok(!/app\.reader = ReaderLaunch\(book: app\.reader\?\.book \?\? chaiyueBook, origin: origin, coverKey: nil\)/.test(mNoOrigin),
     '① 变异：origin 传 nil（= 改动前）⇒ 会被上面那条抓住');
  const mNoFrame = detail.split('origin: coverFrame').join('origin: nil');
  ok(!/ChaiyueReaderScreen\(book: book, chapters: chapters, start: ch, origin: coverFrame\)/.test(mNoFrame),
     '① 变异：详情页不传位置 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 合书：上滑返回必须走柴阅自己的 close() ──');
{
  ok(/public var readerCloseRequest = 0/.test(appModel),
     '② ⭐⭐⭐ AppModel 上有合书请求计数器，且必须 public（宿主侧要写）');
  ok(/\.onChange\(of: app\.readerCloseRequest\) \{ _, _ in close\(\) \}/.test(container),
     '② ⭐⭐⭐ ReaderContainer 收到请求就走自己的 close()（页面缩回封面 + 封面翻回去）');
  ok(/\{ host\.app\.readerCloseRequest \+= 1 \}/.test(reader),
     '② ⭐⭐⭐ 上滑返回改成请求合书');
  ok(!/host\.app\.reader = nil/.test(reader),
     '② ⭐⭐⭐ 不许再直接把 app.reader 置 nil（那样阅读器被硬撤掉，没有任何退出动画）');
  // 手势松手：要退出时不能把页面弹回原位
  ok(/if up > 96 \|\| predictedUp > 180 \{[\s\S]{0,700}?withAnimation\(\.timingCurve\(0\.5, 0, 0\.2, 1, duration: 0\.72\)\)[\s\S]{0,260}?onBack\(\)/.test(reader),
     '② ⭐⭐⭐ 判定通过时：位移跟着合书动画一起收（不许弹回原位）');
  ok(/\} else \{[\s\S]{0,300}?withAnimation\(\.spring\(response: 0\.28, dampingFraction: 0\.85\)\)/.test(reader),
     '② ⭐⭐ 没到阈值才弹回去（保留原来的手感）');
  ok(/tx\.disablesAnimations = true[\s\S]{0,120}?withTransaction\(tx\) \{ dismiss\(\) \}/.test(reader),
     '② ⭐⭐⭐ 收摊关掉模态下滑动画（否则刚飞回原位的封面又跟着滑走）');
  const mHard = reader.replace('{ host.app.readerCloseRequest += 1 }', '{ host.app.reader = nil }');
  ok(!/\{ host\.app\.readerCloseRequest \+= 1 \}/.test(mHard),
     '② 变异：退回硬撤（= 改动前）⇒ 会被上面那条抓住');
  const mNoHook = container.split('.onChange(of: app.readerCloseRequest) { _, _ in close() }').join('');
  ok(!/\.onChange\(of: app\.readerCloseRequest\) \{ _, _ in close\(\) \}/.test(mNoHook),
     '② 变异：摘掉引擎侧的监听 ⇒ 会被上面那条抓住（真机上就是没有退出动画）');
  const mSpring = reader.replace('withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: 0.72))',
                                 'withAnimation(.spring(response: 0.28, dampingFraction: 0.85))');
  ok(!/withAnimation\(\.timingCurve\(0\.5, 0, 0\.2, 1, duration: 0\.72\)\)/.test(mSpring),
     '② 变异：退回「弹回原位」⇒ 会被上面那条抓住');
  const mAnim = reader.split('tx.disablesAnimations = true').join('');
  ok(!/tx\.disablesAnimations = true/.test(mAnim),
     '② 变异：收摊又带动画 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 不许把已有的东西改坏 ──');
{
  ok(/\.onChange\(of: model\?\.menuVisible\) \{ _, on in app\.readerMenuVisible = on \?\? false \}/.test(container),
     '③ 菜单可见性的同步还在（build422 起）');
  ok(/public var readerSpeechVisible = false/.test(appModel) && /public var readerMenuVisible = false/.test(appModel),
     '③ 两个标志都还在且是 public');
  ok(/readerSwipeUpBack\(isEnabled: !host\.app\.readerMenuVisible && !host\.app\.readerSpeechVisible\)/.test(reader),
     '③ 上滑返回的总开关没变（菜单显示 / 朗读条在场 ⇒ 都不挂热区）');
  ok(/func readerSwipeUpBack\(isEnabled: Bool,/.test(reader),
     '③ 手势扩展方法签名没变');
  ok(!/@Environment\(AppModel\.self\)/.test((reader.match(/struct ReaderSwipeUpBackModifier[\s\S]{0,4200}?\n\}/) || [''])[0]),
     '③ ⭐⭐⭐ 修饰器里仍然【不许】读环境（build425 的闪退教训）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
