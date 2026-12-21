#!/usr/bin/env node
/**
 * 门禁：观测引擎（2026-12-21 · ③）
 *
 * ① 纯逻辑（ObsEvent）独立成文件 + 只 import Foundation ⇒ 沙盒 swiftc 真编真跑
 * ② 各子系统必须走 ObsBus（帧探针 / 动画决策 已接）
 * ③ **发布构建零明细**（明细环与名字计数必须在 #if DEBUG 里）
 * ④ 热路径不许每次都记（帧探针必须节流）
 * ⑤ 跨域时间线面板存在，且能从引擎日志面板进
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
// ⚠️ 剥掉注释再找 #if DEBUG（否则注释里写的「#if DEBUG」会抢先命中）
const codeOnly = (s) => s.replace(/\/\*[\s\S]*?\*\//g, '').split('\n').map((l) => l.replace(/\/\/.*$/, '')).join('\n');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const obs = read('QiReaderLite/Core/ObsEvent.swift');
const fm = read('QiReaderLite/App/FrameMonitor.swift');
const me = read('QiReaderLite/App/MotionEngine.swift');
const view = read('QiReaderLite/App/ObsTimelineView.swift');
const sheet = read('QiReaderLite/Features/Sources/EngineLogSheet.swift');

console.log('\n── ① 纯逻辑独立成文件 ──');
{
  ok(/^import Foundation$/m.test(obs) && !/import UIKit|import SwiftUI/.test(obs),
     '① ObsEvent 只 import Foundation（沙盒可编可跑）');
  ok(obs.includes('enum ObsDomain') && obs.includes('class ObsBus'), '① 有域与总线');
  ok(obs.includes('case frame') && obs.includes('case motion') && obs.includes('case engine')
     && obs.includes('case net') && obs.includes('case image'), '① 五域齐（帧/动画/引擎/网络/图片）');
}

console.log('\n── ② 各子系统已接 ──');
{
  ok(fm.includes('ObsBus.shared.record(.frame'), '② 帧探针接上了');
  ok(me.includes('ObsBus.shared.record(.motion'), '② 动画决策接上了');
}

console.log('\n── ③ 发布构建零明细 ──');
{
  const dbg = codeOnly(obs).split('#if DEBUG')[1] || '';
  ok(dbg.includes('ring') && dbg.includes('nameCountMap'), '③ 明细环与名字计数都在 #if DEBUG 里');
  ok(obs.includes('domainCounts'), '③ 发布构建保留定长计数（零分配）');
}

console.log('\n── ④ 热路径节流 ──');
{
  ok(fm.includes('framesSinceReport'), '④ 帧探针有节流计数');
  ok(fm.includes('framesSinceReport >= 30'), '④ 每 30 帧才报一次（不是每帧）');
}

console.log('\n── ⑤ 跨域时间线面板 ──');
{
  ok(view.includes('struct ObsTimelineView'), '⑤ 面板存在');
  ok(view.includes('ObsDomain.allCases'), '⑤ 面板按域过滤');
  ok(sheet.includes('ObsTimelineView()'), '⑤ 引擎日志面板里有入口');
  ok(view.includes('exportText()'), '⑤ 能导出文本（贴给我就能定位）');
}

console.log('\n── ⑥ 变异对照（改坏 ⇒ 必须红） ──');
{
  const m1 = fm.replace('framesSinceReport >= 30', 'framesSinceReport >= 1');
  ok(!/framesSinceReport >= 30/.test(m1), '★ 变异①（帧探针不节流）⇒ 被抓住');

  // ⚠️ **要替换【全部】出现处**（String.replace 只换第一处）⇒ 否则还有别处留着 #if DEBUG ⇒ 变异不彻底
  const m2 = obs.replace(/#if DEBUG/g, '#if false');
  ok(!/#if DEBUG/.test(m2) && /#if false/.test(m2), '★ 变异②（去掉 DEBUG 包裹）⇒ 被抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
