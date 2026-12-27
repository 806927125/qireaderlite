#!/usr/bin/env node
/**
 * 门禁：通知中心（build 1039 · P3-2）
 *
 *   ① 纯逻辑：Core/AppNotice.swift（类型 / 发 / 合并去重 / 未读已读 / 删清 / 上限 / 落盘）
 *   ② 宿主仓 + 页面：NoticeCenter（Documents/app_notices.json）+ NoticeCenterScreen
 *   ③ 生产者：书架追更（ShelfUpdateCenter）· 换源成功（BookDetailView）
 *   ④ 入口：设置页 set-notice + 未读徽标；page-zoom 子页 14 → 15
 *   ⑤ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 纯逻辑 ──');
const core = read('QiReaderLite/Core/AppNotice.swift');
ok(/enum NoticeKind: String, Codable, CaseIterable/.test(core) && /case update, sourceFailed, patch, backup, system/.test(core), '五种通知类型');
ok(/struct AppNotice: Codable, Identifiable, Equatable/.test(core), 'AppNotice 可编码');
ok(/static let limit = 60/.test(core) && /static let mergeWindow: Double = 300/.test(core), '上限 60 / 合并窗 5 分钟');
ok(/mutating func post\(kind: NoticeKind/.test(core) && /items\.insert\(notice, at: 0\)/.test(core), 'post 插最前');
ok(/if let merged \{ return merged\.id \}/.test(core) && /item\.kind == kind && item\.title == t && item\.detail == detail && !item\.read/.test(core), '同款合并不重复堆（已读的不合）');
ok(/mutating func markRead\(id: String\) -> Bool/.test(core) && /mutating func markAllRead\(\) -> Int/.test(core), '已读 / 全部已读');
ok(/mutating func remove\(id: String\) -> Bool/.test(core) && /mutating func clearAll\(\) -> Int/.test(core), '删一条 / 清空');
ok(/mutating func prune\(limit: Int = NoticeBoard\.limit\)/.test(core) && /items\.removeLast\(items\.count - limit\)/.test(core), '超上限削最老的');
ok(/var unreadCount: Int \{ items\.filter \{ !\$0\.read \}\.count \}/.test(core), 'unreadCount');
ok(/static func decode\(_ data: Data\) -> NoticeBoard/.test(core) && /func encoded\(\) -> Data/.test(core), '落盘 encode/decode');

console.log('── ② 宿主仓 + 页面 ──');
const ui = read('QiReaderLite/Features/Settings/NoticeCenterScreen.swift');
ok(/final class NoticeCenter: ObservableObject/.test(ui) && /static let shared = NoticeCenter\(\)/.test(ui), 'NoticeCenter 单例');
ok(/appendingPathComponent\("app_notices\.json"\)/.test(ui), '落盘 app_notices.json');
ok(/board = NoticeBoard\.decode\(/.test(ui) && /board\.encoded\(\)\.write\(to: fileURL/.test(ui), '读写走 Core 编解码');
ok(/struct NoticeCenterScreen: View/.test(ui), 'NoticeCenterScreen 在');
ok(/Text\(item\.title\)/.test(ui) && /Text\(item\.detail\)/.test(ui), '行：标题 + 内容');
ok(/Circle\(\)\.fill\(Theme\.accent\)\.frame\(width: 7, height: 7\)/.test(ui), '未读蓝点');
ok(/center\.markRead\(item\.id\)/.test(ui), '点一行标已读');
ok(/Button\("全部已读"\) \{ center\.markAllRead\(\) \}/.test(ui) && /Button\("清空", role: \.destructive\) \{ center\.clearAll\(\) \}/.test(ui), '全部已读 / 清空');
ok(/static func relativeTime\(_ ts: Double/.test(ui) && /刚刚/.test(ui) && /分钟前/.test(ui), '相对时间文案');

console.log('── ③ 生产者 ──');
const shelf = read('QiReaderLite/Core/ShelfUpdateCenter.swift');
ok(/NoticeCenter\.shared\.post\(kind: \.update, title: "书架追更", detail: detail\)/.test(shelf), '追更有更新 ⇒ 发通知');
ok(/let parts = report\.updated\.prefix\(3\)/.test(shelf), '摘要跟本地通知同一份（前 3 本）');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
ok(/NoticeCenter\.shared\.post\(kind: \.sourceFailed, title: "已换源",/.test(detail), '换源成功 ⇒ 发通知');

console.log('── ④ 入口 + 门禁登记 ──');
const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
ok(/@ObservedObject private var noticeCenter = NoticeCenter\.shared/.test(sv), '设置页盯未读数');
ok(/NoticeCenterScreen\(\)/.test(sv) && /pageZoomDestination\("set-notice", in: zoomNS\)/.test(sv), '设置入口挂 set-notice');
ok(/rowLabel\("bell\.badge", "通知中心"/.test(sv), '入口叫「通知中心」');
const pz = read('test/page-zoom-transitions.test.js');
// ⚠️ 别钉死总子页数（build 1044 起又加了 set-rate / set-patrol / set-labs）⇒ 只钉「set-notice 在清单里」
ok(/set-notice/.test(pz), '页面转场门禁：set-notice 在子页清单里');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/AppNotice\.swift/.test(lcg), 'Linux 编译门禁清单含 AppNotice.swift');
const rst = read('test/run-swift-tests.sh');
ok(/test\/notice-board-test\.swift/.test(rst), 'swift 原生层门禁注册 notice-board-test');
const rag = read('test/run-all-gates.sh');
ok(/notice-center:test\/notice-center\.test\.js/.test(rag), '全量门禁 node 列表登记 notice-center');
ok(/mutation-notice-center\.sh/.test(rag), '全量门禁变异循环登记 mutation-notice-center.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
