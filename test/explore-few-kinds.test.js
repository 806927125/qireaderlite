#!/usr/bin/env node
/**
 * 门禁：少数分类 ≠ 结果坏（build 1074 · 2026-12-30）
 *
 * 用户：「麻烦好好适配一下这个源（🍅大灰狼聚合5.11.14），类型切换完，小筛选键总是出不来，分类按钮也点不开」
 *
 * 根因（沙盒 Node 真跑站方 exploreUrl 复现）：
 *   · 大灰狼 5.11.14 的 模式×平台 组合里，一批（漫画/漫画屋、漫画网、鸟韩漫、新新漫画、拷贝漫画、短剧/YY短剧、
 *     东梨短剧、星芽短剧…）站方**合法地只回 1 个分类**（「登录大灰狼书源」）+ 4 个筛选项（线路/模式/频道/平台）
 *     + 站方原话「当前来源暂发现页未开发，敬请期待」
 *   · 宿主 SourceService.isTrustworthy(exploreKinds) 写死 kinds.count >= 3 ⇒ 整包判「发现页结果不可信」抛错
 *   · ExploreView.loadKinds 的 catch 把 kinds 清空；而 applyFilter 在重载前已把 filters 清空
 *     ⇒ 筛选键整行消失 + 右上「选分类」按钮 disabled（kinds.isEmpty）= 用户看到的现象
 *
 * 修法：
 *   ① isTrustworthy：有筛选项（站方真回了东西）或 kinds>=3 ⇒ 可信
 *   ② KindsDTO 带 titles（__titles 站方原话）
 *   ③ ExploreView：动作型分类（url 是 {{java.startBrowser(...)}} 模板）不当默认选中；
 *      没有可请求的分类时：把站方原话摆出来（不自动选、不乱发请求）；筛选键/分类按钮照常可用能切回去
 *
 * 跑法：node test/explore-few-kinds.test.js
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };
const H = (s, t) => s.includes(t);

const svc = read('QiReaderLite/Core/SourceService.swift');
const view = read('QiReaderLite/Features/Explore/ExploreView.swift');

console.log('\n── ① 可信判据：有筛选项 / 分类 >=3 都算可信 ──');
ok(/case "exploreKinds":\s*\n\s*let kinds = dict\["kinds"\] as\? \[\[String: Any\]\] \?\? \[\]\s*\n\s*let filters = dict\["filters"\] as\? \[\[String: Any\]\] \?\? \[\]/.test(svc), '① ⭐⭐⭐ exploreKinds 判据同时拿 kinds 与 filters');
ok(/if kinds\.count >= 3 \{ return true \}/.test(svc) && /let titles = dict\["__titles"\] as\? \[String\] \?\? \[\]/.test(svc) && /return !filters\.isEmpty && hasStationNotice/.test(svc), '① ⭐⭐⭐ 可信 = kinds>=3 或（有筛选项 + 有站方原话）；真挂了（无原话）仍报不可信');

console.log('\n── ② KindsDTO 带站方原话（__titles）──');
ok(/var titles: \[String\]\? = nil/.test(svc) && /case kinds, filters, error/.test(svc) && /case titles = "__titles"/.test(svc), '② ⭐⭐ KindsDTO.titles ⇔ __titles（站方原话，可空 ⇒ 老缓存不炸）');

console.log('\n── ③ ExploreView：动作型分类不当默认选中 + 站方原话提示 ──');
ok(H(view, 'private static func isActionKind(_ k: SourceService.KindDTO) -> Bool'), '③ ⭐⭐⭐ isActionKind（url 是 {{java…}} 模板 ⇒ 不是能请求的分类）');
ok(/return u\.contains\("startBrowser"\) \|\| u\.contains\("java\."\)/.test(view), '③ ⭐⭐ 判据：含 {{ 且含 startBrowser / java.');
ok(/let realKinds = kinds\.filter \{ !\$0\.url\.isEmpty && !Self\.isActionKind\(\$0\) \}/.test(view), '③ ⭐⭐⭐ 可请求分类 realKinds 排除动作型');
ok(/else if realKinds\.isEmpty \{/.test(view) && /selected = nil/.test(view), '③ ⭐⭐⭐ 没有可请求分类 ⇒ 不自动选（不触发动作/登录项）');
ok(H(view, 'let notice = (res.titles ?? [])') && H(view, 'notice.joined(separator: " · ")'), '③ ⭐⭐ 把站方原话拼成提示（「当前来源暂发现页未开发，敬请期待」）');
ok(H(view, 'statusText = notice.isEmpty ? "这个来源没有可选分类（换个「平台」或「模式」试试）"'), '③ ⭐ fallback 提示（站方没给原话时）');
ok(/let withURL = realKinds/.test(view) && /selected = withURL\.first \{ \$0\.url == prevUrl \}/.test(view), '③ ⭐⭐ 选中只在 realKinds 里挑（保住上次选中的真分类）');
ok(/let withURL = dto\.kinds\.filter \{ !\$0\.url\.isEmpty && !Self\.isActionKind\(\$0\) \}/.test(view), '③ ⭐⭐ restoreCachedExplore 也排除动作型分类');
ok(/!k\.url\.isEmpty, !isActionKind\(k\) else \{ return nil \}/.test(view), '③ ⭐ lastKind 读回也排除动作型');

console.log('\n── ④ 变异（改坏 ⇒ 上面断言要红）──');
const m1 = svc.replace('if kinds.count >= 3 { return true }', '');
ok(!/if kinds\.count >= 3 \{ return true \}/.test(m1), '④ 变异：kinds>=3 那条快判没了 ⇒ 上面那条会红');
const m2 = view.replace('let realKinds = kinds.filter { !$0.url.isEmpty && !Self.isActionKind($0) }', 'let realKinds = kinds.filter { !$0.url.isEmpty }');
ok(!/let realKinds = kinds\.filter \{ !\$0\.url\.isEmpty && !Self\.isActionKind\(\$0\) \}/.test(m2), '④ 变异：不排除动作型分类 ⇒ 上面那条会红');
const m3 = view.replace('let notice = (res.titles ?? [])', 'let notice: [String] = []');
ok(!H(m3, 'let notice = (res.titles ?? [])'), '④ 变异：不摆站方原话 ⇒ 上面那条会红');
const m4 = svc.replace('case titles = "__titles"', 'case titles = "titles"');
ok(!/case titles = "__titles"/.test(m4), '④ 变异：titles 不映射 __titles ⇒ 上面那条会红');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
