#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：AI 接入 · DeepSeek（OpenAI 兼容）**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/ai-deepseek.test.js
 *
 * 规则：
 *   ① 默认 = DeepSeek（api.deepseek.com/v1 · deepseek-chat）；预设可切别家（都 OpenAI 兼容）
 *   ② Key **只存 Keychain**（LoginKeychain.save/load/delete）—— 不进 UserDefaults、不进日志（脱敏）
 *   ③ 没开 / 没 key ⇒ 不发请求（isReady 守卫 + ask 里两道 throw）
 *   ④ 纯函数：chatURL / requestBody / decode（成功 / 401 / 402 / 404 / 429 / 空 / 非 JSON）
 *   ⑤ 提示词：划词解释输入截断 ≤1200 字（不把整本发出去）+ 中文≤120字要求
 *   ⑥ 接线：设置页入口 + AI 设置页（开关/预设/Key/测试连接）+ 阅读器划词钩子（AIExplainCenter + sheet）
 *   ⑦ 红线：禁 try! / fatalError；不内置任何 key
 *   ⑧ 场景二：本章小结（更多菜单钩子 → 宿主取当前章 → AISummaryCenter/AISummarySheet）
 *   ⑨ 场景三：AI 修源（测书源页 → 完整诊断不截断 → AI 回 JSON → AISourceFix 自动写回规则）
 *   ⑩ 变异：上面每条改坏 ⇒ 对应断言必须红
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

const core = read('QiReaderLite/Core/AIClient.swift');
const screen = read('QiReaderLite/Features/Settings/AISettingsScreen.swift');
const settings = read('QiReaderLite/Features/Settings/SettingsView.swift');
const sheet = read('QiReaderLite/Features/Reader/Chaiyue/AIExplainSheet.swift');
const readerScreen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
const vendor = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
const manifest = read('test/vendor-diff-registration.test.js');
const chrome = read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift');
const summarySheet = read('QiReaderLite/Features/Reader/Chaiyue/AISummarySheet.swift');
const fixSheet = read('QiReaderLite/Features/Sources/AIFixSheet.swift');
const logSheet = read('QiReaderLite/Features/Sources/EngineLogSheet.swift');
const hostFile = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift');
const testView = read('QiReaderLite/Features/Sources/AIFixInput.swift') + '\n' + read('QiReaderLite/Features/Sources/SourceDebugView.swift');
const debugModel = read('QiReaderLite/Core/SourceDebugModel.swift');
const runner = read('QiReaderLite/Core/SourceTestRunner.swift');
const fixCore = read('QiReaderLite/Core/AISourceFix.swift');
const guide = read('QiReaderLite/Core/AISourceGuide.swift');
const history = read('QiReaderLite/Core/SourceFixHistory.swift');

console.log('\n── ① 默认 DeepSeek + 预设（都 OpenAI 兼容）──');
{
  ok(/static let defaultBaseURL = "https:\/\/api\.deepseek\.com"/.test(core), '① ⭐⭐⭐ 默认 baseURL = https://api.deepseek.com（官方文档口径）');
  // ⭐ 2026-12-24 修正：用户要的「你这个 DeepSeek」= MCode 里的 DeepSeek-Flash（官方模型名 deepseek-flash）
  ok(/static let defaultModel = "deepseek-flash"/.test(core), '① ⭐⭐⭐ 默认模型 = deepseek-flash（DeepSeek V4.1 Flash，就是 MCode 里那个 DeepSeek-Flash）');
  ok(/name: "DeepSeek Flash（默认）", base: defaultBaseURL, model: defaultModel/.test(core), '① ⭐ 预设第一项就是 DeepSeek Flash');
  ok(/name: "DeepSeek V4 Pro", base: defaultBaseURL, model: "deepseek-v4-pro"/.test(core), '① ⭐ 同时给 DeepSeek V4 Pro 预设（想要更稳可切）');
  ok(/compatible-mode\/v1/.test(core) && /open\.bigmodel\.cn/.test(core), '① ⭐ 还有通义/智谱预设（同一套 /chat/completions）');
  // ⭐ 2026-12-24：用户用 MiniMax 的 key ⇒ 预设里必须有 MiniMax（OpenAI 兼容 api.minimax.cn/v1）
  ok(/static let minimaxBaseURL = "https:\/\/api\.minimax\.cn\/v1"/.test(core), '① ⭐⭐⭐ MiniMax 开放平台 OpenAI 端点 = https://api.minimax.cn/v1（文档口径）');
  ok(/static let minimaxDeepSeekModel = "DeepSeek-Flash"/.test(core), '① ⭐⭐⭐ MiniMax 那边也有三方模型 DeepSeek-Flash（就是 MCode 里那个）');
  ok(/name: "MiniMax · DeepSeek-Flash（M Plan）", base: minimaxBaseURL, model: minimaxDeepSeekModel/.test(core), '① ⭐⭐⭐ 预设：MiniMax · DeepSeek-Flash（M Plan）');
  ok(/name: "MiniMax · M4", base: minimaxBaseURL, model: "MiniMax-M4"/.test(core) && /name: "MiniMax · M3.1-Flash", base: minimaxBaseURL, model: "MiniMax-M3.1-Flash"/.test(core), '① ⭐ MiniMax 自家 M4 / M3.1-Flash 也有预设');
  const mMini = core.split('minimaxBaseURL = "https://api.minimax.cn/v1"').join('minimaxBaseURL = ""');
  ok(!/static let minimaxBaseURL = "https:\/\/api\.minimax\.cn\/v1"/.test(mMini), '① 变异：把 MiniMax 地址改空 ⇒ 上面那条会红');
  ok(/static var baseURL: String \{[\s\S]*?nonEmpty\(UserDefaults\.standard\.string\(forKey: baseURLKey\)\) \?\? defaultBaseURL/.test(core),
     '① ⭐⭐⭐ 没填 baseURL ⇒ 回落 DeepSeek 默认（不会空地址请求）');
  const mDef = core.replace('nonEmpty(UserDefaults.standard.string(forKey: baseURLKey)) ?? defaultBaseURL', 'nonEmpty(UserDefaults.standard.string(forKey: baseURLKey)) ?? ""');
  ok(!/\?\? defaultBaseURL/.test(mDef), '① 变异：去掉默认回落 ⇒ 上面那条会红');
}

console.log('\n── ② Key 只存 Keychain（不进 UserDefaults / 日志脱敏）──');
{
  ok(/static var apiKey: String \{\s*LoginKeychain\.load\(account: keychainAccount\) \?\? ""\s*\}/.test(core),
     '② ⭐⭐⭐ apiKey 只从 LoginKeychain 读');
  ok(/static func setKey\(_ raw: String\) \{[\s\S]*?LoginKeychain\.delete\(account: keychainAccount\)[\s\S]*?LoginKeychain\.save\(k, account: keychainAccount\)/.test(core),
     '② ⭐⭐⭐ setKey 走 LoginKeychain.save / delete（空串 = 删）');
  ok(!/UserDefaults\.standard\.set\([^)]*apiKey/.test(core) && !/forKey: keychainAccount\)/.test(core.replace(/string\(forKey: baseURLKey\)|string\(forKey: modelKey\)|bool\(forKey: enabledKey\)/g, '')),
     '② ⭐⭐⭐ Key 不写 UserDefaults');
  ok(/static let keychainAccount = "ai\.apiKey"/.test(core), '② ⭐ account 固定 ai.apiKey');
  ok(/static func maskKey/.test(core) && /prefix\(3\).*suffix\(2\)/.test(core), '② ⭐ 日志/界面只给脱敏形态（头3尾2）');
  ok(/static var isReady: Bool \{ isEnabled && hasKey \}/.test(core), '② ⭐⭐⭐ isReady = 开关 && 有 key');
  const mKey = core.replace('LoginKeychain.load(account: keychainAccount) ?? ""', 'UserDefaults.standard.string(forKey: keychainAccount) ?? ""');
  ok(!/LoginKeychain\.load\(account: keychainAccount\)/.test(mKey), '② 变异：Key 改回 UserDefaults ⇒ 上面那条会红');
}

console.log('\n── ③ 没开 / 没 key ⇒ 不发请求 ──');
{
  ok(/guard AIConfig\.isEnabled else \{ throw AIError\.disabled \}/.test(core), '③ ⭐⭐⭐ 没开开关 ⇒ 抛 disabled（不联网）');
  ok(/let key = AIConfig\.apiKey\s*\n\s*guard !key\.isEmpty else \{ throw AIError\.noKey \}/.test(core), '③ ⭐⭐⭐ 没 key ⇒ 抛 noKey（不联网）');
  ok(/case \.disabled: return "AI 还没开/.test(core) && /case \.noKey: return "还没填 API Key/.test(core), '③ ⭐⭐ 两种错误都有中文人话');
  ok(/case 401, 403: return "Key 不对/.test(core) && /case 402: return "余额不足/.test(core) && /case 404: return "地址\/模型名不对/.test(core) && /case 429: return "被限流了/.test(core),
     '③ ⭐⭐ 401/402/404/429 各自有人话（服务商原文也带出来）');
  // ⭐ build 1051：AIClient 里 now 有两处 noKey 守卫（ask 与 chatMessage）⇒ 全部摘掉才叫变异
  const mNoKey = core.split('guard !key.isEmpty else { throw AIError.noKey }').join('');
  ok(!/guard !key\.isEmpty else \{ throw AIError\.noKey \}/.test(mNoKey), '③ 变异：摘掉没 key 守卫 ⇒ 上面那条会红');
}

console.log('\n── ④ 纯函数（JS 端口真跑）：chatURL / requestBody / decode ──');
{
  // JS 端口（与 Swift 同构）
  function chatURL(base) {
    let s = String(base || '').trim();
    while (s.endsWith('/')) s = s.slice(0, -1);
    if (!s) return null;
    if (s.endsWith('/chat/completions')) return s;
    return s + '/chat/completions';
  }
  ok(chatURL('https://api.deepseek.com/v1') === 'https://api.deepseek.com/v1/chat/completions', '④ ⭐⭐⭐ 补 /chat/completions');
  ok(chatURL('https://api.deepseek.com/v1/') === 'https://api.deepseek.com/v1/chat/completions', '④ ⭐ 去尾斜杠再拼');
  ok(chatURL('https://x/v1/chat/completions') === 'https://x/v1/chat/completions', '④ ⭐ 已经带全路径不重复加');
  ok(chatURL('') === null && chatURL('   ') === null, '④ ⭐ 空地址 ⇒ null（不请求）');
  // decode 端口
  function decode(dataStr, status) {
    if (status < 200 || status >= 300) {
      let msg = null;
      try {
        const o = JSON.parse(dataStr);
        if (o && o.error && typeof o.error.message === 'string' && o.error.message) msg = o.error.message;
        else if (o && typeof o.message === 'string' && o.message) msg = o.message;
      } catch (e) {}
      return { ok: false, err: 'http', code: status, msg: msg || String(dataStr).slice(0, 200) };
    }
    let o;
    try { o = JSON.parse(dataStr); } catch (e) { return { ok: false, err: 'decode' }; }
    const choices = o && Array.isArray(o.choices) ? o.choices : null;
    const message = choices && choices[0] && choices[0].message ? choices[0].message : null;
    const content = message && typeof message.content === 'string' ? message.content : null;
    if (content == null) return { ok: false, err: 'decode' };
    const t = content.trim();
    return t ? { ok: true, text: t } : { ok: false, err: 'empty' };
  }
  ok(decode(JSON.stringify({ choices: [{ message: { content: ' 这段话说的是… ' } }] }), 200).text === '这段话说的是…', '④ ⭐⭐⭐ 正常响应 → choices[0].message.content（去首尾空白）');
  ok(decode(JSON.stringify({ error: { message: 'Authentication Fails' } }), 401).code === 401
     && decode(JSON.stringify({ error: { message: 'Authentication Fails' } }), 401).msg === 'Authentication Fails',
     '④ ⭐⭐⭐ 401 ⇒ 带出服务商原文');
  ok(decode(JSON.stringify({ error: { message: 'Insufficient Balance' } }), 402).code === 402, '④ ⭐ 402 余额不足也带原文');
  ok(decode('not json', 200).err === 'decode', '④ ⭐ 200 但不是 JSON ⇒ decode 错误');
  ok(decode(JSON.stringify({ choices: [] }), 200).err === 'decode', '④ ⭐ 没有 choices ⇒ decode 错误');
  ok(decode(JSON.stringify({ choices: [{ message: { content: '   ' } }] }), 200).err === 'empty', '④ ⭐⭐⭐ 空 content ⇒ empty（不当作成功）');
  // 静态：Swift 端的判定与端口一致
  ok(/choices\.first\?\["message"\] as\? \[String: Any\]/.test(core) && /let text = content\.trimmingCharacters\(in: \.whitespacesAndNewlines\)/.test(core), '④ ⭐⭐ Swift 端字段同路径 + 去空白');
  ok(/return text\.isEmpty \? \.failure\(\.empty\) : \.success\(text\)/.test(core), '④ ⭐⭐⭐ 空 content ⇒ .empty');
  ok(/static func requestBody\(model: String, messages: \[\[String: String\]\], temperature: Double = 0\.4\) -> Data/.test(core)
     && /"stream": false/.test(core), '④ ⭐⭐⭐ 非流式请求体（model + messages + temperature）');
  ok(/forHTTPHeaderField: "Authorization"/.test(core) && /"Bearer /.test(core), '④ ⭐⭐⭐ Authorization: Bearer <key>');
  const mDec = core.replace('return text.isEmpty ? .failure(.empty) : .success(text)', 'return .success(text)');
  ok(!/return text\.isEmpty \? \.failure\(\.empty\) : \.success\(text\)/.test(mDec), '④ 变异：空 content 当成功 ⇒ 上面那条会红');
}

console.log('\n── ⑤ 提示词：截断 ≤1200 字 + 中文 ≤120 字（费用可控）──');
{
  ok(/static let maxExplainChars = 1200/.test(core), '⑤ ⭐⭐⭐ 输入上限 1200 字');
  ok(/if t\.count > maxExplainChars \{ t = String\(t\.prefix\(maxExplainChars\)\) \}/.test(core), '⑤ ⭐⭐⭐ 超长就截断（不把整章/整本发出去）');
  ok(/不超过 120 字/.test(core) && /不要复述原文/.test(core) && /不要编造/.test(core), '⑤ ⭐ 提示词：≤120字 / 不复述 / 不编造');
  // JS 端口验证截断
  const cut = (t) => (t.length > 1200 ? t.slice(0, 1200) : t);
  ok(cut('字'.repeat(5000)).length === 1200, '⑤ ⭐⭐ 端口：5000 字 ⇒ 1200 字');
  ok(cut('短短一句').length === 4, '⑤ ⭐ 端口：短文本不动');
  ok(/static func explainMessages\(text: String, book: String = "", chapter: String = ""\) -> \[\[String: String\]\]/.test(core), '⑤ ⭐ 解释提示词函数签名');
  ok(/"role": "system", "content": system/.test(core) && /"role": "user", "content": head \+ t/.test(core), '⑤ ⭐ system + user 两条消息');
  ok(/static func ping\(\) async throws -> String/.test(core) && /请只回复两个字：OK/.test(core), '⑤ ⭐⭐ 「测试连接」= 最短 ping（最便宜）');
}

console.log('\n── ⑥ 接线：设置入口 / AI 页 / 划词钩子 / 面板 ──');
{
  ok(/AISettingsScreen\(\)/.test(settings) && /rowLabel\("sparkles", "AI", aiRowValue/.test(settings), '⑥ ⭐⭐⭐ 设置页有 AI 入口（sparkles 图标 + 行尾小字）');
  ok(/@AppStorage\(AIConfig\.enabledKey\) private var aiEnabled = false/.test(settings)
     && /guard aiEnabled else \{ return "未开启" \}/.test(settings) && /guard AIConfig\.hasKey else \{ return "未填 Key" \}/.test(settings),
     '⑥ ⭐⭐ 行尾小字：未开启 / 未填 Key / 模型名（@AppStorage 即时刷新）');
  ok(/struct AISettingsScreen: View/.test(screen), '⑥ ⭐ AI 设置页在');
  ok(/SettingsToggleRow\(icon: "sparkles", title: "启用 AI"/.test(screen), '⑥ ⭐ 开关「启用 AI」');
  ok(/ForEach\(Array\(AIConfig\.presets\.enumerated\(\)\)/.test(screen), '⑥ ⭐ 服务商预设列表');
  ok(/SecureField\("粘贴 API Key", text: \$keyDraft\)/.test(screen) && /AIConfig\.setKey\(keyDraft\)/.test(screen), '⑥ ⭐⭐⭐ Key 输入是 SecureField + 走 setKey（Keychain）');
  ok(/AIClient\.ping\(\)/.test(screen) && /测试连接/.test(screen), '⑥ ⭐⭐ 「测试连接」按钮 → AIClient.ping');
  ok(/platform\.minimax\.cn/.test(screen) && /订阅 Key/.test(screen), '⑥ ⭐⭐ 设置页说清 MiniMax 的 Key = M Plan 「订阅 Key」（和按量 API Key 是两把）');
  ok(/AIConfig\.maskKey\(k\)/.test(screen) && !/keyDraft.*foregroundStyle[^\n]*\n[^\n]*Text\(AIConfig\.apiKey\)/.test(screen), '⑥ ⭐ 界面只显示脱敏 Key');
  ok(/final class AIExplainCenter: ObservableObject/.test(sheet) && /func request\(_ text: String\)/.test(sheet), '⑥ ⭐⭐⭐ AIExplainCenter（钩子中转）');
  ok(/struct AIExplainSheet: View/.test(sheet) && /AIClient\.ask\(messages: AIClient\.explainMessages\(text: text\)\)/.test(sheet), '⑥ ⭐⭐⭐ 面板里真调 AIClient.ask(explainMessages)');
  ok(/ReaderAIAction\.onExplain = \{ text in AIExplainCenter\.shared\.request\(text\) \}/.test(readerScreen), '⑥ ⭐⭐⭐ 阅读器把 vendor 划词钩子接到宿主');
  ok(/\.sheet\(item: \$aiExplain\.ask\)/.test(readerScreen) && /AIExplainSheet\(text: ask\.text\)/.test(readerScreen), '⑥ ⭐⭐⭐ 阅读器层 .sheet 弹 AI 面板（浮在阅读器之上）');
  ok(/enum TextAction \{[\s\S]*?annotate, aiExplain/.test(vendor) && /item\("AI 解释", "sparkles", \.aiExplain\)/.test(vendor), '⑥ ⭐⭐⭐ vendor 划词菜单有「AI 解释」');
  ok(/public enum ReaderAIAction \{[\s\S]*?public static var onExplain: \(\(String\) -> Void\)\?/.test(vendor), '⑥ ⭐⭐⭐ vendor 公开钩子 ReaderAIAction.onExplain');
  ok(/case \.aiExplain:[\s\S]*?if let hook = ReaderAIAction\.onExplain \{\s*\n\s*hook\(pick\.text\)/.test(vendor), '⑥ ⭐⭐⭐ 点了就调钩子（没接 ⇒ island 提示）');
  ok(/TextSelection\.swift/.test(manifest) && /'aiExplain'/.test(manifest) && /'ReaderAIAction'/.test(manifest), '⑥ ⭐⭐⭐ vendor 改动已登记（vendor-diff-registration 清单）');
  const mVendor = vendor.replace('item("AI 解释", "sparkles", .aiExplain),', '');
  ok(!/item\("AI 解释", "sparkles", \.aiExplain\)/.test(mVendor), '⑥ 变异：摘掉菜单项 ⇒ 上面那条会红');
  const mHook = readerScreen.replace('ReaderAIAction.onExplain = { text in AIExplainCenter.shared.request(text) }', '');
  ok(!/ReaderAIAction\.onExplain = /.test(mHook), '⑥ 变异：摘掉钩子注册 ⇒ 上面那条会红');
}

console.log('\n── ⑦ 红线：不内置 key、不崩（禁 try! / fatalError）──');
{
  ok(!/sk-[A-Za-z0-9]{10,}/.test(core), '⑦ ⭐⭐⭐ AIClient 里没有内置任何 API Key');
  ok(!/try!/.test(core) && !/fatalError/.test(core), '⑦ ⭐⭐ 禁 try! / fatalError（失败抛 AIError）');
  ok(!/sk-[A-Za-z0-9]{10,}/.test(screen) && !/try!/.test(screen), '⑦ ⭐⭐ 设置页也没有内置 key / try!');
  ok(/任何日志只打脱敏后的形态/.test(core) || /不进日志/.test(core), '⑦ ⭐ 注释红线在位（Key 不进日志）');
  const mBuiltIn = core.replace('enum AIConfig {', 'enum AIConfig {\n    static let leaked = "sk-abcdefghijklmnop"');
  ok(/sk-[A-Za-z0-9]{10,}/.test(mBuiltIn), '⑦ 变异：塞一个内置 key ⇒ 上面那条会红');
}

console.log('\n── ⑧ 场景二：AI 本章小结（更多菜单 → 宿主取当前章 → AISummarySheet）──');
{
  ok(/static let maxSummaryChars = 6000/.test(core), '⑧ ⭐⭐⭐ 本章正文上限 6000 字（不把整本发出去）');
  ok(/if t\.count > maxSummaryChars \{ t = String\(t\.prefix\(maxSummaryChars\)\) \}/.test(core), '⑧ ⭐⭐⭐ 超长就截断（prefix）');
  ok(/static func summaryMessages\(text: String, book: String = "", chapter: String = ""\) -> \[\[String: String\]\]/.test(core), '⑧ ⭐ 小结提示词函数签名');
  ok(/不超过 200 字/.test(core) && /本章小结/.test(core) && /不要编造/.test(core), '⑧ ⭐ 提示词：≤200 字 / 本章小结 / 不编造');
  ok(/nonisolated\(unsafe\) public static var onSummarize: \(\(\) -> Void\)\?/.test(vendor), '⑧ ⭐⭐⭐ vendor 公开钩子 ReaderAIAction.onSummarize');
  ok(/if let hook = ReaderAIAction\.onSummarize \{[\s\S]{0,120}?hook\(\)/.test(chrome) && /Label\("AI 本章小结", icon: "sparkles"\)/.test(chrome), '⑧ ⭐⭐⭐ 阅读器「更多」菜单有「AI 本章小结」按钮（调钩子）');
  ok(/ReaderAIAction\.onSummarize = \{ \[weak h\] in h\?\.requestChapterSummary\(\) \}/.test(readerScreen), '⑧ ⭐⭐⭐ 阅读器 prepare 把钩子接到宿主（弱引用）');
  ok(/ReaderAIAction\.onSummarize = nil/.test(readerScreen), '⑧ ⭐ 离场摘钩子');
  ok(/final class AISummaryCenter: ObservableObject/.test(summarySheet) && /func request\(book: String, chapter: String, text: String\)/.test(summarySheet), '⑧ ⭐⭐ AISummaryCenter（宿主 → 面板中转）');
  ok(/struct AISummarySheet: View/.test(summarySheet) && /AIClient\.ask\(messages: AIClient\.summaryMessages\(text: ask\.text, book: ask\.book, chapter: ask\.chapter\), timeout: 120\)/.test(summarySheet), '⑧ ⭐⭐⭐ 面板里真调 AIClient.ask(summaryMessages, timeout: 120)');
  ok(/\.sheet\(item: \$aiSummary\.ask\)/.test(readerScreen) && /AISummarySheet\(ask: ask\)/.test(readerScreen), '⑧ ⭐⭐⭐ 阅读器层 .sheet 弹小结面板');
  ok(/func requestChapterSummary\(\)/.test(hostFile) && /session\.text\(of: index\)/.test(hostFile) && /plainContent/.test(hostFile), '⑧ ⭐⭐⭐ 宿主取当前章正文（session.text(of:) → plainContent）');
  ok(/guard let text = session\.text\(of: index\) else \{[\s\S]{0,120}?AISummaryCenter\.shared\.notice\("本章还在加载/.test(hostFile), '⑧ ⭐⭐ 本章没加载完 ⇒ 面板只提示（不弹空面板）');
  ok(/func notice\(_ message: String\)/.test(summarySheet) && /if ask\.text\.isEmpty \{[\s\S]{0,120}?errorText = ask\.notice/.test(summarySheet), '⑧ ⭐⭐⭐ ask.text 空 ⇒ 只显示 notice，不到 AI');
  ok(/ReaderChrome\.swift/.test(manifest) && /'onSummarize'/.test(manifest), '⑧ ⭐⭐⭐ vendor 改动已登记（vendor-diff-registration 清单）');
  const mHook2 = vendor.replace('nonisolated(unsafe) public static var onSummarize: (() -> Void)?', '');
  ok(!/public static var onSummarize/.test(mHook2), '⑧ 变异：摘掉 onSummarize 钩子 ⇒ 上面那条会红');
  const mMenu = chrome.replace('Label("AI 本章小结", icon: "sparkles")', 'Label("x", icon: "x")');
  ok(!/Label\("AI 本章小结", icon: "sparkles"\)/.test(mMenu), '⑧ 变异：摘掉菜单项 ⇒ 上面那条会红');
  const cutS = (t) => (t.length > 6000 ? t.slice(0, 6000) : t);
  ok(cutS('字'.repeat(9000)).length === 6000, '⑧ ⭐⭐ 端口：9000 字 ⇒ 6000 字');
}

console.log('\n── ⑨ 场景三：AI 修源（测书源页 → 完整诊断 → AI 回 JSON → 自动写回规则）──');
{
  // ── 提示词：完整诊断不截断 + 只回一个 JSON（reason + changes[path,value]）──
  ok(/static func fixMessages\(log: String, history: \[\[String: String\]\] = \[\]\) -> \[\[String: String\]\]/.test(core), '⑨ ⭐ 修源提示词函数签名（支持多轮 history）');
  const fixBody = core.slice(core.indexOf('static func fixMessages'), core.indexOf('static func fixMessages') + 2500);
  ok(!/maxFixChars/.test(core) && !/String\(t\.suffix\(/.test(core) && !/prefix\(/.test(fixBody) && /let t = log\.trimmingCharacters\(in: \.whitespacesAndNewlines\)/.test(fixBody), '⑨ ⭐⭐⭐ 修源输入不截断（全部诊断原样发给 AI）');
  ok(/"changes"/.test(core) && /"path"/.test(core) && /"value"/.test(core) && /只输出一个 JSON/.test(core), '⑨ ⭐⭐⭐ 提示词：只回一个 JSON（reason + changes[path,value]）');
  ok(/任何字段都能改/.test(core) && /ruleSearch\.bookList/.test(core) && /ruleToc\.chapterList/.test(core) && /bookSourceName/.test(core), '⑨ ⭐⭐⭐ 提示词：书源 JSON 里任何字段都能改（含 bookSourceName / bookSourceUrl）');
  ok(/AISourceGuide\.text/.test(core) && /轻阅 Lite 书源适配规则/.test(core), '⑨ ⭐⭐⭐ 修源提示词带上「轻阅 Lite 书源适配规则」（AISourceGuide.text）');
  ok(/^import Foundation$/m.test(guide) && !/import (SwiftUI|UIKit)/.test(guide), '⑨ ⭐⭐ AISourceGuide 纯 Foundation 常量');
  ok(/@css:/.test(guide) && /@json:/.test(guide) && /@js:/.test(guide) && /\{\{key\}\}/.test(guide) && /##/.test(guide) && /class@attr/.test(guide), '⑨ ⭐⭐⭐ 规则速查含：前缀（@css/@json/@js）/ {{key}} / ## / class@attr');
  ok(/变量三槽/.test(guide) && /ruleToc\.chapterUrl/.test(guide) && /nextContentUrl/.test(guide) && /replaceRegex/.test(guide) && /jsLib/.test(guide) && /canReName/.test(guide), '⑨ ⭐⭐⭐ 规则速查含：变量三槽 / 关键字段 / 坑（nextContentUrl、replaceRegex、jsLib、canReName）');
  // ⚠️ 只替换第一处会漏（genSourceMessages 也带 AISourceGuide.text）⇒ 全量替换
  const mGuide = core.split('AISourceGuide.text').join('"（没带规则）"');
  ok(!/AISourceGuide\.text/.test(mGuide), '⑨ 变异：摘掉规则速查 ⇒ 上面那条会红');
  // ⚠️ 同上：两处提示词都有这句 ⇒ 全量替换
  const mNoJson = core.split('只输出一个 JSON 对象').join('随便回答');
  ok(!/只输出一个 JSON/.test(mNoJson), '⑨ 变异：提示词不要求 JSON ⇒ 上面那条会红');

  // ── AISourceFix：解析 + 应用（纯函数；JS 端口真值表）──
  ok(/struct AIFixPlan/.test(fixCore) && /struct AIFixChange/.test(fixCore), '⑨ ⭐⭐ AIFixPlan / AIFixChange 结构在');
  ok(/static func parsePlan\(_ answer: String\) -> AIFixPlan\?/.test(fixCore), '⑨ ⭐⭐⭐ parsePlan：从 AI 文本里抠 JSON');
  ok(/static func applyToRaw\(_ plan: AIFixPlan, raw: \[String: Any\]\) -> Result<\[String: Any\], AIFixError>/.test(fixCore), '⑨ ⭐⭐⭐ applyToRaw：按点路径写回书源 JSON');
  ok(!/allowedTops/.test(fixCore) && /return !parts\.contains\(where: \{ \$0\.isEmpty \}\)/.test(fixCore), '⑨ ⭐⭐⭐ 不再设字段白名单：任何字段都能改（只拒空段路径）');
  ok(/全有或全无/.test(fixCore) && /return \.success\(copy\)/.test(fixCore), '⑨ ⭐⭐ 全有或全无（一条不合法 ⇒ 整批不应用）');
  ok(/^import Foundation$/m.test(fixCore) && !/import (SwiftUI|UIKit)/.test(fixCore), '⑨ ⭐⭐ AISourceFix 纯 Foundation（沙盒 swiftc 能真编真跑）');

  // JS 端口（与 Swift 同构）——parsePlan / applyToRaw 真值表
  const BS = String.fromCharCode(92);
  function repairJSON(text) {
    let out = ''; let inString = false;
    const a = Array.from(String(text));
    for (let i = 0; i < a.length; i++) {
      const c = a[i];
      if (!inString) { out += c; if (c === '"') inString = true; continue; }
      if (c === '"') { out += '"'; inString = false; continue; }
      if (c === BS) {
        const n = a[i + 1];
        if (n === undefined) { out += BS + BS; continue; }
        if (n === 'u') {
          const h = a.slice(i + 2, i + 6);
          if (h.length === 4 && h.every((x) => /[0-9a-fA-F]/.test(x))) { out += BS + 'u' + h.join(''); i += 5; continue; }
          out += BS + BS; continue;
        }
        if (('"' + BS + '/bfnrt').includes(n)) { out += BS + n; i++; continue; }
        out += BS + BS; continue;
      }
      if (c === String.fromCharCode(10)) { out += BS + 'n'; continue; }
      if (c === String.fromCharCode(13)) { out += BS + 'r'; continue; }
      if (c === String.fromCharCode(9)) { out += BS + 't'; continue; }
      const code = c.codePointAt(0);
      if (code < 0x20) { out += BS + 'u' + code.toString(16).padStart(4, '0'); continue; }
      out += c;
    }
    return out;
  }
  function parsePlan(answer) {
    const t = String(answer || '').trim();
    const a = t.indexOf('{'), b = t.lastIndexOf('}');
    if (a < 0 || b < a) return null;
    let obj;
    const rawJson = t.slice(a, b + 1);
    try { obj = JSON.parse(rawJson); } catch (e) {
      try { obj = JSON.parse(repairJSON(rawJson)); } catch (e2) { return null; }
    }
    const compat = (obj && obj.compat && typeof obj.compat === 'object') ? obj.compat : {};
    const compatPre = String((compat.pre !== undefined ? compat.pre : obj.compatPre) || '');
    const compatPost = String((compat.post !== undefined ? compat.post : obj.compatPost) || '');
    const hasCompat = compatPre.trim() !== '' || compatPost.trim() !== '';
    if (!obj || (!Array.isArray(obj.changes) && !hasCompat)) return null;
    const changes = [];
    for (const it of (obj.changes || [])) {
      if (!it || typeof it.path !== 'string' || !it.path.trim() || it.value === undefined || it.value === null) return null;
      changes.push({ path: it.path.trim(), value: it.value });
    }
    return { reason: obj.reason || obj.diagnosis || '', note: obj.note || '', changes, compatPre, compatPost, hasCompat };
  }
  function allowedPath(p) {
    const parts = p.split('.');
    return parts.length > 0 && !parts.some(x => !x);
  }
  function applyToRaw(plan, raw) {
    const copy = JSON.parse(JSON.stringify(raw));
    for (const ch of plan.changes) {
      if (!ch.path.trim()) return { ok: false, err: 'emptyPath' };
      if (!allowedPath(ch.path)) return { ok: false, err: 'badPath:' + ch.path };
      const parts = ch.path.split('.');
      let node = copy;
      for (let i = 0; i < parts.length - 1; i++) {
        const k = parts[i];
        if (node[k] === undefined) node[k] = {};
        if (typeof node[k] !== 'object' || node[k] === null || Array.isArray(node[k])) return { ok: false, err: 'notAnObject' };
        node = node[k];
      }
      node[parts[parts.length - 1]] = ch.value;
    }
    return { ok: true, raw: copy };
  }
  const p1 = parsePlan('{"reason":"目录规则失效","changes":[{"path":"ruleToc.chapterList","value":"class.odd a"}]}');
  ok(p1 && p1.changes.length === 1 && p1.changes[0].path === 'ruleToc.chapterList' && p1.changes[0].value === 'class.odd a' && p1.reason === '目录规则失效', '⑨ ⭐⭐⭐ 端口：纯 JSON ⇒ plan（reason + change）');
  const p2 = parsePlan('好的，修改如下：\n\`\`\`json\n{"changes":[{"path":"ruleContent.content","value":"#content@html"}]}\n\`\`\`\n以上。');
  ok(p2 && p2.changes.length === 1 && p2.changes[0].path === 'ruleContent.content', '⑨ ⭐⭐⭐ 端口：代码块围栏 / 前后废话也能抠出 JSON');
  ok(parsePlan('我不知道') === null && parsePlan('{"reason":"x"}') === null && parsePlan('{"changes":[{"path":"ruleToc.chapterList"}]}') === null, '⑨ ⭐⭐ 端口：非 JSON / 没 changes / 缺 value ⇒ null');
  ok(parsePlan('{"reason":"没辙","changes":[]}').changes.length === 0, '⑨ ⭐ 端口：changes 空数组 = 合法（无需修改）');
  const r0 = { ruleToc: { chapterList: 'old' }, ruleContent: { content: 'old' } };
  const a1 = applyToRaw({ changes: [{ path: 'ruleToc.chapterList', value: 'new' }] }, r0);
  ok(a1.ok && a1.raw.ruleToc.chapterList === 'new' && a1.raw.ruleContent.content === 'old', '⑨ ⭐⭐⭐ 端口：ruleToc.chapterList 写回成功，别的字段不动');
  const a2 = applyToRaw({ changes: [{ path: 'ruleSearch.ruleUrl', value: 'https://x/search?q={{key}}' }, { path: 'header', value: '{"UA":"x"}' }] }, r0);
  ok(a2.ok && a2.raw.ruleSearch.ruleUrl.includes('{{key}}') && a2.raw.header === '{"UA":"x"}', '⑨ ⭐⭐ 端口：多段路径 + 顶层 header 也能写');
  const a3 = applyToRaw({ changes: [{ path: 'bookSourceName', value: '新名字' }] }, r0);
  ok(a3.ok && a3.raw.bookSourceName === '新名字', '⑨ ⭐⭐⭐ 端口：任何字段都能改（bookSourceName 也允许）');
  const a4 = applyToRaw({ changes: [{ path: 'ruleToc.chapterList', value: 'new' }, { path: 'ruleToc..bad', value: 'x' }] }, r0);
  ok(!a4.ok && r0.ruleToc.chapterList === 'old', '⑨ ⭐⭐⭐ 端口：全有或全无（第二条路径不合法 ⇒ 第一条也不生效）');
  const a6 = applyToRaw({ changes: [{ path: 'bookSourceUrl', value: 'https://new.example' }] }, r0);
  ok(a6.ok && a6.raw.bookSourceUrl === 'https://new.example', '⑨ ⭐⭐ 端口：bookSourceUrl 也能改（宿主负责删旧 key）');
  const a5 = applyToRaw({ changes: [{ path: 'ruleToc.chapterList', value: 'x' }] }, { ruleToc: 'not-an-object' });
  ok(!a5.ok && a5.err === 'notAnObject', '⑨ ⭐⭐ 端口：上一层不是对象 ⇒ 报错不硬改');
  // ⭐ 引擎规则库（compat）：AI 修源判定引擎缺 API 时输出 pre/post
  const c1 = parsePlan('{"reason":"引擎缺 Packages.android.os.Build","changes":[],"compat":{"pre":"G.Packages=G.Packages||{};G.Packages.android.os.Build={BRAND:1}","post":""}}');
  ok(c1 && c1.hasCompat && c1.changes.length === 0 && c1.compatPre.includes('Packages.android.os.Build') && c1.compatPost === '', '⑨ ⭐⭐⭐ 端口：AI 返回 compat.pre ⇒ 解析出 compatPre（changes 可空）');
  const c2 = parsePlan('{"reason":"缺 java.getThemeMode","compat":{"post":"java.getThemeMode=function(){return 0}"}}');
  ok(c2 && c2.hasCompat && c2.changes.length === 0 && c2.compatPost.includes('java.getThemeMode'), '⑨ ⭐⭐⭐ 端口：只给 compat（甚至连 changes 键都可省）⇒ 合法 plan');
  ok(parsePlan('{"reason":"x","changes":[],"compat":{"pre":" ","post":""}}').hasCompat === false, '⑨ ⭐ 端口：compat 空脚本 ⇒ hasCompat=false');
  // ⭐ 2026-12-25 真机：AI 回的 JSON 串里有 JS 正则反斜杠 d + 裸换行 ⇒ 严格解析失败
  const rawNL = String.fromCharCode(10);
  const nasty = '{"reason":"目录 0 章","changes":[{"path":"ruleToc.chapterList","value":"@js:var html=String(result);' + rawNL + 'var re=/' + BS + 'd+/;"}]}';
  let strictOk = true; try { JSON.parse(nasty); } catch (e) { strictOk = false; }
  ok(strictOk === false, '⑨ ⭐ 端口：带裸换行 + 反斜杠 d 的 AI JSON 严格解析确实失败（复现真机）');
  const fixed = parsePlan(nasty);
  ok(fixed && fixed.changes.length === 1 && fixed.changes[0].value.includes(BS + 'd') && fixed.changes[0].value.includes(rawNL), '⑨ ⭐⭐⭐ 端口：repairJSON 修裸换行 / 非法转义后 parsePlan 成功（保留反斜杠 d 与换行）');
  ok(/static func repairJSON\(_ text: String\) -> String/.test(fixCore) && /let fixed = repairJSON\(json\)/.test(fixCore), '⑨ ⭐⭐⭐ AISourceFix.parsePlan：严格解析失败 ⇒ repairJSON 兜底');
  ok(/let compatPre: String/.test(fixCore) && /let compatPost: String/.test(fixCore) && /var hasCompat: Bool/.test(fixCore) && /compatPre: String = "", compatPost: String = ""/.test(fixCore), '⑨ ⭐⭐⭐ AIFixPlan 带 compatPre / compatPost / hasCompat（SourcePatch 旧调用兼容默认值）');
  ok(/obj\["compat"\] as\? \[String: Any\]/.test(fixCore) && /compatPre = \(c\["pre"\] as\? String\)/.test(fixCore) && /compatPost = \(c\["post"\] as\? String\)/.test(fixCore), '⑨ ⭐⭐⭐ parsePlan 解析 compat { pre, post }');
  ok(/引擎规则库（compat，可选）/.test(core) && /\\"compat\\"/.test(core) && /compat\.pre/.test(core) && /compat\.post/.test(core) && /不要.*改书源 jsLib/.test(core), '⑨ ⭐⭐⭐ 提示词：引擎缺 API 优先写 compat.pre/post，不改书源 jsLib');
  ok(/六、引擎规则库（compat）/.test(guide) && /Packages\.android\.os\.Build/.test(guide) && /okhttpPost/.test(guide), '⑨ ⭐⭐ AISourceGuide 含「引擎规则库（compat）」速查');
  ok(/plan\.hasCompat/.test(fixSheet) && /compatPreview\("pre", plan\.compatPre\)/.test(fixSheet) && /compatPreview\("post", plan\.compatPost\)/.test(fixSheet), '⑨ ⭐⭐⭐ AIFixSheet 展示 compat.pre / compat.post 预览');
  ok(/SourceCompatCenter\.shared\.applyLocalCompat\(url: source\.bookSourceUrl/.test(fixSheet) && /SourceCompatLocalStore\.localEntry\(forURL: source\.bookSourceUrl\)/.test(fixSheet), '⑨ ⭐⭐⭐ 应用修改：compat ⇒ 写入本机引擎规则库（SourceCompatCenter.applyLocalCompat）');
  ok(/wroteCompat/.test(fixSheet) && /已应用：/.test(fixSheet) && /compat\.pre/.test(fixSheet) && /compat\.post/.test(fixSheet), '⑨ ⭐⭐ 应用反馈/修改记录：compat.pre / compat.post 也进 SourceFixHistory');
  ok(/SourceCompatLocalStore\.promptText\(forURL: source\.bookSourceUrl\)/.test(testView) && /本源当前的引擎规则库条目/.test(testView), '⑨ ⭐⭐⭐ AI 修源输入带「本源当前的引擎规则库条目」（远端 + 本机）');
  ok(/func applyLocalCompat\(url: String, pre: String, post: String/.test(read('QiReaderLite/Features/Sources/SourceCompatCenter.swift')), '⑨ ⭐⭐ SourceCompatCenter.applyLocalCompat 存在');


  // ── 面板：解析 → 列出修改 → 点「应用修改」→ 写回 store ──
  ok(/struct AIFixSheet: View/.test(fixSheet) && /AIClient\.ask\(messages: AIClient\.fixMessages\(log: input\), timeout: 180\)/.test(fixSheet), '⑨ ⭐⭐⭐ 面板里真调 AIClient.ask(fixMessages, timeout: 180)（全量诊断给长超时）');
  ok(/static func ask\(messages: \[\[String: String\]\], timeout: TimeInterval = 90\) async throws -> String/.test(core), '⑨ ⭐⭐ ask 默认超时 90s（原 60s 真机报「请求超时」）');
  ok(/timeout: 120/.test(summarySheet), '⑨ ⭐ 本章小结 120s');
  ok(/Label\("重试", systemImage: "arrow\.clockwise"\)/.test(fixSheet), '⑨ ⭐ 修源失败有「重试」按钮（不用关掉重开）');
  const mTo = fixSheet.replace('timeout: 180', 'timeout: 60');
  ok(!/AIClient\.ask\(messages: AIClient\.fixMessages\(log: input\), timeout: 180\)/.test(mTo), '⑨ 变异：修源超时改回 60 ⇒ 上面那条会红');
  ok(/plan = AISourceFix\.parsePlan\(r\)/.test(fixSheet), '⑨ ⭐⭐⭐ 回答用 parsePlan 解析成修改方案');
  ok(/@EnvironmentObject private var store: SourceStore/.test(fixSheet) && /store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(fixSheet), '⑨ ⭐⭐⭐ 应用修改 = store.importSources 写回书源（与编辑器保存同一条路）');
  ok(/AISourceFix\.applyToRaw\(plan, raw: base\)/.test(fixSheet) && /SourceRawArchive\.raw\(for: source\.bookSourceUrl\)/.test(fixSheet) && /BookSourceParser\.parse\(data, archive: false\)/.test(fixSheet), '⑨ ⭐⭐⭐ 写回基准 = 原始 JSON 存档；改完再解析 → 落盘');
  ok(/应用修改（写入书源）/.test(fixSheet) && /onApplied\?\(\)/.test(fixSheet) && /applyError/.test(fixSheet), '⑨ ⭐⭐ 「应用修改」按钮 + 写回回调 + 失败提示');
  ok(/if updated\.bookSourceUrl != source\.bookSourceUrl \{[\s\S]{0,120}?store\.remove\(ids: \[source\.bookSourceUrl\]\)/.test(fixSheet), '⑨ ⭐⭐ 连 bookSourceUrl 都改了 ⇒ 删旧 key（不多出一条源）');
  ok(/struct AIFixSheet: View/.test(fixSheet) && !/只给建议/.test(fixSheet), '⑨ ⭐ 面板文案已改成自动写回（不再是「只给建议」）');

  // ── 测书源页：完整诊断 + 按钮 + 本源的 sheet ──
  ok(/static func aiFixInput\(source: BookSource, report: SourceTestReport\?, scope: AIFixScope\?, logs: \[String\]\) -> String/.test(testView), '⑨ ⭐⭐⭐ 修源输入按【这个书源】生成（aiFixInput(source:report:scope:logs:)）');
  // ⭐ 2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」
  ok(/enum AIFixScope: String, CaseIterable, Identifiable \{[\s\S]{0,400}?case search, explore, detail, toc, content/.test(fixCore), '⑨ ⭐⭐⭐ AIFixScope：搜索 / 发现 / 详情 / 目录 / 正文 五个环节');
  ok(/case \.search: return "ruleSearch"[\s\S]{0,200}?case \.explore: return "ruleExplore"[\s\S]{0,200}?case \.detail: return "ruleBookInfo"[\s\S]{0,200}?case \.toc: return "ruleToc"[\s\S]{0,200}?case \.content: return "ruleContent"/.test(fixCore), '⑨ ⭐⭐⭐ 每个环节对应一条规则字段（ruleSearch/ruleExplore/ruleBookInfo/ruleToc/ruleContent）');
  ok(/if let scope \{[\s\S]{0,200}?本次要修的环节/.test(testView) && /scopeJSON\(source: source, scope: scope\)/.test(testView) && /pick\[scope\.ruleKey\]/.test(testView), '⑨ ⭐⭐⭐ 分环节输入：只带这一环的规则 + header（搜索再带 searchUrl、发现带 exploreUrl）');
  ok(/只修这一环/.test(testView) && /全部（整个书源都能修）/.test(testView), '⑨ ⭐⭐ 输入里写明「只修这一环」/「全部」');
  ok(/@State private var scope: AIFixScope\?/.test(fixSheet) && /ForEach\(AIFixScope\.allCases\)/.test(fixSheet) && /scopeChip\(nil, "全部"\)/.test(fixSheet), '⑨ ⭐⭐⭐ 面板顶部 chips：全部 + 搜索/发现/详情/目录/正文');
  ok(/static func failedScope\(_ report: SourceTestReport\?\) -> AIFixScope\?/.test(fixSheet) && /case \.discover: return \.explore/.test(fixSheet) && /_scope = State\(initialValue: AIFixSheet\.failedScope\(report\)\)/.test(fixSheet), '⑨ ⭐⭐⭐ 默认选中本次测试失败的那一环（没有 ⇒ 全部）');
  ok(/inputText = AIFixInput\.aiFixInput\(source: source, report: report, scope: scope, logs: logs\)/.test(fixSheet) && /scope = s[\s\S]{0,160}?started = false/.test(fixSheet), '⑨ ⭐⭐⭐ 切换环节 ⇒ 回到待开始（需再点「开始分析」）');
  ok(/@State private var started = false/.test(fixSheet) && /@State private var loading = false/.test(fixSheet) && /Label\("开始分析", systemImage: "play\.circle"\)/.test(fixSheet), '⑨ ⭐⭐⭐ 修源面板有「开始分析」按钮，loading 初值 false（不自动开跑）');
  ok(!/\.task \{ await run\(\) \}/.test(fixSheet) && /\.task \{[\s\S]{0,240}?SourceFixHistory\.records\(for: source\.bookSourceUrl\)/.test(fixSheet) && !/\.task \{[^}]*await run/.test(fixSheet), '⑨ ⭐⭐⭐ 进来不自动请求（.task 只读修改记录/历史轮数）');
  ok(/if !started \{/.test(fixSheet) && /started = true/.test(fixSheet), '⑨ ⭐⭐ 点开始才 started = true');
  const mStart = fixSheet.replace('Label("开始分析", systemImage: "play.circle")', 'Label("x", systemImage: "x")');
  ok(!/Label\("开始分析", systemImage: "play\.circle"\)/.test(mStart), '⑨ 变异：摘掉开始按钮 ⇒ 上面那条会红');
  ok(/本次要修的环节/.test(core) && /只修那一环/.test(core), '⑨ ⭐⭐ 提示词：材料写了环节就只修那一环');
  const mScope = fixSheet.replace('ForEach(AIFixScope.allCases)', '');
  ok(!/ForEach\(AIFixScope\.allCases\)/.test(mScope), '⑨ 变异：摘掉环节 chips ⇒ 上面那条会红');
  ok(/lines\.append\("名称：\\\(source\.name\)"\)/.test(testView) && /lines\.append\("地址：\\\(source\.bookSourceUrl\)"\)/.test(testView), '⑨ ⭐⭐⭐ 输入开头写着源名 + 地址（AI 知道在修哪个源）');
  ok(/SourceRawArchive\.raw\(for: source\.bookSourceUrl\)/.test(testView) && /书源完整 JSON/.test(testView), '⑨ ⭐⭐⭐ 输入带完整书源 JSON（原始存档优先）');
  ok(/report\.stageText\(\)/.test(testView) && /这个源还没跑过测试/.test(testView), '⑨ ⭐⭐ 输入带本源测试结果（stageText：只有环节报告；没测过也说明）');
  const fixInputBody = testView.slice(testView.indexOf('static func aiFixInput'), testView.indexOf('private static func scopeJSON'));
  ok(/logs\.joined\(separator: "\\n"\)/.test(fixInputBody) && !/fullLogText\(\)/.test(fixInputBody) && !/reportText\(\)/.test(fixInputBody), '⑨ ⭐⭐⭐ 只给当前书源的诊断：stageText + 本轮日志快照（不碰全局 fullLogText / reportText）');
  ok(/logs: viewModel\.logs\.map/.test(testView) && /let logs: \[String\]/.test(fixSheet), '⑨ ⭐⭐⭐ 本源日志快照：调试页把这一轮日志带进 AIFixSheet');
  ok(/logs: viewModel\.logs\.map/.test(testView) && /logs: logs/.test(fixSheet) && /let logs: \[String\]/.test(fixSheet), '⑨ ⭐⭐ 日志快照一路传进 AIFixSheet → aiFixInput');
  ok(/func stageText\(\) -> String/.test(runner), '⑨ ⭐⭐ SourceTestReport.stageText()：只有环节报告（不含日志）');
  const stageBody = runner.slice(runner.indexOf('func stageText()'), runner.indexOf('/// **复制测试报告**'));
  ok(!/fullLogText/.test(stageBody), '⑨ ⭐ stageText 里不拼全局日志');
  ok(!/suffix\(2500\)/.test(testView) && !/clip\(text, 900\)/.test(testView) && /logs\.isEmpty/.test(fixInputBody), '⑨ ⭐⭐ 不截断 + 没测过时说明「还没有本源日志」');
  ok(/@EnvironmentObject private var store: SourceStore/.test(testView) && /private var current: BookSource/.test(testView), '⑨ ⭐⭐ 测书源页认 store 的实时书源（写回后页面跟着变）');
  ok(/@State private var aiFix = false/.test(testView) && /aiFix = true/.test(testView) && /Label\("AI 修源", systemImage: "wand\.and\.stars"\)/.test(testView), '⑨ ⭐⭐⭐ 测书源工具栏有「AI 修源」按钮（打开面板现拍本源的完整诊断）');
  ok(/\.sheet\(isPresented: \$aiFix\)/.test(testView) && /AIFixSheet\(source: current, report: nil, logs: viewModel\.logs\.map/.test(testView) && /onApplied: \{[\s\S]{0,200}?clearLogs\(\)/.test(testView) && /\.environmentObject\(store\)/.test(testView), '⑨ ⭐⭐⭐ 弹 AIFixSheet：带本源 + 本源日志 + 写回后清旧日志 + 注入 store');
  ok(/viewModel\.startDebug\(\)/.test(testView) && /SourceDebugRunner\.run\(source: capturedSource, key: effectiveKey, onEvent: onEvent\)/.test(debugModel), '⑨ ⭐⭐ 调试页用 SourceDebugRunner 真跑（写回后页面跟着变）');
  ok(!/AI 修源/.test(logSheet) && !/AIFixSheet/.test(logSheet), '⑨ ⭐⭐⭐ 全局「引擎自检」页不再挂修源（挪回对应书源）');
  ok(!/AIConfig\.apiKey/.test(testView) && !/AIConfig\.apiKey/.test(fixSheet), '⑨ ⭐⭐⭐ 修源输入/面板里绝不带 API Key');

  // ⭐ 2026-12-25 用户：「修源要把修改记录加上，不然修改好几次同样的规则在来回改」
  ok(/struct AIFixRecord: Codable, Equatable/.test(history) && /enum SourceFixHistory/.test(history), '⑨ ⭐⭐⭐ AIFixRecord + SourceFixHistory 在');
  ok(/static let maxRecords = 20/.test(history) && /"ai\.fix\.history\."/.test(history) && /static func append\(_ record: AIFixRecord, for sourceURL: String\)/.test(history) && /static func records\(for sourceURL: String\) -> \[AIFixRecord\]/.test(history), '⑨ ⭐⭐ 每源最多 20 条、存 UserDefaults（ai.fix.history.<url>）、append/records');
  ok(/static func promptText\(for sourceURL: String, limit: Int = 8\) -> String/.test(history) && /别再来回改同一处/.test(history), '⑨ ⭐⭐⭐ 历史文本给 AI（最近 8 条，标注「别再来回改同一处」）');
  ok(/static func value\(at path: String, in raw: \[String: Any\]\) -> Any\?/.test(fixCore) && /static func displayText\(_ value: Any\?\) -> String/.test(fixCore) && /static func clipRecord\(_ s: String\) -> String/.test(fixCore), '⑨ ⭐⭐ 旧值读取 value(at:) + displayText + clipRecord');
  ok(/SourceFixHistory\.promptText\(for: source\.bookSourceUrl\)/.test(testView) && /之前的修改记录/.test(testView), '⑨ ⭐⭐⭐ 修源输入带上「之前的修改记录」');
  ok(/先看上次把哪个字段从什么改成了什么/.test(core) && /不要无理由把同一字段改回去/.test(core), '⑨ ⭐⭐⭐ 提示词：别来回改同一字段；回滚要说明上次改错在哪');
  ok(/let oldValues: \[String\] = plan\.changes\.map/.test(fixSheet) && /SourceFixHistory\.append\(AIFixRecord\(time: Date\(\)\.timeIntervalSince1970,/.test(fixSheet) && /scope: scope\?\.title \?\? "全部"/.test(fixSheet), '⑨ ⭐⭐⭐ 写回成功 ⇒ 记一条：时间 / 环节 / 原因 / 每条 path 旧值→新值');
  ok(/@State private var records: \[AIFixRecord\] = \[\]/.test(fixSheet) && /private var historyView: some View/.test(fixSheet) && /修改记录（/.test(fixSheet) && /records = SourceFixHistory\.records\(for: source\.bookSourceUrl\)/.test(fixSheet), '⑨ ⭐⭐ 面板显示修改记录 + 写回后刷新');
  // JS 端口：value(at:) 路径取值（与 Swift 同构）
  function getPath(raw, p) {
    let node = raw;
    for (const k of String(p).split('.')) {
      if (node === null || typeof node !== 'object' || Array.isArray(node) || !(k in node)) return undefined;
      node = node[k];
    }
    return node;
  }
  const hRaw = { ruleToc: { chapterList: 'old', list: { a: 1 } }, header: '{"UA":"x"}' };
  ok(getPath(hRaw, 'ruleToc.chapterList') === 'old', '⑨ ⭐⭐ 端口：value(at:) 取到旧值');
  ok(getPath(hRaw, 'ruleToc.list.a') === 1 && getPath(hRaw, 'header') === '{"UA":"x"}', '⑨ ⭐ 端口：嵌套 / 顶层都能取');
  ok(getPath(hRaw, 'ruleToc.nope') === undefined && getPath(hRaw, 'a.b.c') === undefined, '⑨ ⭐ 端口：不存在 ⇒ undefined（记录写「（空）」）');
  // 记录裁剪：只留最近 maxRecords 条
  const capRec = (arr) => (arr.length > 20 ? arr.slice(-20) : arr);
  ok(capRec(Array.from({ length: 25 }, (_, i) => i)).length === 20 && capRec(Array.from({ length: 25 }, (_, i) => i))[0] === 5, '⑨ ⭐ 端口：记录最多 20 条（留最近）');
  const mHist = testView.replace('SourceFixHistory.promptText(for: source.bookSourceUrl)', '');
  ok(!/SourceFixHistory\.promptText\(for: source\.bookSourceUrl\)/.test(mHist), '⑨ 变异：摘掉历史输入 ⇒ 上面那条会红');

  const mApply = fixSheet.replace('store.importSources(parsed.list, raws: parsed.raws)', '');
  ok(!/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(mApply), '⑨ 变异：摘掉写回 store ⇒ 上面那条会红');
  const mFull = testView.replace('logs.joined(separator: "\\n")', 'String(logs.joined(separator: "\\n").suffix(2500))');
  ok(/suffix\(2500\)/.test(mFull) && !/suffix\(2500\)/.test(testView), '⑨ 变异：日志改回截断 ⇒ 上面那条会红');
  const mLeak = testView.replace('lines.append(report.stageText())', 'lines.append(report.reportText())');
  ok(!/lines\.append\(report\.stageText\(\)\)/.test(mLeak), '⑨ 变异：改用 reportText（带全局日志）⇒ 上面那条会红');
  const mGuard = fixCore.replace('guard isAllowedPath(path) else { return .failure(.badPath(path)) }', '');
  ok(!/guard isAllowedPath\(path\) else \{ return \.failure\(\.badPath\(path\)\) \}/.test(mGuard), '⑨ 变异：拿掉路径守卫 ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
