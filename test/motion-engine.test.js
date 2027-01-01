#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：MotionEngine 动画引擎 G1–G7**（2026-12-20 动画引擎 1B）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/motion-engine.test.js
 * 依据：docs/2026-12-20-动画引擎设计.md（I1–I6 / G1–G7）+ 实现计划
 *
 *   G1 8 单元公开签名逐字在位；每个单元实现经过 MotionEngine；两条踩坑修法在位
 *   G2 Motion.swift 之外驱动动画的 withAnimation 只允许白名单（逐文件计数登记；Reader 排除）
 *   G3 默认输入 ⇒ full（行为件在探针里）；阈值常量在位
 *   G4 引擎 + modifier 只用 opacity/offset/scale/numericText/symbolEffect；禁 blur/drawingGroup
 *   G5 MotionKind 每个 case 都有 Trace 打点（静态覆盖 + 探针计数）
 *   G6 CA 后端只在登记 kind 启用（949 真机后 caEnabled=blockEnter/shimmer；tabBump 摘掉回退）；
 *      隔一帧提交；宿主解析必须「尺寸匹配 ∧ 有内容」（build950：空容器不当宿主）
 *   G7 MotionPolicy/MotionTrace 沙盒 swiftc 真编真跑（DEBUG + Release 两份）
 *   2C/G6 行为件：抽**真 MotionEngine Decision/Flags/play/thermalLevel** + 桩注入
 *      （Animation/UIAccessibility/FrameMonitor/ScrollGate/ProcessInfo 同名遮蔽）
 *      与真 MotionPolicy + 真 MotionTrace 一起 swiftc 真编真跑（motion-engine-probe.swift）
 *
 * ⚠️ 既有动画四门禁（motion-max/motion-effects/scroll-perf-keep-animation/app-smoothness）
 *   保持绿不削弱——本门禁是**加**的，不是替代。
 * ⚠️ G2 白名单按**剥注释后实扫**登记：SplashTimeline/SplashScreen 的 withAnimation
 *   只出现在注释里（讲「为什么不用它」）⇒ 代码计数 0，不占白名单名额。
 */
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFileSync, spawnSync } = require('child_process');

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
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const motion = read('QiReaderLite/App/Motion.swift');
const motionCode = strip(motion);
const policy = read('QiReaderLite/App/MotionPolicy.swift');
const trace = read('QiReaderLite/App/MotionTrace.swift');
const engine = read('QiReaderLite/App/MotionEngine.swift');
const engineCode = strip(engine);
const ca = read('QiReaderLite/App/MotionBackendCoreAnimation.swift');
const caCode = strip(ca);
const frame = read('QiReaderLite/App/FrameMonitor.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');

// 从（剥注释后的）源码里抽一个以 anchor 开头的花括号块
function braceBlock(src, anchor) {
  const i = src.indexOf(anchor);
  if (i < 0) return '';
  const open = src.indexOf('{', i);
  if (open < 0) return '';
  let depth = 0;
  for (let j = open; j < src.length; j++) {
    if (src[j] === '{') depth++;
    else if (src[j] === '}') { depth--; if (depth === 0) return src.slice(i, j + 1); }
  }
  return '';
}

console.log('\n── G1 8 单元签名在位 + 实现经过 MotionEngine + 两条踩坑修法 ──');
{
  const sigs = [
    'func cardAppear(_ index: Int = 0, rise: CGFloat = 26, startScale: CGFloat = 0.94, immediate: Bool = false,',
    'func blockAppear(_ token: String) -> some View',
    'func tabBump(active: Bool) -> some View',
    'struct Pressable: ButtonStyle',
    'func iconBounce(_ value: some Equatable) -> some View',
    'struct RollingNumber: View',
    'struct ShimmerBlock: View',
    'struct SkeletonCard: View',
    'func motionScrollGate() -> some View',
  ];
  for (const s of sigs) ok(motion.includes(s), 'G1 签名逐字在位：' + s.slice(0, 60));
  ok(motion.includes('alwaysStagger: Bool = false) -> some View'), 'G1 cardAppear 签名带 alwaysStagger（build 1081）');

  ok(/enum MotionEngine/.test(engine)
     && /static func play\(kind: MotionKind, animation: Animation\?\) -> Decision/.test(engine),
     'G1 引擎唯一入口 MotionEngine.play(kind:animation:) 在位');

  // 每个单元的实现块里必须有 MotionEngine. 调用（kind 一一对应）
  const units = [
    ['private struct CardAppear', '.cardEnter'],
    ['private struct BlockAppear', '.blockEnter'],
    ['private struct TabBump', '.tabBump'],
    ['struct Pressable', '.press'],
    ['struct RollingNumber', '.rollingNumber'],
    ['struct ShimmerBlock', '.shimmer'],
  ];
  for (const [anchor, kind] of units) {
    const blk = braceBlock(motionCode, anchor);
    ok(blk.includes('MotionEngine.play(kind: ' + kind),
       'G1 ' + anchor.replace('private struct ', '').replace('struct ', '') + ' 经过 MotionEngine.play(kind: ' + kind + ')');
  }
  const iconWin = motionCode.slice(motionCode.indexOf('func iconBounce'), motionCode.indexOf('func iconBounce') + 500);
  ok(iconWin.includes('MotionEngine.play(kind: .symbolBounce'), 'G1 iconBounce 经过 MotionEngine.play(kind: .symbolBounce)');
  const gateBlk = braceBlock(motionCode, 'private struct MotionScrollGate');
  ok(gateBlk.includes('MotionEngine.scrollGate(active: active)'), 'G1 MotionScrollGate 经 MotionEngine.scrollGate 转发');
  // SkeletonCard 由 ShimmerBlock + cardAppear 组合 ⇒ 组合即接入
  const skel = braceBlock(motionCode, 'struct SkeletonCard');
  ok(skel.includes('ShimmerBlock('), 'G1 SkeletonCard 由 ShimmerBlock 组合（组合即接入）');

  // 两条踩坑修法（I4）：隔一帧 + 真进屏才播
  for (const anchor of ['private struct CardAppear', 'private struct BlockAppear', 'private struct TabBump']) {
    const blk = braceBlock(motionCode, anchor);
    ok(blk.includes('DispatchQueue.main.asyncAfter(deadline: .now() + 0.02)'),
       'G1/I4① ' + anchor.replace('private struct ', '') + ' 隔一帧（asyncAfter 0.02）在位');
  }
  const cardBlk = braceBlock(motionCode, 'private struct CardAppear');
  ok(cardBlk.includes('.onScrollVisibilityChange(threshold: 0.2)'),
     'G1/I4② CardAppear 真进屏才播（onScrollVisibilityChange）');
  ok(cardBlk.includes('let fresh = Date().timeIntervalSince(born) < 0.6'),
     'G1 首屏错峰瀑布（born < 0.6s）保留');
}

console.log('\n── G2 withAnimation 白名单（Motion.swift 之外；Reader 排除）──');
{
  // 剥注释后实扫登记（2026-12-20）：BookshelfView 5 / BookDetailView 2 / HongguoView 1
  const whitelist = {
    'QiReaderLite/Features/Bookshelf/BookshelfView.swift': 5,
    'QiReaderLite/Features/BookDetail/BookDetailView.swift': 2,
    'QiReaderLite/Features/Hongguo/HongguoView.swift': 1,
    // ⭐ build 1083：新手引导翻页（3 步卡片的步骤切换动画）⇒ 登记 1 处
    'QiReaderLite/Features/Onboarding/OnboardingView.swift': 1,
  };
  const walk = (dir, out = []) => {
    for (const e of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
      const rel = dir + '/' + e.name;
      if (e.isDirectory()) walk(rel, out);
      else if (e.name.endsWith('.swift')) out.push(rel);
    }
    return out;
  };
  const files = walk('QiReaderLite').filter((f) =>
    f !== 'QiReaderLite/App/Motion.swift' && !f.includes('/Reader/'));
  const offenders = [];
  const counts = {};
  for (const f of files) {
    const n = (strip(read(f)).match(/withAnimation\s*[({]/g) || []).length;
    if (n === 0) continue;
    counts[f] = n;
    if (whitelist[f] === undefined || whitelist[f] !== n) offenders.push(f + '=' + n);
  }
  ok(offenders.length === 0,
     'G2 白名单外零 withAnimation（登记：BookshelfView 5 / BookDetailView 2 / HongguoView 1 / OnboardingView 1）',
     offenders.join(', '));
  for (const [f, n] of Object.entries(whitelist)) {
    ok(counts[f] === n, 'G2 白名单计数不变：' + path.basename(f) + ' = ' + n, '实际 ' + (counts[f] || 0));
  }
}

console.log('\n── G3 默认 full + 阈值常量（行为件在 G7 探针①）──');
{
  ok(/static let dropThreshold = 0\.25/.test(policy), 'G3 dropThreshold = 0.25 在位');
  ok(/static let dropHighThreshold = 0\.5/.test(policy), 'G3 dropHighThreshold = 0.5 在位');
  ok(/if inputs\.reduceMotion \{ return \(\.instant, \.swiftUI\) \}/.test(policy),
     'G3/I5 reduceMotion ⇒ instant 规则在位');
  ok(/FrameMonitor\.shared\.start\(\)/.test(app), 'G3 App.init 启动掉帧探针');
  ok(/l\.add\(to: \.main, forMode: \.common\)/.test(frame), 'G3 CADisplayLink common modes（滚动中也走针）');
  const tickBlk = braceBlock(strip(frame), '@objc private func tick');
  ok(!/engineLog|NSLog|print\(/.test(tickBlk) && !/\.append\(|\.map\(|\.filter\(/.test(tickBlk),
     'G3 探针热路径零日志零分配（tick 只相减+定长写入）');
}

console.log('\n── G4 只用图层变换；禁 blur/drawingGroup ──');
{
  for (const [name, code] of [['Motion.swift', motionCode], ['MotionEngine.swift', engineCode],
                              ['MotionBackendCoreAnimation.swift', caCode], ['MotionPolicy.swift', strip(policy)]]) {
    ok(!/\bblur\(/.test(code) && !/drawingGroup/.test(code), 'G4 ' + name + ' 无 blur/drawingGroup');
  }
  const keyPaths = [...caCode.matchAll(/keyPath: "([^"]+)"/g)].map((m) => m[1]);
  const allowed = new Set(['opacity', 'position.x', 'position.y', 'transform', 'transform.scale']);
  ok(keyPaths.length > 0 && keyPaths.every((k) => allowed.has(k)),
     'G4 CA 只动 opacity/position/transform（图层变换）', keyPaths.join(','));
}

console.log('\n── G5 每个 MotionKind 都有 Trace 打点 ──');
{
  const kindEnum = braceBlock(strip(policy), 'enum MotionKind');
  const kinds = [...kindEnum.matchAll(/^\s*case (\w+)/gm)].map((m) => m[1]);
  ok(kinds.length === 7, 'G5 MotionKind 恰 7 个 case', kinds.join(','));
  for (const k of kinds) {
    ok(motionCode.includes('kind: .' + k), 'G5 Motion.swift 有 kind: .' + k + ' 的 play 调用');
  }
  const records = (engineCode.match(/MotionTrace\.shared\.record\(/g) || []).length;
  ok(records >= 2, 'G5 引擎两条路径（正常/单 kind 回退）都打点', '只有 ' + records + ' 处');
}

console.log('\n── G6 CA 只在登记 kind 启用；2A 三 kind 接线；隔一帧提交 ──');
{
  ok(/static let caRegisteredKinds: Set<MotionKind> = \[\.blockEnter, \.tabBump, \.shimmer\]/.test(policy),
     'G6 登记表恰为 blockEnter/tabBump/shimmer（单一真相）');
  ok(/var caEnabled: Set<MotionKind> = \[\.blockEnter, \.shimmer\]/.test(engine),
     'G6 caEnabled = blockEnter/shimmer（949 真机 tabBump 摘掉回退 SwiftUI；每 kind 独立开关）');
  ok(/guard MotionPolicy\.caRegisteredKinds\.contains\(kind\) else \{ return \}/.test(ca),
     'G6 CA commit 拒绝未登记 kind');
  ok(caCode.includes('DispatchQueue.main.asyncAfter(deadline: .now() + 0.02)'),
     'G6/I4① CA 隔一帧提交契约在位');
  // 2A：三个登记 kind 的 modifier 必须有 CA 分支 + 宿主找不到回退 SwiftUI
  for (const [anchor, label] of [['private struct BlockAppear', 'BlockAppear'],
                                 ['private struct TabBump', 'TabBump'],
                                 ['struct ShimmerBlock', 'ShimmerBlock']]) {
    const blk = braceBlock(motionCode, anchor);
    ok(blk.includes('decision.backend == .coreAnimation'), 'G6/2A ' + label + ' 有 CA 分支');
  }
  for (const anchor of ['private struct BlockAppear', 'private struct TabBump']) {
    const blk = braceBlock(motionCode, anchor);
    ok(blk.includes('CAHostProbe(') && blk.includes('fallback:'),
       'G6/2A ' + anchor.replace('private struct ', '') + ' 宿主找不到 ⇒ fallback 回退 SwiftUI');
  }
  ok(/if v is UIWindow \{ return nil \}/.test(ca),
     'G6/2A 宿主解析绝不拿窗口层乱动（尺寸不匹配 ⇒ nil ⇒ 回退）');
  // 未登记 kind 一律不碰 CA（防半成品扩散）
  for (const anchor of ['private struct CardAppear', 'struct Pressable', 'struct RollingNumber']) {
    const blk = braceBlock(motionCode, anchor);
    ok(!blk.includes('coreAnimation'),
       'G6 ' + anchor.replace('private struct ', '').replace('struct ', '') + '（未登记）不碰 CA');
  }
  const iconWin2 = motionCode.slice(motionCode.indexOf('func iconBounce'), motionCode.indexOf('func iconBounce') + 500);
  ok(!iconWin2.includes('coreAnimation'), 'G6 iconBounce（未登记）不碰 CA');
}

console.log('\n── 2B cardEnter transform-only 变体（掉帧才降；full 逐字不变；I1 不砍动画）──');
{
  ok(/var cardTransformOnly = true/.test(engine), '2B 独立开关 cardTransformOnly 默认开');
  const cardBlk2 = braceBlock(motionCode, 'private struct CardAppear');
  ok(cardBlk2.includes('transformOnly = decision.tier == .transformOnly && MotionEngine.flags.cardTransformOnly'),
     '2B 每次 play 实时判定 + 独立开关串联');
  // transformOnly 分支：无 opacity、只留原地 pop（scale）——**不许再上浮**
  const toBranch = (cardBlk2.split('if transformOnly {')[1] || '').split('} else {')[0] || '';
  ok(toBranch.length > 0 && !/\.opacity\(/.test(toBranch),
     '2B transformOnly 分支不挂 opacity（少一层离屏合成组）');
  // ⭐ 2026-12-24 用户：「发现页…卡片先出现再往上弹一下，这样不对，应该直接弹出来，不应该在中间卡一下」
  //   ⇒ transformOnly 档没有淡入遮住起始帧（卡片本就可见）⇒ 上浮 offset 会变成「先出现再往上弹」
  //      ⇒ 去掉上浮，只留 scaleEffect 原地 pop
  ok(!/\.offset\(/.test(toBranch) && toBranch.includes('.scaleEffect(shown ? 1 : startScale)'),
     '2026-12-24 transformOnly 只留原地 pop（无 offset 上浮，不再「先出现再往上弹」）');
  const fullBranch = (cardBlk2.split('} else {')[1] || '');
  ok(fullBranch.includes('.opacity(shown ? 1 : 0)') && fullBranch.includes('.scaleEffect(shown ? 1 : startScale)')
     && !/\.offset\(/.test(fullBranch),
     '2026-12-24 full 分支：淡入 + 原地 pop（不再上浮）');
  ok(cardBlk2.includes('let playAnim = (transformOnly && !alwaysStagger) ? Motion.spring() : anim')
     && cardBlk2.includes('withAnimation(playAnim) { shown = true }'),
     'transformOnly 档默认不吃错峰延迟；alwaysStagger（书源列表）例外 —— 仍一个一个弹');
  // 两条触发通道两个档位共用（不许 transformOnly 绕开真进屏触发）
  ok((cardBlk2.match(/triggers\(content/g) || []).length === 2,
     '2B 两个档位走同一 triggers（onScrollVisibilityChange/onAppear 不丢）');
}

console.log('\n── G7 纯逻辑层沙盒 swiftc 真编真跑（DEBUG + Release）──');
{
  for (const [name, src] of [['MotionPolicy.swift', policy], ['MotionTrace.swift', trace]]) {
    const imports = [...src.matchAll(/^import (\w+)/gm)].map((m) => m[1]);
    ok(imports.length === 1 && imports[0] === 'Foundation',
       'G7 ' + name + ' 只 import Foundation（不碰 UIKit）', imports.join(','));
  }
  const candidates = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
  let swiftc = null;
  for (const c of candidates) {
    try { execFileSync(c, ['--version'], { stdio: 'pipe' }); swiftc = c; break; } catch {}
  }
  if (!swiftc) {
    console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译真跑（正则钉住仍生效；CI macOS 会跑）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'motion-engine-'));
    const env = { ...process.env };
    if (fs.existsSync('/tmp/swift/usr/lib/swift/linux')) {
      env.LD_LIBRARY_PATH = '/tmp/swift/usr/lib/swift/linux' + (env.LD_LIBRARY_PATH ? ':' + env.LD_LIBRARY_PATH : '');
    }
    fs.copyFileSync(path.join(ROOT, 'QiReaderLite/App/MotionPolicy.swift'), path.join(tmp, 'MotionPolicy.swift'));
    fs.copyFileSync(path.join(ROOT, 'QiReaderLite/App/MotionTrace.swift'), path.join(tmp, 'MotionTrace.swift'));
    fs.copyFileSync(path.join(ROOT, 'test/motion-policy-probe.swift'), path.join(tmp, 'main.swift'));
    const files = ['MotionPolicy.swift', 'MotionTrace.swift', 'main.swift'].map((f) => path.join(tmp, f));
    for (const [label, flags, bin] of [['DEBUG', ['-D', 'DEBUG'], 'probe-d'], ['Release', ['-O'], 'probe-r']]) {
      const build = spawnSync(swiftc, [...flags, ...files, '-o', path.join(tmp, bin)],
                              { encoding: 'utf8', env, timeout: 180000 });
      ok(build.status === 0, 'G7 swiftc 真编译（' + label + '：真 MotionPolicy + 真 MotionTrace + 探针）',
         (build.stderr || '').split('\n').filter((l) => l.includes('error')).slice(0, 3).join(' | '));
      if (build.status === 0) {
        const run = spawnSync(path.join(tmp, bin), [], { encoding: 'utf8', env, timeout: 60000 });
        ok(run.status === 0 && /MOTION_OK/.test(run.stdout || ''),
           'G7 探针真跑全过（' + label + '）',
           (run.stdout || '').split('\n').filter((l) => l.includes('✗')).slice(0, 5).join(' | '));
      }
    }
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

console.log('\n── 2C/G6 行为件：抽真 play + 桩注入沙盒真编真跑（DEBUG + Release）──');
{
  // 静态钉：四个抽取锚点 + flags 行必须逐字在位（抽不出来 = 引擎被搬空/改名）
  const decisionBlk = braceBlock(engineCode, 'struct Decision');
  const flagsBlk = braceBlock(engineCode, 'struct Flags');
  const playBlk = braceBlock(engineCode, 'static func play');
  const thermalBlk = braceBlock(engineCode, 'private static func thermalLevel');
  const flagsLine = (engineCode.match(/^\s*static var flags = Flags\(\)\s*$/m) || [''])[0];
  ok(decisionBlk && flagsBlk && playBlk && thermalBlk && flagsLine,
     '2C 真 Decision/Flags/play/thermalLevel + flags 锚点全部在位');
  ok(playBlk.includes('guard flags.enabledKinds.contains(kind) else {'),
     '2C 单 kind 回退通道锚点在位（摘掉 enabledKinds ⇒ 不决策不降档）');
  ok(playBlk.includes('anim = nil'),
     '2C instant ⇒ 曲线置 nil 锚点在位');

  const candidates2 = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
  let swiftc2 = null;
  for (const c of candidates2) {
    try { execFileSync(c, ['--version'], { stdio: 'pipe' }); swiftc2 = c; break; } catch {}
  }
  if (!swiftc2 || !decisionBlk || !flagsBlk || !playBlk || !thermalBlk || !flagsLine) {
    if (!swiftc2) console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译真跑（正则钉住仍生效；CI macOS 会跑）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'motion-engine-2c-'));
    const env = { ...process.env };
    if (fs.existsSync('/tmp/swift/usr/lib/swift/linux')) {
      env.LD_LIBRARY_PATH = '/tmp/swift/usr/lib/swift/linux' + (env.LD_LIBRARY_PATH ? ':' + env.LD_LIBRARY_PATH : '');
    }
    // 真引擎决策链：只抽决策相关四块 + flags 行，包回 enum MotionEngine（逐字，不改写）
    const engineReal = 'import Foundation\n\nenum MotionEngine {\n'
      + [decisionBlk, flagsBlk, flagsLine.trim(), playBlk, thermalBlk].join('\n\n') + '\n}\n';
    fs.writeFileSync(path.join(tmp, 'EngineReal.swift'), engineReal);
    // 桩：只替身 UIKit/SwiftUI 输入面；ProcessInfo 同名遮蔽 Foundation（热状态注入）
    const stubs = `import Foundation

struct Animation {}
enum UIAccessibility { static var isReduceMotionEnabled = false }
final class FrameMonitor {
    static let shared = FrameMonitor()
    var droppedRatio: Double = 0
}
final class ScrollGate {
    static let shared = ScrollGate()
    var depth = 0
}
final class ProcessInfo {
    enum ThermalState { case nominal, fair, serious, critical }
    static let processInfo = ProcessInfo()
    var thermalState = ThermalState.nominal
}
`;
    fs.writeFileSync(path.join(tmp, 'Stubs.swift'), stubs);
    fs.copyFileSync(path.join(ROOT, 'QiReaderLite/App/MotionPolicy.swift'), path.join(tmp, 'MotionPolicy.swift'));
    fs.copyFileSync(path.join(ROOT, 'QiReaderLite/App/MotionTrace.swift'), path.join(tmp, 'MotionTrace.swift'));
    fs.copyFileSync(path.join(ROOT, 'test/motion-engine-probe.swift'), path.join(tmp, 'main.swift'));
    const files = ['MotionPolicy.swift', 'MotionTrace.swift', 'EngineReal.swift', 'Stubs.swift', 'main.swift']
      .map((f) => path.join(tmp, f));
    for (const [label, flags, bin] of [['DEBUG', ['-D', 'DEBUG'], 'engine-d'], ['Release', ['-O'], 'engine-r']]) {
      const build = spawnSync(swiftc2, [...flags, ...files, '-o', path.join(tmp, bin)],
                              { encoding: 'utf8', env, timeout: 180000 });
      ok(build.status === 0, '2C swiftc 真编译（' + label + '：真 play + 真 Policy/Trace + 桩 + 探针）',
         (build.stderr || '').split('\n').filter((l) => l.includes('error')).slice(0, 3).join(' | '));
      if (build.status === 0) {
        const run = spawnSync(path.join(tmp, bin), [], { encoding: 'utf8', env, timeout: 60000 });
        ok(run.status === 0 && /ENGINE_OK/.test(run.stdout || ''),
           '2C 引擎决策链探针真跑全过（' + label + '）',
           (run.stdout || '').split('\n').filter((l) => l.includes('✗')).slice(0, 5).join(' | '));
      }
    }
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

console.log('\n── G6 宿主解析行为件（build950 修复：空容器不当宿主）──');
{
  // 静态钉：尺寸匹配必须串联 hasContent；hasContent 三条件逐字在位
  ok(/if abs\(s\.width - target\.width\) <= 2, abs\(s\.height - target\.height\) <= 2, hasContent\(v\) \{/.test(ca),
     'G6/950 尺寸匹配 ∧ hasContent 串联在位（光尺寸匹配 = 949 根因）');
  const hasContentBlk = braceBlock(caCode, 'private static func hasContent');
  ok(hasContentBlk.includes('v.layer.contents != nil || v.subviews.count > 1 || (v.layer.sublayers?.count ?? 0) > 1'),
     'G6/950 hasContent 三条件逐字在位（有绘制/多子视图/多子层）');

  const resolveBlk = braceBlock(caCode, 'static func resolveHostLayer');
  const candidates3 = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
  let swiftc3 = null;
  for (const c of candidates3) {
    try { execFileSync(c, ['--version'], { stdio: 'pipe' }); swiftc3 = c; break; } catch {}
  }
  if (!swiftc3 || !resolveBlk || !hasContentBlk) {
    if (!swiftc3) console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译真跑（正则钉住仍生效；CI macOS 会跑）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'motion-host-'));
    const env = { ...process.env };
    if (fs.existsSync('/tmp/swift/usr/lib/swift/linux')) {
      env.LD_LIBRARY_PATH = '/tmp/swift/usr/lib/swift/linux' + (env.LD_LIBRARY_PATH ? ':' + env.LD_LIBRARY_PATH : '');
    }
    // 真解析逻辑：只抽 resolveHostLayer + hasContent，包回 enum（逐字，不改写）
    const real = 'import Foundation\n\nenum MotionBackendCoreAnimation {\n'
      + [resolveBlk, hasContentBlk].join('\n\n') + '\n}\n';
    fs.writeFileSync(path.join(tmp, 'HostReal.swift'), real);
    // 桩：只替身 UIKit 层级面（add 同步维护 subviews/superview/sublayers）
    const stubs = `import Foundation

class CALayer {
    var contents: AnyObject?
    var sublayers: [CALayer]?
}
class UIView {
    var bounds = CGRect(x: 0, y: 0, width: 0, height: 0)
    var superview: UIView?
    var subviews: [UIView] = []
    let layer = CALayer()
    func add(_ child: UIView) {
        subviews.append(child)
        child.superview = self
        var ls = layer.sublayers ?? []
        ls.append(child.layer)
        layer.sublayers = ls
    }
}
class UIWindow: UIView {}
`;
    fs.writeFileSync(path.join(tmp, 'Stubs.swift'), stubs);
    fs.copyFileSync(path.join(ROOT, 'test/motion-host-probe.swift'), path.join(tmp, 'main.swift'));
    const files = ['HostReal.swift', 'Stubs.swift', 'main.swift'].map((f) => path.join(tmp, f));
    for (const [label, flags, bin] of [['DEBUG', ['-D', 'DEBUG'], 'host-d'], ['Release', ['-O'], 'host-r']]) {
      const build = spawnSync(swiftc3, [...flags, ...files, '-o', path.join(tmp, bin)],
                              { encoding: 'utf8', env, timeout: 180000 });
      ok(build.status === 0, 'G6/950 swiftc 真编译（' + label + '：真 resolveHostLayer/hasContent + 桩 + 探针）',
         (build.stderr || '').split('\n').filter((l) => l.includes('error')).slice(0, 3).join(' | '));
      if (build.status === 0) {
        const run = spawnSync(path.join(tmp, bin), [], { encoding: 'utf8', env, timeout: 60000 });
        ok(run.status === 0 && /HOST_OK/.test(run.stdout || ''),
           'G6/950 宿主解析探针真跑全过（' + label + '）',
           (run.stdout || '').split('\n').filter((l) => l.includes('✗')).slice(0, 5).join(' | '));
      }
    }
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);