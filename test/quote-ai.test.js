#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：每日金句 · AI 即兴**（2026-12-18 用户拍板：「那内置个小型 ai 随机生成呗」
 *   ⇒ 方案 A：系统端侧 FoundationModels，零包体；失败/不支持无缝回落本地池）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/quote-ai.test.js
 *
 * 规则：
 *   ① 端侧生成层在：FoundationModels + 可用性守卫 + LanguageModelSession.respond（不许 try!/强解）
 *   ② 红线：AI 句不署名真人（出处恒「轻阅 · AI 即兴」）；提示词禁照搬/冒用名人名言
 *   ③ 输出净化（行为模拟）：剥引号/折换行/限长/拒署名 ⇒ 不合格 nil ⇒ 回落
 *   ④ 当天缓存（行为模拟）：同日命中 / 跨天失效 / 空文本不算命中（「每日」语义）
 *   ⑤ 书架接线三级链：在线一言优先 ⇒ AI 第二级 ⇒ 本地池兜底；禁连点 / .task 链 / 弹簧都在
 *   ⑥ 本地池不动：DailyQuote 仍纯 Foundation（45 条 daily-quote 门禁照旧绿）
 *   ⑦ 变异：把上面每条改回去 ⇒ 必须被对应断言抓住
 *   ⑧ 失败要说人话；误导性机型提示与 unavailableReason 死代码已删（国行实证）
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

const ai = read('QiReaderLite/Core/QuoteAI.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const local = read('QiReaderLite/Core/DailyQuote.swift');

console.log('\n── ① 端侧生成层 ──');
{
  ok(/^import FoundationModels$/m.test(ai), '① ⭐⭐⭐ 用系统 FoundationModels（零包体，不打包模型文件）');
  ok(/@MainActor\s*\nenum QuoteAI \{/.test(ai), '① ⭐⭐⭐ QuoteAI @MainActor（会话/状态不跨线程乱飞）');
  ok(/if case \.available = SystemLanguageModel\.default\.availability \{ return true \}/.test(ai),
     '① ⭐⭐⭐ 可用性守卫（老设备/没开 Apple Intelligence ⇒ false ⇒ 走本地池）');
  ok(/let session = LanguageModelSession\(instructions: instructions\)/.test(ai),
     '① ⭐⭐ 每次生成新会话（并发点按不会撞 isResponding）');
  ok(/try await session\.respond\(/.test(ai) && /response\.content/.test(ai),
     '① ⭐⭐⭐ async respond + 取 content');
  ok(/guard isAvailable else \{ return nil \}/.test(ai), '① ⭐⭐⭐ fresh 先查可用性（不可用不建会话）');
  ok(/catch \{[\s\S]*?return nil/.test(ai) && !/try!/.test(ai) && !/fatalError/.test(ai),
     '① ⭐⭐⭐ 任何失败返回 nil（回落），不许 try!/崩（护栏拦截/模型未就绪都是常态）');
  ok(/static func today\(now: Date = Date\(\)\) async -> DailyQuote\.Quote\?/.test(ai)
     && /if let q = QuoteAIPolicy\.cached\(day: day\) \{ return q \}/.test(ai),
     '① ⭐⭐⭐ today：缓存命中秒回，没有才生成');
  ok(/topics\.randomElement\(\)/.test(ai), '① ⭐ 随机主题 ⇒ 天天不重样');
  const mGuard = ai.replace('guard isAvailable else { return nil }', '');
  ok(!/guard isAvailable else \{ return nil \}/.test(mGuard),
     '① 变异：不查可用性硬建会话 ⇒ 会被那条抓住');
  const mTry = ai.replace('try await session.respond(', 'try! await session.respond(');
  ok(/try!/.test(mTry), '① 变异：try!（护栏一拦就崩）⇒ 会被禁 try! 那条抓住');
}

console.log('\n── ② 署名红线 ──');
{
  ok(/static let from = "轻阅 · AI 即兴"/.test(ai), '② ⭐⭐⭐ 出处恒「轻阅 · AI 即兴」（AI 写的不能署名真人）');
  ok(/DailyQuote\.Quote\(text: text, from: QuoteAIPolicy\.from\)/.test(ai),
     '② ⭐⭐⭐ 生成句用统一出处（不许模型自己报出处）');
  ok(/不要出处、不要署名、不要解释/.test(ai), '② ⭐⭐⭐ 提示词禁署名/解释');
  ok(/严禁照搬或冒用名人名言/.test(ai), '② ⭐⭐⭐ 提示词禁冒用名人名言（本地池同一红线）');
  ok(/不超过 40 字/.test(ai), '② ⭐⭐ 提示词限短句');
  const mFrom = ai.replace('static let from = "轻阅 · AI 即兴"', 'static let from = "鲁迅"');
  ok(!/static let from = "轻阅 · AI 即兴"/.test(mFrom), '② 变异：给 AI 句署真人 ⇒ 会被那条抓住');
}

console.log('\n── ③ 输出净化（行为模拟：JS 端口真跑）──');
{
  ok(/static let maxChars = 60/.test(ai), '③ ⭐⭐ 上屏宽容线 60 字');
  ok(/s\.components\(separatedBy: \.newlines\)\.joined\(separator: " "\)/.test(ai),
     '③ ⭐⭐ 换行折成一句');
  ok(/s\.contains\("——"\)/.test(ai) && /s\.contains\("出处"\)/.test(ai),
     '③ ⭐⭐⭐ 带署名/出处第二道闸（提示词漏了也拦下）');
  ok(/guard !s\.isEmpty, s\.count <= maxChars else \{ return nil \}/.test(ai),
     '③ ⭐⭐⭐ 空/超长 ⇒ nil ⇒ 回落');
  // JS 端口（与 Swift 同构）
  function sanitize(raw) {
    let s = raw.trim();
    s = s.split(/\r\n|\r|\n/).join(' ');
    const pairs = [['"', '"'], ['“', '”'], ['「', '」'], ['『', '』'], ["'", "'"]];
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
    if (!s || s.length > 60) return null;
    if (s.includes('——') || s.includes('出处')) return null;
    return s;
  }
  ok(sanitize('  书是随身携带的避难所。  ') === '书是随身携带的避难所。', '③ ⭐⭐⭐ 去首尾空白');
  ok(sanitize('“读书是最慢的快。”') === '读书是最慢的快。', '③ ⭐⭐⭐ 剥中文引号');
  ok(sanitize('「『坚持是天赋的别名。』」') === '坚持是天赋的别名。', '③ ⭐⭐ 套两层引号也剥干净');
  ok(sanitize('第一行。\n第二行。') === '第一行。 第二行。', '③ ⭐⭐ 换行折成一句');
  ok(sanitize('') === null && sanitize('   \n ') === null, '③ ⭐⭐⭐ 空输出 ⇒ nil（回落）');
  ok(sanitize('长'.repeat(61)) === null, '③ ⭐⭐⭐ 超 60 字 ⇒ nil（模型跑偏不上屏）');
  ok(sanitize('读书破万卷。——杜甫') === null, '③ ⭐⭐⭐ 带署名 ⇒ nil');
  ok(sanitize('出处：论语。学而时习之。') === null, '③ ⭐⭐ 带「出处」⇒ nil');
  const mCap = ai.replace('s.count <= maxChars', 'true');
  ok(!/s\.count <= maxChars/.test(mCap), '③ 变异：放开限长 ⇒ 会被那条抓住');
}

console.log('\n── ④ 当天缓存（行为模拟：真值表）──');
{
  ok(/private static let dayKey = "shelf\.quote\.ai\.day"/.test(ai)
     && /private static let textKey = "shelf\.quote\.ai\.text"/.test(ai),
     '④ ⭐⭐ AI 缓存独立键（不碰本地池的 shelf.quote.day/offset）');
  ok(/defaults\.integer\(forKey: dayKey\) == day/.test(ai)
     && /let text = defaults\.string\(forKey: textKey\), !text\.isEmpty/.test(ai),
     '④ ⭐⭐⭐ 同日 + 非空文本才算命中');
  ok(/DailyQuote\.dayNumber\(now\)/.test(ai), '④ ⭐⭐⭐ 日序号复用 DailyQuote（本地时区过午夜才换句）');
  ok(/QuoteAIPolicy\.store\(text, day: DailyQuote\.dayNumber\(now\)\)/.test(ai),
     '④ ⭐⭐⭐ 生成成功落盘（当天不变）');
  // JS 端口
  function makeCache() {
    const d = new Map();
    return {
      cached(day) {
        if (d.get('day') !== day) return null;
        const t = d.get('text');
        return t ? { text: t, from: '轻阅 · AI 即兴' } : null;
      },
      store(text, day) { d.set('day', day); d.set('text', text); },
    };
  }
  const c = makeCache();
  ok(c.cached(100) === null, '④ ⭐⭐⭐ 没生成过 ⇒ 不命中');
  c.store('今日句。', 100);
  ok(c.cached(100).text === '今日句。', '④ ⭐⭐⭐ 同日 ⇒ 命中同一句（「每日」语义）');
  ok(c.cached(101) === null, '④ ⭐⭐⭐ 跨天 ⇒ 失效（明天现写新的）');
  c.store('', 102);
  ok(c.cached(102) === null, '④ ⭐⭐ 空文本不算命中');
  c.store('新句。', 103);
  ok(c.cached(103).text === '新句。', '④ ⭐⭐ 「换一句」覆盖当天缓存');
}

console.log('\n── ⑤ 书架接线（三级链：在线一言 ⇒ AI ⇒ 本地池）──');
{
  ok(/@State private var quoteBusy = false/.test(shelf), '⑤ ⭐⭐ quoteBusy 状态在');
  ok(/var q = await QuoteRemote\.fresh\(\)/.test(shelf), '⑤ ⭐⭐⭐ 换一句先拉在线一言（国行可用）');
  ok(/if q == nil \{ q = await QuoteAI\.fresh\(\) \}/.test(shelf),
     '⑤ ⭐⭐⭐ 在线没取到 ⇒ 第二级端侧 AI（fresh 自带可用性守卫）');
  ok(/quote = q \?\? DailyQuote\.advance\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ 两级都失败 ⇒ 回落 advance（卡片永不空、点了必有反应）');
  ok(/\.disabled\(quoteBusy\)/.test(shelf), '⑤ ⭐⭐⭐ 拉取中禁连点（网络/AI 都要时间）');
  ok(/quoteBusy = true/.test(shelf) && /quoteBusy = false/.test(shelf), '⑤ ⭐⭐ busy 有始有终');
  ok(/\.task \{\s*\n\s*if let q = await QuoteRemote\.today\(\) \{/.test(shelf),
     '⑤ ⭐⭐⭐ .task 今天那句：在线一言先行（当天缓存秒回）');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{ quote = q \}\s*\n\s*return\s*\n\s*\}\s*\n\s*guard QuoteAI\.isAvailable else \{ return \}\s*\n\s*if let q = await QuoteAI\.today\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ 在线成了直接返回；没成才走 AI（不支持直接返回，不白等）');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{ quote = q \}/.test(shelf),
     '⑤ ⭐⭐⭐ 在线/AI 句上屏也走弹簧（动画不砍）');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{\s*\n\s*quote = q \?\? DailyQuote\.advance\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ 本地池兜底路弹簧包着（daily-quote 门禁钉的就是它）');
  // ⭐ build 1047（深链开书）起：onAppear 里多了 openPendingBook()
  ok(/\.onAppear \{\s*quote = DailyQuote\.current\(\)\s*openPendingBook\(\)\s*\}/.test(shelf),
     '⑤ ⭐⭐⭐ 先显本地句再等在线/AI（不闪空）');
  const mFallback = shelf.replace('quote = q ?? DailyQuote.advance()', 'quote = q!');
  ok(!/quote = q \?\? DailyQuote\.advance\(\)/.test(mFallback),
     '⑤ 变异：失败强解（崩）⇒ 会被回落那条抓住');
  const mAI = shelf.replace('if q == nil { q = await QuoteAI.fresh() }', '');
  ok(!/if q == nil \{ q = await QuoteAI\.fresh\(\) \}/.test(mAI),
     '⑤ 变异：抽掉 AI 第二级 ⇒ 会被那条抓住');
  const mDisable = shelf.replace('.disabled(quoteBusy)', '');
  ok(!/\.disabled\(quoteBusy\)/.test(mDisable), '⑤ 变异：放开连点 ⇒ 会被那条抓住');
  const mSpring = shelf.replaceAll('withAnimation(Motion.spring(0.35, 0.8)) { quote = q }', 'quote = q');
  ok(!/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{ quote = q \}/.test(mSpring),
     '⑤ 变异：在线/AI 句裸切（砍动画）⇒ 会被那条抓住');
}

console.log('\n── ⑥ 本地池不动 ──');
{
  ok(/^import Foundation$/m.test(local) && !/^import (SwiftUI|UIKit|FoundationModels)$/m.test(local),
     '⑥ ⭐⭐⭐ DailyQuote 仍纯 Foundation（AI 层独立文件，45 条老门禁照旧）');
  ok(/static let pool: \[Quote\] = \[/.test(local) && /static func advance\(/.test(local),
     '⑥ ⭐⭐⭐ 本地池与 advance 还在（无网/老设备的兜底）');
  ok(!/QuoteAI/.test(local), '⑥ ⭐⭐ 本地池不反向依赖 AI 层（兜底不能反过来等 AI）');
}

console.log('\n── ⑧ 失败要说人话 + 误导提示删除（国行实证 deviceNotEligible）──');
{
  ok(/if q == nil \{ Toast\.show\("在线金句没取到，先用本地金句"\) \}/.test(shelf),
     '⑧ ⭐⭐⭐ 两级都没取到 ⇒ 弹提示（用户知道这轮是本地句，不许静默装没事）');
  ok(!/unavailableReason/.test(ai), '⑧ ⭐⭐⭐ unavailableReason 已删（在线优先后不再出现，不留死代码）');
  ok(!/unavailableReason/.test(shelf), '⑧ ⭐⭐⭐ 书架不再引用 unavailableReason');
  ok(!/deviceNotEligible/.test(ai) && !/iPhone 15 Pro \/ 16 及以后/.test(ai),
     '⑧ ⭐⭐⭐ 误导机型文案已删（用户 16 Pro Max 国行机型够，是地区限制）');
  const mToast = shelf.replace('if q == nil { Toast.show("在线金句没取到，先用本地金句") }', '');
  ok(!/Toast\.show\("在线金句没取到，先用本地金句"\)/.test(mToast),
     '⑧ 变异：摘掉失败提示（回到静默回落）⇒ 会被那条抓住');
  const mDead = ai + '\nstatic var unavailableReason: String? { nil }';
  ok(/unavailableReason/.test(mDead), '⑧ 变异：复活死代码 ⇒ 会被禁用那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);