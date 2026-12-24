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
 *   ⑨ 场景三：AI 修源（**对应书源**的测书源页 → aiFixInput(source:report:) → AIFixSheet）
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
const testView = read('QiReaderLite/Features/Sources/SourceTestView.swift');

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
  const mNoKey = core.replace('guard !key.isEmpty else { throw AIError.noKey }', '');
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
  ok(/struct AISummarySheet: View/.test(summarySheet) && /AIClient\.ask\(messages: AIClient\.summaryMessages\(text: ask\.text, book: ask\.book, chapter: ask\.chapter\)\)/.test(summarySheet), '⑧ ⭐⭐⭐ 面板里真调 AIClient.ask(summaryMessages)');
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

console.log('\n── ⑨ 场景三：AI 修源（**对应书源**的「测书源」页 → AIFixSheet）──');
{
  ok(/static let maxFixChars = 8000/.test(core), '⑨ ⭐⭐⭐ 修源输入上限 8000 字');
  ok(/static func fixMessages\(log: String\) -> \[\[String: String\]\]/.test(core), '⑨ ⭐ 修源提示词函数签名');
  ok(/if t\.count > maxFixChars \{ t = "…（前文已截断）\\n" \+ String\(t\.suffix\(maxFixChars\)\) \}/.test(core), '⑨ ⭐⭐⭐ 超长留尾巴截断（最新报错一定在内）');
  ok(/ruleSearch/.test(core) && /ruleToc\.chapterList/.test(core) && /ruleContent\.content/.test(core), '⑨ ⭐⭐ 提示词点名规则字段（ruleSearch / ruleToc / ruleContent）');
  ok(/不超过 300 字/.test(core) && /只针对这个书源/.test(core) && /测试结果/.test(core), '⑨ ⭐⭐⭐ 提示词：只针对这个书源 / 对照测试结果 / ≤300 字');
  const mFixCut = core.replace('if t.count > maxFixChars { t = "…（前文已截断）\\n" + String(t.suffix(maxFixChars)) }', '');
  ok(!/String\(t\.suffix\(maxFixChars\)\)/.test(mFixCut), '⑨ 变异：去掉留尾截断 ⇒ 上面那条会红');
  ok(/struct AIFixSheet: View/.test(fixSheet) && /AIClient\.ask\(messages: AIClient\.fixMessages\(log: input\)\)/.test(fixSheet), '⑨ ⭐⭐⭐ 面板里真调 AIClient.ask(fixMessages)');
  // ⭐⭐⭐ 2026-12-24 用户：「修源应该在这个书源里」⇒ 入口在【对应书源】的测书源页（不再是全局引擎自检）
  ok(/static func aiFixInput\(source: BookSource, report: SourceTestReport\?\) -> String/.test(testView), '⑨ ⭐⭐⭐ 修源输入按【这个书源】生成（aiFixInput(source:report:)）');
  ok(/lines\.append\("名称：\\\(source\.name\)"\)/.test(testView) && /lines\.append\("地址：\\\(source\.bookSourceUrl\)"\)/.test(testView), '⑨ ⭐⭐⭐ 输入开头写着源名 + 地址（AI 知道在修哪个源）');
  ok(/report\.reportText\(\)/.test(testView) && /这个源还没跑过测试/.test(testView), '⑨ ⭐⭐ 输入带本源测试结果（没测过也说明）');
  ok(/for item in codeKeys/.test(testView) && /ruleJSON\(source, item\.key\)/.test(testView) && /clip\(text, 900\)/.test(testView), '⑨ ⭐⭐⭐ 输入带本源五段规则（每段截断 900 字）');
  ok(/String\(log\.suffix\(2500\)\)/.test(testView), '⑨ ⭐⭐ 日志只留最后 2500 字（总量压 ≤8000）');
  ok(/@State private var aiFix = false/.test(testView) && /aiFixText = Self\.aiFixInput\(source: source, report: report\)/.test(testView) && /Label\("AI 修源", systemImage: "wand\.and\.stars"\)/.test(testView), '⑨ ⭐⭐⭐ 测书源工具栏有「AI 修源」按钮（点击时拍本源信息）');
  ok(/\.sheet\(isPresented: \$aiFix\)/.test(testView) && /AIFixSheet\(input: aiFixText\)/.test(testView), '⑨ ⭐⭐⭐ 点了弹 AIFixSheet（输入 = 拍下来的 aiFixInput）');
  ok(!/AI 修源/.test(logSheet) && !/AIFixSheet/.test(logSheet), '⑨ ⭐⭐⭐ 全局「引擎自检」页不再挂修源（挪回对应书源）');
  ok(!/AIConfig\.apiKey/.test(testView) && !/AIConfig\.apiKey/.test(fixSheet), '⑨ ⭐⭐⭐ 修源输入/面板里绝不带 API Key');
  const mFix = testView.replace('AIFixSheet(input: aiFixText)', 'EmptyView()');
  ok(!/AIFixSheet\(input: aiFixText\)/.test(mFix), '⑨ 变异：摘掉面板 ⇒ 上面那条会红');
  const mSrc = testView.replace('lines.append("名称：\\(source.name)")', '');
  ok(!/lines\.append\("名称：\\\(source\.name\)"\)/.test(mSrc), '⑨ 变异：输入不写源名 ⇒ 上面那条会红');
  const cutF = (t) => (t.length > 8000 ? t.slice(-8000) : t);
  ok(cutF('a'.repeat(5000) + 'ERROR_TAIL').slice(-10) === 'ERROR_TAIL' && cutF('x'.repeat(9000)).length === 8000, '⑨ ⭐⭐ 端口：留尾截断 9000 ⇒ 8000 且保住最新报错');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
