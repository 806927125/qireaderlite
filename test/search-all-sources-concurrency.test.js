#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：全源搜索并发上限（2026-12-16 真机「搜索全部书源死机闪退」）**⭐⭐⭐⭐⭐
 *
 * 跑法：node test/search-all-sources-concurrency.test.js
 *
 * **根因**：SearchView.run 以前是**每个启用源一个 Task 全量并发**
 *   ⇒ 引擎 invoke 是**全同步**的（URLSession + 信号量阻塞线程，跑在 DispatchQueue.global 上）
 *   ⇒ 几百个源 = 几百条被阻塞的线程 + 几百份 JSC 会话同时开工
 *   ⇒ GCD 线程爆炸 + 内存/CPU 打满 ⇒ 主线程饿死 ⇒ 看门狗/热保护杀 App ⭐⭐⭐
 *
 * **修法**：滑动窗口（最多 3 个在跑，完成一个补一个；与一键换源 searchAll 同一套）
 *   + 结果边搜边上屏（publish）+ 进度 x/y（searchDone/searchTotal）⭐⭐⭐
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

const search = read('QiReaderLite/Features/Search/SearchView.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');

console.log('\n── ① 根因事实：引擎 invoke 是同步阻塞线程的（所以并发必须封顶）──');
{
  ok(/DispatchQueue\.global\(qos: \.userInitiated\)\.async/.test(svc)
     && /LegadoEngineBackend\.shared\.invoke\(op, payload, source: source\)/.test(svc),
     '① ⭐⭐⭐ 引擎调用确实阻塞 GCD 线程（全同步 invoke + global queue）⇒ 无上限并发 = 线程爆炸');
}

console.log('\n── ② 滑动窗口：最多 3 个在跑，完成一个补一个 ──');
{
  ok(/for _ in 0\.\.<3 \{ if !addNext\(\) \{ break \} \}/.test(search),
     '② ⭐⭐⭐⭐⭐ 初始窗口只放 3 个（不许全量并发）');
  ok(/while let r = await group\.next\(\) \{\s*_ = addNext\(\)/.test(search),
     '② ⭐⭐⭐⭐⭐ 每完成一个立刻补一个（窗口滑动，不空转）');
  ok(!/for s in targets \{\s*group\.addTask/.test(search),
     '② ⭐⭐⭐⭐⭐ 不许再出现「每个源一个 Task」的全量并发（死机闪退真凶）');
  const mUnbounded = search
    .split('for _ in 0..<3 { if !addNext() { break } }')
    .join('for s in targets { group.addTask { } }; while pending.next() != nil { _ = addNext() }');
  ok(!/for _ in 0\.\.<3 \{ if !addNext\(\) \{ break \} \}/.test(mUnbounded),
     '② 变异：去掉窗口上限 ⇒ 会被上面那条抓住（几百条线程又把 App 拖死）');
  const mNoRefill = search.split('while let r = await group.next() {\n                _ = addNext()')
    .join('while let r = await group.next() {');
  ok(!/while let r = await group\.next\(\) \{\s*_ = addNext\(\)/.test(mNoRefill),
     '② 变异：完成不补位 ⇒ 会被上面那条抓住（搜完 3 个源就停，剩下的源永远不搜）');
  ok(/var pending = targets\.makeIterator\(\)/.test(search)
     && /guard let s = pending\.next\(\) else \{ return false \}/.test(search),
     '② ⭐⭐ 待搜队列用迭代器推进（addNext 取一个少一个，不重不漏）');
}

console.log('\n── ③ 边搜边上屏 + 进度 x/y（慢源排队时用户看得到动静）──');
{
  ok(/func publish\(\) \{\s*results = BookDedup\.merge\(collected\)\.sorted/.test(search),
     '③ ⭐⭐⭐ publish：合并去重 + 按书源顺序排序（与原口径一致）');
  ok(/searchDone \+= 1\s*publish\(\)/.test(search),
     '③ ⭐⭐⭐⭐⭐ 每个源完成就更新进度并上屏（不等全部源搜完）');
  const mNoStream = search.split('searchDone += 1\n                publish()').join('searchDone += 1');
  ok(!/searchDone \+= 1\s*publish\(\)/.test(mNoStream),
     '③ 变异：去掉边上屏 ⇒ 会被上面那条抓住（几百个源期间界面一直空白像死了）');
  ok(/searched = true\s*var pending/.test(search),
     '③ ⭐⭐⭐ searched 在开搜前置位（否则边搜边上屏的结果会被历史面板盖住）');
  ok(/@State private var searchDone = 0/.test(search)
     && /@State private var searchTotal = 0/.test(search)
     && /searchTotal = targets\.count/.test(search),
     '③ ⭐⭐ 进度状态：searchDone/searchTotal，开搜时记总数');
  ok(search.includes('searchTotal > 1 ? "搜索中…（\\(searchDone)/\\(searchTotal) 个书源）" : "搜索中…"'),
     '③ ⭐⭐ 全源时进度文案带 x/y');
  ok(/Text\(searchProgressText\)/.test(search),
     '③ ⭐⭐ 进度条与空态转圈都用同一份进度文案');
}

console.log('\n── ④ 原有口径不许破坏 ──');
{
  ok(/BookDedup\.merge\(collected\)/.test(search) && /order\[\$0\.origin\] \?\? 999/.test(search),
     '④ ⭐⭐⭐ 去重仍走 BookDedup.merge、排序仍按书源列表顺序');
  ok(/for \(i, t\) in targets\.enumerated\(\) where order\[t\.bookSourceUrl\] == nil/.test(search),
     '④ ⭐⭐ 排序表仍是「重复 key 不崩」的写法（不用 uniqueKeysWithValues）');
  ok(/statusText = firstError \?\? "所有书源都没搜到结果"/.test(search),
     '④ ⭐⭐ 空结果文案原样（第一个错误优先展示）');
  ok(/history\.removeAll \{ \$0 == kw \}/.test(search) && /history = Array\(history\.prefix\(12\)\)/.test(search),
     '④ ⭐⭐ 搜索历史逻辑没被动');
  // 一键换源的窗口（同款方案）也不许被回退成全量并发
  const sw = read('QiReaderLite/Features/BookDetail/SourceSwitchSheet.swift');
  ok(/for _ in 0\.\.<3 \{ if !addNext\(\) \{ break \} \}/.test(sw),
     '④ ⭐⭐ 一键换源 searchAll 的 3 并发窗口还在（同一套防线）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);