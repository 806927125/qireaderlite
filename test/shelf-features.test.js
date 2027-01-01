#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：四个新功能的关键接线**（2026-12-16 用户拍板：
 *   「1.书架追更通知 2.一键换源 3.书源订阅 4.app 锁，这个要联通 faceid」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/shelf-features.test.js
 *
 * ① 追更：Optional 字段（旧库不炸）+ 第一次只记基线 + 看书即消 + BG 注册在 App.init
 *    + plist 两条硬声明 + 徽章真的挂在书架卡上 ⭐⭐⭐
 * ② 换源：进度迁移必须走 ChapterMatcher 且【下标口径换算】不许混
 *    （正章下标 ⇄ 整表下标，混了 = 续读跳错章）+ 换完原地落库 ⭐⭐⭐
 * ③ 订阅：archive:false（先比后存，「未变」判定才成立）+ 复用 importSources 三态
 *    + 启动自动刷 >24h 的 + GitHub 网页直链要说人话 ⭐⭐⭐
 * ④ App 锁：冷启动即锁 + .inactive 盖遮罩/.background 才上锁（快照不露内容，控制中心回来免扫脸）+
 *    .deviceOwnerAuthentication（系统自动 Face ID→密码降级）+ 开关本身先验证 +
 *    plist NSFaceIDUsageDescription（没有它 Face ID 静默失败）+ 锁屏盖在开屏之上 ⭐⭐⭐
 *
 * ⭐⭐⭐ 每条关键断言配变异：把实现改坏 ⇒ 判据必须变红 ⇒ 否则那条断言是摆设 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

const book = read('QiReaderLite/Core/Book.swift');
const center = read('QiReaderLite/Core/ShelfUpdateCenter.swift');
const lock = read('QiReaderLite/Core/AppLock.swift');
const subs = read('QiReaderLite/Core/SourceSubscriptions.swift');
const subsView = read('QiReaderLite/Features/Sources/SourceSubscriptionsView.swift');
const switchSheet = read('QiReaderLite/Features/BookDetail/SourceSwitchSheet.swift');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const settings = read('QiReaderLite/Features/Settings/SettingsView.swift');
const sourcesView = read('QiReaderLite/Features/Sources/SourcesView.swift');
const components = read('QiReaderLite/App/Components.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const plist = read('Config/Info.plist');

console.log('\n── ① 书架追更通知 ──');
{
  // Optional 是硬要求：LibraryItem 合成 Codable，非可选新字段 ⇒ 旧 library.json 整库解码失败
  const optRe = /var knownChapterCount: Int\? = nil[\s\S]*?var seenChapterCount: Int\? = nil/;
  ok(optRe.test(book), '① ⭐⭐⭐ 两个计数字段都是 Optional（非可选 ⇒ 旧库整库解码失败）');
  const mNonOpt = book.replace('var knownChapterCount: Int? = nil', 'var knownChapterCount: Int = 0');
  ok(!optRe.test(mNonOpt), '① 变异：改成非可选 Int ⇒ 上面那条会红（旧用户的书架直接清空）');

  const pendRe = /var pendingUpdates: Int \{\s*guard let known = knownChapterCount, let seen = seenChapterCount else \{ return 0 \}\s*return max\(0, known - seen\)/;
  ok(pendRe.test(book), '① 徽章数 = max(0, known - seen)，任一没记过 ⇒ 0');
  const mNeg = book.replace('return max(0, known - seen)', 'return known - seen');
  ok(!pendRe.test(mNeg), '① 变异：去掉 max(0,…) ⇒ 会红（下架删章会亮负数徽章）');

  ok(/static let taskID = "com\.qireaderlite\.shelfrefresh"/.test(center)
     && /<key>BGTaskSchedulerPermittedIdentifiers<\/key>\s*<array>\s*<string>com\.qireaderlite\.shelfrefresh<\/string>/.test(plist),
     '① ⭐⭐⭐ BG 任务 ID 与 plist PermittedIdentifiers 一致（不一致 register 直接抛异常）');
  ok(/<key>UIBackgroundModes<\/key>\s*<array>\s*<string>fetch<\/string>\s*<string>processing<\/string>/.test(plist),
     '① plist UIBackgroundModes 有 fetch+processing（缺了系统根本不唤醒）');
  // ⚠️ build 1084：后台模式里多了 audio（听书后台播放）⇒ 用「整段 array 移除」做变异，不再钉死字符串列表
  const mNoMode = plist.replace(/<key>UIBackgroundModes<\/key>\s*<array>[\s\S]*?<\/array>/, '');
  ok(!/<key>UIBackgroundModes<\/key>/.test(mNoMode),
     '① 变异：删掉 UIBackgroundModes ⇒ 上面那条会红（后台追更永远不跑）');

  // 注册必须在 App.init（didFinishLaunching 结束前），不能挪到 .task / onAppear
  const initPart = app.split('var body')[0];
  ok(/ShelfUpdateCenter\.registerBackgroundTask\(\)/.test(initPart),
     '① ⭐⭐⭐ registerBackgroundTask 在 App.init 里调（晚注册直接抛异常）');
  const mLate = app.replace('ShelfUpdateCenter.registerBackgroundTask()', '');
  ok(!/ShelfUpdateCenter\.registerBackgroundTask\(\)/.test(mLate.split('var body')[0]),
     '① 变异：摘掉 init 里的注册 ⇒ 会红（BG handler 不存在，系统唤醒即崩）');
  ok(/BGTaskScheduler\.shared\.register\(forTaskWithIdentifier: taskID, using: nil\)/.test(center)
     && /task\.expirationHandler = \{ work\.cancel\(\) \}/.test(center),
     '① BG handler 真注册 + 到期取消工作（不 cancel ⇒ 系统杀进程并拉黑调度）');

  const baseRe = /if it\.seenChapterCount == nil \{ it\.seenChapterCount = count \}/;
  ok(baseRe.test(center), '① ⭐⭐⭐ 第一次检查只记基线（不然整本书都当新章节轰炸用户）');
  ok(!baseRe.test(center.replace(baseRe, '')),
     '① 变异：删掉基线回填 ⇒ 会红');
  ok(/if let seen = seenBefore, count > seen \{/.test(center),
     '① 报增量用的是【检查前】的 seen（用检查后的 ⇒ 永远 0 增量）');

  ok(/func markSeen\(bookId: String, plainCount: Int\)/.test(center)
     && /ShelfUpdateCenter\.shared\.markSeen\(bookId: book\.id/.test(detail),
     '① ⭐⭐⭐ 打开书目录到手 ⇒ markSeen 消徽章');
  const mNoSeen = detail.replace(/ShelfUpdateCenter\.shared\.markSeen\(bookId: book\.id[\s\S]*?\.count\)/, '');
  ok(!/markSeen/.test(mNoSeen), '① 变异：详情页不 markSeen ⇒ 会红（徽章永远消不掉）');

  ok(/if item\.pendingUpdates > 0 \{[\s\S]{0,200}PillTag\(text: "\\\(item\.pendingUpdates\) 章新"/.test(components),
     '① 书架卡真的挂「N 章新」徽章');
  ok(/updater\.checkAndReport\(notify: false\)/.test(shelf)
     && /Toast\.show\(r\.summary\)/.test(shelf),
     '① 书架手动刷新按钮 ⇒ 检查 + Toast 报结果');
  ok(/guard notificationsEnabled, !updated\.isEmpty else \{ return \}/.test(center)
     && /UNUserNotificationCenter\.current\(\)\.add\(req\)/.test(center),
     '① 通知只在「开关开着 + 真有增量」时发（本地通知，无服务器）');
  ok(/requestAuthorization\(options: \[\.alert, \.sound, \.badge\]\)/.test(center)
     && /shelfUpdater\.setNotificationsEnabled\(want\)/.test(settings),
     '① 设置开关先要通知权限，被拒 Toast 指路（开关自动弹回）');
  ok(/ShelfUpdateCenter\.shared\.attach\(library: library, sources: sources\)/.test(app)
     && /if phase == \.background \{\s*ShelfUpdateCenter\.shared\.scheduleBackgroundRefresh\(\)/.test(app),
     '① App 启动挂仓 + 退后台预约下一轮系统唤醒');
}

console.log('\n── ② 一键换源（进度不清零）──');
{
  ok(/import ChaiyueReader/.test(switchSheet) && /let book: QiBook/.test(switchSheet),
     '② ⭐⭐⭐ import ChaiyueReader 且宿主模型用 QiBook 别名（裸 Book 会撞柴阅名）');
  const mAlias = switchSheet.replace('let book: QiBook', 'let book: Book');
  ok(!/let book: QiBook/.test(mAlias), '② 变异：退回裸 Book ⇒ 会红（与柴阅 Book 撞名，CI 编译炸）');

  ok(/sources\.enabled\.filter \{ \$0\.bookSourceUrl != book\.origin \}/.test(switchSheet),
     '② 搜索跳过当前源（换到自己是白费流量）');
  ok(/n1\.caseInsensitiveCompare\(n2\) == \.orderedSame/.test(switchSheet)
     && /if !a1\.isEmpty, !a2\.isEmpty, a1\.caseInsensitiveCompare\(a2\) != \.orderedSame \{ return false \}/.test(switchSheet),
     '② 候选判定：书名一致 + 两边作者都非空且不同 ⇒ 剔除');

  // ⭐ 下标口径：ChapterMatcher 吃整表下标（含卷），宿主进度是正章下标 ⇒ 两边必须换算
  const convRe = /let oldWhole = oldConverted\.plainIndexes\[safe: oldPlainIndex\] \?\? oldPlainIndex/;
  ok(convRe.test(switchSheet), '② ⭐⭐⭐ 旧正章下标 → 旧整表下标（不换算 ⇒ 有卷的书续读跳错章）');
  ok(!convRe.test(switchSheet.replace(convRe, '')), '② 变异：删掉正向换算 ⇒ 会红');
  const matchRe = /ChapterMatcher\.index\(oldIndex: oldWhole, oldTitle: oldTitle,\s*newChapters: newConverted\.all,/;
  ok(matchRe.test(switchSheet), '② ⭐⭐⭐ 匹配走柴阅 ChapterMatcher，喂的是换算后的【整表】');
  const mMix = switchSheet.replace('newChapters: newConverted.all,', 'newChapters: newChapters,');
  ok(!matchRe.test(mMix), '② 变异：直接喂宿主目录（口径混用）⇒ 会红');
  ok(/newConverted\.plainIndexes\.firstIndex\(of: matchedWhole\)/.test(switchSheet),
     '② ⭐⭐⭐ 匹配结果再换回【新正章下标】交还宿主');
  const mBack = switchSheet.replace('newConverted.plainIndexes.firstIndex(of: matchedWhole)', 'matchedWhole');
  ok(!/newConverted\.plainIndexes\.firstIndex\(of: matchedWhole\)/.test(mBack),
     '② 变异：整表下标直接当正章下标 ⇒ 会红');

  ok(/guard !newChapters\.filter\(\{ !\$0\.isVolume \}\)\.isEmpty else \{/.test(switchSheet),
     '② 新源空目录 ⇒ 报错不落库（不许把书换成空壳）');
  ok(/newBook\.origin = source\.bookSourceUrl\s*newBook\.sourceName = source\.name/.test(switchSheet),
     '② 换源后 origin/sourceName 覆写成新源（不然追更/再换源还找旧源）');

  ok(/SourceSwitchSheet\(book: book, chapters: chapters, autoPick: autoPickSwitch\)/.test(detail)
     && /\.accessibilityLabel\("一键换源"\)/.test(detail),
     '② 详情页真的挂了换源面板 + 入口按钮（含自动换源 autoPick）');
  const applyRe = /item\.book = newBook\s*item\.lastChapterIndex = plainIndex\s*item\.readChapters = \[:\]\s*(?:item\.readPages = nil[^\n]*\n\s*)?item\.knownChapterCount = plainCount\s*item\.seenChapterCount = plainCount/;
  ok(applyRe.test(detail), '② ⭐⭐⭐ 落库：原地换书 + 迁章号 + 清章内偏移 + 追更基线重置');
  ok(!applyRe.test(detail.replace('item.lastChapterIndex = plainIndex', 'item.lastChapterIndex = 0')),
     '② 变异：进度清零 ⇒ 会红（换源丢进度 = 这功能白做）');
}

console.log('\n── ③ 书源订阅 ──');
{
  const archRe = /BookSourceParser\.parse\(data, archive: false\)/;
  ok(archRe.test(subs), '③ ⭐⭐⭐ archive:false 先比后存（「未变」三态判定才成立）');
  ok(!archRe.test(subs.replace('BookSourceParser.parse(data, archive: false)', 'BookSourceParser.parse(data, archive: true)')),
     '③ 变异：archive:true ⇒ 会红（每次刷新都当新导入，用户改动被覆盖）');
  ok(/await store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(subs)
     && /return st\.summary/.test(subs),
     '③ ⭐⭐⭐ 复用共享导入链（新增/更新/未变三态 + 结果原话展示）');
  ok(/scheme == "http" \|\| scheme == "https"/.test(subs)
     && /这条链接已经订阅过了/.test(subs),
     '③ 添加校验：http(s) 直链 + 同 URL 去重');
  ok(/hasPrefix\("<"\)/.test(subs) && /raw\.githubusercontent\.com/.test(subs),
     '③ 拉到网页要说人话（GitHub /blob/ ⇒ 提示 raw 域名，与 URLImportView 同套）');
  ok(/Date\(\)\.timeIntervalSince\(t\) > 24 \* 60 \* 60/.test(subs)
     && /SourceSubscriptionStore\.shared\.refreshDue\(into: sources\)/.test(app),
     '③ ⭐⭐⭐ 启动自动刷「超过 24h 没刷」的订阅（App .task 真接上）');
  const mNoAuto = app.replace('await SourceSubscriptionStore.shared.refreshDue(into: sources)', '');
  ok(!/refreshDue/.test(mNoAuto), '③ 变异：启动不自动刷 ⇒ 会红（订阅变一次性导入）');
  ok(/source_subscriptions\.json/.test(subs), '③ 订阅表落盘（重启不丢）');
  ok(/Label\("书源订阅", systemImage: "antenna\.radiowaves\.left\.and\.right"\)/.test(sourcesView)
     && /\.sheet\(isPresented: \$showSubscriptions\) \{\s*SourceSubscriptionsView\(\)/.test(sourcesView),
     '③ 书源页菜单入口 + 管理面板真的挂上');
  ok(/subs\.refreshAll\(into: store\)/.test(subsView)
     && /await subs\.refresh\(id, into: store\)/.test(subsView)
     && /subs\.remove\(sub\.id\)/.test(subsView),
     '③ 管理页：全部刷新 / 订完立即刷 / 删除，三条都接上');
}

console.log('\n── ④ App 锁（联通 Face ID）──');
{
  ok(/<key>NSFaceIDUsageDescription<\/key>\s*<string>[^<]+<\/string>/.test(plist),
     '④ ⭐⭐⭐ plist NSFaceIDUsageDescription（没有它 Face ID 请求静默失败）');
  const mNoDesc = plist.replace(/<key>NSFaceIDUsageDescription<\/key>\s*<string>[^<]+<\/string>/, '');
  ok(!/NSFaceIDUsageDescription/.test(mNoDesc), '④ 变异：删掉描述 ⇒ 会红');

  const coldRe = /enabled = on\s*locked = on/;
  ok(coldRe.test(lock), '④ ⭐⭐⭐ 冷启动即锁（init 里 locked=开关值 ⇒ 首帧就是锁屏）');
  ok(!coldRe.test(lock.replace('locked = on', 'locked = false')),
     '④ 变异：冷启动不锁 ⇒ 会红（重启绕过锁）');

  // ⭐⭐⭐ 2026-12-17 修「打开个控制中心就要扫脸」：遮罩与锁分开 ⇒
  //   .inactive 只盖 covered（快照不露内容，回来免验证）；.background 才 locked=true ⭐⭐⭐
  const inactiveRe = /case \.inactive:\s*(\/\/[^\n]*\n\s*)*if enabled \{ covered = true \}/;
  ok(inactiveRe.test(lock), '④ ⭐⭐⭐ .inactive 只盖隐私遮罩 covered（控制中心回来不用扫脸）');
  ok(!inactiveRe.test(lock.replace('if enabled { covered = true }', 'if enabled { covered = true; locked = true }')),
     '④ 变异：.inactive 也上锁 ⇒ 会红（拉控制中心回来就弹扫脸）');
  const bgRe = /case \.background:\s*(\/\/[^\n]*\n\s*)*if enabled \{ covered = true; locked = true \}/;
  ok(bgRe.test(lock), '④ ⭐⭐⭐ .background 才真上锁（退后台回来要验证）');
  ok(!bgRe.test(lock.replace('if enabled { covered = true; locked = true }', 'if enabled { covered = true }')),
     '④ 变异：退后台不上锁 ⇒ 会红（别人切回来直接看内容）');
  const activeRe = /case \.active:\s*(\/\/[^\n]*\n\s*)*covered = false\s*if locked \{ unlock\(\) \}/;
  ok(activeRe.test(lock), '④ ⭐⭐⭐ .active 撤遮罩；只有真锁着才弹验证（纯遮罩回来免验证）');
  ok(!activeRe.test(lock.replace('covered = false\n            if locked { unlock() }', 'covered = false\n            unlock()')),
     '④ 变异：.active 无条件 unlock ⇒ 会红（遮罩场景也弹扫脸）');
  ok(/if !want \{ locked = false; covered = false \}/.test(lock),
     '④ 关锁连遮罩一起清（验证弹窗期间关锁不会把遮罩卡死）');

  const policyRe = /ctx\.evaluatePolicy\(\.deviceOwnerAuthentication, localizedReason: reason\)/;
  ok(policyRe.test(lock), '④ ⭐⭐⭐ 验证走 .deviceOwnerAuthentication（系统自动 Face ID→Touch ID→密码降级）');
  ok(!policyRe.test(lock.replace('evaluatePolicy(.deviceOwnerAuthentication,', 'evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,')),
     '④ 变异：只用生物识别 ⇒ 会红（Face ID 失败没有密码兜底，用户被锁死）');

  const gateRe = /let ok = await authenticate\(reason: want \? "开启轻阅应用锁" : "关闭轻阅应用锁"\)\s*guard ok else \{ return \}\s*enabled = want\s*UserDefaults\.standard\.set\(want, forKey: Self\.enabledKey\)/;
  ok(gateRe.test(lock), '④ ⭐⭐⭐ 开/关开关都要先过验证，验证过了才写 UserDefaults');
  ok(!gateRe.test(lock.replace('guard ok else { return }\n        enabled = want', 'enabled = want')),
     '④ 变异：不验证直接写 ⇒ 会红（拿到已解锁手机的人能直接关锁）');
  ok(/guard enabled, locked, !authenticating else \{ return \}/.test(lock),
     '④ unlock 防重入（.active 连发不会叠两层系统验证弹窗）');

  ok(/appLock\.scenePhaseChanged\(phase\)/.test(app),
     '④ App 的 scenePhase 真的转发给锁（不转发 = 退后台不锁）');
  const lockOverlay = /if appLock\.locked \|\| appLock\.covered \{\s*AppLockScreen\(lock: appLock\)/;
  ok(lockOverlay.test(app), '④ ⭐⭐⭐ 锁屏/遮罩 overlay 挂在 App 根视图（locked || covered）');
  ok(app.indexOf('if splash.visible') < app.search(lockOverlay),
     '④ 锁屏在开屏 overlay 之后（盖在一切之上，锁着时连开屏都看不见）');
  const mNoOverlay = app.replace(/if appLock\.locked \|\| appLock\.covered \{\s*AppLockScreen\(lock: appLock\)/, 'if false { AppLockScreen(lock: appLock)');
  ok(!lockOverlay.test(mNoOverlay), '④ 变异：overlay 永不显示 ⇒ 会红（锁形同虚设）');

  ok(/Binding\(get: \{ appLock\.enabled \},\s*set: \{ want in Task \{ await appLock\.setEnabled\(want\) \} \}\)/.test(settings)
     && /SettingsToggleRow\(icon: "faceid"/.test(settings),
     '④ 设置页开关：get 读真值 ⇒ 验证失败开关自动弹回');
  ok(/LinearGradient\(colors: \[Terminal\.pageTop, Terminal\.pageBottom\]/.test(lock),
     '④ 锁屏用主题渐变（不硬编码颜色，跟皮肤走）');
}

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail > 0 ? 1 : 0);