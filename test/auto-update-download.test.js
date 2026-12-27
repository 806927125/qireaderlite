#!/usr/bin/env node
/**
 * 门禁：自动追更下载（build 1043 · P3-3）
 *
 *   ① 纯逻辑：Core/AutoUpdateDownload.swift（开关默认关 / 上限 / 补章计划 / 摘要）
 *   ② 追更中心：fetchToc 带回目录 → 有更新攒 pendingDownload → 开着开关就 autoDownload
 *   ③ autoDownload：看板任务（kind update / 自动追更下载）/ OfflineCenter.enqueue / 通知中心
 *   ④ 设置页开关 shelf.autoDownload（默认关）
 *   ⑤ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 纯逻辑（Core/AutoUpdateDownload.swift）──');
const core = read('QiReaderLite/Core/AutoUpdateDownload.swift');
ok(/static let enabledKey = "shelf\.autoDownload"/.test(core) && /static let limitKey = "shelf\.autoDownloadLimit"/.test(core), '键名固定');
ok(/defaults\.object\(forKey: enabledKey\) == nil \? false/.test(core), '默认关（不偷跑流量）');
ok(/static let defaultLimit = 20/.test(core) && /static let maxLimit = 200/.test(core), '默认 20 章 / 上限 200');
ok(/min\(maxLimit, max\(1, value\)\)/.test(core), 'clampLimit 夹 1…200');
ok(/static func plan\(seen: Int\?, total: Int, limit: Int\) -> Range<Int>\?/.test(core), 'plan(seen,total,limit)');
ok(/guard let seen, seen >= 0, total > seen else \{ return nil \}/.test(core), '第一次检查(seen=nil)不算更新、章数没变不算');
ok(/let upper = min\(total, seen \+ clampLimit\(limit\)\)/.test(core) && /return upper > seen \? seen\.\.<upper : nil/.test(core), '只补 seen..<min(total, seen+limit)');
ok(core.includes('static func summary(queued: [(name: String, chapters: Int)]) -> String') && core.includes('等 ' + String.fromCharCode(92) + '(queued.count) 本'), 'summary（前 3 本 + 等 N 本）');

console.log('── ② 追更中心接线 ──');
const shelf = read('QiReaderLite/Core/ShelfUpdateCenter.swift');
ok(/fetchToc\(book: Book, source: BookSource\) async -> \(count: Int, lastTitle: String, chapters: \[Chapter\]\)\?/.test(shelf), 'fetchToc 把目录一起带回来');
ok(/return \(plain\.count, plain\.last\?\.title \?\? "", res\.chapters\)/.test(shelf), 'fetchToc 返回 chapters');
ok(/var pendingDownload: \[\(book: Book, source: BookSource, chapters: \[Chapter\]\)\] = \[\]/.test(shelf), 'pendingDownload 攒有更新的书');
ok(/pendingDownload\.append\(\(item\.book, src, chapters\)\)/.test(shelf), '有更新 ⇒ 记进 pendingDownload');
ok(/if AutoUpdateDownload\.isEnabled\(\), !pendingDownload\.isEmpty \{\s*\n\s*await autoDownload\(pendingDownload\)/.test(shelf), '开着开关才自动下载');
ok(/private func autoDownload\(_ jobs: \[\(book: Book, source: BookSource, chapters: \[Chapter\]\)\]\) async/.test(shelf), 'autoDownload 方法在');
ok(/BackgroundTaskCenter\.shared\.enqueue\(kind: \.update, title: "自动追更下载"/.test(shelf), '看板登记「自动追更下载」任务');
ok(/AutoUpdateDownload\.plan\(seen: seen, total: plain, limit: limit\)/.test(shelf), '按 plan 判这一次补哪些章');
ok(/OfflineCenter\.shared\.enqueue\(book: job\.book, chapters: job\.chapters, source: job\.source\)/.test(shelf), '入离线下载队列（引擎跳过已缓存）');
ok(/NoticeCenter\.shared\.post\(kind: \.update, title: "自动追更下载", detail: detail\)/.test(shelf), '通知中心留一条痕');
ok(/BackgroundTaskCenter\.shared\.finish\(taskID, ok: true, message: detail\)/.test(shelf), '看板收尾带摘要');

console.log('── ③ 设置页 ──');
const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
ok(/@AppStorage\("shelf\.autoDownload"\) private var autoDownload = false/.test(sv), '开关默认关（@AppStorage shelf.autoDownload）');
ok(/title: "自动追更下载"/.test(sv) && /isOn: \$autoDownload/.test(sv), '设置页有「自动追更下载」开关');
ok(/每本一次最多补 20 章/.test(sv), '副标题说清上限');

console.log('── ④ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/AutoUpdateDownload\.swift/.test(lcg), 'Linux 编译门禁清单含 AutoUpdateDownload.swift');
const rst = read('test/run-swift-tests.sh');
ok(/test\/auto-update-download-test\.swift/.test(rst), 'swift 原生层门禁注册 auto-update-download-test');
const rag = read('test/run-all-gates.sh');
ok(/auto-update-download:test\/auto-update-download\.test\.js/.test(rag), '全量门禁 node 列表登记 auto-update-download');
ok(/mutation-auto-update-download\.sh/.test(rag), '全量门禁变异循环登记 mutation-auto-update-download.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
