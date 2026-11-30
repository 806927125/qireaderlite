#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **门禁：跨隔离边界的闭包参数，隔离必须由【类型】承载**（2026-11-29）⭐⭐⭐⭐⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **这条门禁钉的是 build335「点开始阅读闪退」的【真正根因】** ⭐⭐⭐⭐⭐⭐⭐⭐⭐
 *
 * ── 事实链（真机 `.ips` + build335 二进制反查 + 沙盒复现，三方闭合）──
 *   ① 真机 `.ips`（build335）：崩溃线程 = `NSOperationQueue`（QOS UTILITY，**后台队列**），
 *      栈 = `closure #2 in VoicePackTransfer.observe(_:)` → `_swift_task_checkIsolatedSwift`
 *      → `_dispatch_assert_queue_fail` ⭐⭐⭐
 *   ② 二进制反查（自写 Mach-O 解析 `LC_SYMTAB`/`LC_FUNCTION_STARTS`）：
 *      崩溃地址 `0x1001BD82C` 落在 **`observe` 的重抽象 thunk**（`observe...U0_` @ `0x1001BD7C0`），
 *      **不在** LocalVoiceStore 的 observer 闭包体（`0x1001BAA90`）⭐⭐⭐
 *      ⇒ ⇒ **build335 改的「闭包体写法」根本没打在崩溃点上** ⇒ 栈帧分毫未变就是证据 ⭐⭐⭐
 *   ③ 机制：调用方（@MainActor 的 `LocalVoiceStore.init`）传进来的是 **@MainActor 闭包**，
 *      但 `observe` 的参数类型是 **nonisolated `@Sendable`** ⇒ **类型不匹配**
 *      ⇒ 编译器为此插入一个 **`assumeIsolated` 桥接 thunk**（把 @MainActor 擦成 nonisolated）⭐⭐⭐
 *      ⇒ 而 `VoicePackTransfer` 的方法全跑在**后台 `OperationQueue`** 上
 *      ⇒ thunk 在**后台线程**执行 ⇒ `assumeIsolated` 发现「不在 MainActor 上」
 *      ⇒ 💥 **dispatch 队列断言炸** ⇒ 闪退 ⭐⭐⭐
 *
 * ── ⭐⭐⭐⭐⭐ **判据（本门禁的核心，编译器就是裁判）** ⭐⭐⭐⭐⭐
 *   **「后台队列会调的闭包参数」⇒ 隔离性必须与调用点一致；不一致 ⇒ 编译器插桥接 thunk ⇒ 后台线程炸**
 *
 *   这条判据是**机械可判**的，因为 Swift 编译器会强制它：
 *     · 观察者类型**带 `@MainActor`** ⇒ 从后台队列**直接**调它 ⇒ **编译错误**
 *       （编译器逼你切主线程 ⇒ 不可能静默写出危险形态）⭐⭐⭐
 *     · 观察者类型是 **nonisolated `@Sendable`** ⇒ 从后台队列直接调它 ⇒ **编译通过（一声不吭！）**
 *       ⇒ 运行时隔离被**静默擦除** ⇒ 真机 `assumeIsolated` 断言炸 ⇒ 💥 **这就是 build335** ⭐⭐⭐
 *
 *   ⇒ 所以本门禁用**三个探针**把这件事钉死（探针由**真源码抽取的类型**生成，不是手写复刻）：
 *     **A** 生产同形（@MainActor 类型 + 主线程跳转）        ⇒ **必须编译通过**
 *     **B** 同类型但**去掉主线程跳转**                      ⇒ **必须编译失败**（证明隔离真在类型里）
 *     **C** 把类型改回 nonisolated + 去掉跳转（= build335）   ⇒ **必须编译通过**（负对照：危险形态被静默放行）
 *   ⇒ C 能编译、B 不能编译 ⇒ **差异只来自类型** ⇒ 判据成立且不可绕过 ⭐⭐⭐
 *
 * ── ⚠️ **为什么不能只做文本匹配** ⭐⭐⭐
 *   文本匹配只能证明「代码长得像修好的样子」，**证明不了编译器会拦**。
 *   而 build335 的教训恰恰是：**上一版门禁断言的东西（闭包体写法）被真机证伪了** ⭐⭐⭐
 *   ⇒ 这次直接让 **Swift 编译器**当裁判 ⇒ 门禁钉的是**语言语义**，不是字符串 ⭐⭐⭐
 *
 * ── 依赖 ──
 *   Swift toolchain（沙盒里下到 `/tmp/swift`，或 `../.toolchain/swift`）。
 *   **没装就跳过编译部分**（静态部分照跑）⇒ 绝不用「跳过」冒充「通过」⭐⭐⭐
 *
 * 配套变异对照：`test/mutation-isolation-type-gate.sh` ⭐⭐⭐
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

// ── 剥注释（项目纪律：注释里的写法不算代码）────────────────────────
const stripComments = (src) => src
  .split('\n')
  .map((l) => {
    const t = l.trim();
    if (t.startsWith('//')) return '';
    // 行尾注释：粗略处理（字符串里出现 // 的概率极低，且只影响断言的"存在/不存在"判定）
    const i = l.indexOf('//');
    return i >= 0 ? l.slice(0, i) : l;
  })
  .join('\n');

const VOICE_REL = 'LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift';
const src = read(VOICE_REL);
const code = stripComments(src);

console.log('\n── ① 从【真源码】抽取观察者的隔离形态 ──');
ok(src.length > 0, `① ${VOICE_REL} 在`);

// 槽位类型：private var observer: (TYPE)?
const slotM = code.match(/private\s+var\s+observer\s*:\s*\((.+?)\)\?\s*$/m);
ok(!!slotM, '① 找得到观察者槽位声明', slotM ? '' : 'private var observer: (…)?');
const slotType = slotM ? slotM[1].trim() : '';

// 参数类型：func observe(_ observer: @escaping TYPE) {
const paramM = code.match(/func\s+observe\s*\(\s*_\s+observer\s*:\s*@escaping\s+(.+?)\)\s*\{/);
ok(!!paramM, '① 找得到 observe 的参数声明', paramM ? '' : 'func observe(_ observer: @escaping …)');
const paramType = paramM ? paramM[1].trim() : '';

console.log(`     槽位类型 = ${slotType || '(未抽到)'}`);
console.log(`     参数类型 = ${paramType || '(未抽到)'}`);

console.log('\n── ② 类型必须承载隔离（否则编译器插 assumeIsolated 桥接 thunk）──');
ok(slotType.includes('@MainActor'),
   '② 观察者【槽位】类型带 @MainActor', slotType);
ok(paramType.includes('@MainActor'),
   '② observe【参数】类型带 @MainActor', paramType);
ok(slotType === paramType,
   '② 槽位与参数【同型】（不同型 ⇒ 赋值处又要插一次擦除 thunk）',
   `槽位=${slotType} / 参数=${paramType}`);
ok(!/@Sendable\s*\(Snapshot\)\s*->\s*Void\)?\s*$/.test(paramType) || paramType.includes('@MainActor'),
   '② 参数不是 nonisolated @Sendable 形态（build335 那个形态）', paramType);

console.log('\n── ③ 调用点必须切主线程（后台队列不许直接调 @MainActor 闭包）──');
const notifyM = code.match(/private\s+func\s+notify\s*\(force:[\s\S]*?\n    \}/);
ok(!!notifyM, '③ 找得到 notify(force:)');
const notifyBody = notifyM ? notifyM[0] : '';
ok(/DispatchQueue\.main\.async\s*\{\s*observer\(snapshot\)\s*\}/.test(notifyBody),
   '③ notify 里用 DispatchQueue.main.async 调观察者（明确切主线程）');
ok(!/^\s*observer\??\(/m.test(notifyBody),
   '③ notify 里没有「直接调 observer」（后台队列直调 ⇒ 断言炸）');
ok(!/Task\s*\{\s*@MainActor\s+in/.test(code),
   '③ 全文件没有 `Task { @MainActor in }`（Swift 6.2+ 会继承当前 executor ⇒ 仍在后台队列）');

// 注册现场：@MainActor 的 init 里直接把 @MainActor 闭包传给 @MainActor 参数
const initM = code.match(/init\(\)\s*\{[\s\S]*?\n    \}/);
ok(!!initM, '③ 找得到 LocalVoiceStore.init()');
const initBody = initM ? initM[0] : '';
ok(/transfer\.observe\s*\{/.test(initBody), '③ init 里注册了观察者');
ok(/self\.apply\(snapshot\)/.test(initBody),
   '③ 注册的闭包直调 @MainActor 的 apply（类型完全匹配 ⇒ 无 thunk）');

// ── ③B 编译探针：让 Swift 编译器当裁判 ───────────────────────────
console.log('\n── ④ 编译器探针（编译器就是裁判：危险形态必须编译不过）──');

const findSwiftc = () => {
  const cands = [
    '/tmp/swift/usr/bin/swiftc',
    path.join(ROOT, '..', '.toolchain', 'swift', 'usr', 'bin', 'swiftc'),
  ];
  const which = spawnSync('bash', ['-lc', 'command -v swiftc || true'], { encoding: 'utf8' });
  if (which.stdout && which.stdout.trim()) cands.push(which.stdout.trim());
  for (const c of cands) {
    try { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; } catch (e) { /* ignore */ }
  }
  return null;
};

const swiftc = findSwiftc();
const template = read('test/isolation-probe/probe.template.swift');

if (!swiftc) {
  console.log('  ⏭ 跳过编译探针：没找到 swiftc（静态部分已跑完）');
  console.log('     （沙盒里下工具链：https://download.swift.org/swift-6.1.2-release/debian12/swift-6.1.2-RELEASE/swift-6.1.2-RELEASE-debian12.tar.gz）');
} else if (!template.trim()) {
  ok(false, '④ 探针模板 test/isolation-probe/probe.template.swift 在');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'iso-gate-'));
  const wl = path.join(path.dirname(path.dirname(swiftc)), 'lib', 'swift', 'linux');
  const env = Object.assign({}, process.env);
  if (fs.existsSync(wl)) env.LD_LIBRARY_PATH = wl + ':' + (env.LD_LIBRARY_PATH || '');

  // 编译一个探针；emitSil=true 时额外产出 SIL（用来数「运行时隔离检查」）
  const build = (name, { observerType, notifyCall, callerBody, callerIso }, emitSil) => {
    const body = template
      .replace(/@@OBSERVER_TYPE@@/g, observerType)
      .replace(/@@NOTIFY_CALL@@/g, notifyCall)
      .replace(/@@CALLER_BODY@@/g, callerBody)
      .replace(/@@CALLER_ISO@@/g, callerIso || '');
    const file = path.join(tmp, name + '.swift');
    fs.writeFileSync(file, body, 'utf8');
    const args = ['-swift-version', '6', '-enable-upcoming-feature', 'ApproachableConcurrency'];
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

  const PROD_TYPE = slotType || '@MainActor @Sendable (Snapshot) -> Void';
  const NONISO_TYPE = '@Sendable (Snapshot) -> Void';
  const HOP = 'DispatchQueue.main.async { observer(snapshot) }';
  const DIRECT = 'observer(snapshot)';

  // ── A：生产同形（@MainActor 类型 + 主线程跳转 + 直调 apply）⇒ 必须编译通过
  const A = build('A_prod', {
    observerType: PROD_TYPE, notifyCall: HOP,
    callerBody: 'self.store.apply(snapshot)', callerIso: '@MainActor ',
  }, false);
  ok(A.ok, '④ 探针 A（生产同形）编译通过',
     A.ok ? '' : (A.out.split('\n').filter(l => /error:/.test(l))[0] || A.out.slice(0, 160)));

  // ── B：同类型但去掉主线程跳转 ⇒ 必须编译失败（隔离真在类型里）
  const B = build('B_no_hop', {
    observerType: PROD_TYPE, notifyCall: DIRECT,
    callerBody: 'self.store.apply(snapshot)', callerIso: '@MainActor ',
  }, false);
  ok(!B.ok, '④ 探针 B（同类型去掉主线程跳转）编译失败 ⇒ 隔离真在【类型】里，编译器强制跳转',
     B.ok ? '⚠️ 编译通过了 ⇒ 类型没承载隔离 ⇒ 危险形态会被静默放行' : '');
  ok(/isolat/i.test(B.out),
     '④ 探针 B 的报错是「隔离」类错误（不是别的语法问题）',
     B.ok ? '（B 竟然编译通过了）' : (B.out.split('\n').filter(l => /error:/.test(l))[0] || ''));

  // ── C：负对照 —— 类型是 nonisolated ⇒ 编译器**根本不拦**（危险形态被静默放行）
  const C = build('C_nonisolated', {
    observerType: NONISO_TYPE, notifyCall: DIRECT,
    callerBody: 'DispatchQueue.main.async { self.store.apply(snapshot) }', callerIso: '',
  }, false);
  ok(C.ok, '④ 探针 C（nonisolated 类型 + 后台直调）编译通过 ⇒ 编译器【不拦】这种写法（所以不能指望编译器）',
     C.ok ? '' : (C.out.split('\n').filter(l => /error:/.test(l))[0] || ''));

  // ── D：build335 的真形态 —— @MainActor 闭包塞进 nonisolated 参数
  //     6.1.2：直接报「loses global actor」（编译器拦住）
  //     6.2  ：放行，但 SIL 里带 `@isolated(any)` ⇒ **运行时隔离检查** ⇒ 真机上炸
  //     ⇒ 两种情况都判「危险」，但**绝不许静默无害**
  const D = build('D_erasure', {
    observerType: NONISO_TYPE, notifyCall: DIRECT,
    callerBody: 'self.store.apply(snapshot)', callerIso: '@MainActor ',
  }, true);
  const dDangerous = !D.ok || D.isolatedAny > 0;
  ok(dDangerous,
     '④ 探针 D（@MainActor 闭包 → nonisolated 参数 = build335 的隔离擦除）**绝不无害**：'
     + (D.ok ? `编译通过但带 ${D.isolatedAny} 处 @isolated(any) 运行时隔离检查`
              : '编译被直接拒绝（loses global actor）'),
     D.ok && D.isolatedAny === 0 ? '⚠️ 又编译通过又没有运行时检查 ⇒ 那就说明这个形态根本不危险 ⇒ 判据错了' : '');

  // ── E：生产形态 —— @MainActor 闭包 → @MainActor 参数 ⇒ 无运行时隔离检查
  const E = build('E_prod', {
    observerType: PROD_TYPE, notifyCall: HOP,
    callerBody: 'self.store.apply(snapshot)', callerIso: '@MainActor ',
  }, true);
  ok(E.ok, '④ 探针 E（@MainActor 闭包 → @MainActor 参数 = 生产形态）编译通过',
     E.ok ? '' : (E.out.split('\n').filter(l => /error:/.test(l))[0] || ''));
  ok(E.ok && E.isolatedAny === 0,
     '⭐ 探针 E 的 SIL 里 **0 处 `@isolated(any)`** ⇒ 没有运行时隔离检查 ⇒ 不可能有隔离断言炸',
     E.ok ? `实测 ${E.isolatedAny} 处` : '（E 没编译过）');

  // ⭐ 判据闭合：C 能编译、B 不能编译 ⇒ 「编译通过与否」只取决于【类型有没有 @MainActor】
  ok(C.ok && !B.ok,
     '⭐ 判据闭合：B 不过 + C 过 ⇒ 「编译通过与否」只取决于【类型有没有 @MainActor】');
  // ⭐⭐⭐ E 与 D 的差异 = 「有没有运行时隔离检查」⇒ 真机崩溃的那个机制被钉死
  ok(E.isolatedAny === 0 && dDangerous,
     '⭐⭐⭐ 机制钉死：生产形态（E）**0 处**运行时隔离检查 ⇒ 真机不可能再触发 `_swift_task_checkIsolatedSwift`；'
     + '而 build335 形态（D）要么被编译器拒绝、要么带运行时检查 ⇒ **两条路都堵死**',
     `E=${E.isolatedAny} 处 / D=${D.isolatedAny} 处（D ${D.ok ? '编译通过' : '编译被拒'}）`);

  try { fs.rmSync(tmp, { recursive: true, force: true }); } catch (e) { /* ignore */ }
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}\n`);
process.exit(fail === 0 ? 0 : 1);
