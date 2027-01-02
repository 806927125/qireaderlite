#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批6 三件套**（2026-12-17 用户拍板：「12 点击区域自定义、26 书源健康看板、43 页眉页脚自定义」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/batch6-tapzones-health-chrome.test.js
 *
 * ① 点击区域自定义：TapZoneAction 枚举 + 三个设置键；翻页/滚动 handleTap 都按设置分发；
 *    菜单在场收菜单（原行为）；「两侧都翻页」老开关优先（不破坏既有习惯）
 * ② 书源健康看板：健康档案落盘、连败≥3 判失效、检测 3 并发窗口（与全源搜索同一条防线）、
 *    自动禁用默认关、搜索跳过失效源 + 被动记录、书源页入口/定期检测接线
 * ③ 页眉页脚自定义：ReaderChromeSlot 枚举 + 四个槽位键；脚本 header/footer 仍优先；
 *    默认槽位与原版一致（页眉左=书名·章名，页脚=页码+进度）；电量未知不显示
 * ④ 宿主设置页与引擎同 UserDefaults 键（零桥接）；每卡入场动画不砍
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const settings = read('LegadoEngine/Sources/ChaiyueReader/ReaderSettings.swift');
const pager = read('LegadoEngine/Sources/ChaiyueReader/PagerController.swift');
const vertical = read('LegadoEngine/Sources/ChaiyueReader/VerticalController.swift');
const model = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
const screens = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
const health = read('QiReaderLite/Core/SourceHealth.swift');
const healthView = read('QiReaderLite/Features/Sources/SourceHealthView.swift');
const sourcesView = read('QiReaderLite/Features/Sources/SourcesView.swift');
const search = read('QiReaderLite/Features/Search/SearchView.swift');

console.log('\n── ① 点击区域自定义：枚举 + 设置键 + 双控制器分发 ──');
{
  ok(/public enum TapZoneAction: String, CaseIterable, Identifiable \{\s*case previous, next, menu, none/.test(settings),
     '① ⭐⭐⭐ 动作枚举 public（宿主设置页 import ChaiyueReader 直接用）：上一页/下一页/菜单/无动作');
  ok(settings.includes('case .previous: "上一页"') && settings.includes('case .next: "下一页"')
     && settings.includes('case .menu: "菜单"') && settings.includes('case .none: "无动作"'),
     '① ⭐⭐ 四个动作的中文标题齐全');
  for (const [key, def] of [['tapLeft', 'previous'], ['tapCenter', 'menu'], ['tapRight', 'next']]) {
    ok(settings.includes(`defaults.set(${key}.rawValue, forKey: "reader.${key}")`)
       && new RegExp(`${key} = TapZoneAction\\(rawValue: defaults\\.string\\(forKey: "reader\\.${key}"\\) \\?\\? ""\\) \\?\\? \\.${def}`).test(settings),
       `① ⭐⭐⭐ reader.${key} 落盘 + reload 回落默认 .${def}（默认与原版行为一致）`);
  }
  ok(/"reader\.tapLeft", "reader\.tapCenter", "reader\.tapRight"/.test(settings),
     '① ⭐⭐ 三个键进 backupKeys（备份还原不丢）');
  // 翻页模式：左/中/右按设置分发；菜单在场收菜单；老开关优先
  ok(/if model\.menuVisible \{\s*onCenterTap\?\(\)\s*return\s*\}/.test(pager),
     '① ⭐⭐⭐ 翻页：菜单在场任何点按都收菜单（原行为不变）');
  ok(/action = model\.settings\.tapToTurnBothSides \? \.next : model\.settings\.tapLeft/.test(pager)
     && /action = model\.settings\.tapToTurnBothSides \? \.next : model\.settings\.tapRight/.test(pager)
     && /action = model\.settings\.tapCenter/.test(pager),
     '① ⭐⭐⭐⭐⭐ 翻页：左/中/右按设置分发；「两侧都翻页」开着 ⇒ 左右强制下一页（老开关优先）');
  ok(/case \.menu: onCenterTap\?\(\)\s*case \.previous: turn\(forward: false\)\s*case \.next: turn\(forward: true\)\s*case \.none: break/.test(pager),
     '① ⭐⭐⭐ 翻页：四个动作全接（previous/next 走 turn，none 真无动作）');
  const mPagerHard = pager
    .split('action = model.settings.tapToTurnBothSides ? .next : model.settings.tapLeft')
    .join('action = .previous');
  ok(!/action = model\.settings\.tapToTurnBothSides \? \.next : model\.settings\.tapLeft/.test(mPagerHard),
     '① 变异：左区写死上一页（无视设置）⇒ 会被上面那条抓住');
  const mPagerMenu = pager
    .split('if model.menuVisible {\n            onCenterTap?()\n            return\n        }')
    .join('if false { }');
  ok(!/if model\.menuVisible \{\s*onCenterTap\?\(\)\s*return\s*\}/.test(mPagerMenu),
     '① 变异：菜单在场不再收菜单 ⇒ 会被上面那条抓住（菜单点不掉）');
  // 滚动模式：上/中/下同一套设置
  ok(/action = model\.settings\.tapLeft/.test(vertical)
     && /action = model\.settings\.tapCenter/.test(vertical)
     && /action = model\.settings\.tapRight/.test(vertical),
     '① ⭐⭐⭐ 滚动：上/中/下三区用同一套设置（上一页=上滚一屏、下一页=下滚一屏）');
  ok(/if y < height \/ 3 \{/.test(vertical) && /else if y < height \* 2 \/ 3 \{/.test(vertical),
     '① ⭐⭐ 滚动按高度三等分（与翻页的宽度三等分同口径）');
  ok(/case \.previous, \.next:\s*userMoved = true/.test(vertical),
     '① ⭐⭐ 滚动翻页仍置 userMoved（自动翻页暂停逻辑不坏）');
  const mVertHard = vertical.split('action = model.settings.tapLeft').join('action = .previous');
  ok(!/action = model\.settings\.tapLeft/.test(mVertHard),
     '① 变异：滚动上区写死 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 书源健康看板：档案 + 失效判定 + 3 并发 + 接线 ──');
{
  ok(/struct SourceHealthRecord: Codable/.test(health)
     && /var ok: Bool/.test(health) && /var failStreak: Int/.test(health) && /var checkedAt: Date/.test(health),
     '② ⭐⭐⭐ 健康档案：成败/延迟/时间/连败次数，Codable 落盘');
  ok(health.includes('static let deadStreak = 3')
     && /isDead\(_ url: String\) -> Bool \{ \(records\[url\]\?\.failStreak \?\? 0\) >= Self\.deadStreak \}/.test(health),
     '② ⭐⭐⭐ 连败≥3 = 失效（阈值只写一处）');
  ok(/r\.failStreak = ok \? 0 : r\.failStreak \+ 1/.test(health),
     '② ⭐⭐⭐ 成功清零连败、失败累加（一次性失败不判死刑）');
  ok(health.includes('defaults.set(data, forKey: Self.recordsKey)')
     && health.includes('private static let recordsKey = "sourceHealth.records"'),
     '② ⭐⭐ 档案落盘 UserDefaults（重启不丢）');
  ok(/skipDead = defaults\.object\(forKey: "sourceHealth\.skipDead"\) as\? Bool \?\? true/.test(health),
     '② ⭐⭐⭐ 「搜索跳过失效源」默认开');
  ok(/autoDisable = defaults\.object\(forKey: "sourceHealth\.autoDisable"\) as\? Bool \?\? false/.test(health),
     '② ⭐⭐⭐⭐⭐ 「连续失败自动禁用」默认关（禁用是用户的决定，不偷偷做）');
  ok(/if !ok, autoDisable, r\.failStreak >= Self\.deadStreak, let store \{\s*store\.setEnabled\(false, for: url\)/.test(health),
     '② ⭐⭐⭐ 自动禁用只在：开关开 + 失败 + 连败达标 三条同时成立才停用');
  const mAuto = health.split('autoDisable = defaults.object(forKey: "sourceHealth.autoDisable") as? Bool ?? false')
    .join('autoDisable = defaults.object(forKey: "sourceHealth.autoDisable") as? Bool ?? true');
  ok(!/autoDisable = defaults\.object\(forKey: "sourceHealth\.autoDisable"\) as\? Bool \?\? false/.test(mAuto),
     '② 变异：自动禁用默认开 ⇒ 会被上面那条抓住（偷偷停用用户的源）');
  // 检测并发：与全源搜索同一条防线
  ok(/static let probeConcurrency = 2/.test(health)
     && /for _ in 0\.\.<Self\.probeConcurrency \{ if !addNext\(\) \{ break \} \}/.test(health)
     && /while let \(url, ok, ms\) = await group\.next\(\) \{/.test(health),
     '② ⭐⭐⭐⭐⭐ 全量检测滑动窗口（build 1091 收窄到 2 并发 —— 引擎同步阻塞线程，不许全量并发；给滑动留余量）');
  const mHealthUnbounded = health
    .split('for _ in 0..<Self.probeConcurrency { if !addNext() { break } }')
    .join('for s in targets { group.addTask { await Self.probe(s, service: service) } }');
  ok(!/for _ in 0\.\.<Self\.probeConcurrency \{ if !addNext\(\) \{ break \} \}/.test(mHealthUnbounded),
     '② 变异：检测去掉窗口上限 ⇒ 会被上面那条抓住（几百条线程又把 App 拖死）');
  ok(/if Task\.isCancelled \{ break \}/.test(health) && /func stop\(\)/.test(health),
     '② ⭐⭐ 检测可停（stop 取消 Task，循环里认 isCancelled）');
  ok(/guard !targets\.isEmpty, force \|\| stale else \{ return \}/.test(health)
     && /Date\(\)\.timeIntervalSince\(latest\) > 24 \* 3600/.test(health),
     '② ⭐⭐ 定期口径：距上次检测超过 24 小时才自动跑；「立即检测」force 不受限');
  ok(/exploreKinds\(source: s, cacheResult: false\)/.test(health) && /keyword: "都市"/.test(health)
     && /withTimeout\(seconds: 20/.test(health),
     '② ⭐⭐ 探测口径与测速一致：发现分类优先（体检不写分类缓存）、回落搜索「都市」；20 秒 UI 超时');
  const mCacheOff = health.replace('service.exploreKinds(source: s, cacheResult: false)', 'service.exploreKinds(source: s)');
  ok(!/exploreKinds\(source: s, cacheResult: false\)/.test(mCacheOff),
     '② 变异：体检又写分类磁盘缓存 ⇒ 上面那条会红');
  // 看板 UI
  ok(/dead \? Color\.red : \(r == nil \? Color\.yellow : Color\.green\)/.test(healthView),
     '② ⭐⭐⭐ 红=失效 / 黄=没测过 / 绿=正常');
  ok(/if health\.isDead\(s\.bookSourceUrl\) \{ return \(0,/.test(healthView),
     '② ⭐⭐ 失效源排最前（要处理的先看到）');
  ok(/private func rank\(_ s: BookSource\) -> \(Int, Int\)/.test(healthView)
     && !/sources\.sorted \{ a, b in\s*func rank/.test(healthView),
     '② ⭐⭐⭐ 排序键是 View 方法（嵌套 func 不继承 MainActor 隔离 ⇒ 编译报错，build899 教训）');
  const mNestedRank = healthView
    .split('sources.sorted { rank($0) < rank($1) }')
    .join('sources.sorted { a, b in\n            func rank(_ s: BookSource) -> (Int, Int) { (0, 0) }\n            return rank(a) < rank(b)\n        }');
  ok(!/sources\.sorted \{ a, b in\s*func rank/.test(mNestedRank) === false,
     '② 变异：排序键退回嵌套 func ⇒ 会被上面那条抓住（macOS 编译直接红）');
  ok(healthView.includes('立即检测') && healthView.includes('停止')
     && healthView.includes('搜索跳过失效源') && healthView.includes('连续失败自动禁用'),
     '② ⭐⭐ 看板四件控件齐全：立即检测/停止 + 两个开关');
  ok(/store\.setEnabled\(false, for: s\.bookSourceUrl\)/.test(healthView),
     '② ⭐⭐ 失效行带手动「停用」按钮（自动禁用关着也能一键处理）');
  ok(/\.cardAppear\(i\)/.test(healthView),
     '② ⭐⭐⭐ 每行入场动画（动画不许砍）');
  // 书源页接线
  ok(/@State private var showHealth = false/.test(sourcesView)
     && sourcesView.includes('Label("健康看板", systemImage: "heart.text.square")'),
     '② ⭐⭐⭐ 书源页菜单有「健康看板」入口');
  ok(/\.sheet\(isPresented: \$showHealth\) \{\s*SourceHealthView\(\)\.environmentObject\(store\)/.test(sourcesView),
     '② ⭐⭐⭐ sheet 弹看板并注入 store（与测速面板同款接线）');
  // ⭐ build 1044（P3-9 定时巡检）起：onAppear 里先调到点巡检（runIfDue），再跑原来的 24 小时自动检测
  ok(/\.onAppear \{\s*SourcePatrolCenter\.shared\.runIfDue\(store\)\s*SourceHealthStore\.shared\.checkAll\(store\)\s*\}/.test(sourcesView),
     '② ⭐⭐ 进书源页自动检测（checkAll 内部判 stale，不反复跑）');
  const mEntry = sourcesView.split('SourceHealthStore.shared.checkAll(store)').join('');
  ok(!/SourceHealthStore\.shared\.checkAll\(store\)/.test(mEntry),
     '② 变异：拆掉定期检测接线 ⇒ 会被上面那条抓住（档案永远不更新）');
  // 搜索联动
  ok(/let targets = \(sourceId == nil && health\.skipDead\)\s*\? all\.filter \{ !health\.isDead\(\$0\.bookSourceUrl\) \}\s*: all/.test(search),
     '② ⭐⭐⭐⭐⭐ 全源搜索跳过失效源；单源点名照搜（跳过是省时间，不是剥夺选择）');
  ok(/health\.record\(url, ok: true, store: sources\)/.test(search)
     && /health\.record\(url, ok: false, store: sources\)/.test(search),
     '② ⭐⭐⭐ 被动记录：搜索每完成一个源记一笔成败（档案越用越准）');
  // ⭐ build 1045（P1 聚合搜索同名合并）起：结果多带一个 ms（每个源耗时）
  ok(/withTaskGroup\(of: \(String, Result<\[Book\], Error>, Int\)\.self\)/.test(search)
     && /let \(url, result, ms\) = r/.test(search),
     '② ⭐⭐ 结果带源 URL 回来（不然不知道给谁记账）');
  const mSkipAll = search.split('(sourceId == nil && health.skipDead)').join('health.skipDead');
  ok(!/let targets = \(sourceId == nil && health\.skipDead\)/.test(mSkipAll),
     '② 变异：单源也被跳过 ⇒ 会被上面那条抓住（用户点名的源搜不了）');
  ok(search.includes('启用的书源都被标记为失效了'),
     '② ⭐⭐ 全被跳过时给出路（去健康看板重测 / 关掉跳过），不误报「没有启用的书源」');
}

console.log('\n── ③ 页眉页脚自定义：槽位枚举 + 脚本优先 + 默认不变更 ──');
{
  ok(/public enum ReaderChromeSlot: String, CaseIterable, Identifiable \{\s*case none, title, bookName, chapterTitle, pageProgress, bookPercent, time, battery/.test(settings),
     '③ ⭐⭐⭐ 槽位枚举 public：不显示/书名·章名/书名/章名/页码/进度/时间/电量');
  for (const [key, def] of [['headerLeft', 'title'], ['headerRight', 'none'],
                            ['footerLeft', 'pageProgress'], ['footerRight', 'bookPercent']]) {
    ok(settings.includes(`defaults.set(${key}.rawValue, forKey: "reader.${key}")`)
       && new RegExp(`${key} = ReaderChromeSlot\\(rawValue: defaults\\.string\\(forKey: "reader\\.${key}"\\) \\?\\? ""\\) \\?\\? \\.${def}`).test(settings),
       `③ ⭐⭐⭐ reader.${key} 落盘 + 默认 .${def}（默认与原版显示一致，老用户无感）`);
  }
  ok(/"reader\.headerLeft", "reader\.headerRight", "reader\.footerLeft", "reader\.footerRight"/.test(settings),
     '③ ⭐⭐ 四个键进 backupKeys');
  ok(/if let script = themeScript, script\.hasHeader, let value = script\.header\(/.test(model)
     && /if let script = themeScript, script\.hasFooter, let value = script\.footer\(/.test(model),
     '③ ⭐⭐⭐⭐⭐ 主题脚本 header/footer 仍优先（皮肤口径不动）');
  ok(/chromeSlotText\(settings\.headerLeft, ctx: ctx, pointer: p, page: page\)/.test(model)
     && /chromeSlotText\(settings\.headerRight, ctx: ctx, pointer: p, page: page\)/.test(model)
     && /chromeSlotText\(settings\.footerLeft, ctx: ctx, pointer: pointer, page: page\)/.test(model)
     && /chromeSlotText\(settings\.footerRight, ctx: ctx, pointer: pointer, page: page\)/.test(model),
     '③ ⭐⭐⭐ 无脚本时四个槽位全按设置组合');
  const mSlotHard = model.split('chromeSlotText(settings.headerLeft').join('chromeSlotText(.title');
  ok(!/chromeSlotText\(settings\.headerLeft/.test(mSlotHard),
     '③ 变异：页眉左写死书名·章名 ⇒ 会被上面那条抓住（设置改了没反应）');
  ok(/case \.title: return header\(for: p, page: page\)/.test(model),
     '③ ⭐⭐⭐ .title 走原版 header(for:)（本章第一页书名、其余章名，口径不变）');
  ok(/case \.battery: return ctx\.battery < 0 \? "" : "\\\(ctx\.battery\)%"/.test(model),
     '③ ⭐⭐ 电量未知（-1，模拟器/未开监控）不显示假数字');
  ok(/case \.pageProgress: return "\\\(ctx\.page\) \/ \\\(ctx\.pages\)"/.test(model)
     && /case \.bookPercent: return String\(format: "%.1f%%", ctx\.percent\)/.test(model),
     '③ ⭐⭐ 页码/全书进度用 scriptContext 同一份数据（与脚本口径一致）');
  ok(/func footer\(for layout: ChapterLayout, page: Int\) -> \(String, String\)/.test(model),
     '③ ⭐⭐ 老 footer(for:) 皮肤口径还在（别处引用不坏）');
}

console.log('\n── ④ 宿主设置页：同键零桥接 + 动画 ──');
{
  for (const key of ['reader.tapLeft', 'reader.tapCenter', 'reader.tapRight',
                     'reader.headerLeft', 'reader.headerRight', 'reader.footerLeft', 'reader.footerRight']) {
    ok(screens.includes(`@AppStorage("${key}")`),
       `④ ⭐⭐⭐ 设置页 @AppStorage("${key}")（与引擎同 UserDefaults 键 ⇒ 零桥接）`);
  }
  ok(screens.includes('sectionTitle("点击区域")') && screens.includes('sectionTitle("页眉页脚")'),
     '④ ⭐⭐ 两张设置卡：点击区域 / 页眉页脚');
  ok(/tapZoneRow\(icon: "arrow\.left\.to\.line", title: "左侧（滚动模式=上区）", selection: \$tapLeft\)/.test(screens)
     && /tapZoneRow\(icon: "arrow\.right\.to\.line", title: "右侧（滚动模式=下区）", selection: \$tapRight\)/.test(screens),
     '④ ⭐⭐ 三区行齐全且标注滚动模式口径（上/下区）');
  ok(/chromeSlotRow\(icon: "text\.alignleft", title: "页眉左", selection: \$headerLeft\)/.test(screens)
     && /chromeSlotRow\(icon: "text\.alignright", title: "页脚右", selection: \$footerRight\)/.test(screens),
     '④ ⭐⭐ 四个槽位行齐全');
  ok(/private func tapZoneRow\(/.test(screens) && /private func chromeSlotRow\(/.test(screens)
     && /private var tapZoneHint/.test(screens) && /private var chromeSlotHint/.test(screens),
     '④ ⭐⭐ 行构建器与提示文案在（提示讲清老开关优先/脚本优先）');
  ok(screens.includes('主题自带页眉页脚脚本时优先脚本'),
     '④ ⭐⭐ 提示明说脚本优先（用户不困惑「改了怎么没变」）');
  ok(/TapZoneAction\.allCases/.test(screens) && /ReaderChromeSlot\.allCases/.test(screens),
     '④ ⭐⭐⭐ 选项直接用引擎枚举 allCases（宿主 import ChaiyueReader，单一事实源）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);