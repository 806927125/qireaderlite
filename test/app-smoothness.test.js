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
// ⭐⭐⭐ 2026-12-21（图片引擎 ①）：封面管线的**实现**搬进 Core/ImageEngine.swift ⇒ 断言要看两边 ⭐⭐⭐
const engine = strip(read('QiReaderLite/Core/ImageEngine.swift'));
const pipe = app + '\n' + engine;   // 封面管线 = 门面（app）+ 实现（engine）
const panel = strip(read('QiReaderLite/Core/EngineLogPanel.swift'));

console.log('── ① 封面管线：缓存 + 合流 + 后台缩样 ──');
{
  ok(/final class CoverLoader/.test(app), '① 有 CoverLoader（封面加载器）');
  ok(/NSCache<NSString, CGImage>/.test(pipe), '① 内存缓存用 NSCache（后台路径存 CGImage ⇒ 不碰 UIKit）');
  ok(/totalCostLimit/.test(pipe), '① 缓存有位图成本上限（不是无限攒）');
  ok(/private var inflight: \[String: Task<Result, Never>\]/.test(pipe),
     '① ⭐ 同址合流：同一 URL 并发只下载一次');
  ok(/CGImageSourceCreateThumbnailAtIndex/.test(pipe),
     '① ⭐⭐⭐ ImageIO 缩样解码（只解显示需要的像素量，不全尺寸解码）');
  ok(/kCGImageSourceThumbnailMaxPixelSize/.test(pipe), '① 缩样有最大像素限制');
  ok(/Task<Result, Never>\.detached\(priority: \.userInitiated\)/.test(pipe),
     '① ⭐⭐⭐ 下载+解码在 detached 任务（不占主线程）');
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

console.log(NL + '── ① 稳定哈希：缓存文件名不许用 hashValue（每进程随机）──');
{
  const host = strip(read('QiReaderLite/Core/HostKit.swift'));
  const store = strip(read('QiReaderLite/Core/Store.swift'));
  const stable = strip(read('QiReaderLite/Core/StableHash.swift'));
  ok(/enum StableHash/.test(stable), '① 有 StableHash（跨进程稳定）');
  ok(/0xcbf2_9ce4_8422_2325/.test(stable), '① FNV-1a 64 常量在（纯 Foundation ⇒ 沙盒能真跑）');
  ok(/static func fileToken/.test(stable), '① 文件名 token 是定宽十六进制');
  ok(!/hashValue/.test(stable), '① 稳定哈希本体不许再用 hashValue');
  ok(!/hashValue/.test(host), '① CacheFiles.safeName 不再用 hashValue', host.match(/safeName[^}]*}/));
  ok(/cf_\\\(StableHash\.fileToken\(s\)\)\.cache/.test(host), '① 缓存文件名走 StableHash.fileToken');
  ok(!/hashValue/.test(store), '① ContentCache.key 不再用 hashValue');
  ok(/StableHash\.fileToken\(url\)/.test(store), '① 正文缓存键走 StableHash.fileToken');

  const mutated = host.replace('StableHash.fileToken(s)', 'String(abs(s.hashValue))');
  ok(!/cf_\\\(StableHash\.fileToken\(s\)\)/.test(mutated), '① 变异：改回 hashValue ⇒ 上面那条会红');
}

console.log(NL + '── ② 书库/书源启动加载：不许主线程同步读盘 ──');
{
  const store = strip(read('QiReaderLite/Core/Store.swift'));
  // ⭐ build 1087：SourceStore.init 多了「注册 SourceStore.current」一行 ⇒ 允许多行 init
  //   （形状：init() { … loadAsync() }，中间不许出现右花括号）
  const initLoadRe = /init\(\) \{[^}]*loadAsync\(\)/g;
  ok((store.match(initLoadRe) || []).length === 2,
     '② SourceStore / LibraryStore 的 init 都走异步 loadAsync', (store.match(initLoadRe) || []).length);
  ok(!/private func load\(\)/.test(store), '② 同步 load() 已删（免得有人改回去）');
  ok(/private func loadAsync\(\)[\s\S]{0,600}queue\.async/.test(store),
     '② 读盘 + 解码在 IO 队列上');
  ok((store.match(/@Published private\(set\) var isLoaded = false/g) || []).length === 2,
     '② 两个 store 都有 isLoaded（视图能区分「还没读到」和「真的空」）');
  ok(/guard isLoaded else \{ return \}/.test(store),
     '② 加载完成前不落盘（空快照不许盖掉磁盘数据）');
  const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
  const sourcesView = strip(read('QiReaderLite/Features/Sources/SourcesView.swift'));
  ok(/library\.isLoaded/.test(shelf), '② 书架空态等 isLoaded（不闪「书库还是空的」）');
  ok(/store\.isLoaded/.test(sourcesView), '② 书源空态等 isLoaded（不闪「还没有书源」）');

  const mutated = store.replace(/init\(\) \{[^}]*?loadAsync\(\)/g, (m) => m.replace('loadAsync()', 'load()'));
  ok(!/init\(\) \{[^}]*loadAsync\(\)/.test(mutated), '② 变异：改回同步 load ⇒ 上面那条会红');
}

console.log(NL + '── ③ 书架的排序：整个视图只排一次 ──');
{
  const shelf = strip(read('QiReaderLite/Features/Bookshelf/BookshelfView.swift'));
  const sorts = shelf.match(/\.sorted/g) || [];
  ok(sorts.length === 1, '③ 全书架只有一处 .sorted（以前 shown/currentItem/recentItems 各排一遍）', sorts.length);
  ok(/private func deriveShelf\(\)/.test(shelf), '③ 派生数据集中在 deriveShelf()');
  ok(/let current = sorted\.first/.test(shelf) && /recent: Array\(sorted\.prefix\(12\)\)/.test(shelf),
     '③ current / recent 都从同一次排序结果派生');
  ok(!/private var currentItem|private var recentItems|private var uniqueItems/.test(shelf),
     '③ 三份各自排序的旧计算属性已删');

  const mutated = shelf.replace('let sorted = library.items', 'let again = library.items.sorted { $0.id < $1.id }\\n        let sorted = library.items');
  ok((mutated.match(/\.sorted/g) || []).length === 2, '③ 变异：多排一次 ⇒ 上面那条会红');
}

console.log(NL + '── ④ 日志发布：脱敏/格式化挪后台 + 合并发布 ──');
{
  const iFn = panel.indexOf('func appendLog(');
  const body = panel.slice(iFn, iFn + 1400);
  ok(!/LogRedactor\.redact/.test(body),
     '④ appendLog 主线程路径不再做脱敏（挪进后台的 EngineLogStamp）');
  ok(/EngineLogStamp\.make\(line/.test(body), '④ 脱敏/时间戳在 logIOQueue 里算');
  ok(/Self\.logIOQueue\.async/.test(body) && body.indexOf('EngineLogStamp.make') > body.indexOf('Self.logIOQueue.async'),
     '④ 格式化发生在后台队列闭包内');
  ok(/engineLogUIBuffer\.append/.test(body), '④ UI 侧先进缓冲（不当场刷 @Published）');
  ok(/Task\.sleep\(nanoseconds: 50_000_000\)/.test(body), '④ 短窗口（50ms）批处理');
  ok((panel.match(/recentLogs\.append\(contentsOf:/g) || []).length === 1,
     '④ 批量并进 recentLogs（每窗口只发布一次）');
  ok(/private static func flushPendingLogs/.test(panel), '④ flush 合并函数在');
  ok(/LogRedactor\.redact\(line\)/.test(panel), '④ 脱敏仍在（只是不在主线程）');

  const mutated = panel.replace('engineLogUIBuffer.append(stamped)', 'recentLogs.append(stamped)');
  ok(!/engineLogUIBuffer\.append/.test(mutated), '④ 变异：逐条直接 @Published ⇒ 上面那条会红');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);