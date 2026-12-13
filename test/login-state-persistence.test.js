#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录态写回 = 柴阅语义（整份写穿）+ 登录 op 必须串行**（2026-12-03）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/login-state-persistence.test.js
 *
 * ★ 用户：「我要的就是只剩门面」⇒ 保守合并（本地赢）**删掉** ⇒ 回归柴阅的整份写穿 ⭐⭐⭐
 *   ⇒ 换令牌立刻生效 / logout 真正生效（★ 以前都不生效 ⇒ 可能是「重启后掉登录」的帮凶）⭐⭐⭐
 *   ⇒ 那并发导致的「旧快照盖新值」靠什么防？⇒ **`LoginOpQueue`：登录 op 串行** ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.join(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };
const read = (p) => (fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '');

const svc = read(path.join(ROOT, 'QiReaderLite/Core/SourceService.swift'));
const queue = read(path.join(ROOT, 'QiReaderLite/Core/LoginOpQueue.swift'));
const merge = read(path.join(ROOT, 'QiReaderLite/Core/SourceStateMerge.swift'));
const vars = read(path.join(ROOT, 'QiReaderLite/Core/SourceVariables.swift'));

console.log('\n── ① 登录 op 必须串行（★ 取代保守合并的真正防线）──');
ok(/actor LoginOpQueue/.test(queue), '① 有 LoginOpQueue（actor 串行队列）');
ok(/private var tail: Task<Void, Never>\?/.test(queue) && /await previous\?\.value/.test(queue),
   '① 队列保证「前一个彻底结束才跑下一个」');
ok(/serializedOps/.test(svc), '① SourceService 有 serializedOps 名单');
for (const op of ['loginRows', 'loginViewNames', 'loginSubmit', 'loginLogout', 'loginProbe']) {
  ok(svc.indexOf('"' + op + '"') >= 0, '① ' + op + ' 在串行名单里');
}
ok(/if Self\.serializedOps\.contains\(op\) \{[\s\S]{0,160}LoginOpQueue\.shared\.run/.test(svc),
   '① ⭐ call 里【真的按名单判断】走队列（★ 变异 A：改成 if false 必须被抓）');
// ⚠️ 2026-12-13：login 改走 invokeAsync（信号量阻塞落在 GCD 线程 ⇒ 不占 Swift 协作池）⇒ 两种都认
ok(/LoginOpQueue\.shared\.run \{[\s\S]{0,200}invoke(?:Async)?\("login"/.test(svc), '① ⭐ login（用户点按钮那个）也走队列');

console.log('\n── ② 合并 = 柴阅语义（整份写穿）──');
ok(/static func mergeMapPreservingLocal[\s\S]{0,600}?incoming\n    \}/.test(merge),
   '② ⭐ mergeMapPreservingLocal 直接返回 incoming（整份写穿）');
ok(!/if let cur = local\[k\]/.test(merge), '② 不再有「本地赢」的按键级判断');
ok(!/looksLikeCredentialKey/.test(merge), '② 凭据键判定已删（凭据补写早删了）');
ok(/setLoginInfoJSON\(json\.isEmpty \? "\{\}" : json/.test(vars),
   '② ⭐ loginInfo 整份写（空也照写 ⇒ logout 生效）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);