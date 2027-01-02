#!/usr/bin/env node
/**
 * 门禁：build 1087 —— 合并源（App 端虚拟聚合源）
 *   书源页批量选择 ≥2 个书源 → 「合并」成一个入口；发现页筛选栏出现「平台」下拉（= 子源）；
 *   选了哪个平台 ⇒ SourceService 所有 op 路由到那个子源（搜索 / 详情 / 目录 / 正文 / 发现）。
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const core = read('QiReaderLite/Core/AggregateSource.swift');
const bs = read('QiReaderLite/Core/BookSource.swift');
const store = read('QiReaderLite/Core/Store.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const search = read('QiReaderLite/Features/Search/SearchView.swift');
const health = read('QiReaderLite/Core/SourceHealth.swift');
const whatsnew = read('QiReaderLite/Core/WhatsNew.swift');

console.log('\n── ① 合并源核心（AggregateSource + BookSource.mergeChildren）──');
{
  ok(/enum AggregateSource/.test(core) && /qireaderlite-merge:\/\//.test(core) && /static let platformTitle = "平台"/.test(core), '① AggregateSource：URL 前缀 + 平台标题');
  ok(/static func isAggregate\(_ url: String\) -> Bool/.test(core) && /static func makeURL\(\) -> String/.test(core), '① isAggregate / makeURL');
  ok(/static func children\(urls: \[String\], nameOf:/.test(core) && /static func resolveURL\(children:/.test(core) && /static func selectedChild\(children:/.test(core), '① children / resolveURL / selectedChild（沙盒探针真跑）');
  ok(/static func defaultName\(_ names: \[String\]\) -> String/.test(core), '① defaultName 默认名字');
  ok(/var mergeChildren: \[String\]\? = nil/.test(bs) && /mergeChildren = \(try\? c\.decodeIfPresent\(\[String\]\.self, forKey: \.mergeChildren\)\) \?\? nil/.test(bs) && /case mergeChildren/.test(bs), '① BookSource.mergeChildren（可空 + 解码 + CodingKeys）');
  ok(/var mergeChildren: \[String\]\? = nil/.test(bs) && /旧 sources\.json/.test(bs), '① 旧数据没有这个键 ⇒ 解码不炸（注释也在）');
}

console.log('\n── ② SourceStore：建合并源 + 注册 current + 删除摘引用 ──');
{
  ok(/static weak var current: SourceStore\?/.test(store) && /SourceStore\.current = self/.test(store), '② SourceStore.current（合并源路由按 URL 找子源）');
  ok(/func addAggregate\(name: String, childURLs: \[String\]\) -> BookSource\?/.test(store), '② addAggregate(name:childURLs:)');
  ok(/!AggregateSource\.isAggregate\(url\)/.test(store) && /kids\.count >= 2/.test(store), '② 禁止套娃（合并源不能当子源）+ 至少 2 个');
  ok(/agg\.bookSourceUrl = AggregateSource\.makeURL\(\)/.test(store) && /agg\.mergeChildren = kids/.test(store) && /agg\.bookSourceName = clean\.isEmpty \? fallback : clean/.test(store), '② 生成合并源（URL/名字/子源列表）');
  ok(/for i in sources\.indices where sources\[i\]\.mergeChildren != nil \{[\s\S]{0,160}sources\[i\]\.mergeChildren\?\.filter \{ !ids\.contains\(\$0\) \}/.test(store), '② 删除子源时从合并源里摘掉引用');
  // 变异
  const m1 = store.replace('guard !AggregateSource.isAggregate(url), !seen.contains(url) else { return false }\n', '');
  ok(!/!AggregateSource\.isAggregate\(url\)/.test(m1), '② 变异：允许合并源当子源 ⇒ 上面 ② 会红');
}

console.log('\n── ③ SourceService：路由 + 平台筛选 ──');
{
  ok(/if AggregateSource\.isAggregate\(source\.bookSourceUrl\) \{\s*\n\s*let child = try aggregateChild\(of: source\)\s*\n\s*return try await callRaw\(op, payload, as: type, source: child\)\s*\n\s*\}/.test(svc), '③ callRaw 顶部：合并源 ⇒ 递归转给选中的子源');
  ok(/private func aggregateChild\(of source: BookSource\) throws -> BookSource/.test(svc), '③ aggregateChild：解析「平台」选中子源');
  ok(/SourceVariables\.filterChoice\(for: source\.bookSourceUrl, title: AggregateSource\.platformTitle\)/.test(svc), '③ 选中平台 = filterChoice(合并源URL, "平台")');
  ok(svc.includes('的子源不见了') && svc.includes('去书源页重新合并') && /throw ServiceError\.engineFailed\("合并源「/.test(svc), '③ 子源被删 ⇒ 人话报错（说去哪儿处理）');
  ok(/private func aggregatePlatformFilter\(for source: BookSource\) -> FilterDTO/.test(svc) && /f\.title = AggregateSource\.platformTitle/.test(svc) && /f\.chars = children\.map \{ \$0\.name \}/.test(svc) && /f\.default = sel\?\.name \?\? children\.first\?\.name \?\? ""/.test(svc), '③ aggregatePlatformFilter：平台下拉（选项=子源显示名，当前=已选）');
  ok(/if AggregateSource\.isAggregate\(source\.bookSourceUrl\) \{\s*\n\s*dto\.filters = \[aggregatePlatformFilter\(for: source\)\]\s*\n\s*\}/.test(svc), '③ exploreKinds：合并源筛选栏只摆「平台」');
  ok(/var dto: KindsDTO = try await call\("exploreKinds"/.test(svc), '③ exploreKinds 的 dto 可变（要在路由结果上加筛选）');
  ok(/init\(\) \{\}/.test(svc.slice(svc.indexOf('struct FilterDTO'), svc.indexOf('struct FilterDTO') + 1400)), '③ FilterDTO 有宿主自造 init()');
  // 变异
  const m2 = svc.replace('return try await callRaw(op, payload, as: type, source: child)', 'return try await callRaw(op, payload, as: type, source: source)');
  ok(!/return try await callRaw\(op, payload, as: type, source: child\)/.test(m2), '③ 变异：不路由（自己当普通源跑）⇒ 上面 ③ 会红');
  const m3 = svc.replace('dto.filters = [aggregatePlatformFilter(for: source)]', '// removed');
  ok(!/dto\.filters = \[aggregatePlatformFilter\(for: source\)\]/.test(m3), '③ 变异：平台筛选不合成 ⇒ 上面 ③ 会红');
}

console.log('\n── ④ 书源页 UI：批量合并 + 合并源标记 ──');
{
  ok(/Button \{\s*\n\s*mergeSelected\(\)\s*\n\s*\} label: \{\s*\n\s*Text\("合并"\)/.test(sources), '④ 批量选择底栏有「合并」按钮');
  ok(/\.disabled\(selectedURLs\.count < 2\)/.test(sources), '④ 少于 2 个不能点');
  ok(/\.alert\("合并为合并源", isPresented: \$showMergePrompt\)/.test(sources) && /TextField\("合并源名字", text: \$mergeDraftName\)/.test(sources), '④ 起名弹框（TextField）');
  ok(/private func mergeSelected\(\)/.test(sources) && /private func confirmMerge\(\)/.test(sources), '④ mergeSelected / confirmMerge');
  ok(/store\.addAggregate\(name: mergeDraftName, childURLs: urls\)/.test(sources), '④ 确认 ⇒ store.addAggregate');
  ok(/private func confirmMerge\(\)[\s\S]{0,600}selecting = false[\s\S]{0,120}selectedURLs = \[\]/.test(sources), '④ 合并后退出选择模式');
  ok(/PillTag\(text: "合并", color: Theme\.tagPurple\)/.test(sources), '④ 合并源行打「合并」标记');
  ok(/个子源 · 发现页选「平台」切换/.test(sources), '④ 合并源行显示「N 个子源」');
  ok(/if !AggregateSource\.isAggregate\(s\.bookSourceUrl\) \{[\s\S]{0,900}测书源…/.test(sources), '④ 合并源长按菜单隐藏 检测登录/测书源/编辑（没真规则）');
  ok(/Label\("测书源…", systemImage: "testtube\.2"\)/.test(sources) && /Label\("编辑书源…", systemImage: "pencil"\)/.test(sources), '④ 普通书源的三项菜单还在');
  // 变异
  const m4 = sources.replace('Text("合并")', 'Text("合并X")');
  ok(!/Text\("合并"\)/.test(m4), '④ 变异：合并按钮没了 ⇒ 上面 ④ 会红');
}

console.log('\n── ⑤ 其它接线：全源搜索 / 体检 / 更新日志 ──');
{
  ok(/sources\.enabled\.filter \{ !AggregateSource\.isAggregate\(\$0\.bookSourceUrl\) \}/.test(search), '⑤ 全源搜索跳过合并源（不把子源搜两遍）');
  ok(/let targets = store\.enabled\.filter \{ !AggregateSource\.isAggregate\(\$0\.bookSourceUrl\) \}/.test(health), '⑤ 书源体检跳过合并源（子源自己会被测）');
  ok(/WhatsNewEntry\(build: 1087,/.test(whatsnew) && /合并源/.test(whatsnew), '⑤ 更新日志有 1087（合并源）这条');
  // 注册
  const reg = read('test/run-all-gates.sh');
  ok(/aggregate-source:test\/aggregate-source\.test\.js/.test(reg), '⑤ 全量门禁注册 aggregate-source');
  const rst = read('test/run-swift-tests.sh');
  ok(/aggregate-source-test\.swift/.test(rst), '⑤ swift 原生层注册 aggregate-source-test');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiReaderLite\/Core\/AggregateSource\.swift/.test(lcg), '⑤ linux 编译门禁清单含 AggregateSource.swift');
}

console.log('\n── ⑥ 发现页能看到合并源（build 1088：用户「发现里面没有合并的源啊」）──');
{
  const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
  const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');
  ok(/static func hasExplore\(url: String, exploreUrl: String\?\) -> Bool/.test(core) && /if isAggregate\(url\) \{ return true \}/.test(core), '⑥ AggregateSource.hasExplore：合并源算「有发现页」');
  ok(/private var base: \[BookSource\] \{[\s\S]{0,260}AggregateSource\.hasExplore\(url: s\.bookSourceUrl, exploreUrl: s\.exploreUrl\)/.test(discover), '⑥ 发现页源列表不再按 exploreUrl 把合并源过滤掉');
  ok(!/guard let u = s\.exploreUrl else \{ return false \}/.test(discover), '⑥ 旧的「exploreUrl 必须有」判据已删');
  ok(/if let s = current, !AggregateSource\.hasExplore\(url: s\.bookSourceUrl, exploreUrl: s\.exploreUrl\) \{/.test(explore) && /这个书源没有发现页/.test(explore), '⑥ 点进合并源不再显示「这个书源没有发现页」');
  ok(/private func subtitleOf\(_ s: BookSource\) -> String[\s\S]{0,220}个子源 · 选「平台」切换/.test(discover), '⑥ 合并源卡片副标题显示「N 个子源 · 选「平台」切换」');
  ok(/Text\(subtitleOf\(s\)\)/.test(discover) && !/Text\(hostOf\(s\)\)/.test(discover), '⑥ 列表/网格卡片都走 subtitleOf（不显示 merge:// 的 uuid）');
  // 变异
  const mD = discover.replace('AggregateSource.hasExplore(url: s.bookSourceUrl, exploreUrl: s.exploreUrl)',
    's.exploreUrl != nil && !(s.exploreUrl ?? "").isEmpty');
  ok(!/AggregateSource\.hasExplore\(url: s\.bookSourceUrl, exploreUrl: s\.exploreUrl\)/.test(mD), '⑥ 变异：发现页列表改回只看 exploreUrl ⇒ 合并源又被过滤 ⇒ 上面 ⑥ 会红');
  const mE = explore.replace('!AggregateSource.hasExplore(url: s.bookSourceUrl, exploreUrl: s.exploreUrl)', 's.exploreUrl.isNil');
  ok(!/hasExplore\(url: s\.bookSourceUrl, exploreUrl: s\.exploreUrl\)/.test(mE), '⑥ 变异：发现页判空改回 exploreUrl.isNil ⇒ 合并源点进去仍报「没有发现页」⇒ 会红');
  // 更新日志 1088 + 注册
  ok(/WhatsNewEntry\(build: 1088,/.test(whatsnew) && /发现/.test(whatsnew), '⑥ 更新日志有 1088（发现页能看到合并源）这条');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
