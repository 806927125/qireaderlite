#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：每日金句**（2026-12-18 用户拍板：「在书架上增加个每日金句，
 *   可以是一段格言一句励志话语，点击切换按钮切换」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/daily-quote.test.js
 *
 * 规则：
 *   ① 格言池 ≥30 条，text/from 都非空、不重复；纯 Foundation（不 import SwiftUI）
 *   ② 索引 = 双取模（负数也落在池内）；count=0 兜 0
 *   ③ 每天自动换：日序号按本地时区；新的一天手动偏移归零（current 与 advance 都要）
 *   ④ 书架接线：卡片在快捷气泡与最近阅读之间；换一句按钮 withAnimation + advance；
 *     .id + .transition（切换动画不砍）；onAppear 跨天刷新
 *   ⑤ 行为模拟：current/advance 的 JS 端口真跑（同日同句 / 点按换句 / 回绕 / 跨天归零）
 *   ⑥ 变异：把每条改回去 ⇒ 必须被对应断言抓住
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

const quote = read('QiReaderLite/Core/DailyQuote.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');

console.log('\n── ① 格言池 ──');
{
  ok(/enum DailyQuote \{/.test(quote), '① ⭐⭐⭐ DailyQuote 在');
  ok(/^import Foundation$/m.test(quote) && !/^import (SwiftUI|UIKit)$/m.test(quote),
     '① ⭐⭐ 纯 Foundation（索引/翻日逻辑门禁验得到）');
  const entries = [...quote.matchAll(/Quote\(text: "([^"]+)", from: "([^"]+)"\)/g)];
  ok(entries.length >= 30, '① ⭐⭐⭐ 池 ≥30 条（一个月不重样）', '实际 ' + entries.length);
  ok(entries.every(e => e[1].trim().length > 0 && e[2].trim().length > 0), '① ⭐⭐ 每条都有正文和出处');
  const texts = entries.map(e => e[1]);
  ok(new Set(texts).size === texts.length, '① ⭐⭐ 正文不重复');
  ok(texts.every(t => t.length <= 60), '① ⭐ 每条 ≤60 字（卡片放得下，不撑爆书架）');
}

console.log('\n── ② 索引纯逻辑 ──');
{
  ok(/static func index\(day: Int, offset: Int, count: Int\) -> Int \{/.test(quote), '② ⭐⭐⭐ index(day:offset:count:) 在');
  ok(/return \(\(day \+ offset\) % count \+ count\) % count/.test(quote),
     '② ⭐⭐⭐ 双取模（Swift 的 % 对负数返回负 ⇒ 单取模会数组越界闪退）');
  ok(/guard count > 0 else \{ return 0 \}/.test(quote), '② ⭐⭐ 空池兜 0（除零崩溃不许有）');
  ok(/calendar\.startOfDay\(for: date\)\.timeIntervalSince1970 \/ 86_400/.test(quote),
     '② ⭐⭐ 日序号按本地时区的「天」（用户过自己的午夜才换句）');
  const mMod = quote.replace('((day + offset) % count + count) % count', '(day + offset) % count');
  ok(!/\(\(day \+ offset\) % count \+ count\) % count/.test(mMod),
     '② 变异：单取模（负数越界）⇒ 会被双取模那条抓住');
  const mGuard = quote.replace('guard count > 0 else { return 0 }', '');
  ok(!/guard count > 0 else \{ return 0 \}/.test(mGuard), '② 变异：摘掉空池守卫 ⇒ 会被那条抓住');
}

console.log('\n── ③ 翻日归零 ──');
{
  ok(/private static let dayKey = "shelf\.quote\.day"/.test(quote)
     && /private static let offsetKey = "shelf\.quote\.offset"/.test(quote),
     '③ ⭐⭐ 日序号与偏移分开存（shelf.quote.day / shelf.quote.offset）');
  const cur = (quote.match(/static func current\(now: Date = Date\(\)\) -> Quote \{[\s\S]*?\n    \}/) || [''])[0];
  const adv = (quote.match(/static func advance\(now: Date = Date\(\)\) -> Quote \{[\s\S]*?\n    \}/) || [''])[0];
  ok(cur.length > 0 && adv.length > 0, '③ ⭐⭐⭐ current / advance 都在');
  ok(/if d\.integer\(forKey: dayKey\) != day \{\s*\n\s*d\.set\(day, forKey: dayKey\)\s*\n\s*d\.set\(0, forKey: offsetKey\)/.test(cur),
     '③ ⭐⭐⭐ current：新的一天 ⇒ 偏移归零（昨天点过的不影响今天）');
  ok(/let off = \(d\.integer\(forKey: dayKey\) == day\) \? d\.integer\(forKey: offsetKey\) : 0/.test(adv),
     '③ ⭐⭐⭐ advance：跨天点击从 0 重新计（不吃昨天的偏移）');
  ok(/d\.set\(off \+ 1, forKey: offsetKey\)/.test(adv), '③ ⭐⭐⭐ advance：偏移 +1 ⇒ 下一句');
  ok(/pool\[index\(day: day, offset: d\.integer\(forKey: offsetKey\), count: pool\.count\)\]/.test(cur),
     '③ ⭐⭐ current 用纯逻辑索引取句');
  ok(/pool\[index\(day: day, offset: off \+ 1, count: pool\.count\)\]/.test(adv),
     '③ ⭐⭐ advance 用纯逻辑索引取句');
  const mReset = cur.replace('d.set(0, forKey: offsetKey)', '');
  ok(!/d\.set\(0, forKey: offsetKey\)/.test(mReset), '③ 变异：翻日不归零 ⇒ 会被那条抓住');
  const mAdv = adv.replace('d.set(off + 1, forKey: offsetKey)', 'd.set(off, forKey: offsetKey)');
  ok(!/d\.set\(off \+ 1, forKey: offsetKey\)/.test(mAdv), '③ 变异：点了不换句 ⇒ 会被 +1 那条抓住');
}

console.log('\n── ④ 书架接线（动画不砍）──');
{
  ok(/@State private var quote = DailyQuote\.current\(\)/.test(shelf), '④ ⭐⭐⭐ 书架持有当前金句');
  const iQuick = shelf.indexOf('quickBar\n');
  const iCard = shelf.indexOf('dailyQuoteCard\n');
  const iRail = shelf.indexOf('recentRail(shelf.recent)');
  ok(iQuick >= 0 && iCard > iQuick && iRail > iCard,
     '④ ⭐⭐⭐ 卡片位置：快捷气泡之后、最近阅读之前');
  ok(/private var dailyQuoteCard: some View \{/.test(shelf), '④ ⭐⭐⭐ dailyQuoteCard 视图在');
  ok(/Text\("每日金句"\)/.test(shelf), '④ ⭐⭐ 卡片标题');
  ok(/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{\s*\n\s*quote = q \?\? DailyQuote\.advance\(\)/.test(shelf),
     '④ ⭐⭐⭐ 换一句 = 弹簧动画包着兜底 advance（不许裸切）');
  ok(/Image\(systemName: "arrow\.triangle\.2\.circlepath"\)/.test(shelf), '④ ⭐⭐ 切换按钮图标');
  ok(/\.accessibilityLabel\("换一句"\)/.test(shelf), '④ ⭐ 无障碍标签');
  ok(/\.id\(quote\.text\)/.test(shelf), '④ ⭐⭐⭐ 句子换 id ⇒ 过渡才触发（同 id 只换字没有动画）');
  ok(/\.transition\(\.asymmetric\(\s*\n\s*insertion: \.opacity\.combined\(with: \.move\(edge: \.bottom\)\),\s*\n\s*removal: \.opacity\)\)/.test(shelf),
     '④ ⭐⭐⭐ 切换过渡：淡入上浮 / 淡出（动画不砍）');
  // ⭐ build 1047（深链开书）起：onAppear 里多了 openPendingBook()
  ok(/\.onAppear \{\s*quote = DailyQuote\.current\(\)\s*openPendingBook\(\)\s*\}/.test(shelf), '④ ⭐⭐⭐ 回到书架跨天刷新');
  ok(/\.terminalCard\(cornerRadius: 16\)/.test((shelf.match(/private var dailyQuoteCard[\s\S]*?\n    \}/) || [''])[0]),
     '④ ⭐⭐ 卡片走终端玻璃卡（与书架同一套皮肤）');
  const mAnim = shelf.replace('withAnimation(Motion.spring(0.35, 0.8)) {\n                            quote = q ?? DailyQuote.advance()\n                        }', 'quote = q ?? DailyQuote.advance()');
  ok(!/withAnimation\(Motion\.spring\(0\.35, 0\.8\)\) \{\s*\n\s*quote = q \?\? DailyQuote\.advance/.test(mAnim),
     '④ 变异：裸切无动画 ⇒ 会被 withAnimation 那条抓住');
  const mTrans = shelf.replace('.transition(.asymmetric(\n                    insertion: .opacity.combined(with: .move(edge: .bottom)),\n                    removal: .opacity))', '');
  ok(!/\.transition\(\.asymmetric/.test(mTrans), '④ 变异：摘掉过渡 ⇒ 会被那条抓住');
  const mAdv = shelf.replace('quote = q ?? DailyQuote.advance()', 'quote = DailyQuote.current()');
  ok(!/quote = q \?\? DailyQuote\.advance\(\)/.test(mAdv), '④ 变异：按钮不换句（重取当前）⇒ 会被兜底 advance 那条抓住');
  const mPos = shelf.replace('                    dailyQuoteCard\n\n', '');
  ok(!/dailyQuoteCard\n/.test(mPos), '④ 变异：卡片从书架摘掉 ⇒ 会被位置那条抓住');
}

console.log('\n── ⑤ 行为模拟：current/advance 真值表（JS 端口真跑）──');
{
  // Swift 逻辑的 JS 端口（双取模 + 翻日归零），fake UserDefaults
  const idx = (day, offset, count) => count > 0 ? ((day + offset) % count + count) % count : 0;
  function makeModel(count) {
    const d = new Map();
    const get = k => d.has(k) ? d.get(k) : 0;
    return {
      current(day) {
        if (get('day') !== day) { d.set('day', day); d.set('off', 0); }
        return idx(day, get('off'), count);
      },
      advance(day) {
        const off = get('day') === day ? get('off') : 0;
        d.set('day', day); d.set('off', off + 1);
        return idx(day, off + 1, count);
      },
    };
  }
  const N = 36;
  // 索引真值表：任意整数都落在池内
  let allInRange = true;
  for (let day = -80; day <= 80; day += 7) {
    for (let off = -80; off <= 80; off += 9) {
      const i = idx(day, off, N);
      if (i < 0 || i >= N) allInRange = false;
    }
  }
  ok(allInRange, '⑤ ⭐⭐⭐ 双取模对负数/回绕都落在池内（越界 = 闪退）');
  ok(idx(5, 0, 0) === 0, '⑤ ⭐⭐ 空池兜 0');
  // 同日同句
  let m = makeModel(N);
  ok(m.current(100) === m.current(100), '⑤ ⭐⭐⭐ 同一天打开都是同一句');
  // 点按换句 + 回绕
  m = makeModel(N);
  const base = m.current(100);
  const next = m.advance(100);
  ok(next === (base + 1) % N, '⑤ ⭐⭐⭐ 点「换一句」⇒ 下一句');
  let wrapOK = true, cur = next;
  for (let i = 0; i < N; i++) {
    const n = m.advance(100);
    if (n !== (cur + 1) % N) wrapOK = false;
    cur = n;
  }
  ok(wrapOK, '⑤ ⭐⭐⭐ 连点一整圈 ⇒ 逐句前进且回绕不越界');
  ok(cur === next, '⑤ ⭐⭐ 点满池大小次回到原点');
  // 跨天归零
  m = makeModel(N);
  m.current(100); m.advance(100); m.advance(100);
  ok(m.current(101) === idx(101, 0, N), '⑤ ⭐⭐⭐ 新的一天 ⇒ 偏移归零（回到当日句）');
  m = makeModel(N);
  m.current(100); m.advance(100); m.advance(100);
  ok(m.advance(101) === idx(101, 1, N), '⑤ ⭐⭐⭐ 跨天直接点换句 ⇒ 从 0 重新计（不吃昨天偏移）');
  // 同一天重进书架不吃掉手动偏移
  m = makeModel(N);
  m.current(100); m.advance(100);
  ok(m.current(100) === idx(100, 1, N), '⑤ ⭐⭐ 同日重进 ⇒ 保留手动选的那句');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);