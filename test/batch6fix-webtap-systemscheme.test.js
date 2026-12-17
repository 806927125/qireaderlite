#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批6 真机两条回归**（2026-12-17 用户：「区域自定义网页主题不生效」「跟随系统不跟随」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/batch6fix-webtap-systemscheme.test.js
 *
 * ① 网页主题点击区域：批6 只改了原生 Pager/Vertical，网页主题的点按走 JS（R.hit / tap）
 *    ⇒ 设置必须随 configure 下发进 cfg，R.hit 与 tap 都按 zoneAct 分发；
 *    互动内容（段评/重试/data-tap/链接/按钮/scrub）仍优先；tapBoth 老开关仍优先；
 *    Swift 兜底（JS 未就绪）也按设置分发；配置 key 含三区值（改了立刻重下发）
 * ② 跟随系统：Info.plist 曾钉死 UIUserInterfaceStyle=Light ⇒ 全 App trait 永远浅色
 *    ⇒ preferredColorScheme(nil) 也救不回来 ⇒ 删键（= Automatic）；
 *    RootView 按 ShellAppearance.scheme 施加（system ⇒ nil ⇒ 真跟随）
 * ③ 内嵌 runtime JS 必须语法合法（vm 编译整段）
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const engine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
const runtime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
const plist = read('Config/Info.plist');
const rootView = read('QiReaderLite/App/RootView.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const settingsView = read('QiReaderLite/Features/Settings/SettingsView.swift');

console.log('\n── ① 网页主题：点击区域设置下发 + JS 分发 ──');
{
  ok(/"tapLeft": settings\.tapLeft\.rawValue, "tapCenter": settings\.tapCenter\.rawValue,\s*"tapRight": settings\.tapRight\.rawValue/.test(engine),
     '① ⭐⭐⭐⭐⭐ configure 下发三区动作（网页主题与原生同一套设置键）');
  ok(/\\\(settings\.tapLeft\.rawValue\)\|\\\(settings\.tapCenter\.rawValue\)\|\\\(settings\.tapRight\.rawValue\)/.test(engine),
     '① ⭐⭐⭐ 配置 key 含三区值（设置一改 ⇒ key 变 ⇒ 立刻重 configure，不用重开书）');
  const mNoKey = engine.split('|\\(settings.tapLeft.rawValue)|\\(settings.tapCenter.rawValue)|\\(settings.tapRight.rawValue)').join('');
  ok(!/\\\(settings\.tapLeft\.rawValue\)\|/.test(mNoKey),
     '① 变异：key 不含三区值 ⇒ 会被上面那条抓住（改了设置网页端收不到）');
  ok(/pageCurl\.tapZones = \(settings\.tapLeft, settings\.tapCenter, settings\.tapRight, settings\.tapToTurnBothSides\)/.test(engine),
     '① ⭐⭐ 卷页控制器同步拿到三区 + tapBoth（JS 未就绪的兜底路径）');
  ok(/case "used", "scrub", "none": break/.test(engine),
     '① ⭐⭐⭐ Swift 认 JS 的 none（无动作区真无动作，不落进兜底乱翻页）');
  ok(/let action: TapZoneAction = point\.x < width \/ 3 \? \(z\.both \? \.next : z\.left\)/.test(engine)
     && /case \.previous: self\.turn\(forward: false\)/.test(engine),
     '① ⭐⭐ 兜底分发按设置（不再写死三等分）；previous/next/menu/none 全接');
  const mFallback = engine.split('let action: TapZoneAction = point.x < width / 3 ? (z.both ? .next : z.left)')
    .join('let action: TapZoneAction = .previous');
  ok(!/let action: TapZoneAction = point\.x < width \/ 3 \? \(z\.both \? \.next : z\.left\)/.test(mFallback),
     '① 变异：兜底写死 ⇒ 会被上面那条抓住');
  // JS 侧
  ok(/tapLeft: 'previous', tapCenter: 'menu', tapRight: 'next'/.test(runtime),
     '① ⭐⭐ cfg 默认三区 = 原版行为（previous/menu/next，老用户无感）');
  ok(/function zoneAct\(cx\) \{/.test(runtime)
     && /cx < W \/ 3 \? \(cfg\.tapBoth \? 'next' : cfg\.tapLeft\)/.test(runtime)
     && /: cx < W \* 2 \/ 3 \? cfg\.tapCenter/.test(runtime)
     && /: \(cfg\.tapBoth \? 'next' : cfg\.tapRight\);/.test(runtime),
     '① ⭐⭐⭐⭐⭐ zoneAct：左/中/右按 cfg 分发；tapBoth 开着左右强制下一页（与原生逐字同口径）');
  ok(/return a === 'previous' \? 'prev' : a === 'next' \? 'next' : a === 'menu' \? 'menu' : 'none';/.test(runtime),
     '① ⭐⭐ 动作映射齐全（previous→prev / next / menu / none）');
  ok(/if \(cfg\.menu\) return 'menu';\s*return zoneAct\(x\);/.test(runtime),
     '① ⭐⭐⭐ R.hit（系统卷页路径）：菜单在场收菜单；否则走 zoneAct');
  const mHitHard = runtime.split("if (cfg.menu) return 'menu';\n        return zoneAct(x);")
    .join("if (cfg.menu || (x > W / 3 && x < W * 2 / 3)) return 'menu';\n        return (cfg.tapBoth || x >= W * 2 / 3) ? 'next' : 'prev';");
  ok(!/return zoneAct\(x\);/.test(mHitHard),
     '① 变异：R.hit 退回写死三等分 ⇒ 会被上面那条抓住（网页主题又不生效）');
  ok(/const a = zoneAct\(cx\);\s*if \(a === 'menu'\) return post\('menu'\);\s*if \(a === 'none'\) return;\s*turn\(a === 'next'\);/.test(runtime),
     '① ⭐⭐⭐ tap（网页自绘路径）：同一套 zoneAct；none 真无动作');
  const mTapHard = runtime.split('const a = zoneAct(cx);').join('const a = cx >= W * 2 / 3 ? \'next\' : \'prev\';');
  ok(!/const a = zoneAct\(cx\);/.test(mTapHard),
     '① 变异：tap 退回写死 ⇒ 会被上面那条抓住');
  // 互动内容优先级不许被区域分发抢走
  ok(/if \(closest\('#scrub-hit, \[data-scrub\]'\)\) return 'scrub';/.test(runtime)
     && /if \(comment\) \{ post\('action', \{ paragraph: \+comment\.dataset\.comment \}\); return 'used'; \}/.test(runtime)
     && /if \(closest\('a, button, input'\)\) return 'used';/.test(runtime),
     '① ⭐⭐⭐ 段评/重试/data-tap/链接/按钮/scrub 仍优先（区域分发只兜普通正文点按）');
  ok(/if \(cfg\.menu \|\| !paged\(\)\) return post\('menu'\);/.test(runtime),
     '① ⭐⭐ 网页滚动模式点按仍出菜单（原行为，不乱改）');
}

console.log('\n── ② 跟随系统：plist 不许钉死外观 ──');
{
  // 注释里写着改造原因（含这个词）⇒ 剥掉 XML 注释再判
  const plistCode = plist.replace(/<!--[\s\S]*?-->/g, '');
  ok(!/UIUserInterfaceStyle/.test(plistCode),
     '② ⭐⭐⭐⭐⭐ Info.plist 无 UIUserInterfaceStyle（钉死 Light = 全 App 永远浅色，跟随系统失效的根因）');
  const mPlist = plistCode + '\n<key>UIUserInterfaceStyle</key>\n<string>Light</string>';
  ok(/UIUserInterfaceStyle/.test(mPlist),
     '② 变异：把 Light 钉回去 ⇒ 会被上面那条抓住（系统深色切了白切）');
  ok(/\.preferredColorScheme\(ShellAppearance\.scheme\(shellAppearance\)\)/.test(rootView),
     '② ⭐⭐⭐ RootView 按设置施加（system ⇒ nil ⇒ 真跟随系统）');
  ok(/static func scheme\(_ raw: String\) -> ColorScheme\? \{/.test(app)
     && /default: return nil/.test(app),
     '② ⭐⭐⭐ system 档映射 nil（不是映射成 .dark/.light 假跟随）');
  ok(/Text\("跟随系统"\)\.tag\(ShellAppearance\.auto\)/.test(settingsView),
     '② ⭐⭐ 设置页「外观」有跟随系统档（默认值就是它）');
  ok(/@AppStorage\(ShellAppearance\.key\) private var shellAppearance: String = ShellAppearance\.auto/.test(rootView),
     '② ⭐⭐ 默认 = 跟随系统');
}

console.log('\n── ③ 内嵌 runtime JS 整段语法合法 ──');
{
  const lines = runtime.split('\n');
  const start = lines.findIndex(l => l.includes('static let runtimeJS = #"""'));
  const end = lines.findIndex((l, i) => i > start && l.trim() === '"""#');
  let compiled = false;
  try {
    new vm.Script(lines.slice(start + 1, end).join('\n'));
    compiled = true;
  } catch (e) {
    console.log('    JS 编译错误：' + e.message);
  }
  ok(start >= 0 && end > start && compiled,
     '③ ⭐⭐⭐ runtimeJS 提取后 vm 编译通过（改 JS 手滑一个括号 = 网页主题全废，这里当场抓）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);