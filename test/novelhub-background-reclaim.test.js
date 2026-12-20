#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **NovelHub 进发现页卡死 / 切 App 回来被杀**（2026-12-20 build942）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/novelhub-background-reclaim.test.js
 *
 * ────────────────────────────────────────────────────────────
 * 用户原话（带录屏）：「Nove 这个书源进发现页还是会导致 app 卡死闪退，
 *   你看视频，有时候里面从筛选键切换平台也会这样」
 * 录屏事实：发现页骨架屏长转 ⇒ 用户切去照片 App ⇒ 回来仍加载 ⇒
 *   白屏 → 开屏动画 → 回首页（= 进程被杀后**冷启动**）。
 *
 * build940 已修掉主线程扫描热点；本轮钉两个剩余根因：
 *
 * 【根因 A · 卡死】ExploreView.withTimeout 用 `withThrowingTaskGroup`：
 *   TaskGroup 退出作用域必须等所有子任务 ⇒ work 子任务是引擎 op
 *   （continuation + GCD 信号量 ⇒ 不可取消，最长 60s/300s）
 *   ⇒ 「20 秒超时」形同虚设 ⇒ kindsLoading 一直 true ⇒ 骨架屏永远转。
 *   （与 SourceService 2026-10-25 修掉的是同一个反模式，UI 层漏了一处。）
 *   ⇒ 修法：复用顶层 `TimeoutGate`（一次性 resume 闸门 + 独立定时器）。
 *
 * 【根因 B · 闪退】退后台不回收引擎温会话：
 *   每个温会话攥着 JSContext + 整段 jsLib（NovelHub 1.3MB）× 最多 4 个
 *   ⇒ 挂起时内存大 ⇒ 切去照片等吃内存 App ⇒ jetsam 优先杀挂起的大进程
 *   ⇒ 回来 = 冷启动（与录屏逐帧对上）。
 *   ⇒ 修法：scenePhase == .background ⇒ dropAllSessions()（优雅退役：
 *   在跑的 op 照常完成回传，排队的立刻报错，线程退出、JSContext 释放）；
 *   内存告警 ⇒ dropAllSessions + SourceDictCache.invalidate()。
 *
 * 本门禁钉四件事：
 *   ① App 退后台 / 内存告警的回收调用点在位（正则 + 变异）
 *   ② ExploreView.withTimeout 是真超时（不许 TaskGroup；正则 + 变异）
 *   ③ 行为真跑：抽出真 TimeoutGate + 真 withTimeout 编译 ⇒
 *      卡死的 work 必须被准时超时（旧 TaskGroup 写法 ⇒ 必须红）
 *   ④ 行为真跑：真 WarmRuleSessionPool + 桩 ⇒ dropAll 时
 *      在跑的 op 照常回传 / 排队的立刻报错 / 下一个 op 用全新 worker
 */
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFileSync, spawnSync } = require('child_process');

const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log(`  ✓ ${m}`); }
  else { fail++; console.log(`  ✗ ${m}${extra ? '  → ' + extra : ''}`); }
};

/** 剥注释（静态断言不许被注释骗过） */
function stripComments(src) {
  return src
    .replace(/\/\*[\s\S]*?\*\//g, ' ')
    .replace(/(^|[^:])\/\/.*$/gm, '$1');
}

/** 从 `start` 处按大括号配平抽出一段完整声明 */
function braceBlock(src, start) {
  const i = src.indexOf('{', start);
  if (i < 0) return '';
  let depth = 0;
  for (let j = i; j < src.length; j++) {
    if (src[j] === '{') depth++;
    else if (src[j] === '}') { depth--; if (depth === 0) return src.slice(start, j + 1); }
  }
  return '';
}

const appRaw = read('QiReaderLite/App/QiReaderLiteApp.swift');
const viewRaw = read('QiReaderLite/Features/Explore/ExploreView.swift');
const serviceRaw = read('QiReaderLite/Core/SourceService.swift');
const warmRaw = read('LegadoEngine/Sources/ChaiyueEngine/Engine/WarmRuleSession.swift');
const ruleRaw = read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');
const app = stripComments(appRaw);
const view = stripComments(viewRaw);

// ────────────────────────────────────────────────────────────
console.log('=== ① 退后台 / 内存告警 ⇒ 回收引擎温会话（防 jetsam）===');
let bgBranch = '';
{
  const i0 = app.indexOf('.onChange(of: scenePhase)');
  ok(i0 >= 0, 'scenePhase 观察在位');
  const seg = app.slice(i0, i0 + 2500);
  const b0 = seg.indexOf('if phase == .background {');
  ok(b0 >= 0, 'background 分支在位');
  bgBranch = braceBlock(seg, b0);
  ok(/LegadoEngineBackend\.shared\.dropAllSessions\(\)/.test(bgBranch),
     '⭐⭐⭐ 退后台 ⇒ dropAllSessions()（挂起前放掉 JSContext + jsLib）');
  ok(/ShelfUpdateCenter\.shared\.scheduleBackgroundRefresh\(\)/.test(bgBranch),
     '既有后台追更调度不被挤掉');
}
{
  const m0 = app.indexOf('UIApplication.didReceiveMemoryWarningNotification');
  ok(m0 >= 0, '⭐ 内存告警观察在位');
  const obs = app.slice(Math.max(0, m0 - 300), m0 + 700);
  ok(/NotificationCenter\.default\.addObserver\(/.test(obs), '用 NotificationCenter 注册');
  ok(/LegadoEngineBackend\.shared\.dropAllSessions\(\)/.test(obs),
     '⭐ 内存告警 ⇒ 回收温会话');
  ok(/SourceDictCache\.invalidate\(\)/.test(obs),
     '⭐ 内存告警 ⇒ 连源字典/形态扫描缓存一起放（下次 op 后台重建）');
}

console.log('\n=== ② ExploreView.withTimeout 必须是真超时（不许 TaskGroup）===');
let wtBody = '';
{
  const f0 = view.indexOf('private static func withTimeout');
  ok(f0 >= 0, 'withTimeout 还在（对外形状不变）');
  wtBody = braceBlock(view, f0);
  ok(!/withThrowingTaskGroup/.test(wtBody),
     '⭐⭐⭐ 不再用 withThrowingTaskGroup（退出作用域等子任务 ⇒ 超时形同虚设）');
  ok(!/group\.addTask/.test(wtBody), '没有 group.addTask 残留');
  ok(/TimeoutGate<T>\(onTimeout: \{ throw ExploreTimeout\(\) \}\)/.test(wtBody),
     '⭐⭐⭐ 复用顶层 TimeoutGate（一次性 resume 闸门）');
  ok(/gate\.arm\(cont, timeout: seconds\)/.test(wtBody), 'arm 装 continuation + 定时器');
  ok(/Task\.detached/.test(wtBody) && /gate\.succeed\(try await work\(\)\)/.test(wtBody)
     && /gate\.fail\(error\)/.test(wtBody),
     'work 丢 detached ⇒ 成功/失败都走闸门（卡死也拖不住返回）');
  // arm 必须在启动 work 之前（否则 work 先完成 ⇒ arm 误抛超时）
  ok(wtBody.indexOf('gate.arm(') < wtBody.indexOf('Task.detached'),
     '⭐ arm 先于 work 启动（先装续体再跑 work ⇒ 不丢早到的结果）');
}
{
  // 超时不抹掉已摆出的缓存 UI（build935）；真错误才清分类
  const c0 = view.indexOf('if !(error is ExploreTimeout) { kinds = [] }');
  ok(c0 >= 0, '⭐ 超时保留缓存 UI（分类胶囊/筛选键不消失）；真错误才清分类');
}

console.log('\n=== ③ 变异对照（正则件：改坏 ⇒ 必须红）===');
{
  const m = bgBranch.replace(/LegadoEngineBackend\.shared\.dropAllSessions\(\)/, '');
  ok(!/dropAllSessions/.test(m), '变异①：退后台不回收 ⇒ 会被 ① 抓住');
}
{
  const m = wtBody.replace(/TimeoutGate<T>\(onTimeout: \{ throw ExploreTimeout\(\) \}\)/, '');
  ok(!/TimeoutGate<T>/.test(m), '变异②：删闸门 ⇒ 会被 ② 抓住');
}
{
  const m = view.replace('if !(error is ExploreTimeout) { kinds = [] }', 'kinds = []');
  ok(!/if !\(error is ExploreTimeout\)/.test(m), '变异③：超时抹缓存 UI ⇒ 会被 ② 抓住');
}

// ────────────────────────────────────────────────────────────
console.log('\n=== ④ 行为真跑（swiftc：真 TimeoutGate + 真 withTimeout + 真温会话池）===');
const candidates = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
let swiftc = null;
for (const c of candidates) {
  try { execFileSync(c, ['--version'], { stdio: 'pipe' }); swiftc = c; break; } catch {}
}
if (!swiftc) {
  console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译真跑（正则钉住仍生效；CI macOS 会跑）');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'nh-bg-reclaim-'));
  const env = { ...process.env };
  if (fs.existsSync('/tmp/swift/usr/lib/swift/linux')) {
    env.LD_LIBRARY_PATH = '/tmp/swift/usr/lib/swift/linux' + (env.LD_LIBRARY_PATH ? ':' + env.LD_LIBRARY_PATH : '');
  }

  // ── 抽出真代码（不是 mock）──
  const gateStart = serviceRaw.indexOf('struct TimeoutGateError');
  const gateEnd = serviceRaw.indexOf('// MARK: - 视图用的异步包装');
  const gateSrc = serviceRaw.slice(gateStart, gateEnd);
  ok(/final class TimeoutGate<T>/.test(gateSrc) && /func arm\(/.test(gateSrc),
     '抽出真 TimeoutGate + TimeoutGateError（SourceService 顶层）');
  const wtSrc = braceBlock(viewRaw, viewRaw.indexOf('private static func withTimeout'))
    // harness 在顶层调它 ⇒ 去掉 private（其余逐字保留真代码）
    .replace('private static func withTimeout', 'static func withTimeout');
  const etSrc = braceBlock(viewRaw, viewRaw.indexOf('struct ExploreTimeout'));
  ok(wtSrc.length > 100 && etSrc.length > 50, '抽出真 withTimeout + ExploreTimeout（ExploreView）');
  const cfStart = ruleRaw.indexOf('final class CancellationFlag');
  const cfSrc = braceBlock(ruleRaw, cfStart);
  ok(/func cancel\(\)/.test(cfSrc), '抽出真 CancellationFlag（RuleSession.swift）');

  // ── 场景 A：withTimeout 的真超时行为 ──
  const harnessA = `import Foundation

${gateSrc}

enum ExploreViewHarness {
${wtSrc}
${etSrc}
}

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ \\(m)") } else { fail += 1; print("  ✗ \\(m)") }
}

// ① 卡死的 work（模拟不可取消的引擎 op：continuation + GCD ⇒ 不吃 Task 取消）⇒ 必须准时超时
let sem1 = DispatchSemaphore(value: 0)
Task.detached {
    let t0 = Date()
    do {
        let _: Int = try await ExploreViewHarness.withTimeout(seconds: 0.3) {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int, Error>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume(returning: 1) }
            }
        }
        ok(false, "卡死的 work 应该超时（却没抛）")
    } catch {
        let dt = Date().timeIntervalSince(t0)
        ok(error is ExploreViewHarness.ExploreTimeout, "超时错误类型 = ExploreTimeout")
        ok(dt < 2.0, "⭐⭐⭐ 准时返回（实际 \\(String(format: "%.2f", dt))s < 2s；旧 TaskGroup 要等 3s）")
    }
    sem1.signal()
}
sem1.wait()

// ② work 先完成 ⇒ 正常返回值（超时不误伤）
let sem2 = DispatchSemaphore(value: 0)
Task.detached {
    do {
        let v: Int = try await ExploreViewHarness.withTimeout(seconds: 5) { 42 }
        ok(v == 42, "work 先完成 ⇒ 值正常返回")
    } catch { ok(false, "不该抛错：\\(error)") }
    sem2.signal()
}
sem2.wait()

// ③ work 抛错 ⇒ 原样传播（不是超时错误）
struct WorkErr: Error {}
let sem3 = DispatchSemaphore(value: 0)
Task.detached {
    do {
        let _: Int = try await ExploreViewHarness.withTimeout(seconds: 5) { throw WorkErr() }
        ok(false, "应该抛 WorkErr")
    } catch { ok(error is WorkErr, "work 的错误原样传播") }
    sem3.signal()
}
sem3.wait()

// ④ 迟到的成功 ⇒ 丢弃（只 resume 一次 ⇒ 不崩）
let sem4 = DispatchSemaphore(value: 0)
Task.detached {
    do {
        let _: Int = try await ExploreViewHarness.withTimeout(seconds: 0.2) {
            await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { c.resume(returning: 7) }
            }
        }
        ok(false, "应该超时")
    } catch { ok(error is ExploreViewHarness.ExploreTimeout, "迟到成功前的超时正常") }
    try? await Task.sleep(nanoseconds: 800_000_000)   // 等迟到结果真正到达 ⇒ 双 resume 会 trap
    ok(true, "迟到结果被丢弃（无二次 resume / 无崩溃）")
    sem4.signal()
}
sem4.wait()

print(fail == 0 ? "SWIFT_OK \\(pass)" : "SWIFT_FAIL \\(fail)")
exit(fail == 0 ? 0 : 1)
`;
  fs.writeFileSync(path.join(tmp, 'a.swift'), harnessA);
  const ba = spawnSync(swiftc, [path.join(tmp, 'a.swift'), '-o', path.join(tmp, 'a')],
                       { encoding: 'utf8', env, timeout: 180000 });
  ok(ba.status === 0, 'swiftc 真编译（真 TimeoutGate + 真 withTimeout + 行为 harness）',
     (ba.stderr || '').split('\n').slice(0, 4).join(' | '));
  if (ba.status === 0) {
    const ra = spawnSync(path.join(tmp, 'a'), [], { encoding: 'utf8', env, timeout: 60000 });
    process.stdout.write(ra.stdout || '');
    ok(ra.status === 0 && /SWIFT_OK/.test(ra.stdout || ''),
       '⭐⭐⭐ 行为真跑全绿（卡死准时超时 / 快路径不误伤 / 错误传播 / 迟到丢弃）');

    // ── 编译变异：把 withTimeout 换回旧 TaskGroup 写法 ⇒ 行为必须红 ──
    const oldBody = `    static func withTimeout<T>(seconds: Double,
                                       _ work: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw ExploreTimeout()
            }
            guard let first = try await group.next() else { throw ExploreTimeout() }
            group.cancelAll()
            return first
        }
    }`;
    const mutatedA = harnessA.replace(wtSrc, oldBody);
    ok(mutatedA !== harnessA, '变异体生成成功（换回旧 TaskGroup 写法）');
    fs.writeFileSync(path.join(tmp, 'ma.swift'), mutatedA);
    const mb = spawnSync(swiftc, [path.join(tmp, 'ma.swift'), '-o', path.join(tmp, 'ma')],
                         { encoding: 'utf8', env, timeout: 180000 });
    ok(mb.status === 0, '变异体编译通过（旧写法语法合法）',
       (mb.stderr || '').split('\n').slice(0, 3).join(' | '));
    if (mb.status === 0) {
      const mr = spawnSync(path.join(tmp, 'ma'), [], { encoding: 'utf8', env, timeout: 60000 });
      ok(mr.status !== 0 && /SWIFT_FAIL/.test(mr.stdout || ''),
         '⭐⭐⭐ 编译变异：旧 TaskGroup ⇒ 「准时返回」被抓住（门禁可证伪）');
    }
  }

  // ── 场景 B：真温会话池的「优雅退役」语义（dropAll = 退后台回收的落点）──
  const stubs = `import Foundation

// ── 桩：只替身 WarmRuleSession 用到的最小面（池本体是真代码）──
struct SourceDescriptor: Sendable { let key: String }
final class SourceState { var loginChanged = false }
final class CookiesStub { func digest() -> String { "" } }
final class SourceEnvironment {
    let cookies = CookiesStub()
    func sourceLoginDidChange(_ key: String) {}
}
enum RuleError: Error {
    case cancelled
    case message(String)
}
// Linux Foundation（swift 5.10）没有 NSLock.withLock ⇒ 补一个同语义垫片（macOS 原生有 ⇒ 不冲突）
#if os(Linux)
extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock(); defer { unlock() }
        return try body()
    }
}
#endif
final class RuleSession {
    let state = SourceState()
    init(source: SourceDescriptor, env: SourceEnvironment) {}
    func updateSource(_ d: SourceDescriptor) {}
    func prepareForOp(cancel: CancellationFlag?) {}
}
${cfSrc}
`;
  const harnessB = `import Foundation

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ \\(m)") } else { fail += 1; print("  ✗ \\(m)") }
}

let env = SourceEnvironment()
let desc = SourceDescriptor(key: "novelhub")
let pool = WarmRuleSessionPool.shared

// ① 在跑的 op（0.5s）+ 排队的 op ⇒ dropAll（= 退后台）
let runSem = DispatchSemaphore(value: 0)
let startedSem = DispatchSemaphore(value: 0)
var inFlightValue: Int? = nil
var queuedError: Error? = nil
Task.detached {
    do {
        inFlightValue = try await pool.run(desc, env: env) { _ in
            startedSem.signal()
            Thread.sleep(forTimeInterval: 0.5)   // 模拟在跑的引擎 op
            return 42
        }
    } catch { inFlightValue = nil }
    runSem.signal()
}
startedSem.wait()
Task.detached {
    do {
        let _: Int = try await pool.run(desc, env: env) { _ in 99 }
        queuedError = nil
    } catch { queuedError = error }
    runSem.signal()
}
Thread.sleep(forTimeInterval: 0.3)   // 确保第二个 op 已入队
pool.dropAll()                        // ⭐ 退后台 ⇒ 优雅退役
runSem.wait(); runSem.wait()
ok(inFlightValue == 42, "⭐⭐⭐ 在跑的 op 照常完成并回传结果（不丢用户正在等的数据）")
ok(queuedError != nil, "⭐⭐⭐ 排队的 op 立刻报错（不悬挂 ⇒ UI 不会永远骨架屏）")

// ② 退役后下一个 op ⇒ 全新 worker 正常跑（回前台重建温会话）
let sem2 = DispatchSemaphore(value: 0)
var nextValue: Int? = nil
Task.detached {
    nextValue = try? await pool.run(desc, env: env) { _ in 7 }
    sem2.signal()
}
sem2.wait()
ok(nextValue == 7, "⭐ 下一个 op 用全新 worker 正常跑（回前台只付一次冷启动）")

print(fail == 0 ? "SWIFT_OK \\(pass)" : "SWIFT_FAIL \\(fail)")
exit(fail == 0 ? 0 : 1)
`;
  fs.writeFileSync(path.join(tmp, 'stubs.swift'), stubs);
  // 多文件编译 ⇒ 顶层代码只能住在 main.swift
  fs.writeFileSync(path.join(tmp, 'main.swift'), harnessB);
  const bb = spawnSync(swiftc, [path.join(tmp, 'stubs.swift'),
                                path.join(root, 'LegadoEngine/Sources/ChaiyueEngine/Engine/WarmRuleSession.swift'),
                                path.join(tmp, 'main.swift'), '-o', path.join(tmp, 'b')],
                       { encoding: 'utf8', env, timeout: 180000 });
  ok(bb.status === 0, 'swiftc 真编译（真 WarmRuleSessionPool + 最小桩 + 行为 harness）',
     (bb.stderr || '').split('\n').slice(0, 4).join(' | '));
  if (bb.status === 0) {
    const rb = spawnSync(path.join(tmp, 'b'), [], { encoding: 'utf8', env, timeout: 60000 });
    process.stdout.write(rb.stdout || '');
    ok(rb.status === 0 && /SWIFT_OK/.test(rb.stdout || ''),
       '⭐⭐⭐ 优雅退役行为全绿（在跑回传 / 排队报错 / 新 worker 重建）');
  }

  fs.rmSync(tmp, { recursive: true, force: true });
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);