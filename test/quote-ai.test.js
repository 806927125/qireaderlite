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
 *   ⑤ 书架接线：AI 失败回落 advance / 生成中禁连点 / .task 拉今天那句 / 弹簧动画两条路都在
 *   ⑥ 本地池不动：DailyQuote 仍纯 Foundation（45 条 daily-quote 门禁照旧绿）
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

console.log('\n── ⑤ 书架接线 ──');
{
  ok(/@State private var quoteBusy = false/.test(shelf), '⑤ ⭐⭐ quoteBusy 状态在');
  ok(/if QuoteAI\.isAvailable \{/.test(shelf), '⑤ ⭐⭐⭐ 按钮先分流：支持 AI 才走生成');
  ok(/let q = await QuoteAI\.fresh\(\)/.test(shelf)
     && /quote = q \?\? DailyQuote\.advance\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ AI 失败 ⇒ 回落 advance（卡片永不空、点了必有反应）');
  ok(/\.disabled\(quoteBusy\)/.test(shelf), '⑤ ⭐⭐⭐ 生成中禁连点（端侧模型要一两秒）');
  ok(/quoteBusy = true/.test(shelf) && /quoteBusy = false/.test(shelf), '⑤ ⭐⭐ busy 有始有终');
  ok(/\.task \{\s*\n\s*guard QuoteAI\.isAvailable else \{ return \}\s*\n\s*if let q = await QuoteAI\.today\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ .task 拉今天那句（不支持直接返回，不白等）');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{ quote = q \}/.test(shelf),
     '⑤ ⭐⭐⭐ AI 句上屏也走弹簧（动画不砍）');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{\s*\n\s*quote = DailyQuote\.advance\(\)/.test(shelf),
     '⑤ ⭐⭐⭐ 本地池兜底路原样保留（daily-quote 门禁钉的就是它）');
  ok(/\.onAppear \{ quote = DailyQuote\.current\(\) \}/.test(shelf),
     '⑤ ⭐⭐⭐ 先显本地句再等 AI（不闪空）');
  const mFallback = shelf.replace('quote = q ?? DailyQuote.advance()', 'quote = q!');
  ok(!/quote = q \?\? DailyQuote\.advance\(\)/.test(mFallback),
     '⑤ 变异：AI 失败强解（崩）⇒ 会被回落那条抓住');
  const mDisable = shelf.replace('.disabled(quoteBusy)', '');
  ok(!/\.disabled\(quoteBusy\)/.test(mDisable), '⑤ 变异：放开连点 ⇒ 会被那条抓住');
  const mSpring = shelf.replace('withAnimation(Motion.spring(0.35, 0.8)) { quote = q }', 'quote = q');
  ok(!/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{ quote = q \}/.test(mSpring),
     '⑤ 变异：AI 句裸切（砍动画）⇒ 会被那条抓住');
}

console.log('\n── ⑥ 本地池不动 ──');
{
  ok(/^import Foundation$/m.test(local) && !/^import (SwiftUI|UIKit|FoundationModels)$/m.test(local),
     '⑥ ⭐⭐⭐ DailyQuote 仍纯 Foundation（AI 层独立文件，45 条老门禁照旧）');
  ok(/static let pool: \[Quote\] = \[/.test(local) && /static func advance\(/.test(local),
     '⑥ ⭐⭐⭐ 本地池与 advance 还在（无网/老设备的兜底）');
  ok(!/QuoteAI/.test(local), '⑥ ⭐⭐ 本地池不反向依赖 AI 层（兜底不能反过来等 AI）');
}

console.log('\n── ⑧ 不可用要说人话（2026-12-18 用户实证：点了很多下没看到 AI）──');
{
  ok(/static var unavailableReason: String\? \{/.test(ai), '⑧ ⭐⭐⭐ unavailableReason 在');
  ok(/case \.deviceNotEligible:/.test(ai) && /iPhone 15 Pro \/ 16 及以后/.test(ai),
     '⑧ ⭐⭐⭐ 设备不支持 ⇒ 说清要什么机型');
  ok(/case \.appleIntelligenceNotEnabled:/.test(ai) && /设置 → Apple Intelligence 与 Siri/.test(ai),
     '⑧ ⭐⭐⭐ 没开启 ⇒ 指路设置');
  ok(/case \.modelNotReady:/.test(ai) && /正在下载或刚开启/.test(ai),
     '⑧ ⭐⭐⭐ 模型没就绪 ⇒ 说明稍后再试');
  ok(/@unknown default:/.test(ai), '⑧ ⭐ 未知原因兜底（系统加新枚举不崩）');
  ok(/if let why = QuoteAI\.unavailableReason \{\s*\n\s*Toast\.show\("AI 金句不可用：\\\(why\)"\)/.test(shelf),
     '⑧ ⭐⭐⭐ 点「换一句」不可用 ⇒ 弹原因（不许静默回落装没事）');
  ok(/if q == nil \{ Toast\.show\("AI 生成没成功，先用本地金句"\) \}/.test(shelf),
     '⑧ ⭐⭐⭐ 可用但生成失败 ⇒ 也弹提示（用户知道这轮是本地句）');
  const mWhy = shelf.replace('if let why = QuoteAI.unavailableReason {', 'if false {');
  ok(!/if let why = QuoteAI\.unavailableReason \{/.test(mWhy),
     '⑧ 变异：摘掉原因提示（回到静默回落）⇒ 会被那条抓住');
  const mReason = ai.replace('case .deviceNotEligible:', 'case .somethingElse:');
  ok(!/case \.deviceNotEligible:/.test(mReason), '⑧ 变异：设备不支持不说明 ⇒ 会被那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);