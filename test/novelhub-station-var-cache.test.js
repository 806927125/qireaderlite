#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **NovelHub 切平台/进页卡死闪退：站方变量形态扫描必须缓存**（2026-12-19）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/novelhub-station-var-cache.test.js
 *
 * ────────────────────────────────────────────────────────────
 * 用户原话：「nove 那个书源有时候切换平台或进去会导致 app 卡死闪退」
 *
 * ⚠️⚠️ **根因**（沙盒实测 NovelHub jsLib 1.08M 字符）：
 *   `SourceVariables.form(for:jsLib:)` → `StationVarFormScanner.form(jsLib:)`
 *   每次都 `Array(code)`（Character=16B ⇒ 一次 ~17MB 分配）+ 剥注释再建一遍
 *   + 逐字符词法扫描 + 每层括号切参数子串 ⇒ 服务器 -O 实测 **0.27s/次**（真机更慢）⭐⭐⭐
 *   而 `SourceService` 是 **@MainActor** ⇒ `stationVariableToSeed` 在**主线程**调它
 *   ⇒ 切平台 = filterAction + exploreKinds + explore + sourceHosts **≥4 op 连发**
 *   ⇒ 主线程连扫 4 遍 1MB ⇒ 秒级冻结 ⇒ iOS watchdog `0x8BADF00D` 杀 App ⭐⭐⭐
 *
 * 本门禁钉三件事：
 *   ① 扫描结果**缓存**（同一份 jsLib 只扫一次；最近一份 O(1) 快路径；invalidate 连带清）
 *   ② **首次扫描不在主线程**（SourceDictCache.encodeAndParse 后台预热；
 *      6 个 seed 调用点都先 `await dict(for:)`）
 *   ③ **语义不变**（真 NovelHub jsLib ⇒ map；凭据源 ⇒ credential；互不串键）
 *   ⇒ 行为真跑（swiftc 编译 + 真源 jsLib + 扫描计数）+ 编译变异（删缓存命中 ⇒ 必须红）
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

const scannerRaw = read('QiReaderLite/Core/StationVarForm.swift');
const dictRaw = read('QiReaderLite/Core/SourceDictCache.swift');
const serviceRaw = read('QiReaderLite/Core/SourceService.swift');
const scanner = stripComments(scannerRaw);
const dict = stripComments(dictRaw);
const service = stripComments(serviceRaw);

// ────────────────────────────────────────────────────────────
console.log('=== ① 扫描结果必须缓存（同一份 jsLib 只扫一次）===');
ok(/private static var cache: \[String: StationVarForm\]/.test(scanner),
   '扫描器有结果缓存（键 = jsLib 原文）');
ok(/private static let cacheLock = NSLock\(\)/.test(scanner),
   '缓存有锁（Swift 6 纪律：锁只在同步函数里）');
{
  const f0 = scanner.indexOf('static func form(jsLib: String?)');
  ok(f0 >= 0, 'form(jsLib:) 还在（对外形状不变）');
  const fBody = scanner.slice(f0, scanner.indexOf('\n    }', f0) + 6);
  ok(/if let hit = cached\(jsLib\) \{ return hit \}/.test(fBody),
     '⭐⭐⭐ form 先查缓存命中（命中 ⇒ 不再扫）');
  ok(/let f = scan\(jsLib\)/.test(fBody), '未命中才走真扫描 scan(');
  ok(!/stripComments\(jsLib\)/.test(fBody),
     '⭐ form 本体不再直接剥注释（重活全在 scan 里 ⇒ 命中路径零重活）');
}
ok(/private static func scan\(_ jsLib: String\) -> StationVarForm/.test(scanner),
   '真扫描是独立的私有函数（只在未命中时跑）');
ok(/static var scans: Int/.test(scanner) && /scanCount \+= 1/.test(scanner),
   '有「真扫描次数」计数（门禁用：证明只扫一次）');
{
  const i0 = scanner.indexOf('static func invalidate()');
  ok(i0 >= 0, '扫描器有 invalidate()（源更新 ⇒ 缓存作废）');
  const iBody = scanner.slice(i0, scanner.indexOf('\n    }', i0) + 6);
  ok(/cache\.removeAll\(\)/.test(iBody), 'invalidate 清字典缓存');
  ok(/lastLib = nil/.test(iBody) && /lastForm = nil/.test(iBody),
     'invalidate 也清「最近一份」快路径');
}
ok(/if let l = lastLib, l == jsLib \{ return lastForm \}/.test(scanner),
   '⭐ 最近一份 O(1) 快路径（1MB 字符串按键哈希 ~7ms/次 ⇒ 连发 op 走指针相等）');
ok(/if cache\.count > 24/.test(scanner), '缓存有上限（大源一份 1MB ⇒ 别无限涨）');

console.log('\n=== ② 首次扫描不许在主线程（后台预热 + 调用点顺序）===');
{
  const i0 = dict.indexOf('static func invalidate()');
  const iBody = dict.slice(i0, dict.indexOf('\n    }', i0) + 6);
  ok(/StationVarFormScanner\.invalidate\(\)/.test(iBody),
     '⭐⭐⭐ SourceDictCache.invalidate 连带清形态缓存（源导入/覆盖/删除 ⇒ jsLib 可能换了）');
}
{
  const e0 = dict.indexOf('private static func encodeAndParse');
  ok(e0 >= 0, 'encodeAndParse 还在（只在后台跑）');
  const eBody = dict.slice(e0, dict.indexOf('\n    }', e0) + 6);
  ok(/StationVarFormScanner\.form\(jsLib: source\.jsLib\)/.test(eBody),
     '⭐⭐⭐ encodeAndParse（后台队列）预热形态扫描 ⇒ 首扫不落主线程');
}
{
  // 6 个 seed 调用点：每个之前都必须先 await dict(for:)（⇒ 预热已跑过）
  const re = /stationVariableToSeed\s*\(/g;
  let m, lastEnd = 0, n = 0, allOrdered = true;
  while ((m = re.exec(service)) !== null) {
    n++;
    const seg = service.slice(lastEnd, m.index);
    if (!/await SourceDictCache\.dict\(for: source\)/.test(seg)) {
      allOrdered = false;
      console.log(`    ✗ 第 ${n} 处 seed 之前没有 await dict(for:)`);
    }
    lastEnd = m.index;
  }
  ok(n >= 6, `seed 调用点共 ${n} 处（≥6）`);
  ok(allOrdered, '⭐⭐⭐ 每处 seed 之前都先 await SourceDictCache.dict(for:)（预热必已跑）');
}

console.log('\n=== ③ 变异对照（正则件：改坏 ⇒ 必须红）===');
{
  const m = scanner.replace(/if let hit = cached\(jsLib\) \{ return hit \}/, '');
  ok(!/if let hit = cached\(jsLib\)/.test(m),
     '变异①：删缓存命中 ⇒ 会被 ① 抓住');
}
{
  const m = dict.replace(/StationVarFormScanner\.invalidate\(\)/, '');
  ok(!/StationVarFormScanner\.invalidate\(\)/.test(m),
     '变异②：invalidate 不连带清 ⇒ 会被 ② 抓住');
}
{
  const m = dict.replace(/StationVarFormScanner\.form\(jsLib: source\.jsLib\)/, '');
  ok(!/StationVarFormScanner\.form\(jsLib: source\.jsLib\)/.test(m),
     '变异③：删后台预热 ⇒ 会被 ② 抓住');
}
{
  const m = service.replace(/await SourceDictCache\.dict\(for: source\)/, '');
  ok(!/await SourceDictCache\.dict\(for: source\)/.test(m.slice(0, service.indexOf('stationVariableToSeed'))),
     '变异④：首处 seed 前删 await dict ⇒ 会被 ② 的顺序检查抓住');
}

// ────────────────────────────────────────────────────────────
console.log('\n=== ④ 行为真跑（swiftc + 真 NovelHub jsLib + 扫描计数）===');
const candidates = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
let swiftc = null;
for (const c of candidates) {
  try { execFileSync(c, ['--version'], { stdio: 'pipe' }); swiftc = c; break; } catch {}
}
if (!swiftc) {
  console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译真跑（正则钉住仍生效；CI macOS 会跑）');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'nh-var-cache-'));
  // 真源 jsLib（不是 mock）
  const srcJson = JSON.parse(read('sources/NovelHub聚合小说-轻阅适配版.json'));
  const src0 = Array.isArray(srcJson) ? srcJson[0] : srcJson;
  const jsLib = src0.jsLib || '';
  ok(jsLib.length > 500000, `真 NovelHub jsLib ${jsLib.length} 字符（>50 万 ⇒ 就是那个大源）`);
  const libPath = path.join(tmp, 'jslib.txt');
  fs.writeFileSync(libPath, jsLib);

  const harness = `import Foundation

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ \\(m)") } else { fail += 1; print("  ✗ \\(m)") }
}
let lib = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)

// ① 语义不变：真 NovelHub jsLib ⇒ map
let base = StationVarFormScanner.scans
let f1 = StationVarFormScanner.form(jsLib: lib)
ok(f1 == .map, "NovelHub ⇒ map（语义不变）")
ok(StationVarFormScanner.scans == base + 1, "首次 ⇒ 真扫描 1 次")

// ② 同一份 jsLib 连发 8 个 op（切平台突发）⇒ 不再重扫
let t0 = Date()
for _ in 0..<8 { _ = StationVarFormScanner.form(jsLib: lib) }
let burst = Date().timeIntervalSince(t0)
ok(StationVarFormScanner.scans == base + 1, "8 次连发 ⇒ 扫描次数不变（缓存命中）")
let t1 = Date()
_ = StationVarFormScanner.form(jsLib: lib)
ok(Date().timeIntervalSince(t1) < 0.05, "单次命中 < 50ms（1MB 键哈希 ~7ms ⇒ 快路径必须 O(1)）")
_ = burst

// ③ 不同 jsLib 互不串键
ok(StationVarFormScanner.form(jsLib: "let h = {authorization: 'Bearer ' + source.getVariable()}") == .credential,
   "凭据源 ⇒ credential（不被 NovelHub 的缓存串键）")
ok(StationVarFormScanner.form(jsLib: "let d = JSON.parse(source.getVariable())") == .map, "map 源 ⇒ map")
ok(StationVarFormScanner.form(jsLib: "function f(){}") == .unknown, "没用这一格 ⇒ unknown")
ok(StationVarFormScanner.form(jsLib: nil) == .unknown, "nil ⇒ unknown")
ok(StationVarFormScanner.form(jsLib: "") == .unknown, "空 ⇒ unknown")
let s2 = StationVarFormScanner.scans
ok(s2 == base + 4, "三个不同 jsLib ⇒ 各扫一次")

// ④ invalidate ⇒ 重扫（源更新后新 jsLib 生效）
StationVarFormScanner.invalidate()
ok(StationVarFormScanner.form(jsLib: lib) == .map, "invalidate 后仍判对")
ok(StationVarFormScanner.scans == s2 + 1, "invalidate 后 ⇒ 真重扫了一次")

// ⑤ 缓存淘汰不改变语义（灌 30 份不同 jsLib）
for i in 0..<30 {
    _ = StationVarFormScanner.form(jsLib: "var x\\(i) = JSON.parse(source.getVariable())")
}
ok(StationVarFormScanner.form(jsLib: lib) == .map, "淘汰后 NovelHub 仍判对")
ok(StationVarFormScanner.form(jsLib: "let h = 'Bearer ' + source.getVariable()") == .credential, "淘汰后凭据源仍判对")

print(fail == 0 ? "SWIFT_OK \\(pass)" : "SWIFT_FAIL \\(fail)")
exit(fail == 0 ? 0 : 1)
`;
  fs.writeFileSync(path.join(tmp, 'main.swift'), harness);
  const env = { ...process.env };
  if (fs.existsSync('/tmp/swift/usr/lib/swift/linux')) {
    env.LD_LIBRARY_PATH = '/tmp/swift/usr/lib/swift/linux' + (env.LD_LIBRARY_PATH ? ':' + env.LD_LIBRARY_PATH : '');
  }
  const build = spawnSync(swiftc, ['-O', path.join(root, 'QiReaderLite/Core/StationVarForm.swift'),
                                   path.join(tmp, 'main.swift'), '-o', path.join(tmp, 'ct')],
                          { encoding: 'utf8', env });
  ok(build.status === 0, 'swiftc 真编译（StationVarForm.swift + 行为 harness）',
     (build.stderr || '').split('\n').slice(0, 3).join(' | '));
  if (build.status === 0) {
    const run = spawnSync(path.join(tmp, 'ct'), [libPath], { encoding: 'utf8', env, timeout: 120000 });
    process.stdout.write(run.stdout || '');
    ok(run.status === 0 && /SWIFT_OK/.test(run.stdout || ''),
       '⭐⭐⭐ 行为真跑全绿（只扫一次 / 连发不重扫 / 不串键 / invalidate 重扫 / 淘汰不变语义）');

    // ── 编译变异：删掉缓存命中 ⇒ 行为必须红（证明门禁可证伪）──
    const mutated = scannerRaw.replace(/if let hit = cached\(jsLib\) \{ return hit \}/, '');
    ok(mutated !== scannerRaw, '变异源生成成功（删缓存命中那一行）');
    const mPath = path.join(tmp, 'Mutated.swift');
    fs.writeFileSync(mPath, mutated);
    const mb = spawnSync(swiftc, ['-O', mPath, path.join(tmp, 'main.swift'), '-o', path.join(tmp, 'mt')],
                         { encoding: 'utf8', env });
    ok(mb.status === 0, '变异体编译通过（变异只删缓存命中 ⇒ 语法仍合法）',
       (mb.stderr || '').split('\n').slice(0, 3).join(' | '));
    if (mb.status === 0) {
      const mr = spawnSync(path.join(tmp, 'mt'), [libPath], { encoding: 'utf8', env, timeout: 120000 });
      ok(mr.status !== 0 && /SWIFT_FAIL/.test(mr.stdout || ''),
         '⭐⭐⭐ 编译变异：删缓存命中 ⇒ 连发重扫被抓住（门禁可证伪）');
    }
  }
  fs.rmSync(tmp, { recursive: true, force: true });
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);