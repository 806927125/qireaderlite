#!/usr/bin/env node
/**
 * 门禁：后台任务中心（build 1038 · P3-1）
 *
 *   ① 纯逻辑：Core/BackgroundTaskBoard.swift（类型 / 状态 / 入队 / 开跑 / 进度 / 暂停 / 取消 / 重试 / 历史）
 *   ② 宿主仓：BackgroundTaskCenter（落盘 Documents/background_tasks.json）
 *   ③ 任务中心页：离线下载（引擎 CacheDownloadManager 真身）+ 看板任务 + 操作按钮
 *   ④ 接线：书源测速登记看板（enqueue/start/progress/finish/cancel）；设置页入口（set-tasks）
 *   ⑤ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 看板纯逻辑 ──');
const core = read('QiReaderLite/Core/BackgroundTaskBoard.swift');
ok(/enum BackgroundTaskKind: String, Codable, CaseIterable/.test(core) && /case download, speedTest, aiFix, update/.test(core), '四种任务类型');
ok(/enum BackgroundTaskState: String, Codable/.test(core), '六种状态');
ok(/var isActive: Bool \{ self == \.queued \|\| self == \.running \|\| self == \.paused \}/.test(core), 'isActive = 排队/跑/暂停');
ok(/mutating func enqueue\(kind: BackgroundTaskKind/.test(core), 'enqueue 入队');
ok(/mutating func start\(id: String\)/.test(core) && /tasks\[i\]\.state == \.queued/.test(core), 'start 只允许排队 → 跑');
ok(/mutating func progress\(id: String, done: Int\)/.test(core) && /min\(value, tasks\[i\]\.total\)/.test(core), 'progress 夹到 total');
ok(/mutating func finish\(id: String, ok: Bool/.test(core) && /if ok, tasks\[i\]\.total > 0 \{ tasks\[i\]\.done = tasks\[i\]\.total \}/.test(core), 'finish 成功补满进度');
ok(/mutating func pause\(id: String\)/.test(core) && /mutating func resume\(id: String\)/.test(core), 'pause / resume');
ok(/mutating func cancel\(id: String/.test(core) && /mutating func retry\(id: String\)/.test(core), 'cancel / retry');
ok(/mutating func clearFinished\(\) -> Int/.test(core) && /tasks\.removeAll \{ !\$0\.state\.isActive \}/.test(core), 'clearFinished 只清已结束的');
ok(/static let historyLimit = 30/.test(core) && /mutating func pruneHistory/.test(core), '历史最多 30 条');
ok(/func nextRunnable\(\) -> String\?/.test(core) && /\$0\.state == \.queued && \$0\.kind\.serial/.test(core), 'nextRunnable 只挑串行类型的排队任务');
ok(/var serial: Bool \{ self != \.download \}/.test(core), '下载不算串行类型（引擎自己管并发）');
ok(/static func decode\(_ data: Data\) -> BackgroundTaskBoard/.test(core) && /func encoded\(\) -> Data/.test(core), '落盘 encode/decode');

console.log('── ② 宿主仓 + 页面 ──');
const ui = read('QiReaderLite/Features/Settings/TaskCenterScreen.swift');
ok(/final class BackgroundTaskCenter: ObservableObject/.test(ui) && /static let shared = BackgroundTaskCenter\(\)/.test(ui), 'BackgroundTaskCenter 单例');
ok(/AppPaths\.documents\.appendingPathComponent\("background_tasks\.json"\)/.test(ui), '落盘 background_tasks.json');
ok(/board = BackgroundTaskBoard\.decode\(/.test(ui) && /board\.encoded\(\)\.write\(to: fileURL/.test(ui), '读写都走 Core 的编解码');
ok(/struct TaskCenterScreen: View/.test(ui), 'TaskCenterScreen 在');
ok(/let tasks = offline\.manager\.tasks/.test(ui), '离线下载直接读引擎 manager.tasks（不复制状态）');
ok(/offline\.manager\.pause\(task\.bookUrl\)/.test(ui) && /offline\.manager\.resume\(task\.bookUrl\)/.test(ui) && /offline\.manager\.remove\(task\.bookUrl\)/.test(ui), '下载任务：暂停/继续/移除');
ok(/offline\.manager\.retryFailed\(task\.bookUrl\)/.test(ui), '下载任务：重试失败章');
ok(/center\.cancel\(task\.id\)/.test(ui) && /center\.retry\(task\.id\)/.test(ui) && /center\.clearFinished\(\)/.test(ui), '看板任务：取消/重来/清空已结束');
ok(/Text\(task\.state\.title\)/.test(ui) && /ProgressView\(value: task\.fraction\)/.test(ui), '看板行：状态 + 进度条');

console.log('── ③ 接线：书源测速 + 设置入口 ──');
const speed = read('QiReaderLite/Features/Sources/SourceSpeedTestView.swift');
ok(/BackgroundTaskCenter\.shared\.enqueue\(kind: \.speedTest, title: "书源测速"/.test(speed), '测速开始：登记看板任务');
ok(/BackgroundTaskCenter\.shared\.start\(taskID\)/.test(speed), '测速开始：start');
ok(/BackgroundTaskCenter\.shared\.progress\(taskID, done: done\)/.test(speed), '每测完一个：progress');
ok(/BackgroundTaskCenter\.shared\.cancel\(taskID\)/.test(speed), '被取消：cancel');
ok(/BackgroundTaskCenter\.shared\.finish\(taskID, ok: true/.test(speed) && /最快：/.test(speed), '跑完：finish + 摘要（最快源）');
const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
ok(/@ObservedObject private var backgroundTasks = BackgroundTaskCenter\.shared/.test(sv), '设置页盯 activeCount');
ok(/TaskCenterScreen\(\)/.test(sv) && /pageZoomDestination\("set-tasks", in: zoomNS\)/.test(sv), '设置入口挂 set-tasks');
ok(/rowLabel\("clock\.arrow\.circlepath", "后台任务"/.test(sv), '入口叫「后台任务」');
const pz = read('test/page-zoom-transitions.test.js');
// ⚠️ 别钉死总子页数（每加一个设置子页就要改一次）⇒ 只钉「这一页挂上了转场」
ok(/set-tasks/.test(pz), '页面转场门禁：set-tasks 在子页清单里');

console.log('── ④ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/BackgroundTaskBoard\.swift/.test(lcg), 'Linux 编译门禁清单含 BackgroundTaskBoard.swift');
const rst = read('test/run-swift-tests.sh');
ok(/test\/background-tasks-test\.swift/.test(rst), 'swift 原生层门禁注册 background-tasks-test');
const rag = read('test/run-all-gates.sh');
ok(/background-tasks:test\/background-tasks\.test\.js/.test(rag), '全量门禁 node 列表登记 background-tasks');
ok(/mutation-background-tasks\.sh/.test(rag), '全量门禁变异循环登记 mutation-background-tasks.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
