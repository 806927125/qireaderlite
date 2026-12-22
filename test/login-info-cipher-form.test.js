#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：loginInfo 槽物理形态 = 单密文**（2026-12-17 · build905）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/login-info-cipher-form.test.js
 *
 * ★ 用户真机：「登录不掉了，但是 token 那栏会掉」（qimo 源 loginUi 的 Token(password) 栏重启丢）
 * ★ 根因链（三条路径把物理槽写成三种形态）：
 *   ① setLoginInfoJSON ⇒ 加密一次（单密文 = 柴阅规范）
 *   ② 旧 setLoginInfoValue ⇒ 直写明文 JSON
 *   ③ 旧 readSlot(.loginInfo) 给引擎【明文】⇒ 柴阅 SourceState.loginInfo 再 AES 解失败 ⇒ nil
 *      ⇒ loginInfoMap() 派生 loginUi 默认 {Token:""} 并写回 ⇒ 引擎加密 + 门面再加密 ⇒ 双密文
 *      ⇒ 用户 Token 被空值覆盖；UI loginInfo(for:) 解原始密文失败 ⇒ [:]（面板 0 项）
 * ★ 正解（本门禁钉死）：
 *   · 物理层永远【单密文】；读到明文/双密文 ⇒ 就地归一（升级自愈）
 *   · readSlot 给引擎【原始密文】（引擎自解）；writeSlot 先把引擎密文解成明文再写穿（门面加密一次）
 *   · loginInfo(for:) 经 loginInfoJSON（解密后）解析；setLoginInfoValue 走 setLoginInfoJSON（加密）
 *   · makeStore 仍不注入加解密闭包（适配器透传 ⇒ 不双重）
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.join(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const vars = read('QiReaderLite/Core/SourceVariables.swift');
const runtime = read('QiReaderLite/Core/ChaiyueRuntime.swift');
const store = read('LegadoEngine/Sources/LegadoEngine/ChaiyueKeyValueStore.swift');
const session = read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');

// 取某个函数体（到下一个同缩进 static func / func 为止）
const fnBody = (txt, name) => {
  const i = txt.indexOf(`static func ${name}(`);
  if (i < 0) return '';
  const seg = txt.slice(i, i + 4000);
  const end = seg.search(/\n    (?:@discardableResult\n    )?static func /);
  return end > 0 ? seg.slice(0, end) : seg;
};
const caseBody = (txt, fn, slot) => {
  const f = fnBody(txt, fn) || txt.slice(txt.indexOf(`static func ${fn}(`));
  const i = f.indexOf(`case .${slot}(`);
  if (i < 0) return '';
  const rest = f.slice(i);
  const end = rest.slice(1).search(/\n        case /);
  return end > 0 ? rest.slice(0, end + 1) : rest;
};

console.log('\n── ① 门面：物理槽归一为单密文 ──');
const norm = fnBody(vars, 'normalizeLoginInfoIfNeeded');
const stored = fnBody(vars, 'loginInfoStored');
const json = fnBody(vars, 'loginInfoJSON');
ok(/static func isPlainLoginJSON/.test(vars), '① 有 isPlainLoginJSON（明文判定）');
const plainFn = fnBody(vars, 'isPlainLoginJSON');
ok(/hasPrefix\("\{"\)/.test(plainFn) && /JSONSerialization\.jsonObject/.test(plainFn),
   '① 明文判定 = `{` 开头 + JSON 可解（Base64 密文不会命中）');
ok(norm.length > 0, '① 有 normalizeLoginInfoIfNeeded');
ok(/if isPlainLoginJSON\(stored\) \{[\s\S]{0,200}loginInfoEncrypt\(stored\)/.test(norm),
   '① ⭐ 明文形态 ⇒ 补加密一次（旧 setLoginInfoValue 直写的明文自愈）');
ok(/let once = loginInfoDecrypt\(stored\)/.test(norm) && /if isPlainLoginJSON\(once\) \{ return \}/.test(norm),
   '① ⭐ 单密文（解一次即明文）⇒ 不动（规范形态不反复重写）');
ok(/let twice = loginInfoDecrypt\(once\)/.test(norm) && /loginInfoEncrypt\(twice\)/.test(norm),
   '① ⭐ 双密文 ⇒ 剥到明文再加密一次（★ 不是把 once 再加密 ⇒ 那还是双密文）');
ok(/guard isPlainLoginJSON\(twice\) else \{ return \}/.test(norm),
   '① 解不出的陌生形态 ⇒ 保守不动（不许乱清用户数据）');
ok(/migrateLegacyVarsIfNeeded\(for: sourceUrl\)/.test(stored) && /normalizeLoginInfoIfNeeded\(for: sourceUrl\)/.test(stored),
   '① loginInfoStored 先迁移 + 归一');
// ⚠️ 2026-07-22：登录信息搬 Keychain ⇒ 读取改走 readLoginRaw 门面（**形态不变**：仍是原始密文）⭐⭐⭐
ok(/return readLoginRaw\(sourceUrl\) \?\? ""/.test(stored)
   && !/loginInfoDecrypt/.test(stored)
   && !/loginInfoDecrypt/.test(fnBody(vars, 'readLoginRaw')),
   '① ⭐ loginInfoStored 返回【原始密文】（绝不解密 ⇒ 给引擎的就是柴阅要的形态）');
ok(/let stored = loginInfoStored\(for: sourceUrl\)/.test(json) && /return loginInfoDecrypt\(stored\)/.test(json),
   '① loginInfoJSON = 归一后的密文解【一次】（UI 拿明文）');

console.log('\n── ② 门面：读写都走加密通道 ──');
const liFn = fnBody(vars, 'loginInfo');
ok(/let raw = loginInfoJSON\(for: sourceUrl\)/.test(liFn) && !/UserDefaults\.standard\.string\(forKey: loginPrefix/.test(liFn),
   '① ⭐ loginInfo(for:) 经 loginInfoJSON（解密后）解析（★ 直接解原始串 = 真机密文恒 [:]）');
const setVal = fnBody(vars, 'setLoginInfoValue');
ok(/setLoginInfoJSON\(json, for: sourceUrl\)/.test(setVal) && !/UserDefaults\.standard\.set\(json/.test(setVal),
   '① ⭐ setLoginInfoValue 走 setLoginInfoJSON（加密落盘 ⇒ 不再直写明文）');
// ⚠️ 2026-07-22：落盘改走 writeLoginRaw 门面（Keychain 优先）⇒ 仍是【加密一次】⭐⭐⭐
ok(/writeLoginRaw\(loginInfoEncrypt\(json\), sourceUrl\)/.test(fnBody(vars, 'setLoginInfoJSON')),
   '① setLoginInfoJSON 仍加密一次落盘（单密文的唯一写入口）');
ok(/setLoginInfoJSON\(json\.isEmpty \? "\{\}" : json/.test(vars),
   '① mergeLoginInfoJSON 整份写穿语义不变（logout 仍生效）');

console.log('\n── ③ 适配器：读透传密文 / 写先解再写穿 ──');
const rd = caseBody(runtime, 'readSlot', 'loginInfo');
const wr = caseBody(runtime, 'writeSlot', 'loginInfo');
ok(/SourceVariables\.loginInfoStored\(for: sourceKey\)/.test(rd) && !/SourceVariables\.loginInfoJSON/.test(rd),
   '③ ⭐ readSlot(.loginInfo) 给引擎【原始单密文】（★ 给明文 = 引擎解失败 = 默认值覆盖 Token）');
ok(/mergeLoginInfoJSON\(value\.map \{ loginInfoFromChaiyue\(\$0\) \} \?\? "", for: sourceKey\)/.test(wr),
   '③ ⭐ writeSlot(.loginInfo) 引擎密文先解成明文再写穿（门面加密一次 ⇒ 单密文）');
ok(!/loginInfoToChaiyue\s*:/.test(runtime) && !/loginInfoFromChaiyue\s*:/.test(runtime),
   '③ ⭐ makeStore 仍不注入加解密闭包（适配器透传 ⇒ 引擎侧不双重加解密）');

console.log('\n── ④ 引擎侧契约（单密文形态的前提）──');
const getter = session.slice(session.indexOf('var loginInfo: String?'), session.indexOf('func put(_ k:'));
ok(/cache\.get\("userInfo_/.test(getter) && /crypto\.decryptString\(stored\)/.test(getter),
   '④ 柴阅 SourceState.loginInfo getter 自己解密（⇒ store 必须给它密文）');
ok(/crypto\.encryptData/.test(getter) && /cache\.put\("userInfo_/.test(getter),
   '④ 柴阅 setter 自己加密（⇒ writeSlot 收到的是密文 ⇒ 必须先解再写穿）');
ok(/loginInfoToChaiyue\(raw\)/.test(store) && /pure\.map \{ loginInfoFromChaiyue\(\$0\) \}/.test(store),
   '④ 适配器 string/set 的转换钩子仍在（默认透传 ⇒ 由门面/引擎各管一层）');

console.log('\n── ⑤ 变异对照（改坏 ⇒ 必须红）──');
const pins = [
  (v, r) => /SourceVariables\.loginInfoStored\(for: sourceKey\)/.test(caseBody(r, 'readSlot', 'loginInfo')),
  (v, r) => /mergeLoginInfoJSON\(value\.map \{ loginInfoFromChaiyue\(\$0\) \} \?\? "", for: sourceKey\)/.test(caseBody(r, 'writeSlot', 'loginInfo')),
  (v, r) => /let raw = loginInfoJSON\(for: sourceUrl\)/.test(fnBody(v, 'loginInfo')),
  (v, r) => /setLoginInfoJSON\(json, for: sourceUrl\)/.test(fnBody(v, 'setLoginInfoValue'))
            && !/UserDefaults\.standard\.set\(json/.test(fnBody(v, 'setLoginInfoValue')),
  (v, r) => /loginInfoEncrypt\(twice\)/.test(fnBody(v, 'normalizeLoginInfoIfNeeded')),
  (v, r) => !/loginInfoDecrypt/.test(fnBody(v, 'loginInfoStored')),
  (v, r) => !/loginInfoToChaiyue\s*:/.test(r) && !/loginInfoFromChaiyue\s*:/.test(r),
  (v, r) => /let stored = loginInfoStored\(for: sourceUrl\)/.test(fnBody(v, 'loginInfoJSON')),
];
const mutants = [
  ['readSlot 改回给引擎明文（★ Token 被默认值覆盖的真凶）',
    () => [vars, runtime.replace('SourceVariables.loginInfoStored(for: sourceKey)', 'SourceVariables.loginInfoJSON(for: sourceKey)')]],
  ['writeSlot 不解密直接写穿（★ 双密文真凶）',
    () => [vars, runtime.replace('mergeLoginInfoJSON(value.map { loginInfoFromChaiyue($0) } ?? "", for: sourceKey)', 'mergeLoginInfoJSON(value ?? "", for: sourceKey)')]],
  ['loginInfo(for:) 改回直接解原始串（真机恒 [:]）',
    () => [vars.replace('let raw = loginInfoJSON(for: sourceUrl)', 'let raw = UserDefaults.standard.string(forKey: loginPrefix + sourceUrl) ?? ""'), runtime]],
  ['setLoginInfoValue 改回直写明文',
    () => [vars.replace('setLoginInfoJSON(json, for: sourceUrl)', 'UserDefaults.standard.set(json, forKey: loginPrefix + sourceUrl)'), runtime]],
  ['双密文归一时把 once 再加密（还是双密文）',
    () => [vars.replace('loginInfoEncrypt(twice)', 'loginInfoEncrypt(once)'), runtime]],
  ['loginInfoStored 顺手解密（引擎又拿到明文）',
    () => [vars.replace('return readLoginRaw(sourceUrl) ?? ""', 'return loginInfoDecrypt(readLoginRaw(sourceUrl) ?? "")'), runtime]],
  ['makeStore 注入加解密闭包（双重加解密回归）',
    () => [vars, runtime.replace('readSlot: { readSlot($0) },', 'readSlot: { readSlot($0) },\n            loginInfoFromChaiyue: { loginInfoFromChaiyue($0) },')]],
  ['loginInfoJSON 绕过归一（明文/双密文永不自愈）',
    () => [vars.replace('let stored = loginInfoStored(for: sourceUrl)', 'let stored = UserDefaults.standard.string(forKey: loginPrefix + sourceUrl) ?? ""'), runtime]],
];
for (const [name, fn] of mutants) {
  const [mv, mr] = fn();
  ok(mv !== vars || mr !== runtime, `变异「${name}」：锚点命中`);
  const caught = pins.some((p) => p(vars, runtime) && !p(mv, mr));
  ok(caught, `★ 变异「${name}」⇒ 被抓住`);
}

console.log('\n── ⑥ 表单值回灌登录信息（build906 · Token 两槽不同步自愈）──');
const status = read('QiReaderLite/Core/LoginStatus.swift');
const backfill = fnBody(vars, 'backfillLoginFormIntoLoginInfo');
ok(backfill.length > 0, '⑥ 有 backfillLoginFormIntoLoginInfo');
ok(/let form = loginFormValues\(for: sourceUrl\)/.test(backfill),
   '⑥ 回灌源头 = sourceform 槽（用户填的明文持久值）');
ok(/if \(map\[k\] \?\? ""\)\.isEmpty \{ map\[k\] = v; changed = true \}/.test(backfill),
   '⑥ ⭐ 只补【空/缺键】（绝不覆盖引擎已有的非空值 ⇒ 站方 token/uid 不动）');
ok(/for \(k, v\) in form where !k\.isEmpty && !v\.isEmpty/.test(backfill),
   '⑥ 只用表单里【非空】的值回灌（空值不填 ⇒ 不会拿空盖非空）');
ok(/writeLoginRaw\(loginInfoEncrypt\(json\), sourceUrl\)/.test(backfill),
   '⑥ 回灌后加密一次落盘（单密文形态不破坏）');
ok(/backfillLoginFormIntoLoginInfo\(for: sourceUrl\)/.test(stored),
   '⑥ ⭐ loginInfoStored 读时真的调回灌（引擎读到的就是补好的 Token）');
ok(/loginMap\["Token"\]/.test(status) && /formMap\["Token"\]/.test(status),
   '⑥ ⭐ 探针认 Token 键（不再只查 邮箱/密钥 ⇒ Token 源不再假报「本地登录信息（空）」）');
ok(/loginMap\.keys\.sorted\(\)\.joined/.test(status),
   '⑥ 探针列出登录信息槽真实键（两槽是否同步一眼可见）');

const pins6 = [
  (v) => /if \(map\[k\] \?\? ""\)\.isEmpty \{ map\[k\] = v; changed = true \}/.test(fnBody(v, 'backfillLoginFormIntoLoginInfo')),
  (v) => /backfillLoginFormIntoLoginInfo\(for: sourceUrl\)/.test(fnBody(v, 'loginInfoStored')),
  (v) => /for \(k, v\) in form where !k\.isEmpty && !v\.isEmpty/.test(fnBody(v, 'backfillLoginFormIntoLoginInfo')),
];
const mutants6 = [
  ['回灌改成无条件覆盖（站方非空 token 被表单旧值吃掉）',
    () => vars.replace('if (map[k] ?? "").isEmpty { map[k] = v; changed = true }', 'map[k] = v; changed = true')],
  ['loginInfoStored 不调回灌（Token 两槽永不同步）',
    () => vars.replace('        backfillLoginFormIntoLoginInfo(for: sourceUrl)\n', '')],
  ['回灌连空值也填（拿空盖非空 ⇒ Token 被清）',
    () => vars.replace('for (k, v) in form where !k.isEmpty && !v.isEmpty', 'for (k, v) in form')],
];
for (const [name, fn] of mutants6) {
  const mv = fn();
  ok(mv !== vars, `变异「${name}」：锚点命中`);
  ok(pins6.some((p) => p(vars) && !p(mv)), `★ 变异「${name}」⇒ 被抓住`);
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);