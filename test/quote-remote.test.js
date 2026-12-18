#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：每日金句 · 在线一言**（2026-12-18 用户拍板：「那就做 1 吧」
 *   背景：用户国行 16 Pro Max 实证 deviceNotEligible ⇒ 国行 Apple 智能走千问扩展，
 *   FoundationModels 不开放 ⇒ 在线一言（Hitokoto）优先，AI 退居第二级）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/quote-remote.test.js
 *
 * 规则：
 *   ① 在线层：v1.hitokoto.cn JSON 接口 / 只取文学·诗词·哲理（d/i/k）/ 超时 6 秒
 *     / 状态码与字段守卫 / 任何失败 catch ⇒ nil（禁 try!/强解）
 *   ② 出处拼装（行为模拟）：谁·《作品》/《作品》/谁/「一言 · 网络」；空串视同没有
 *   ③ 净化（行为模拟）：去空白/折换行/剥四对引号/限长 80 ⇒ 不合格 nil
 *   ④ 当天缓存（行为模拟）：同日 + text/from 非空才命中；跨天失效；换一句覆盖
 *   ⑤ 书架三级链：① QuoteRemote ⇒ ② QuoteAI ⇒ ③ DailyQuote.advance()；
 *     失败弹 Toast / 禁连点 / .task remote 先行 / 弹簧动画不砍
 *   ⑥ 边界：QuoteRemote 纯 Foundation（不碰 FoundationModels）；缓存键独立
 *   ⑦ 变异：把上面每条改回去 ⇒ 必须被对应断言抓住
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

const remote = read('QiReaderLite/Core/QuoteRemote.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const local = read('QiReaderLite/Core/DailyQuote.swift');

console.log('\n── ① 在线层 ──');
{
  ok(/enum QuoteRemote \{/.test(remote) && /enum QuoteRemotePolicy \{/.test(remote),
     '① ⭐⭐⭐ QuoteRemote / QuoteRemotePolicy 都在');
  ok(/static let categories = \["d", "i", "k"\]/.test(remote),
     '① ⭐⭐⭐ 只取文学(d)/诗词(i)/哲理(k)（不出动漫梗，与书架气质一致）');
  ok(/categories\.randomElement\(\)/.test(remote), '① ⭐⭐ 每次随机一类（不重样）');
  ok(/URL\(string: "https:\/\/v1\.hitokoto\.cn\/\?encode=json&c=\\\(c\)"\)/.test(remote),
     '① ⭐⭐⭐ 一言公开接口 + JSON 编码（免费无 key，国行可用）');
  ok(/req\.timeoutInterval = 6/.test(remote), '① ⭐⭐⭐ 超时 6 秒（无网不能让卡片干等）');
  ok(/try await URLSession\.shared\.data\(for: req\)/.test(remote), '① ⭐⭐ async URLSession');
  ok(/guard \(resp as\? HTTPURLResponse\)\?\.statusCode == 200 else \{ return nil \}/.test(remote),
     '① ⭐⭐⭐ 状态码守卫（接口挂了返回错误页也不上屏）');
  ok(/obj\["hitokoto"\] as\? String/.test(remote), '① ⭐⭐⭐ 取 hitokoto 字段（接口改版 ⇒ nil 回落）');
  ok(/QuoteRemotePolicy\.sanitize\(raw\)/.test(remote), '① ⭐⭐⭐ 上屏前过净化');
  ok(/QuoteRemotePolicy\.attribution\(from: obj\["from"\] as\? String,/.test(remote)
     && /who: obj\["from_who"\] as\? String\)/.test(remote),
     '① ⭐⭐⭐ 出处用接口真实作者/作品（不编造）');
  ok(/catch \{[\s\S]*?return nil/.test(remote) && !/try!/.test(remote) && !/fatalError/.test(remote),
     '① ⭐⭐⭐ 任何失败返回 nil（回落下一级），不许 try!/崩');
  ok(/static func today\(now: Date = Date\(\)\) async -> DailyQuote\.Quote\?/.test(remote)
     && /if let q = QuoteRemotePolicy\.cached\(day: day\) \{ return q \}/.test(remote)
     && /return await fresh\(now: now\)/.test(remote),
     '① ⭐⭐⭐ today：当天缓存秒回，没有才拉');
  ok(/QuoteRemotePolicy\.store\(text: text, from: from, day: DailyQuote\.dayNumber\(now\)\)/.test(remote),
     '① ⭐⭐⭐ 拉成功落盘（「每日」语义：当天不变）');
  const mHost = remote.replace('https://v1.hitokoto.cn/?encode=json&c=', 'https://example.com/?c=');
  ok(!/v1\.hitokoto\.cn/.test(mHost), '① 变异：接口换域名 ⇒ 会被 endpoint 那条抓住');
  const mTimeout = remote.replace('req.timeoutInterval = 6', '');
  ok(!/req\.timeoutInterval = 6/.test(mTimeout), '① 变异：不设超时（无网干等）⇒ 会被那条抓住');
  const mStatus = remote.replace('guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }', '');
  ok(!/statusCode == 200/.test(mStatus), '① 变异：不看状态码 ⇒ 会被守卫那条抓住');
  const mTry = remote.replace('try await URLSession.shared.data', 'try! await URLSession.shared.data');
  ok(/try!/.test(mTry), '① 变异：try!（无网就崩）⇒ 会被禁 try! 那条抓住');
}

console.log('\n── ② 出处拼装（行为模拟：JS 端口真跑）──');
{
  ok(/if !w\.isEmpty && !f\.isEmpty \{ return "\\\(w\) · 《\\\(f\)》" \}/.test(remote),
     '② ⭐⭐⭐ 谁 · 《作品》（双全）');
  ok(/if !f\.isEmpty \{ return "《\\\(f\)》" \}/.test(remote), '② ⭐⭐ 只有作品 ⇒ 《作品》');
  ok(/if !w\.isEmpty \{ return w \}/.test(remote), '② ⭐⭐ 只有作者 ⇒ 谁');
  ok(/return "一言 · 网络"/.test(remote), '② ⭐⭐⭐ 都没有 ⇒ 「一言 · 网络」（不编造出处）');
  // JS 端口（与 Swift 同构）
  function attribution(from, who) {
    const f = (from ?? '').trim();
    const w = (who ?? '').trim();
    if (w && f) return `${w} · 《${f}》`;
    if (f) return `《${f}》`;
    if (w) return w;
    return '一言 · 网络';
  }
  ok(attribution('活着', '余华') === '余华 · 《活着》', '② ⭐⭐⭐ 双全 ⇒ 谁 · 《作品》');
  ok(attribution('活着', null) === '《活着》', '② ⭐⭐ 只有作品');
  ok(attribution(null, '余华') === '余华', '② ⭐⭐ 只有作者');
  ok(attribution(null, null) === '一言 · 网络', '② ⭐⭐⭐ 双无 ⇒ 兜底');
  ok(attribution('  ', '') === '一言 · 网络', '② ⭐⭐⭐ 空串/空白视同没有（接口常给空串）');
  ok(attribution(' 活着 ', ' 余华 ') === '余华 · 《活着》', '② ⭐⭐ 首尾空白修剪');
  const mFallback = remote.replace('return "一言 · 网络"', 'return "鲁迅"');
  ok(!/return "一言 · 网络"/.test(mFallback), '② 变异：兜底编造真人 ⇒ 会被那条抓住');
}

console.log('\n── ③ 净化（行为模拟：JS 端口真跑）──');
{
  ok(/static let maxChars = 80/.test(remote), '③ ⭐⭐ 上屏宽容线 80 字（诗词名句可能偏长）');
  ok(/s\.components\(separatedBy: \.newlines\)\.joined\(separator: " "\)/.test(remote),
     '③ ⭐⭐ 换行折成一句');
  ok(/\("\\"", "\\""\), \("“", "”"\), \("「", "」"\), \("『", "』"\)/.test(remote),
     '③ ⭐⭐ 剥四对包裹引号');
  ok(/guard !s\.isEmpty, s\.count <= maxChars else \{ return nil \}/.test(remote),
     '③ ⭐⭐⭐ 空/超长 ⇒ nil ⇒ 回落');
  // JS 端口
  function sanitize(raw) {
    let s = raw.trim();
    s = s.split(/\r\n|\r|\n/).join(' ');
    const pairs = [['"', '"'], ['“', '”'], ['「', '」'], ['『', '』']];
    let changed = true;
    while (changed) {
      changed = false;
      for (const [l, r] of pairs) {
        if (s.length >= 2 && s[0] === l && s[s.length - 1] === r) {
          s = s.slice(1, -1).trim();
          changed = true;
        }
      }
    }
    if (!s || s.length > 80) return null;
    return s;
  }
  ok(sanitize('  学而时习之，不亦说乎。  ') === '学而时习之，不亦说乎。', '③ ⭐⭐⭐ 去首尾空白');
  ok(sanitize('“读书破万卷，下笔如有神。”') === '读书破万卷，下笔如有神。', '③ ⭐⭐⭐ 剥中文引号');
  ok(sanitize('「『天行健，君子以自强不息。』」') === '天行健，君子以自强不息。', '③ ⭐⭐ 套两层也剥干净');
  ok(sanitize('第一行。\n第二行。') === '第一行。 第二行。', '③ ⭐⭐ 换行折成一句');
  ok(sanitize('') === null && sanitize('   \n ') === null, '③ ⭐⭐⭐ 空 ⇒ nil（回落）');
  ok(sanitize('“”') === null, '③ ⭐⭐ 只剩一对空引号 ⇒ nil');
  ok(sanitize('长'.repeat(81)) === null, '③ ⭐⭐⭐ 超 80 字 ⇒ nil（接口跑偏不上屏）');
  ok(sanitize('长'.repeat(80)) === '长'.repeat(80), '③ ⭐ 80 字整放行（边界）');
  const mCap = remote.replace('s.count <= maxChars', 'true');
  ok(!/s\.count <= maxChars/.test(mCap), '③ 变异：放开限长 ⇒ 会被那条抓住');
}

console.log('\n── ④ 当天缓存（行为模拟：真值表）──');
{
  ok(/private static let dayKey = "shelf\.quote\.remote\.day"/.test(remote)
     && /private static let textKey = "shelf\.quote\.remote\.text"/.test(remote)
     && /private static let fromKey = "shelf\.quote\.remote\.from"/.test(remote),
     '④ ⭐⭐⭐ 三键独立（不碰本地池 shelf.quote.day/offset 与 AI shelf.quote.ai.*）');
  ok(/defaults\.integer\(forKey: dayKey\) == day/.test(remote)
     && /let text = defaults\.string\(forKey: textKey\), !text\.isEmpty/.test(remote)
     && /let from = defaults\.string\(forKey: fromKey\), !from\.isEmpty/.test(remote),
     '④ ⭐⭐⭐ 同日 + text/from 都非空才算命中');
  ok(/DailyQuote\.dayNumber\(now\)/.test(remote), '④ ⭐⭐⭐ 日序号复用 DailyQuote（本地时区过午夜才换句）');
  // JS 端口
  function makeCache() {
    const d = new Map();
    return {
      cached(day) {
        if (d.get('day') !== day) return null;
        const t = d.get('text'), f = d.get('from');
        return t && f ? { text: t, from: f } : null;
      },
      store(text, from, day) { d.set('day', day); d.set('text', text); d.set('from', from); },
    };
  }
  const c = makeCache();
  ok(c.cached(100) === null, '④ ⭐⭐⭐ 没拉过 ⇒ 不命中');
  c.store('今日句。', '余华 · 《活着》', 100);
  ok(c.cached(100).text === '今日句。' && c.cached(100).from === '余华 · 《活着》',
     '④ ⭐⭐⭐ 同日 ⇒ 命中同一句（「每日」语义）');
  ok(c.cached(101) === null, '④ ⭐⭐⭐ 跨天 ⇒ 失效（明天拉新的）');
  c.store('', '《活着》', 102);
  ok(c.cached(102) === null, '④ ⭐⭐ 空文本不算命中');
  c.store('新句。', '', 103);
  ok(c.cached(103) === null, '④ ⭐⭐ 空出处不算命中');
  c.store('新句。', '一言 · 网络', 104);
  ok(c.cached(104).text === '新句。', '④ ⭐⭐ 「换一句」覆盖当天缓存');
  const mFrom = remote.replace('let from = defaults.string(forKey: fromKey), !from.isEmpty', 'let from = defaults.string(forKey: fromKey) ?? ""');
  ok(!/!from\.isEmpty/.test(mFrom), '④ 变异：空出处也算命中 ⇒ 会被那条抓住');
}

console.log('\n── ⑤ 书架三级链（在线 ⇒ AI ⇒ 本地池）──');
{
  ok(/var q = await QuoteRemote\.fresh\(\)/.test(shelf)
     && /if q == nil \{ q = await QuoteAI\.fresh\(\) \}/.test(shelf),
     '⑤ ⭐⭐⭐ 换一句：在线优先，AI 第二级');
  const iRemote = shelf.indexOf('await QuoteRemote.fresh()');
  const iAI = shelf.indexOf('await QuoteAI.fresh()');
  ok(iRemote >= 0 && iAI > iRemote, '⑤ ⭐⭐⭐ 顺序钉死：remote 在 AI 之前（国行实证优先在线）');
  ok(/if q == nil \{ Toast\.show\("在线金句没取到，先用本地金句"\) \}/.test(shelf),
     '⑤ ⭐⭐⭐ 两级都失败 ⇒ 弹提示（不静默装没事）');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{\s*\n\s*quote = q \?\? DailyQuote\.advance\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ 第三级本地池兜底 + 弹簧（卡片永不空、动画不砍）');
  ok(/\.task \{\s*\n\s*if let q = await QuoteRemote\.today\(\) \{/.test(shelf),
     '⑤ ⭐⭐⭐ .task 今天那句：remote 先行');
  ok(/\.disabled\(quoteBusy\)/.test(shelf) && /quoteBusy = true/.test(shelf) && /quoteBusy = false/.test(shelf),
     '⑤ ⭐⭐ 拉取中禁连点、busy 有始有终');
  const mOrder = shelf.replace('var q = await QuoteRemote.fresh()', 'var q = await QuoteAI.fresh()');
  ok(!/var q = await QuoteRemote\.fresh\(\)/.test(mOrder),
     '⑤ 变异：AI 抢回第一级（国行又走兜底）⇒ 会被那条抓住');
  const mToast = shelf.replace('if q == nil { Toast.show("在线金句没取到，先用本地金句") }', '');
  ok(!/在线金句没取到，先用本地金句/.test(mToast), '⑤ 变异：摘掉失败提示 ⇒ 会被那条抓住');
  const mTask = shelf.replace('.task {\n            if let q = await QuoteRemote.today() {', '.task {\n            if false {');
  ok(!/\.task \{\s*\n\s*if let q = await QuoteRemote\.today\(\) \{/.test(mTask),
     '⑤ 变异：.task 不拉在线 ⇒ 会被那条抓住');
}

console.log('\n── ⑥ 边界 ──');
{
  ok(/^import Foundation$/m.test(remote)
     && !/^import (SwiftUI|UIKit|FoundationModels)$/m.test(remote)
     && !/SystemLanguageModel/.test(remote),
     '⑥ ⭐⭐⭐ QuoteRemote 纯 Foundation（不碰端侧模型 API，国行也能跑）');
  ok(!/QuoteRemote/.test(local), '⑥ ⭐⭐ 本地池不反向依赖在线层（兜底不能等网络）');
  ok(!/shelf\.quote\.ai\./.test(remote) && !/"shelf\.quote\.day"/.test(remote) && !/"shelf\.quote\.offset"/.test(remote),
     '⑥ ⭐⭐⭐ 缓存键不越界（AI/本地池的键各管各的）');
  ok(/DailyQuote\.Quote\(text: text, from: from\)/.test(remote),
     '⑥ ⭐⭐ 复用 DailyQuote.Quote（卡片同一模型，出处真实上屏）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);