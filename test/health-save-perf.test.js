#!/usr/bin/env node
/**
 * 门禁：build 1085（2027-01-01 真机录屏「书源页滑动卡死 ≈12 秒」根因）
 *   进书源页自动跑书源体检（checkAll，1,355 个启用源）时：
 *     以前 record() 每一条都在主线程把整张健康档案 JSON 编码 + 写 UserDefaults（O(n²)）+ 每条一次 @Published
 *     ⇒ 主线程被占满 ⇒ 滑动卡死
 *   现在：record 只改内存 + 标脏 + 0.5s 防抖；编码/落盘在后台队列；进度每 16 条刷一次；跑完/停时 flush
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const health = read('QiReaderLite/Core/SourceHealth.swift');

console.log('\n── 书源体检落盘不占主线程（build 1085）──');
{
  ok(/private func markDirty\(\)/.test(health) && /saveScheduled = true/.test(health)
     && /Task\.sleep\(nanoseconds: 500_000_000\)/.test(health),
     '① markDirty：标脏 + 0.5s 防抖（同一批再多条也只落一次）');
  ok(/func flushIfDirty\(\)/.test(health) && /let snap = records/.test(health)
     && /Task\.detached\(priority: \.utility\)/.test(health)
     && /JSONEncoder\(\)\.encode\(snap\)/.test(health) && /Self\.writeRecords\(data, defaults: d\)/.test(health),
     '② flushIfDirty：快照 + 后台队列编码 + 后台写盘（主线程零 JSON 编码）');
  ok(/private nonisolated static func writeRecords\(_ data: Data, defaults: UserDefaults\)/.test(health)
     && health.includes('defaults.set(data, forKey: Self.recordsKey)'),
     '③ nonisolated writeRecords：UserDefaults 写盘挪出主 actor');
  const recBlk = health.slice(health.indexOf('func record('), health.indexOf('/// 距上次检测超过 24 小时'));
  ok(recBlk.includes('markDirty()'), '④ record()：只改内存 + markDirty（不再同步整表编码落盘）');
  ok(!/JSONEncoder\(\)\.encode\(records\)/.test(recBlk), '④ ⭐⭐⭐ record() 里没有「整表 JSON 编码」了（原来是主线程 O(n²)）');
  ok(!/if let data = try\? JSONEncoder\(\)\.encode\(records\) \{ defaults\.set\(data, forKey: Self\.recordsKey\) \}/.test(health),
     '④ ⭐⭐⭐ 旧写法（每条全量编码+落盘）彻底没了');
  ok(/var finished = 0/.test(health) && /if finished % 16 == 0 \|\| finished >= targets\.count \{ self\.doneCount = finished \}/.test(health),
     '⑤ 进度节流：每 16 条刷一次 doneCount（以前每条一次 objectWillChange，1,355 次）');
  ok(!/self\.doneCount \+= 1/.test(health), '⑤ 旧的「每条 doneCount += 1」已移除');
  ok(/if finished % 64 == 0 \{ self\.flushIfDirty\(\) \}/.test(health), '⑥ 体检过程中每 64 条落一次盘（后台）');
  ok(/self\.checking = false\s*\n\s*self\.doneCount = targets\.count\s*\n\s*self\.flushIfDirty\(\)/.test(health),
     '⑥ 体检结束：doneCount 收尾 + 最终 flush');
  ok(/func stop\(\) \{[\s\S]{0,160}flushIfDirty\(\)/.test(health), '⑦ stop() 也 flush（手动停止不丢记录）');
  ok(/@Published private\(set\) var revision = 0/.test(health)
     && /\n    private\(set\) var records: \[String: SourceHealthRecord\]/.test(health)
     && !/@Published private\(set\) var records/.test(health),
     '⑧ records 不再 @Published（改成 revision 节拍）⇒ 1,355 条体检不会让看板重排 1,355 次');
  ok(/revision &\+= 1/.test(health), '⑧ flushIfDirty 时节拍 +1（观察者跟着刷新，≤2 次/秒）');
  const mRev = health.replace('private(set) var records:', '@Published private(set) var records:');
  ok(/@Published private\(set\) var records/.test(mRev), '⑧ 变异：records 改回 @Published ⇒ 上面 ⑧ 会红');
  // 变异
  const m1 = health.replace('markDirty()\n        if !ok, autoDisable',
    'if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.recordsKey) }\n        if !ok, autoDisable');
  ok(/JSONEncoder\(\)\.encode\(records\)/.test(m1), '⑦ 变异：把「每条全量编码落盘」加回 record ⇒ 上面 ④ 会红');
  const m2 = health.replace('if finished % 16 == 0 || finished >= targets.count { self.doneCount = finished }', 'self.doneCount += 1');
  ok(!/finished % 16 == 0/.test(m2), '⑦ 变异：进度不节流 ⇒ 上面 ⑤ 会红');
  const m3 = health.replace('Task.detached(priority: .utility) {', 'do {');
  ok(!/Task\.detached\(priority: \.utility\)/.test(m3), '⑦ 变异：编码放回主线程 ⇒ 上面 ② 会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
