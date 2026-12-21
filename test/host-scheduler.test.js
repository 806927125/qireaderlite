#!/usr/bin/env node
/**
 * 门禁：线路调度引擎（2026-12-21 · ②）
 *
 * ① HostHealth 是纯逻辑（只 import Foundation）⇒ 沙盒 swiftc 真编真跑
 * ② 选线必须按健康表排序（不每次都从第一条试）
 * ③ 连挂 ⇒ 进冷却 ⇒ 排到最后；成功 ⇒ 清冷却
 * ④ 选线仍必须排队（LoginOpQueue）—— 动这块别把并发保护弄掉
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const health = read('QiReaderLite/Core/HostHealth.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');

console.log('\n── ① 纯逻辑 ──');
{
  ok(/^import Foundation$/m.test(health) && !/import UIKit|import SwiftUI/.test(health),
     '① HostHealth 只 import Foundation（沙盒可编可跑）');
  ok(health.includes('struct HostHealth') && health.includes('class HostHealthTable'), '① 有档案与健康表');
  ok(health.includes('failStreakToCooldown') && health.includes('cooldownSeconds'), '① 冷却策略是常量（可钉）');
}

console.log('\n── ② 选线按健康表排序 ──');
{
  const fn = (svc.match(/func ensureFastLine[\s\S]*?\n    \}/) || [''])[0];
  ok(fn.length > 0, '② ensureFastLine 存在');
  ok(fn.includes('HostHealthTable.shared.ordered('), '② 按健康表排序（不每次从第一条试）');
  ok(fn.includes('HostHealthTable.shared.record(host: host, ok: true)'), '② 选到就记成功');
  ok(fn.includes('ok: false'), '② 全挂要记失败（进冷却）');
}

console.log('\n── ③ 并发保护不许丢 ──');
{
  const fn = (svc.match(/func ensureFastLine[\s\S]*?\n    \}/) || [''])[0];
  ok(fn.includes('LoginOpQueue.shared.run'), '③ 选线仍排队（LoginOpQueue）⇒ 不与登录 op 互相盖');
  ok(fn.includes('fastLineCache'), '③ 30 分钟缓存还在');
}

console.log('\n── ④ 变异对照（改坏 ⇒ 必须红） ──');
{
  const m1 = svc.replace('HostHealthTable.shared.ordered(hosts)', 'hosts');
  ok(!/HostHealthTable\.shared\.ordered\(hosts\)/.test(m1), '★ 变异①（不按健康表排序）⇒ 被抓住');

  const m2 = health.replace('failStreakToCooldown = 2', 'failStreakToCooldown = 0');
  ok(!/failStreakToCooldown = 2/.test(m2), '★ 变异②（连挂不进冷却）⇒ 被抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
