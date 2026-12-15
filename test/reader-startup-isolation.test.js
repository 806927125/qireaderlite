#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **门禁：阅读器启动链不得再挂「后台回调型子系统」，且隔离必须由类型承载**（2026-11-30）⭐⭐⭐⭐⭐⭐⭐⭐⭐
 *
 * ── 事实链（真机 .ips + 二进制反查 + Swift 编译器实证，四方闭合）──
 *   ① 真机 build335 `.ips`：崩溃线程 = **后台 `NSOperationQueue`**（QOS UTILITY），
 *      栈 = `VoicePackTransfer.observe(_:)` 的重抽象 thunk
 *      → `_swift_task_checkIsolatedSwift` → `_dispatch_assert_queue_fail` ⇒ **EXC_BREAKPOINT** ⭐⭐⭐
 *   ② 二进制反查：崩溃地址落在 **`observe` 的重抽象 thunk**（不是闭包体）
 *      ⇒ 崩的是「**隔离被擦除**」那一层 ⇒ 改闭包体写法没用 ⇒ 要改**类型** ⭐⭐⭐
 *   ③ 编译器实证（Swift 6.3 + `-default-isolation MainActor`，与生产同款）：
 *      · 非隔离槽位 + @MainActor 闭包体 ⇒ **要么编译失败，要么 SIL 带 `@isolated(any)` 运行时检查**
 *        ⇒ 两种都危险 ⇒ **不能指望编译器兜底** ⇒ 必须有门禁 ⭐⭐⭐
 *      · `@MainActor @Sendable` 槽位 + 后台直调 ⇒ **编译器必须拒绝**
 *        ⇒ 「把隔离写进类型」是**语言强制**的修法 ⭐⭐⭐⭐⭐
 *      · 生产形态（类型带隔离 + `DispatchQueue.main.async`）⇒ 编译通过且 **0 处 `@isolated(any)`**
 *        ⇒ 没有运行时隔离检查 ⇒ 不可能触发 dispatch 断言 ⭐⭐⭐⭐⭐
 *   ④ **共因层**：build335 之所以「点开始阅读就崩」，是因为
 *      `AppModel.init` 的**默认参数**构造了 `LocalVoiceStore()`（语音包下载器）
 *      ⇒ 一个跟「读书」毫无关系的子系统被挂在读书的启动链上 ⇒ 它炸，阅读器就炸 ⭐⭐⭐⭐⭐
 *
 * ── ⭐⭐⭐⭐⭐ **本门禁钉的三件事** ────────────────────────────────
 *   **A. 结构隔离**：`AppModel` 的默认参数里**不许**再出现 `LocalVoiceStore()`
 *      ⇒ 语音包子系统**彻底离开**「点开始阅读」的启动路径 ⭐⭐⭐
 *      ⇒ 即使那套代码将来又出问题，也**炸不到阅读器** ⇒ 根因层面的隔离 ⭐⭐⭐⭐⭐
 *   **B. 同款地雷已拆**：`SystemVoiceEngine` / `PCMCollector` 必须是 `nonisolated`
 *      ⇒ 它们在**后台队列 / 系统回调线程**上被调用 ⇒ 若带 @MainActor 就会擦除 ⇒ 💥 ⭐⭐⭐
 *   **C. 语言语义**（编译器当裁判）：上面三条判据由**编译器**验证，不是文本匹配 ⭐⭐⭐⭐⭐
 *
 * ── ⚠️ **为什么不能只做文本匹配** ⭐──
 *   build335 的教训：上一版门禁钉「闭包体写法」，**被真机证伪** ⇒ 门禁钉错了东西 ⇒ 再绿也没用 ⭐⭐⭐
 *   ⇒ 本门禁的 C 组用**编译器当裁判** ⇒ 钉的是**语言语义**，不是字符串 ⭐⭐⭐⭐⭐
 *
 * ── 依赖 ──
 *   Swift toolchain（沙盒里 `/workspace/.toolchain/swift-6.3-*`，或 `../.toolchain/swift`）。
 *   **没装就跳过编译部分**（静态部分照跑）⇒ 绝不用「跳过」冒充「通过」⭐⭐⭐
 *
 * 配套变异对照：`test/mutation-reader-startup-isolation.sh` ⭐⭐⭐
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync, spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

// ── 剥注释（项目纪律：注释里写的东西不算代码）────────────────────
const stripComments = (src) => src
  .split('\n')
  .map((l) => {
    const t = l.trim();
    if (t.startsWith('//')) return '';
    const i = l.indexOf('//');
    return i >= 0 ? l.slice(0, i) : l;
  })
  .join('\n');

const APPMODEL_REL = 'LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift';
const LOCALVOICE_REL = 'LegadoEngine/Sources/ChaiyueReader/LocalVoice.swift';
const HOST_REL = 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift';

console.log('\n── ① A 组：结构隔离（语音包子系统不许挂在「点开始阅读」的启动链上）──');
const appModel = read(APPMODEL_REL);
const appCode = stripComments(appModel);
ok(appModel.length > 0, `① ${APPMODEL_REL} 在`);

// A1：两个 init 的参数列表里都不许有 LocalVoiceStore()
const initBlocks = [...appCode.matchAll(/init\s*\([^)]*\)/g)].map((m) => m[0]);
ok(initBlocks.length >= 2, '① 找得到 AppModel 的两个 init', `只找到 ${initBlocks.length} 个`);
const initWithVoice = initBlocks.filter((b) => /LocalVoiceStore\s*\(/.test(b));
ok(initWithVoice.length === 0,
   '⭐ A1 AppModel 的 init【默认参数】里没有 LocalVoiceStore()（⇒ 打开阅读器不再构造语音包下载器）',
   initWithVoice.join(' | '));

// A2：voiceStore 必须是懒加载（@Observable 不支持 lazy var ⇒ 用显式后备存储）
ok(/@ObservationIgnored\s+private\s+var\s+_voiceStore\s*:\s*LocalVoiceStore\?/.test(appCode),
   '⭐ A2 voiceStore 的后备存储是 @ObservationIgnored private var（⇒ 手写懒加载）');
ok(/var\s+voiceStore\s*:\s*LocalVoiceStore\s*\{/.test(appCode),
   '⭐ A2 voiceStore 是【计算属性】（⇒ 第一次用到才构造）');
ok(!/let\s+voiceStore\s*:\s*LocalVoiceStore/.test(appCode),
   '⭐ A2 voiceStore 不是存储属性（⇒ 不会在 AppModel 构造时建）');

// A3：全仓构造点只有一处（AppModel 的懒加载体内）
const scanDirs = [
  'LegadoEngine/Sources/ChaiyueReader',
  'QiReaderLite',
];
let ctorSites = [];
const walk = (dir) => {
  for (const e of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
    if (e.name === 'node_modules' || e.name.startsWith('.')) continue;
    const rel = path.join(dir, e.name);
    if (e.isDirectory()) walk(rel);
    else if (e.name.endsWith('.swift')) {
      const src = stripComments(read(rel));
      src.split('\n').forEach((l, i) => {
        if (/LocalVoiceStore\s*\(/.test(l)) ctorSites.push(`${rel}:${i + 1}`);
      });
    }
  }
};
scanDirs.forEach(walk);
ok(ctorSites.length === 1 && ctorSites[0].startsWith(APPMODEL_REL),
   '⭐ A3 全仓只有一处构造 LocalVoiceStore（= 懒加载体内）',
   ctorSites.join(', '));

// A4：宿主日志要能定位崩点（造 AppModel 前后各一条）
const host = stripComments(read(HOST_REL));
ok(/engineLog\(.*造 AppModel/.test(host) && /engineLog\(.*AppModel 已建/.test(host),
   '⭐ A4 宿主有「造 AppModel」前后两条日志（⇒ 真机崩了能一眼看出崩在哪一步）');

console.log('\n── ② B 组：同款地雷（后台线程上被调的类型不许带 @MainActor）──');
const lvCode = stripComments(read(LOCALVOICE_REL));
const lvsCode = stripComments(read('LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift'));
ok(/nonisolated\s+final\s+class\s+SystemVoiceEngine/.test(lvCode),
   '⭐ B1 SystemVoiceEngine 是 nonisolated（⇒ 后台队列上调它不会擦除隔离）');
ok(/nonisolated\s+private\s+final\s+class\s+PCMCollector/.test(lvCode),
   '⭐ B2 PCMCollector 是 nonisolated 类（⇒ AVSpeechSynthesizer 的回调线程上调它不会擦除隔离）'
   + '｜⚠️ 试过 nonisolated(unsafe) 方法：编译器报「main actor-isolated property can not be mutated」'
   + ' ⇒ 只放宽调用点、不放宽方法体里的存储属性 ⇒ 必须标【类】');

// B2B：⭐⭐⭐ 二进制普查发现的**最后一处擦除**（build337 的 allTasks）必须被钉住 ⭐⭐⭐
ok(/nonisolated\s+private\s+static\s+func\s+collectAndDispatch\s*\(/.test(lvsCode),
   '⭐ B2B 语音包的【整个后台体】被挪进了 nonisolated 静态函数 collectAndDispatch'
   + '（⇒ 那个 addOperation 闭包在非隔离上下文里成形 ⇒ 不会被推成 @MainActor ⇒ 无擦除）');
const allTasksBlock = (lvsCode.match(/private func allTasks[\s\S]*?\n    \}/) || [''])[0];
const dispatchBlock = (lvsCode.match(/nonisolated private static func collectAndDispatch[\s\S]*?\n    \}/) || [''])[0];
ok(allTasksBlock && !/await\s+session\.allTasks/.test(allTasksBlock) && !/addOperation/.test(allTasksBlock),
   '⭐ B2B allTasks 里不再直接 await / addOperation（⇒ 那两样正是把嵌套闭包拖成 @MainActor 的元凶）',
   allTasksBlock ? (allTasksBlock.match(/await[^\n]*/) || [''])[0] : '（找不到 allTasks）');
ok(dispatchBlock && /addOperation/.test(dispatchBlock),
   '⭐ B2B addOperation 落在 nonisolated 静态函数里（⇒ 它在非隔离上下文成形 ⇒ 类型匹配 ⇒ 无擦除 thunk）');

// B3：阅读器模块里「后台回调点」的文件清单（新增必须显式登记 ⇒ 门禁才拦得住）
const BG_SITES = [
  { re: /addOperation\s*\{/, why: 'OperationQueue 后台队列' },
  { re: /DispatchQueue\.global\s*\(/, why: 'GCD 全局队列' },
  { re: /Task\.detached\s*\(/, why: 'detached 任务（不继承 actor）' },
  { re: /^\s*queue\.async\s*\{/m, why: '自建 DispatchQueue 的后台队列' },
  { re: /\.write\s*\(\s*\w+.*\)\s*\{/, why: 'AVSpeechSynthesizer.write 回调（系统自己的线程）' },
  { re: /CTFontDescriptorMatchFontDescriptorsWithProgressHandler/, why: 'CoreText 进度回调' },
];
const bgFiles = {};
for (const dir of ['LegadoEngine/Sources/ChaiyueReader', 'LegadoEngine/Sources/ChaiyueReaderKit',
                   'LegadoEngine/Sources/ChaiyueReaderServices']) {
  if (!fs.existsSync(path.join(ROOT, dir))) continue;
  const walk2 = (d) => {
    for (const e of fs.readdirSync(path.join(ROOT, d), { withFileTypes: true })) {
      if (e.name.startsWith('.')) continue;
      const rel = path.join(d, e.name);
      if (e.isDirectory()) walk2(rel);
      else if (e.name.endsWith('.swift')) {
        const src = stripComments(read(rel));
        for (const s of BG_SITES) if (s.re.test(src)) (bgFiles[rel] = bgFiles[rel] || []).push(s.why);
      }
    }
  };
  walk2(dir);
}
// 白名单：每一条都要写明「为什么安全」
const BG_ALLOW = {
  'LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift':
    'VoicePackTransfer 是 nonisolated final class ⇒ 成员都非隔离 ⇒ 闭包体不可能要求 @MainActor',
  'LegadoEngine/Sources/ChaiyueReader/LocalVoice.swift':
    '后台队列只调 nonisolated 的 SystemVoiceEngine/PCMCollector ⇒ 闭包体不碰 @MainActor 状态',
  'LegadoEngine/Sources/ChaiyueReader/SpeechController.swift':
    'detached 体只调系统 API（AVSpeechSynthesisVoice.speechVoices）⇒ 不碰我们的 @MainActor 状态',
  'LegadoEngine/Sources/ChaiyueReader/Shims/FontStore.swift':
    'detached 任务只调 nonisolated static copyIn ⇒ 不碰实例状态',
  'LegadoEngine/Sources/ChaiyueReader/Shims/Support/ImagePipeline.swift':
    'detached 任务只调 nonisolated static downsample/extract ⇒ 不碰实例状态',
  'LegadoEngine/Sources/ChaiyueReader/Shims/TocSheet.swift':
    'detached 任务只调 ChapterStore 的 nonisolated 方法 ⇒ 不碰 @MainActor 状态',
  'LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift':
    'detached 任务只调 nonisolated 的 ComicDecoder / ChapterStore ⇒ 不碰 @MainActor 状态',
  'LegadoEngine/Sources/ChaiyueReader/Shims/FontLibrary.swift':
    'CoreText 回调只调 completion ⇒ 调用方 request 里的闭包体不要求 @MainActor（且 prepare() 无调用点）',
  'LegadoEngine/Sources/ChaiyueReaderKit/ReaderThemeScript.swift':
    'ReaderThemeScript 是 @unchecked Sendable 的非隔离类型（该 target 未开默认隔离）⇒ 成员非隔离',
  'LegadoEngine/Sources/ChaiyueReaderServices/Blocking.swift':
    'offload 目前没有调用点（死代码）⇒ body 是 nonisolated @Sendable ⇒ 由调用方自证',
  'LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift':
    'detached 任务只调 BookContentService.prefetch（该 target 未开默认隔离 ⇒ 非隔离）⇒ 不碰 @MainActor 状态',
};
const bgKeys = Object.keys(bgFiles).sort();
const unknownBg = bgKeys.filter((k) => !BG_ALLOW[k]);
ok(unknownBg.length === 0,
   '⭐ B3 所有「后台回调点」都在白名单里（新增必须显式登记 ⇒ 门禁才拦得住）',
   unknownBg.join(', '));
const staleAllow = Object.keys(BG_ALLOW).filter((k) => !bgFiles[k]);
ok(staleAllow.length === 0,
   '⭐ B3 白名单里没有失效条目（文件改名/搬走要及时改白名单）',
   staleAllow.join(', '));

console.log('\n── ③ C 组：编译器当裁判（与生产同款：Swift 6 + -default-isolation MainActor）──');
const findSwiftc = () => {
  const cands = [
    '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc',
    path.join(ROOT, '..', '.toolchain', 'swift', 'usr', 'bin', 'swiftc'),
  ];
  const tc = path.join(ROOT, '..', '.toolchain');
  if (fs.existsSync(tc)) {
    for (const e of fs.readdirSync(tc)) {
      if (/swift-6\.[2-9]/.test(e)) {
        cands.push(path.join(tc, e, 'usr', 'bin', 'swiftc'));
      }
    }
  }
  const which = spawnSync('bash', ['-lc', 'command -v swiftc || true'], { encoding: 'utf8' });
  if (which.stdout && which.stdout.trim()) cands.push(which.stdout.trim());
  for (const c of cands) {
    try { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; } catch (e) { /* ignore */ }
  }
  return null;
};

const swiftc = findSwiftc();
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'startup-iso-gate-'));
const wl = path.join(path.dirname(path.dirname(swiftc || '/x/y/z')), 'lib', 'swift', 'linux');
const env = Object.assign({}, process.env);
if (swiftc && fs.existsSync(wl)) env.LD_LIBRARY_PATH = wl + ':' + (env.LD_LIBRARY_PATH || '');

const PROBES = {
  // F：危险形态（@MainActor 闭包 → nonisolated 槽位 + 后台调用）
  F: `
import Foundation
@MainActor final class Store { func apply(_ v: Int) { _ = v } }
nonisolated final class Transfer: @unchecked Sendable {
    private var slot: (@Sendable (Int) -> Void)?
    func observe(_ cb: @escaping @Sendable (Int) -> Void) { slot = cb }
    func fire() { DispatchQueue.global(qos: .utility).async { self.slot?(1) } }
}
@MainActor func register(_ t: Transfer, _ s: Store) {
    t.observe { v in s.apply(v) }
}`,
  // G：隔离写进类型 ⇒ 后台直调必须编译失败
  G: `
import Foundation
@MainActor final class Store { func apply(_ v: Int) { _ = v } }
nonisolated final class Transfer: @unchecked Sendable {
    private var slot: (@MainActor @Sendable (Int) -> Void)?
    func observe(_ cb: @escaping @MainActor @Sendable (Int) -> Void) { slot = cb }
    func fire() { DispatchQueue.global(qos: .utility).async { self.slot?(1) } }
}
@MainActor func register(_ t: Transfer, _ s: Store) {
    t.observe { v in s.apply(v) }
}`,
  // H：生产形态（类型带隔离 + 显式切主线程）
  H: `
import Foundation
@MainActor final class Store { func apply(_ v: Int) { _ = v } }
nonisolated final class Transfer: @unchecked Sendable {
    private var slot: (@MainActor @Sendable (Int) -> Void)?
    func observe(_ cb: @escaping @MainActor @Sendable (Int) -> Void) { slot = cb }
    func fire() { DispatchQueue.global(qos: .utility).async { DispatchQueue.main.async { self.slot?(1) } } }
}
@MainActor func register(_ t: Transfer, _ s: Store) {
    t.observe { v in s.apply(v) }
}`,
};

const build = (name, code, emitSil) => {
  const file = path.join(tmp, name + '.swift');
  fs.writeFileSync(file, code, 'utf8');
  const args = ['-swift-version', '6', '-default-isolation', 'MainActor'];
  let silFile = null;
  if (emitSil) {
    silFile = path.join(tmp, name + '.sil');
    args.push('-emit-sil', '-o', silFile, file);
  } else {
    args.push('-typecheck', file);
  }
  const r = spawnSync(swiftc, args, { encoding: 'utf8', env });
  let sil = '';
  if (silFile && fs.existsSync(silFile)) sil = fs.readFileSync(silFile, 'utf8');
  return {
    ok: r.status === 0,
    out: (r.stdout || '') + (r.stderr || ''),
    isolatedAny: (sil.match(/@isolated\(any\)/g) || []).length,
  };
};

if (!swiftc) {
  console.log('  ⏭ 跳过编译探针：没找到 swiftc（静态部分已跑完）');
  console.log('     （沙盒里下工具链：swift.org ⇒ 6.2+ 才认 -default-isolation）');
} else {
  const ver = spawnSync(swiftc, ['--version'], { encoding: 'utf8' }).stdout || '';
  const m = ver.match(/Swift version (\d+)\.(\d+)/);
  const major = m ? parseInt(m[1], 10) : 0;
  const minor = m ? parseInt(m[2], 10) : 0;
  ok(major > 6 || (major === 6 && minor >= 2),
     '③ 编译器认 -default-isolation（Swift ≥ 6.2）', ver.split('\n')[0] || '(版本未知)');

  if (major > 6 || (major === 6 && minor >= 2)) {
    // F：危险形态「绝不无害」
    const F = build('F', PROBES.F, true);
    const fDangerous = !F.ok || F.isolatedAny > 0;
    ok(fDangerous,
       '⭐ 探针 F（@MainActor 闭包 → nonisolated 槽位 = build335 的隔离擦除）**绝不无害**：'
       + (F.ok ? `编译通过但带 ${F.isolatedAny} 处 @isolated(any) 运行时隔离检查`
                : '编译被直接拒绝（编译器拦住了）'),
       F.ok && F.isolatedAny === 0 ? '⚠️ 又通过又无检查 ⇒ 那它就不危险 ⇒ 判据错了' : '');

    // G：类型承载隔离 ⇒ 后台调用点必须显式 hop（编译器强制）
    const G = build('G', PROBES.G, false);
    ok(!G.ok,
       '⭐⭐⭐ 探针 G（@MainActor @Sendable 槽位 + 后台直调）**编译失败**'
       + ' ⇒ 「隔离必须由类型承载」是【语言强制】的 ⇒ 后台调用点必须显式 hop',
       G.ok ? '⚠️ 编译通过了 ⇒ 类型没约束住后台调用 ⇒ 危险形态会被静默放行' : '');
    ok(!G.ok && /isolat/i.test(G.out),
       '⭐ 探针 G 的报错是「隔离」类错误（不是别的语法问题）',
       G.ok ? '（G 竟然编译通过了）' : (G.out.split('\n').filter((l) => /error:/.test(l))[0] || ''));

    // H：生产形态 ⇒ 编译通过且无运行时隔离检查
    const H = build('H', PROBES.H, true);
    ok(H.ok, '⭐ 探针 H（生产形态：类型带隔离 + DispatchQueue.main.async）编译通过',
       H.ok ? '' : (H.out.split('\n').filter((l) => /error:/.test(l))[0] || ''));
    ok(H.ok && H.isolatedAny === 0,
       '⭐⭐⭐ 探针 H 的 SIL 里 **0 处 `@isolated(any)`** ⇒ 没有运行时隔离检查 ⇒ 不可能触发 dispatch 断言',
       H.ok ? `实测 ${H.isolatedAny} 处` : '（H 没编译过）');
  } else {
    console.log('  ⏭ 跳过编译探针：编译器 < 6.2，不认 -default-isolation');
  }
}

console.log('');
console.log(`通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);
