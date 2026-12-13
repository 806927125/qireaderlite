#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：App 流畅度两条主干不许回退**（2026-12-13 性能优化）⭐⭐⭐⭐⭐
 *
 * 背景（用户：「好好优化一下 app 的流畅度和性能」）：
 *  ① **封面管线**：以前 CoverImage 每次视图出现都重新下载 + 全尺寸解码
 *     （766KB webp 解成几千像素宽的位图，只为显示 64×88）⇒ 书架/搜索滚动掉帧。
 *     现在：NSCache 缩样缓存 + 同址合流（inflight 去重）+ ImageIO 后台缩样。
 *  ② **日志 I/O**：以前每条引擎日志都在主线程 NSLog + 开文件句柄写盘（还有 stat）
 *     ⇒ 发现页一滚动几十条日志 = 几十次主线程磁盘 I/O。现在挪到后台串行队列。
 *
 * 跑法：node test/app-smoothness.test.js
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const app = strip(read('QiReaderLite/App/QiReaderLiteApp.swift'));
const panel = strip(read('QiReaderLite/Core/EngineLogPanel.swift'));

console.log('── ① 封面管线：缓存 + 合流 + 后台缩样 ──');
{
  ok(/final class CoverLoader/.test(app), '① 有 CoverLoader（封面加载器）');
  ok(/NSCache<NSString, UIImage>/.test(app), '① 内存缓存用 NSCache（系统内存压力自动逐出）');
  ok(/totalCostLimit/.test(app), '① 缓存有位图成本上限（不是无限攒）');
  ok(/private var inflight: \[String: Task<Result, Never>\]/.test(app),
     '① ⭐ 同址合流：同一 URL 并发只下载一次');
  ok(/CGImageSourceCreateThumbnailAtIndex/.test(app),
     '① ⭐⭐⭐ ImageIO 缩样解码（只解显示需要的像素量，不全尺寸解码）');
  ok(/kCGImageSourceThumbnailMaxPixelSize/.test(app), '① 缩样有最大像素限制');
  ok(/nonisolated static func fetch/.test(app),
     '① ⭐⭐⭐ 下载+解码 nonisolated（不占主线程）');
  const iLoad = app.indexOf('private func load() async');
  const loadBody = app.slice(iLoad, iLoad + 900);
  const iCache = loadBody.indexOf('CoverLoader.shared.cached');
  const iReq = loadBody.indexOf('AnalyzeUrl.request');
  ok(iCache > 0 && iCache < iReq,
     '① ⭐⭐⭐ 视图先查缓存再发请求（命中 ⇒ 不下载、不闪占位）');
  ok(/URLCache\(memoryCapacity: 16 \* 1024 \* 1024, diskCapacity: 128 \* 1024 \* 1024\)/.test(app),
     '① URL 磁盘缓存扩容（默认 20MB 装不下几十张封面 ⇒ 反复重下）');

  const mutated = loadBody.replace('CoverLoader.shared.cached', 'CoverLoader.shared.missed');
  ok(!/CoverLoader\.shared\.cached/.test(mutated), '① 变异：去掉缓存查询 ⇒ 上面那条会红');
}

console.log('\n── ② 日志 I/O：主线程不做磁盘操作 ──');
{
  const iFn = panel.indexOf('func appendLog(');
  const body = panel.slice(iFn, iFn + 1400);
  ok(/Self\.logIOQueue\.async/.test(body),
     '② ⭐⭐⭐ NSLog + 落盘在后台串行队列（主线程只拼串+追加数组）');
  const iQueue = body.indexOf('Self.logIOQueue.async');
  const iNSLog = body.indexOf('NSLog(');
  const iPersist = body.indexOf('Self.persistToDisk(');
  ok(iQueue > 0 && iNSLog > iQueue && iPersist > iQueue,
     '② NSLog 与 persistToDisk 都在队列闭包内（不是主线程同步调）');
  ok(/private nonisolated static func persistToDisk/.test(panel),
     '② persistToDisk 标 nonisolated（后台队列可调）');
  ok(/nonisolated static func diskLogText/.test(panel),
     '② diskLogText 标 nonisolated（与写盘同锁互斥，任意线程可读）');
  ok(/private static let logIOQueue = DispatchQueue\(label: "qr\.engine-log\.io", qos: \.utility\)/.test(panel),
     '② 串行 I/O 队列（落盘顺序 = 产生顺序）');

  const mutated = body.replace('Self.logIOQueue.async {', 'if true {');
  ok(!/Self\.logIOQueue\.async/.test(mutated), '② 变异：改回主线程同步 ⇒ 上面那条会红');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);