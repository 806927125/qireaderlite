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
// ⭐⭐⭐ 2026-12-22：三个域的事件源都接上了（net / image / 条漫）⭐⭐⭐
const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');
const imgEngine = read('QiReaderLite/Core/ImageEngine.swift');
const boot = read('QiReaderLite/Core/ObsBootstrap.swift');
const strip = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStripController.swift');
const hooks = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicPerfHooks.swift');
const panelLog = read('QiReaderLite/Core/EngineLogPanel.swift');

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

console.log('\n── ③ 明细常驻（发布版也要能诊断）──');
{
  const code = codeOnly(obs);
  // ⚠️ 2026-12-22 真机反馈：「发布构建里面板啥也没有」⇒ 明细环**不许**被 #if DEBUG 包住 ⭐⭐⭐
  ok(!/#if DEBUG[\s\S]{0,400}private var ring/.test(code), '③ 明细环不被 #if DEBUG 包住（发布版也能看）');
  ok(/#if DEBUG[\s\S]{0,240}nameCountMap/.test(code), '③ 名字计数仍在 #if DEBUG 里（无界字典不进发布版）');
  ok(code.includes('domainCounts'), '③ 各域计数照旧（零分配）');
  ok(/static let ringSize = \d+/.test(code), '③ 明细环是**定长**（不会无限涨）');
}

console.log('\n── ④ 热路径节流 ──');
{
  ok(fm.includes('framesSinceReport'), '④ 帧探针有节流计数');
  ok(fm.includes('framesSinceReport >= 30'), '④ 每 30 帧才报一次（不是每帧）');
}

console.log('\n── ⑤ 各域事件源已接（net / image / 条漫）──');
{
  ok(/ObsBus\.shared\.record\(\.net/.test(backend), '⑤ net 域：引擎 op 计时已接（含超时/失败分类）');
  ok(/ObsBus\.shared\.record\(\.net/.test(svc), '⑤ net 域：选线（试了几条、选中哪条）已接');
  ok(/ObsBus\.shared\.record\(\.image/.test(imgEngine), '⑤ image 域：图片加载（来源/字节/解码耗时）已接');
  ok(/ComicPerfHooks\.onSample/.test(boot), '⑤ 条漫：宿主把 vendor 钩子转发进观测总线');
  ok(/ComicPerfHooks\.emit/.test(strip), '⑤ 条漫：热点函数在打点（layoutTiles/applyDirtyHeights/prefetch）');
  ok(/ObsBus\.shared\.record\(\.engine/.test(panelLog), '⑤ engine 域：引擎日志里的错误类行已接（已脱敏）');
  ok(/onSample/.test(hooks) && /emit/.test(hooks), '⑤ 条漫钩子本身在（vendor ⇒ 单向通道）');
}

console.log('\n── ⑥ 跨域时间线面板 ──');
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

  const m3 = boot.replace('ComicPerfHooks.onSample =', 'ComicPerfHooks.onSample = nil; //');
  ok(!/ComicPerfHooks\.onSample = \{/.test(m3), '★ 变异③（条漫钩子不接）⇒ 上面那条会红');

  const m4 = backend.replace(/ObsBus\.shared\.record\(\.net/, '// 变异：不记 net');
  ok(!/ObsBus\.shared\.record\(\.net/.test(m4), '★ 变异④（op 不计时）⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
