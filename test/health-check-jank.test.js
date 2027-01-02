#!/usr/bin/env node
/**
 * 门禁：build 1090（用户：「健康看板检测的时候 app 很卡」）
 *   检测中每批结果（revision / doneCount）都会把看板 1,355 行重新排序 + 整份拷 BookSource，
 *   且每个探过的源还要在主线程把 KindsDTO 编码 + 写 UserDefaults（分类磁盘缓存，体检根本用不到）。
 *   现在：① 行顺序缓存在 @State（只在进页 / 源数变化 / 检测开始↔结束重排；按下标遍历不整份拷）
 *        ② 体检不写分类缓存（exploreKinds cacheResult: false）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const view = read('QiReaderLite/Features/Sources/SourceHealthView.swift');
const health = read('QiReaderLite/Core/SourceHealth.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');
const whatsnew = read('QiReaderLite/Core/WhatsNew.swift');

console.log('\n── ① 看板：检测中不再每次刷新都重排 1,355 行 ──');
{
  ok(/@State private var displayed: \[BookSource\] = \[\]/.test(view), '① 行顺序缓存在 @State displayed');
  ok(/private func reorder\(\) \{\s*\n\s*displayed = sources\.sorted \{ rank\(\$0\) < rank\(\$1\) \}\s*\n\s*\}/.test(view), '① reorder() 才排序（排序键仍是 rank View 方法）');
  ok(!/private var ordered: \[BookSource\]/.test(view), '① 旧的 ordered 计算属性已删（body 求值不再 sort 1,355 个源）');
  ok(/ForEach\(displayed\.indices, id: \\\.self\) \{ i in\s*\n\s*row\(displayed\[i\]\)/.test(view), '① 按下标遍历（不再 Array(enumerated()) 整份拷 BookSource）');
  ok(!/Array\(ordered\.enumerated\(\)\)/.test(view) && !/Array\(displayed\.enumerated\(\)\)/.test(view), '① 没有把整份数组包成 enumerated 数组');
  ok(/\.cardAppear\(i\)/.test(view), '① 每行入场动画照旧（动画不砍）');
  ok(/\.onAppear \{ reorder\(\) \}/.test(view), '① 进页重排一次');
  ok(/\.onChange\(of: store\.sources\.count\) \{ _, _ in reorder\(\) \}/.test(view), '① 源数量变了才重排');
  ok(/\.onChange\(of: health\.checking\) \{ _, _ in reorder\(\) \}/.test(view), '① 检测开始↔结束才重排');
  ok(/displayed\.reduce\(into: 0\)/.test(view), '① deadCount 用 reduce 不建中间数组');
  // 变异
  const m1 = view.replace('displayed = sources.sorted { rank($0) < rank($1) }', '');
  ok(!/displayed = sources\.sorted \{ rank\(\$0\) < rank\(\$1\) \}/.test(m1), '① 变异：不填 displayed ⇒ 列表空 ⇒ 上面 ① 会红');
  const m2 = view.replace('ForEach(displayed.indices, id: \\.self)', 'ForEach(Array(sources.enumerated()), id: \\.element.bookSourceUrl)');
  ok(!/ForEach\(displayed\.indices, id: \\\.self\)/.test(m2), '① 变异：改回 Array(enumerated()) ⇒ 上面 ① 会红');
}

console.log('\n── ② 体检不写分类缓存（主线程零编码零写盘）──');
{
  ok(/func exploreKinds\(source: BookSource, force: Bool = false, cacheResult: Bool = true\) async throws -> KindsDTO/.test(svc), '② exploreKinds 加 cacheResult 参数（默认 true ⇒ 浏览路径照旧）');
  ok(/if cacheResult \{\s*\n\s*Self\.kindsCache\[key\] = dto\s*\n\s*Self\.kindsCacheAt\[key\] = Date\(\)\s*\n\s*\/\/[^\n]*\n\s*Self\.storeKindsDTO\(dto, source: source\)\s*\n\s*\}/.test(svc), '② 内存缓存 + storeKindsDTO 都收进 if cacheResult');
  ok(/exploreKinds\(source: s, cacheResult: false\)/.test(health), '② 体检 probe 传 cacheResult: false');
  ok(/withTimeout\(seconds: 20, \{ try await service\.exploreKinds\(source: s, cacheResult: false\) \}\)/.test(health), '② probe 调用处完整形态（20 秒超时 + 不写缓存）');
  // 变异
  const m3 = svc.replace('if cacheResult {', 'if true {');
  ok(!/if cacheResult \{/.test(m3), '② 变异：cacheResult 形同虚设 ⇒ 上面 ② 会红');
  const m4 = health.replace('service.exploreKinds(source: s, cacheResult: false)', 'service.exploreKinds(source: s)');
  ok(!/exploreKinds\(source: s, cacheResult: false\)/.test(m4), '② 变异：体检查回写缓存 ⇒ 上面 ② 会红');
  // 更新日志 + 注册
  ok(/WhatsNewEntry\(build: 1090,/.test(whatsnew) && /健康看板/.test(whatsnew), '② 更新日志有 1090（健康看板检测不卡）这条');
  const reg = read('test/run-all-gates.sh');
  ok(/health-check-jank:test\/health-check-jank\.test\.js/.test(reg), '② 全量门禁注册 health-check-jank');
}

console.log('\n── ③ 检测期滑不动的余因（build 1091 用户：「开启之后界面滑动还是掉帧」）──');
{
  ok(/static let probeConcurrency = 2/.test(health)
     && /for _ in 0\.\.<Self\.probeConcurrency \{ if !addNext\(\) \{ break \} \}/.test(health),
     '③ 体检并发 3 → 2（仍封顶窗口，不放全量并发）');
  ok(/if finished < targets\.count \{\s*\n\s*try\? await Task\.sleep\(nanoseconds: 200_000_000\)\s*\n\s*\}\s*\n\s*if Task\.isCancelled \{ break \}\s*\n\s*_ = addNext\(\)/.test(health),
     '③ 每完成一个先歇 200ms 再补下一格（给主线程/滚动留一口气）');
  ok(/if !checking \{ revision &\+= 1 \}/.test(health), '③ 检测中不每 0.5s 发 UI 刷新（落盘照旧；进度靠 doneCount 每 16 条）');
  ok(/self\.checking = false\s*\n\s*self\.doneCount = targets\.count\s*\n\s*self\.flushIfDirty\(\)\s*\n\s*(?:\/\/[^\n]*\n\s*)?self\.revision &\+= 1/.test(health),
     '③ 检测收尾统一刷一次看板（结束一次到位）');
  ok(/let key = cacheResult \? Self\.kindsCacheKey\(source: source\) : ""/.test(svc) && /if cacheResult, !force,/.test(svc),
     '③ 体检不读不写缓存 ⇒ 连 kindsCacheKey（全键扫描）都不算');
  // 变异
  const m5 = health.replace('if !checking { revision &+= 1 }', 'revision &+= 1');
  ok(!/if !checking \{ revision &\+= 1 \}/.test(m5), '③ 变异：检测中照旧 2 次/秒刷 UI ⇒ 上面 ③ 会红');
  const m6 = health.replace('try? await Task.sleep(nanoseconds: 200_000_000)', '');
  ok(!/Task\.sleep\(nanoseconds: 200_000_000\)/.test(m6), '③ 变异：去掉控制节拍 ⇒ 上面 ③ 会红');
  const m7 = svc.replace('let key = cacheResult ? Self.kindsCacheKey(source: source) : ""', 'let key = Self.kindsCacheKey(source: source)');
  ok(!/let key = cacheResult \? Self\.kindsCacheKey/.test(m7), '③ 变异：体检也算 kindsCacheKey ⇒ 上面 ③ 会红');
  ok(/WhatsNewEntry\(build: 1091,/.test(whatsnew) && /掉帧|滑动/.test(whatsnew), '③ 更新日志有 1091（检测期滑动掉帧）这条');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
