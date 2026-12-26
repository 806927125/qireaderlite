#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：自动翻页条按钮点得动 + 横屏支持取证**（2026-12-16 build892 真机反馈）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/autoturn-bar-hittable.test.js
 *
 * **用户报的两件事**：
 *   ① 「自动翻页生效但是按钮点不了，是不是上滑返回手势挡住了」⇒ 正是：
 *      热区写的是 frame → padding → contentShape ⇒ contentShape 把命中区扩成
 *      **整个含 padding 的矩形**（屏幕底 0~132pt）⇒ 自动翻页条（底 26~78pt）整条被盖住
 *      ⇒ 修法两条腿：
 *        a. contentShape 挪到 padding **之前** ⇒ 命中区只有 36pt 那一条（96~132pt）
 *        b. 仿朗读条加 readerAutoTurnVisible 标志 ⇒ 控制条在场干脆不挂热区（双保险）
 *   ② 「横屏双页生效不了，是不是 app 不支持横屏模式」⇒ 取证结论：**支持**
 *      Info.plist 两个 orientations 数组都含 LandscapeLeft/Right，且全仓 Swift 无运行时转向锁
 *      ⇒ 这里把证据钉住（谁以后加了竖屏锁，门禁立刻红）
 *
 * ⚠️ 都在 SwiftUI/配置层（沙盒编不了）⇒ 静态断言 + 变异对照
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

const reader = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
const appModel = read('LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift');
const chrome = read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift');
const plist = read('Config/Info.plist');

console.log('\n── ① 热区命中范围：贴底够得着底边 + contentShape 不垫 padding ──');
{
  const mod = (reader.match(/struct ReaderSwipeUpBackModifier[\s\S]{0,12000}?\n\}/) || [''])[0];
  ok(mod.length > 0, '① 能定位到上滑返回修饰器');
  // ⭐⭐⭐ 2026-12-16 修「上滑返回没有了」：热区贴底 0~(height+bottomInset)=132pt（底边起手够得着）
  //   命中区 = frame → contentShape（紧跟）⇒ 不许再垫 padding 把命中区扩飞/挪位 ⭐⭐⭐
  const orderRe = /\.frame\(height: height \+ bottomInset\)\s*\n\s*\.contentShape\(Rectangle\(\)\)\s*\n\s*\.gesture\(/;
  ok(orderRe.test(mod),
     '① ⭐⭐⭐⭐⭐ frame(height+bottomInset) → contentShape → gesture（贴底 132pt，底边起手可用）');
  const mShrink = mod.split('.frame(height: height + bottomInset)').join('.frame(height: height)');
  ok(!orderRe.test(mShrink),
     '① 变异：热区缩回 36pt 窄带（够不着底边）⇒ 会被上面那条抓住（真机「上滑返回没有了」）');
  // ⚠️ 892 真凶（frame → padding → contentShape 把命中区扩成含 padding 整块）不许复活
  ok(!/\.padding\(\.bottom, bottomInset\)\s*\n\s*\.contentShape\(Rectangle\(\)\)/.test(mod),
     '① ⭐⭐⭐ 不许把 contentShape 垫在 padding 之后（build892 的真凶：命中区扩飞盖住控制条）');
  // ⚠️ 热区与控制条永不共存：靠 isEnabled（② 钉）⇒ 热区本体不许再靠 padding 挪位避让
  ok(!/\.frame\(height: height \+ bottomInset\)[\s\S]{0,120}?\.padding\(\.bottom, bottomInset\)/.test(mod),
     '① ⭐⭐ 热区贴底即可（不盖控制条由 isEnabled 保证，不再靠 padding 挪位）');
  ok(/DragGesture\(minimumDistance: 10\)/.test(mod),
     '① ⭐ 手势仍是拖动才触发（minimumDistance 10 ⇒ 不吃点击）');
}

console.log('\n── ② 自动翻页条在场 ⇒ 不挂热区（仿朗读条的双保险）──');
{
  ok(/public var readerAutoTurnVisible = false/.test(appModel),
     '② ⭐⭐⭐ AppModel 上有 readerAutoTurnVisible 标志，且**必须 public**（宿主侧要读）');
  const mInternal = appModel.replace('public var readerAutoTurnVisible = false', 'var readerAutoTurnVisible = false');
  ok(!/public var readerAutoTurnVisible = false/.test(mInternal),
     '② 变异：退回 internal ⇒ 会被上面那条抓住（跨模块读 ⇒ CI 编译错）');
  ok(/AutoTurnBar\(model: model\)[\s\S]{0,900}?\.onAppear \{ app\.readerAutoTurnVisible = true \}[\s\S]{0,200}?\.onDisappear \{ app\.readerAutoTurnVisible = false \}/.test(chrome),
     '② ⭐⭐⭐ 自动翻页条自己在场 / 离场时把标志透给宿主（onAppear/onDisappear，不重复算显示条件）');
  const mNoSync = chrome.split('.onAppear { app.readerAutoTurnVisible = true }').join('')
                        .split('.onDisappear { app.readerAutoTurnVisible = false }').join('');
  ok(!/\.onAppear \{ app\.readerAutoTurnVisible = true \}/.test(mNoSync),
     '② 变异：摘掉透出 ⇒ 会被上面那条抓住（标志恒 false ⇒ 热区一直挂着）');
  // ⚠️ 2026-12-27（build 1034 手写批注）：尾巴上多了 `&& !inkEdit.editing` ⇒ 允许尾巴多一项，前三项仍必须在
  const callRe = /\.readerSwipeUpBack\(isEnabled: !host\.app\.readerMenuVisible && !host\.app\.readerSpeechVisible && !host\.app\.readerAutoTurnVisible(?: && !inkEdit\.editing)?\)/;
  ok(callRe.test(reader),
     '② ⭐⭐⭐ 宿主总开关纳入自动翻页条（菜单 / 朗读条 / 自动翻页条 任一在场 ⇒ 不挂热区）');
  const mNoFlag = reader.split(' && !host.app.readerAutoTurnVisible').join('');
  ok(!callRe.test(mNoFlag),
     '② 变异：总开关漏掉自动翻页条 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 横屏支持取证：配置支持 + 无运行时转向锁 ──');
{
  // Info.plist 两个数组（iphone / ipad）都必须含左右横屏
  const iphone = (plist.match(/<key>UISupportedInterfaceOrientations<\/key>\s*<array>[\s\S]*?<\/array>/) || [''])[0];
  const ipad = (plist.match(/<key>UISupportedInterfaceOrientations~ipad<\/key>\s*<array>[\s\S]*?<\/array>/) || [''])[0];
  ok(/UIInterfaceOrientationLandscapeLeft/.test(iphone) && /UIInterfaceOrientationLandscapeRight/.test(iphone),
     '③ ⭐⭐⭐ iPhone 的 orientations 含左右横屏（app 支持横屏 ⇒ 横屏双页有舞台）');
  ok(/UIInterfaceOrientationLandscapeLeft/.test(ipad) && /UIInterfaceOrientationLandscapeRight/.test(ipad),
     '③ ⭐⭐ iPad 的 orientations 也含左右横屏');
  const mNoLand = iphone.split('<string>UIInterfaceOrientationLandscapeLeft</string>').join('');
  ok(!/UIInterfaceOrientationLandscapeLeft/.test(mNoLand),
     '③ 变异：摘掉左横屏 ⇒ 会被上面那条抓住');
  // 全仓 Swift 不许有运行时转向锁（有的话 plist 写了横屏也白写）
  // ⭐ 2026-12-16 用户拍板「开关直转」⇒ requestGeometryUpdate 是**用户开关驱动的转屏**，不是锁
  //   ⇒ 只允许出现在 ReaderOrientation.swift 这一处（别处冒出来 = 私加转向控制 ⇒ 红）⭐⭐⭐
  const swiftFiles = [];
  const walk = (dir) => {
    for (const e of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
      const rel = dir + '/' + e.name;
      if (e.isDirectory()) walk(rel);
      else if (e.name.endsWith('.swift')) swiftFiles.push(rel);
    }
  };
  walk('QiReaderLite');
  walk('LegadoEngine/Sources');
  ok(swiftFiles.length > 100, '③ 扫到全仓 Swift 文件（' + swiftFiles.length + ' 个）');
  const lockRe = /supportedInterfaceOrientations|shouldAutorotate|UIInterfaceOrientationMask\.portrait|attemptRotationToDeviceOrientation/;
  const locked = swiftFiles.filter((f) => lockRe.test(read(f)));
  ok(locked.length === 0,
     '③ ⭐⭐⭐⭐⭐ 全仓无运行时转向锁（谁加了竖屏锁 ⇒ 横屏双页永远没舞台 ⇒ 这里立刻红）',
     locked.join(', '));
  const geoUsers = swiftFiles.filter((f) => /requestGeometryUpdate/.test(read(f)));
  ok(geoUsers.length === 1 && geoUsers[0] === 'LegadoEngine/Sources/ChaiyueReader/ReaderOrientation.swift',
     '③ ⭐⭐⭐ requestGeometryUpdate 只在 ReaderOrientation.swift（开关直转的唯一入口，别处不许私加转屏）',
     geoUsers.join(', '));
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);