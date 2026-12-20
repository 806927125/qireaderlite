#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **UserDefaults 热路径：不许每次 source.get 都全量复制**（2026-12-20 build942）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/userdefaults-hotpath.test.js
 *
 * ────────────────────────────────────────────────────────────
 * 用户原话：「Nove 这个书源进发现页还是会导致 app 卡死闪退…从筛选键切换平台也会这样」
 * 关键补充：「**我切后台之前 app 已经卡死了，点啥都没反应**」
 *   ⇒ 是**主线程被阻塞**（切后台瞬间 watchdog 杀 ⇒ 冷启动），不是单纯后台 jetsam。
 *
 * ⚠️⚠️ **根因（代码实锤）**：`dictionaryRepresentation()` 会把**全部键值**复制一份
 *   （NovelHub 场景 explore.kinds 磁盘缓存 + 引擎缓存能攒到几 MB）：
 *   ① `migrateLegacyVarsIfNeeded` 第②步**无条件**全量复制 ⇒ 站方 JS 每次
 *      `source.get` / `getVariable` 都触发（exploreUrl body 19 处 + bookList 32 处）
 *      ⇒ 每 op 几十上百次几 MB 复制 ⇒ malloc 风暴 + UserDefaults 锁争用
 *      ⇒ **主线程拿不到 malloc 锁 ⇒ UI 全冻**（同 2026-10-24 机制）⭐⭐⭐
 *   ② `filterChoiceSignature` 在**主线程**每次 kindsCacheKey 全量复制 ⭐
 *   ③ `CookieStore.digest` → `listPlainCacheKeys` 每请求全量复制 ⭐
 *   ④ `setItemValue` 每次 invalidate ⇒ 键缓存频繁全量重建 ⭐
 *
 * 修法（本门禁钉住）：
 *   ① 迁移守卫：每个源**每次启动只查一次**老键（resetMigrationGuard 供备份恢复作废）
 *   ② 键成员缓存：`noteKeyWritten`（键集合真变了才 invalidate）+ `cachedDefaultsKeys()`
 *   ③ 热路径全走缓存：filterChoiceSignature / listPlainCacheKeys 零全量复制
 *   ④ explore.kinds 磁盘缓存设上限（≤16 份 ⇒ defaults 不再无限膨胀）
 *
 * 验证：正则 + 变异对照 + swiftc 真编译真 SourceVariables 行为真跑
 *   （迁移守卫语义 / 键成员语义 / 签名语义 / 8MB defaults 下 300 次读必须快 /
 *    磁盘缓存上限 / 真 listPlainCacheKeys 闭包）+ 编译变异（删守卫 / 删 note ⇒ 必须红）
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

const varsRaw = read('QiReaderLite/Core/SourceVariables.swift');
const chaiyueRaw = read('QiReaderLite/Core/ChaiyueRuntime.swift');
const backupRaw = read('QiReaderLite/Core/WebDAVBackup.swift');
const serviceRaw = read('QiReaderLite/Core/SourceService.swift');
const vars = stripComments(varsRaw);
const chaiyue = stripComments(chaiyueRaw);
const backup = stripComments(backupRaw);
const service = stripComments(serviceRaw);

// ────────────────────────────────────────────────────────────
console.log('=== ① 迁移守卫：每个源每次启动只查一次老键 ===');
let migBody = '';
{
  const f0 = vars.indexOf('static func migrateLegacyVarsIfNeeded');
  ok(f0 >= 0, 'migrateLegacyVarsIfNeeded 还在');
  migBody = braceBlock(vars, f0);
  ok(/private static var migratedSources: Set<String>/.test(vars),
     '⭐⭐⭐ 有「已查过」守卫集合');
  ok(/migratedSources\.contains\(sourceUrl\)/.test(migBody)
     && /migratedSources\.insert\(sourceUrl\)/.test(migBody)
     && /if alreadyChecked \{ return \}/.test(migBody),
     '⭐⭐⭐ 查过 ⇒ 直接返回（不再每次 source.get 都全量复制 UserDefaults）');
  // 守卫判定必须在第②步全量复制之前
  ok(migBody.indexOf('if alreadyChecked { return }') < migBody.indexOf('dictionaryRepresentation'),
     '⭐ 守卫先于全量复制（顺序反了 = 白修）');
  // 第②步本体仍必须用真全量（缓存看不见刚灌进来的老键 ⇒ 迁移会漏）
  ok(/dictionaryRepresentation\(\)\.keys/.test(migBody),
     '第②步迁移本体仍用真全量键（只跑一次 ⇒ 不是热路径）');
}
{
  const r0 = vars.indexOf('static func resetMigrationGuard');
  ok(r0 >= 0, 'resetMigrationGuard 在位（备份恢复等外部灌入场景）');
  const rBody = braceBlock(vars, r0);
  ok(/migratedSources\.removeAll\(\)/.test(rBody) && /defaultsKeyCache = nil/.test(rBody),
     '⭐ reset 同时作废守卫 + 键缓存');
}

console.log('\n=== ② 键成员缓存：成员真变了才重建 ===');
let noteBody = '';
{
  const n0 = vars.indexOf('static func noteKeyWritten');
  ok(n0 >= 0, 'noteKeyWritten 在位');
  noteBody = braceBlock(vars, n0);
  ok(/let known = keys\.contains\(key\)/.test(noteBody)
     && /if \(removed && known\) \|\| \(!removed && !known\) \{ defaultsKeyCache = nil \}/.test(noteBody),
     '⭐⭐⭐ 写已有键 / 删不存在的键 ⇒ 缓存照用；成员真变才 invalidate');
  ok(/static func cachedDefaultsKeys\(\) -> \[String\] \{ allDefaultsKeys\(\) \}/.test(vars),
     'cachedDefaultsKeys() 对外暴露缓存键清单');
}
{
  // 所有写键的地方都要登记（漏一处 ⇒ 键缓存脏 ⇒ 新键看不见）
  const writers = ['setItemValue', 'removeItemValue', 'registerSource', 'setVariable',
                   'setDefaultVars', 'setLoginFormValues', 'setFilterChoice', 'setLoginHeader'];
  for (const w of writers) {
    const f0 = vars.indexOf(`static func ${w}(`);
    ok(f0 >= 0, `${w} 还在`);
    const b = braceBlock(vars, f0);
    ok(/noteKeyWritten\(/.test(b), `⭐ ${w} 写键后登记 noteKeyWritten`);
  }
  const s0 = vars.indexOf('private static func setItemValue');
  const sBody = braceBlock(vars, s0);
  ok(!/invalidateKeyCache\(\)/.test(sBody),
     '⭐⭐⭐ setItemValue 不再无条件 invalidate（站方每请求回写已有键 ⇒ 以前每次全量重建）');
}

console.log('\n=== ③ 热路径零全量复制（签名 / 引擎缓存枚举 / 写槽登记）===');
let sigBody = '';
{
  const f0 = vars.indexOf('static func filterChoiceSignature');
  ok(f0 >= 0, 'filterChoiceSignature 还在');
  sigBody = braceBlock(vars, f0);
  ok(/allDefaultsKeys\(\)/.test(sigBody) && !/dictionaryRepresentation/.test(sigBody),
     '⭐⭐⭐ 签名走缓存键清单 + 逐键读值（主线程零全量复制）');
  ok(/UserDefaults\.standard\.string\(forKey: key\)/.test(sigBody), '逐键 string 读值');
}
let listClosure = '';
{
  const c0 = chaiyue.indexOf('listPlainCacheKeys: { prefix in');
  ok(c0 >= 0, 'listPlainCacheKeys 闭包还在');
  listClosure = braceBlock(chaiyue, c0);
  ok(/SourceVariables\.cachedDefaultsKeys\(\)/.test(listClosure)
     && !/dictionaryRepresentation/.test(listClosure),
     '⭐⭐⭐ CookieStore.digest 的枚举走缓存（每请求不再几 MB 复制）');
  const w0 = chaiyue.indexOf('case .plainCache(let key), .opaque(let key):',
                             chaiyue.indexOf('static func writeSlot'));
  ok(w0 >= 0, 'writeSlot 的 plainCache/opaque 分支还在');
  const wSeg = chaiyue.slice(w0, w0 + 400);
  ok(/SourceVariables\.noteKeyWritten\(cachePrefix \+ key, removed: value == nil\)/.test(wSeg),
     '⭐⭐⭐ 引擎写缓存键也登记（否则键缓存脏 ⇒ digest 看不到新 cookie 键）');
}
{
  const r0 = backup.indexOf('static func restore');
  ok(r0 >= 0, 'WebDAVBackup.restore 还在');
  const rBody = braceBlock(backup, r0);
  ok(/SourceVariables\.resetMigrationGuard\(\)/.test(rBody),
     '⭐⭐⭐ 恢复备份后作废迁移守卫（备份可能带进老键 ⇒ 下次读重新查）');
  ok(rBody.indexOf('UserDefaults.standard.set(v, forKey: k)') < rBody.indexOf('resetMigrationGuard'),
     'reset 在写完 defaults 之后（顺序反了 = 白 reset）');
}

console.log('\n=== ④ explore.kinds 磁盘缓存上限（defaults 不许无限膨胀）===');
let storeBody = '';
{
  const f0 = service.indexOf('static func storeKindsDTO');
  ok(f0 >= 0, 'storeKindsDTO 还在');
  storeBody = braceBlock(service, f0);
  ok(/SourceVariables\.noteKeyWritten\(key\)/.test(storeBody), '写盘后登记键成员');
  ok(/keys\.count > 16/.test(storeBody), '⭐⭐⭐ 上限 16 份（番茄 74KB/键 ⇒ 攒几 MB 会冻主线程）');
  ok(/k != key/.test(storeBody), '⭐ 当前键必保（淘汰只淘汰别的）');
  ok(/noteKeyWritten\(k, removed: true\)/.test(storeBody), '淘汰键也登记（缓存不脏）');
}

console.log('\n=== ⑤ 变异对照（正则件：改坏 ⇒ 必须红）===');
{
  const m = migBody.replace('if alreadyChecked { return }', '');
  ok(!/if alreadyChecked \{ return \}/.test(m), '变异①：删守卫早退 ⇒ 会被 ① 抓住');
}
{
  const m = noteBody.replace(/if \(removed && known\) \|\| \(!removed && !known\) \{ defaultsKeyCache = nil \}/, '');
  ok(!/defaultsKeyCache = nil/.test(m), '变异②：note 不失效 ⇒ 会被 ② 抓住');
}
{
  const m = sigBody.replace('allDefaultsKeys()', 'Array(UserDefaults.standard.dictionaryRepresentation().keys)');
  ok(/dictionaryRepresentation/.test(m), '变异③：签名回全量复制 ⇒ 会被 ③ 抓住');
}
{
  const m = listClosure.replace('SourceVariables.cachedDefaultsKeys()',
                                'Array(UserDefaults.standard.dictionaryRepresentation().keys)');
  ok(/dictionaryRepresentation/.test(m), '变异④：引擎枚举回全量复制 ⇒ 会被 ③ 抓住');
}
{
  const m = storeBody.replace('guard keys.count > 16 else { return }', 'return');
  ok(!/keys\.count > 16/.test(m), '变异⑤：删上限 ⇒ 会被 ④ 抓住');
}

console.log('\n=== ⑤b 死锁环：写盘绝不许在 varsLock 临界区里（build941 崩溃日志实锤）===');
// 崩溃日志（2026-12-20 15:14 · build941 · 0x8BADF00D）：
//   主线程：SwiftUI 渲染 filterBar（持 AG 锁）→ FilterDTO.currentValue → vars() → migrate → 等 varsLock
//   工作线程：JSSource.put → writeSlot → setSourceVarItem（持 varsLock）→ UserDefaults.set
//            → 同步 didChange 通知 → SwiftUI UserDefaultObserver → 等 AG 锁 ⇒ 互相等 ⇒ 冻死
{
  const f0 = vars.indexOf('static func setSourceVarItem');
  const b = braceBlock(vars, f0);
  ok(f0 >= 0 && !/varsLock\.lock\(\)/.test(b),
     '⭐⭐⭐ setSourceVarItem 不持 varsLock 写盘（单键写原子 ⇒ 锁是旧整份读改写的遗留）');
  for (const h of ['noteKeyWritten', 'allDefaultsKeys', 'invalidateKeyCache', 'resetMigrationGuard']) {
    const i0 = vars.indexOf(`static func ${h}`);
    const hb = braceBlock(vars, i0);
    ok(!/UserDefaults\.standard\.(set|removeObject)\(/.test(hb),
       `⭐ ${h} 临界区无写盘（持锁写盘会同步触发 SwiftUI observer ⇒ 死锁环）`);
  }
  const m = b.replace('setItemValue(value, name: name, for: sourceUrl)',
                      'varsLock.lock()\n        defer { varsLock.unlock() }\n        setItemValue(value, name: name, for: sourceUrl)');
  ok(/varsLock\.lock\(\)/.test(m), '变异⑥：恢复锁包写盘（build941 旧行为）⇒ 会被 ⑤b 抓住');
}

// ────────────────────────────────────────────────────────────
console.log('\n=== ⑥ 行为真跑（swiftc：真 SourceVariables + 真 SourceStateMerge + 真 StationVarForm）===');
const candidates = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
let swiftc = null;
for (const c of candidates) {
  try { execFileSync(c, ['--version'], { stdio: 'pipe' }); swiftc = c; break; } catch {}
}
if (!swiftc) {
  console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译真跑（正则钉住仍生效；CI macOS 会跑）');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ud-hotpath-'));
  const env = { ...process.env };
  if (fs.existsSync('/tmp/swift/usr/lib/swift/linux')) {
    env.LD_LIBRARY_PATH = '/tmp/swift/usr/lib/swift/linux' + (env.LD_LIBRARY_PATH ? ':' + env.LD_LIBRARY_PATH : '');
  }
  // UserDefaults 隔离：每次运行独立 HOME（Linux Foundation 按 HOME 落盘）
  let homeSeq = 0;
  const runEnv = () => ({ ...env, HOME: fs.mkdtempSync(path.join(tmp, `home${homeSeq++}-`)) });

  // 桩：只替身 engineLog（其余全真代码）
  fs.writeFileSync(path.join(tmp, 'stubs.swift'), 'import Foundation\nfunc engineLog(_ message: String) {}\n');

  // 真 storeKindsDTO + 真 listPlainCacheKeys 闭包抽出来（最小桩只替 kindsDiskKey / cachePrefix）
  const storeSrc = braceBlock(serviceRaw, serviceRaw.indexOf('static func storeKindsDTO'));
  ok(storeSrc.length > 200, '抽出真 storeKindsDTO');
  const closureSrc = braceBlock(chaiyueRaw, chaiyueRaw.indexOf('listPlainCacheKeys: { prefix in'))
    .replace(/^listPlainCacheKeys:\s*/, '');
  const cpMatch = chaiyueRaw.match(/static let cachePrefix = "([^"]+)"/);
  ok(cpMatch !== null && closureSrc.length > 80, '抽出真 listPlainCacheKeys 闭包 + 真 cachePrefix');
  const cachePrefix = cpMatch ? cpMatch[1] : 'qr.chaiyue.cache.';

  const harness = `import Foundation

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ \\(m)") } else { fail += 1; print("  ✗ \\(m)") }
}

// ── 真 storeKindsDTO（只替 kindsDiskKey 的键拼装 ⇒ 上限/登记逻辑逐字真代码）──
struct BookSource { let bookSourceUrl: String }
struct KindsDTO: Codable { let kinds: [String] }
enum KindsHarness {
    static func kindsDiskKey(_ source: BookSource) -> String { "explore.kinds." + source.bookSourceUrl }
${storeSrc}
}

// ── 真 listPlainCacheKeys 闭包（cachePrefix = 真值）──
let cachePrefix = "${cachePrefix}"
let listPlainCacheKeys: (String) -> [String] = ${closureSrc}

let d = UserDefaults.standard
let a = "https://a.example"
let b = "https://b.example"

// ① 迁移守卫语义：老键第一次读 ⇒ 迁；再灌老键 ⇒ 本次启动不再查；reset ⇒ 重新查
d.set("{\\"tok\\":\\"abc\\"}", forKey: "sourcevars." + a)
ok(SourceVariables.varsMap(for: a)["tok"] == "abc", "老键第一次读 ⇒ 迁移成功")
ok(d.string(forKey: "sourcevars." + a) == nil, "迁完老键删除")
d.set("{\\"tok2\\":\\"x\\"}", forKey: "sourcevars." + a)
ok(SourceVariables.varsMap(for: a)["tok2"] == nil,
   "⭐⭐⭐ 守卫：本次启动查过 ⇒ 不再迁（= 不再每次 source.get 全量复制）")
ok(d.string(forKey: "sourcevars." + a) != nil, "老键还在（没被偷偷扫）")
SourceVariables.resetMigrationGuard()
ok(SourceVariables.varsMap(for: a)["tok2"] == "x", "⭐ reset 后 ⇒ 重新查并迁移（备份恢复场景）")

// ② 键成员语义：写已有键值立即可见 / 新键立即可见 / 删键立即消失
_ = SourceVariables.varsMap(for: b)                       // 预热键缓存
SourceVariables.setSourceVarItem("k1", "v1", for: b)
ok(SourceVariables.varsMap(for: b)["k1"] == "v1", "⭐⭐⭐ 新键写入 ⇒ 键缓存失效 ⇒ 立即可见")
SourceVariables.setSourceVarItem("k1", "v2", for: b)
ok(SourceVariables.varsMap(for: b)["k1"] == "v2", "⭐ 写已有键 ⇒ 缓存照用且值新鲜（逐键读值）")
SourceVariables.setSourceVarItem("k1", "", for: b)
ok(SourceVariables.varsMap(for: b)["k1"] == nil, "⭐ 删键 ⇒ 成员变化 ⇒ 立即消失")
ok(SourceVariables.allSourceUrls().contains(b), "registerSource 登记 ⇒ 源清单可见")

// ③ 筛选签名语义：稳定 / 值变才变 / 站方临时变量不影响
SourceVariables.setFilterChoice("番茄", for: b, title: "平台")
SourceVariables.setFilterChoice("连载", for: b, title: "状态")
let sig1 = SourceVariables.filterChoiceSignature(for: b)
ok(sig1.contains("平台=番茄") && sig1.contains("状态=连载"), "签名含全部筛选选择")
ok(sig1 == SourceVariables.filterChoiceSignature(for: b), "签名稳定（缓存命中路径）")
SourceVariables.setSourceVarItem("nhBxPage", "3", for: b)
ok(SourceVariables.filterChoiceSignature(for: b) == sig1, "⭐ 站方临时变量不影响签名（缓存不空转）")
SourceVariables.setFilterChoice("七猫", for: b, title: "平台")
ok(SourceVariables.filterChoiceSignature(for: b) != sig1, "用户改筛选 ⇒ 签名变（缓存正确失效）")

// ④ 热路径性能：defaults 攒 8MB（模拟 explore.kinds 膨胀）⇒ 300 次 varsMap 必须快
let blob = String(repeating: "x", count: 1_000_000)
for i in 0..<8 {
    d.set(blob, forKey: "explore.kinds.bloat\\(i)")
    SourceVariables.noteKeyWritten("explore.kinds.bloat\\(i)")
}
_ = SourceVariables.varsMap(for: b)                       // 预热（首扫允许全量一次）
let t0 = Date()
for _ in 0..<300 { _ = SourceVariables.varsMap(for: b) }
let dt = Date().timeIntervalSince(t0)
ok(dt < 2.0, "⭐⭐⭐ 8MB defaults 下 300 次 source.get 读 < 2s（实际 \\(String(format: "%.2f", dt))s；旧实现每次全量复制 ⇒ 数十秒）")

// ⑤ 真 storeKindsDTO：灌 20 份 ⇒ 上限 16 且当前键必保
let dto = KindsDTO(kinds: ["a","b","c","d","e"])
for i in 0..<20 {
    KindsHarness.storeKindsDTO(dto, source: BookSource(bookSourceUrl: "https://k\\(i).example"))
}
let kindKeys = SourceVariables.cachedDefaultsKeys().filter { $0.hasPrefix("explore.kinds.") }
ok(kindKeys.count <= 16, "⭐⭐⭐ 磁盘缓存 ≤16 份（实际 \\(kindKeys.count)）")
ok(kindKeys.contains("explore.kinds.https://k19.example"), "当前键必保")
ok(d.data(forKey: "explore.kinds.https://k19.example") != nil, "当前键数据在盘上")

// ⑥ 真 listPlainCacheKeys：走键缓存且新写键立即可见（引擎写槽登记语义）
//   契约（逐字真代码）：入参 = 物理前缀（cachePrefix 开头）⇒ 返回剥掉 cachePrefix 的键
d.set("1", forKey: cachePrefix + "cookie_x")
SourceVariables.noteKeyWritten(cachePrefix + "cookie_x")
ok(listPlainCacheKeys(cachePrefix + "cookie_") == ["cookie_x"], "⭐ 引擎缓存枚举：剥前缀正确")
d.set("2", forKey: cachePrefix + "cookie_y")
SourceVariables.noteKeyWritten(cachePrefix + "cookie_y")
ok(Set(listPlainCacheKeys(cachePrefix + "cookie_")) == Set(["cookie_x","cookie_y"]),
   "⭐⭐⭐ 新 cookie 键写入 ⇒ 枚举立即可见（digest 不会漏）")
d.removeObject(forKey: cachePrefix + "cookie_x")
SourceVariables.noteKeyWritten(cachePrefix + "cookie_x", removed: true)
ok(listPlainCacheKeys(cachePrefix + "cookie_") == ["cookie_y"], "删键 ⇒ 枚举立即更新")

print(fail == 0 ? "SWIFT_OK \\(pass)" : "SWIFT_FAIL \\(fail)")
exit(fail == 0 ? 0 : 1)
`;
  fs.writeFileSync(path.join(tmp, 'main.swift'), harness);
  const realFiles = [path.join(tmp, 'stubs.swift'),
                     path.join(root, 'QiReaderLite/Core/SourceVariables.swift'),
                     path.join(root, 'QiReaderLite/Core/SourceStateMerge.swift'),
                     path.join(root, 'QiReaderLite/Core/StationVarForm.swift'),
                     path.join(tmp, 'main.swift')];
  const build = spawnSync(swiftc, [...realFiles, '-o', path.join(tmp, 't')],
                          { encoding: 'utf8', env, timeout: 300000 });
  ok(build.status === 0, 'swiftc 真编译（真 SourceVariables + 真合并逻辑 + 真形态扫描 + harness）',
     (build.stderr || '').split('\n').slice(0, 4).join(' | '));
  if (build.status === 0) {
    const run = spawnSync(path.join(tmp, 't'), [], { encoding: 'utf8', env: runEnv(), timeout: 120000 });
    process.stdout.write(run.stdout || '');
    ok(run.status === 0 && /SWIFT_OK/.test(run.stdout || ''),
       '⭐⭐⭐ 行为真跑全绿（守卫语义 / 键成员语义 / 签名 / 热路径快 / 上限 / 枚举）');

    // ── 编译变异 A：删迁移守卫早退 ⇒ 守卫语义必须红 ──
    const mutA = varsRaw.replace('if alreadyChecked { return }', '');
    ok(mutA !== varsRaw, '变异 A 源生成成功（删守卫早退）');
    const maPath = path.join(tmp, 'MutatedA.swift');
    fs.writeFileSync(maPath, mutA);
    const ma = spawnSync(swiftc, [path.join(tmp, 'stubs.swift'), maPath,
                                  ...realFiles.slice(2, 4), path.join(tmp, 'main.swift'),
                                  '-o', path.join(tmp, 'ma')],
                         { encoding: 'utf8', env, timeout: 300000 });
    ok(ma.status === 0, '变异 A 编译通过（语法仍合法）',
       (ma.stderr || '').split('\n').slice(0, 3).join(' | '));
    if (ma.status === 0) {
      const mr = spawnSync(path.join(tmp, 'ma'), [], { encoding: 'utf8', env: runEnv(), timeout: 120000 });
      ok(mr.status !== 0 && /SWIFT_FAIL/.test(mr.stdout || ''),
         '⭐⭐⭐ 编译变异 A：删守卫 ⇒ 「本次启动不再迁」被抓住（门禁可证伪）');
    }

    // ── 编译变异 B：noteKeyWritten 变空操作 ⇒ 新键不可见必须红 ──
    const noteFull = braceBlock(varsRaw, varsRaw.indexOf('static func noteKeyWritten'));
    const noteEmpty = noteFull.slice(0, noteFull.indexOf('{') + 1) + ' }';
    const mutB = varsRaw.replace(noteFull, noteEmpty);
    ok(mutB !== varsRaw, '变异 B 源生成成功（note 变空操作）');
    const mbPath = path.join(tmp, 'MutatedB.swift');
    fs.writeFileSync(mbPath, mutB);
    const mb = spawnSync(swiftc, [path.join(tmp, 'stubs.swift'), mbPath,
                                  ...realFiles.slice(2, 4), path.join(tmp, 'main.swift'),
                                  '-o', path.join(tmp, 'mb')],
                         { encoding: 'utf8', env, timeout: 300000 });
    ok(mb.status === 0, '变异 B 编译通过（语法仍合法）',
       (mb.stderr || '').split('\n').slice(0, 3).join(' | '));
    if (mb.status === 0) {
      const mr = spawnSync(path.join(tmp, 'mb'), [], { encoding: 'utf8', env: runEnv(), timeout: 120000 });
      ok(mr.status !== 0 && /SWIFT_FAIL/.test(mr.stdout || ''),
         '⭐⭐⭐ 编译变异 B：note 空操作 ⇒ 「新键立即可见」被抓住（门禁可证伪）');
    }

    // ── 场景 C：死锁环真复现（真 SourceVariables + UserDefaults 替身模拟 Apple 同步通知链）──
    //   Linux Foundation 不发 didChangeNotification ⇒ 用同名遮蔽的 UserDefaults 替身：
    //   写盘后**同步**调 onWrite（= Apple 的 didChange → SwiftUI UserDefaultObserver → AG 锁）
    const stubs2 = `import Foundation

func engineLog(_ message: String) {}

/// ⭐ UserDefaults 替身（同名遮蔽 Foundation）：写盘同步回调 onWrite ⇒ 忠实模拟 Apple 通知链
final class UserDefaults: @unchecked Sendable {
    static let standard = UserDefaults()
    private var storage: [String: Any] = [:]
    private let lock = NSRecursiveLock()
    var onWrite: (() -> Void)?
    func set(_ value: Any?, forKey key: String) {
        lock.lock(); storage[key] = value; lock.unlock()
        onWrite?()
    }
    func removeObject(forKey key: String) {
        lock.lock(); storage.removeValue(forKey: key); lock.unlock()
        onWrite?()
    }
    func string(forKey key: String) -> String? { lock.lock(); defer { lock.unlock() }; return storage[key] as? String }
    func bool(forKey key: String) -> Bool { lock.lock(); defer { lock.unlock() }; return storage[key] as? Bool ?? false }
    func object(forKey key: String) -> Any? { lock.lock(); defer { lock.unlock() }; return storage[key] }
    func dictionaryRepresentation() -> [String: Any] { lock.lock(); defer { lock.unlock() }; return storage }
}
`;
    const main2 = `import Foundation

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ \\(m)") } else { fail += 1; print("  ✗ \\(m)") }
}

let url = "https://deadlock.example"
let agLock = NSRecursiveLock()   // 模拟 AttributeGraph 更新锁（递归 ⇒ 同线程重入不自锁）
let aHeld = DispatchSemaphore(value: 0)
let bInWrite = DispatchSemaphore(value: 0)
let aDone = DispatchSemaphore(value: 0)
let bDone = DispatchSemaphore(value: 0)

// Apple 链路：UserDefaults.set 同步发 didChange ⇒ SwiftUI observer 抢 AG 锁
UserDefaults.standard.onWrite = {
    bInWrite.signal()
    agLock.lock(); agLock.unlock()
}

// 线程 A = 主线程渲染：持 AG 锁 ⇒ filterBar ⇒ currentValue ⇒ varsMap（要 varsLock）
Thread.detachNewThread {
    agLock.lock()
    aHeld.signal()
    _ = bInWrite.wait(timeout: .now() + 3)   // 等 B 进入写盘回调（环已搭好）
    _ = SourceVariables.varsMap(for: url)
    agLock.unlock()
    aDone.signal()
}
// 线程 B = 引擎工作线程：站方 source.put ⇒ writeSlot ⇒ setSourceVarItem
Thread.detachNewThread {
    _ = aHeld.wait(timeout: .now() + 3)
    SourceVariables.setSourceVarItem("nhBxPage", "3", for: url)
    bDone.signal()
}

let ra = aDone.wait(timeout: .now() + 4)
let rb = bDone.wait(timeout: .now() + 4)
ok(ra == .success && rb == .success,
   "⭐⭐⭐ 主线程渲染读 vars × 引擎写 vars 无死锁（4s 内完成；旧锁包写盘 ⇒ 永久互等）")
if ra != .success || rb != .success {
    print("SWIFT_FAIL deadlock")
    exit(1)
}
print(fail == 0 ? "SWIFT_OK \\(pass)" : "SWIFT_FAIL \\(fail)")
exit(fail == 0 ? 0 : 1)
`;
    // 多文件编译 ⇒ 顶层代码只能住在 main.swift（场景 C 独立子目录）
    const cdir = path.join(tmp, 'c'); fs.mkdirSync(cdir);
    fs.writeFileSync(path.join(cdir, 'stubs2.swift'), stubs2);
    fs.writeFileSync(path.join(cdir, 'main.swift'), main2);
    const bc = spawnSync(swiftc, [path.join(cdir, 'stubs2.swift'),
                                  path.join(root, 'QiReaderLite/Core/SourceVariables.swift'),
                                  ...realFiles.slice(2, 4), path.join(cdir, 'main.swift'),
                                  '-o', path.join(cdir, 'run')],
                         { encoding: 'utf8', env, timeout: 300000 });
    ok(bc.status === 0, 'swiftc 真编译（死锁环复现：真 SourceVariables + 同步通知替身）',
       (bc.stderr || '').split('\n').slice(0, 4).join(' | '));
    if (bc.status === 0) {
      const rc2 = spawnSync(path.join(cdir, 'run'), [], { encoding: 'utf8', env: runEnv(), timeout: 30000 });
      process.stdout.write(rc2.stdout || '');
      ok(rc2.status === 0 && /SWIFT_OK/.test(rc2.stdout || ''),
         '⭐⭐⭐ 死锁环行为真跑：渲染读 × 引擎写并发无死锁');

      // ── 编译变异 C：恢复「varsLock 包住写盘」（build941 旧行为）⇒ 必须死锁超时红 ──
      const mutC = varsRaw.replace('        setItemValue(value, name: name, for: sourceUrl)\n    }',
                                   '        varsLock.lock()\n        defer { varsLock.unlock() }\n        setItemValue(value, name: name, for: sourceUrl)\n    }');
      ok(mutC !== varsRaw, '变异 C 源生成成功（恢复锁包写盘）');
      const mcPath = path.join(tmp, 'MutatedC.swift');
      fs.writeFileSync(mcPath, mutC);
      const mc = spawnSync(swiftc, [path.join(cdir, 'stubs2.swift'), mcPath,
                                    ...realFiles.slice(2, 4), path.join(cdir, 'main.swift'),
                                    '-o', path.join(cdir, 'mrun')],
                           { encoding: 'utf8', env, timeout: 300000 });
      ok(mc.status === 0, '变异 C 编译通过（旧写法语法合法）',
         (mc.stderr || '').split('\n').slice(0, 3).join(' | '));
      if (mc.status === 0) {
        const mr = spawnSync(path.join(cdir, 'mrun'), [], { encoding: 'utf8', env: runEnv(), timeout: 30000 });
        ok(mr.status !== 0 && /SWIFT_FAIL/.test(mr.stdout || ''),
           '⭐⭐⭐ 编译变异 C：锁包写盘 ⇒ 死锁超时被抓住（门禁可证伪）');
      }
    }
  }
  fs.rmSync(tmp, { recursive: true, force: true });
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);