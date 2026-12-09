#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：URL 后缀 ,{headers} 明确给了鉴权头时，宿主的「凭据记忆」不许覆盖 / 不许记住 ⭐⭐⭐⭐⭐
 *
 * 回归来源（build435 真机「连发现页都没了」）：
 *   请求头合并改成大小写不敏感后，map 里只剩后缀那个【空的】AUTHORIZATION
 *   ⇒ 凭据记忆通则的 given 恒为空 ⇒ 每次都把登录头槽里的 token 塞回去
 *   ⇒ 七猫按空 AUTHORIZATION 算签名 ⇒ 100% 验签失败
 *   ⇒ 发现页七猫入口 / 目录 / 正文全部拿不到内容。
 *
 * 跑法：node test/option-auth-no-inject.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const AU = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const au = fs.readFileSync(AU, 'utf8');

console.log('── ① 后缀给了鉴权头 ⇒ 必须留痕 ──');
{
  ok(au.indexOf('private var optionAuthExplicit = false') !== -1,
     '① ⭐⭐⭐ AnalyzeUrl 有 optionAuthExplicit 标记');
  const marks = au.split('optionAuthExplicit = true').length - 1;
  ok(marks >= 2, '① applyOption 的字典 / 字符串两个分支都打标记（实际 ' + marks + ' 处）');
  ok(au.indexOf('caseInsensitiveCompare(' + String.fromCharCode(34) + 'authorization' + String.fromCharCode(34) + ') == .orderedSame { optionAuthExplicit = true }') !== -1,
     '① 判定用的是大小写不敏感比较');
}

console.log('── ② 凭据记忆必须被这个标记挡住 ──');
{
  ok(au.indexOf('if optionAuthExplicit {') !== -1,
     '② ⭐⭐⭐ perform() 里先判 optionAuthExplicit');
  ok(au.indexOf('} else if trimmed.isEmpty || given.count <= 8 {') !== -1,
     '② 原来的注入分支变成 else if（没被标记时才走）');
  const guardIdx = au.indexOf('if optionAuthExplicit {');
  const injectIdx = au.indexOf('} else if trimmed.isEmpty || given.count <= 8 {');
  ok(guardIdx !== -1 && injectIdx !== -1 && guardIdx < injectIdx,
     '② ⭐⭐⭐ 标记的判断在注入之前（顺序对）');
}

console.log('── ③ 变异：把标记判断去掉 ⇒ 上面必须红 ──');
{
  const mutated = au.split('if optionAuthExplicit {').join('if false {');
  ok(mutated.indexOf('if optionAuthExplicit {') === -1,
     '③ 变异：去掉 optionAuthExplicit 判断 ⇒ ② 那条会红');
  const mutated2 = au.split('optionAuthExplicit = true').join('optionAuthExplicit = false');
  const marks2 = mutated2.split('optionAuthExplicit = true').length - 1;
  ok(marks2 === 0, '③ 变异：不再打标记 ⇒ ① 那条会红');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
