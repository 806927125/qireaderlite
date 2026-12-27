#!/usr/bin/env node
/**
 * 门禁：灵动岛 / 锁屏实时活动（build 1048）
 *
 *   ① Core/ReaderLiveProgress（进度 / 文案）
 *   ② 宿主 ReaderLiveActivity（ActivityKit 启停 + 翻章更新）
 *   ③ 小组件 ReaderLiveActivityWidget（ActivityConfiguration + DynamicIsland）
 *   ④ QingYueWidgetBundle 里挂上了
 *   ⑤ 阅读器接线（开书挂 / 翻章更 / 退出收）
 *   ⑥ Info.plist NSSupportsLiveActivities
 *   ⑦ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 纯逻辑（Core/ReaderLiveProgress.swift）──');
const core = read('QiReaderLite/Core/ReaderLiveProgress.swift');
ok(core.includes('enum ReaderLiveProgress'), 'ReaderLiveProgress 在 Core（纯 Foundation）');
ok(core.includes('static func fraction(index: Int, count: Int) -> Double'), 'fraction(index:count:)');
ok(core.includes('guard count > 0 else { return 0 }'), '没章数 => 0（不除零）');
ok(core.includes('return min(1, max(0, done / Double(count)))'), '夹到 0…1');
ok(core.includes('static func text(index: Int, count: Int) -> String'), 'text(index:count:) 「第几章/共几章」');
ok(core.includes('return t.isEmpty ? "轻阅" : t'), '活动参数标题（空书名兑底「轻阅」）');
ok(core.includes('" 章"'), '章名兑底「第 N 章」');

console.log('── ② 宿主 Live Activity（Features/Reader/Chaiyue/ReaderLiveActivity.swift）──');
const host = read('QiReaderLite/Features/Reader/Chaiyue/ReaderLiveActivity.swift');
ok(host.includes('import ActivityKit'), 'import ActivityKit');
ok(host.includes('struct ReaderActivityAttributes: ActivityAttributes'), '属性类型 ReaderActivityAttributes');
ok(host.includes('struct ContentState: Codable, Hashable'), 'ContentState: Codable, Hashable');
ok(host.includes('var bookName: String') && host.includes('var chapterTitle: String')
   && host.includes('var chapterIndex: Int') && host.includes('var chapterCount: Int')
   && host.includes('var fraction: Double'), 'ContentState 五个字段（书名/章名/章号/总章/进度）');
ok(host.includes('ActivityAuthorizationInfo().areActivitiesEnabled'), '先看系统允许不允许实时活动');
ok(host.includes('Activity<ReaderActivityAttributes>.request(') && host.includes('pushType: nil'), 'Activity.request（不推远程更新）');
ok(host.includes('ActivityContent(state: state, staleDate: nil)'), 'ActivityContent 包装');
ok(host.includes('await activity.update(ActivityContent(state: state, staleDate: nil))'), '翻章走 activity.update');
ok(host.includes('await activity.end(nil, dismissalPolicy: .immediate)'), '退出阅读器结束活动');
ok(host.includes('if !Activity<ReaderActivityAttributes>.activities.isEmpty {'), '已有一个就先更新（不叠多个）');
ok(host.includes('ReaderLiveProgress.fraction(index: chapterIndex, count: chapterCount)'), '进度用 Core 算');

console.log('── ③ 小组件 target（QiReaderLiteWidget/ReaderLiveActivityWidget.swift）──');
const wid = read('QiReaderLiteWidget/ReaderLiveActivityWidget.swift');
ok(wid.includes('import ActivityKit') && wid.includes('import WidgetKit'), 'import ActivityKit + WidgetKit');
ok(wid.includes('struct ReaderActivityAttributes: ActivityAttributes'), '小组件侧带一份同名属性类型');
ok(wid.includes('var bookName: String') && wid.includes('var fraction: Double'), '字段与宿主一致');
ok(wid.includes('ActivityConfiguration(for: ReaderActivityAttributes.self)'), 'ActivityConfiguration');
ok(wid.includes('DynamicIsland {') && wid.includes('DynamicIslandExpandedRegion(.leading)')
   && wid.includes('DynamicIslandExpandedRegion(.trailing)') && wid.includes('DynamicIslandExpandedRegion(.bottom)'), '灵动岛展开态四区');
ok(wid.includes('compactLeading:') && wid.includes('compactTrailing:') && wid.includes('minimal:'), '紧凑态 + 最小态');
ok(wid.includes('.keylineTint(') && wid.includes('.activityBackgroundTint('), '配色（keyline / 背景）');
ok(wid.includes('ProgressView(value: min(1, max(0, context.state.fraction)))'), '进度条夹 0…1');

console.log('── ④ 小组件 bundle 挂上 + ⑤ 阅读器接线 ──');
const bundle = read('QiReaderLiteWidget/QingYueWidget.swift');
ok(bundle.includes('ReaderLiveActivityWidget()'), 'QingYueWidgetBundle 里加了 ReaderLiveActivityWidget');
const screen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
ok(screen.includes('private var liveChapterIndex: Int { host?.app.readerPage.chapter ?? 0 }'), '章号取 host.app.readerPage.chapter');
ok(screen.includes('ReaderLiveActivity.start(bookName: book.name, chapterTitle: liveChapterTitle,'), '开书时 start（书名 + 当前章）');
ok(screen.includes('BrowserPresenter.shared.readerPresented = true') && screen.includes('startLiveActivity()'), 'onAppear 里调 startLiveActivity');
ok(screen.includes('.onChange(of: host?.app.readerPage.chapter) { _, _ in'), '翻章就 onChange');
ok(screen.includes('ReaderLiveActivity.update(chapterTitle: liveChapterTitle, chapterIndex: liveChapterIndex,'), '翻章调 update');
ok(screen.includes('BrowserPresenter.shared.readerPresented = false') && screen.includes('ReaderLiveActivity.end()'), 'onDisappear 里 end');

console.log('── ⑥ Info.plist + ⑦ 门禁登记 ──');
const plist = read('Config/Info.plist');
ok(plist.includes('<key>NSSupportsLiveActivities</key>') && /<key>NSSupportsLiveActivities<\/key>\s*<true\/>/.test(plist), 'Info.plist 打开 NSSupportsLiveActivities');
const lcg = read('test/linux-compile-gate.sh');
ok(lcg.includes('QiReaderLite/Core/ReaderLiveProgress.swift'), 'Linux 编译门禁清单含 ReaderLiveProgress.swift');
const rst = read('test/run-swift-tests.sh');
ok(rst.includes('test/live-activity-test.swift') && rst.includes('Core/ReaderLiveProgress.swift'), 'swift 门禁注册 live-activity-test');
const rag = read('test/run-all-gates.sh');
ok(rag.includes('live-activity:test/live-activity.test.js'), '全量门禁 node 列表登记 live-activity');
ok(rag.includes('mutation-live-activity.sh'), '全量门禁变异循环登记 mutation-live-activity.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
