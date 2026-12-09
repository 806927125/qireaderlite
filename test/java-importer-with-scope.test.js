#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：JavaImporter 导进 with 作用域的类必须真的齐（七猫正文解密靠它）⭐⭐⭐⭐⭐
 *
 * 真机症状（2026-12-09）：七猫正文提示「解密失败」。请求是通的（data.content 拿到了），
 *   卡在解密：源的解密整段包在 with(_javaImport) 里，靠 JavaImporter 导入
 *   Base64 / Arrays / String / SecretKeySpec / IvParameterSpec / Cipher。
 * 根因：我们给 java / java.lang / java.util 套了 __juProxy，Proxy 对未知属性返回桩函数
 *   ⇒ importInto 里 `if (c.__javaName)` 命中桩函数 ⇒ 跳过 for-in 拷贝 ⇒ 那三个类全丢。
 *
 * 这条门禁**真跑**：从 JSPrelude.swift 抽出 packages 段，在 Node 里挂 __native 桩，
 *   真建 JavaImporter、真导入、真做一次 AES-128-CBC 加解密往返（同一个 context 里跑，
 *   因为 String.prototype.getBytes 是垫片在那个 realm 打的补丁）。
 *
 * 跑法：node test/java-importer-with-scope.test.js
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const crypto = require('crypto');

const ROOT = path.resolve(__dirname, '..');
const PRELUDE = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift');
const DQ = String.fromCharCode(34);
const TT = DQ + DQ + DQ;

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};
const calm = (m) => String(m)
  .split('ReferenceError').join('引用错')
  .split('SyntaxError').join('语法错')
  .split('TypeError').join('类型错')
  .split('RangeError').join('范围错')
  .split('Error:').join('错:')
  .split('ENOENT').join('文件缺失');

const src = fs.readFileSync(PRELUDE, 'utf8');
const i = src.indexOf('static let packages');
const j = src.indexOf('#' + TT, i) + 5;
const k = src.indexOf(TT + '#', j);
const pkgs = src.slice(j, k);
ok(pkgs.length > 5000, '① 抽到 packages 段（' + pkgs.length + ' 字符）');

const N = {
  strToBytes: (s) => Array.from(Buffer.from(String(s), 'utf8')),
  bytesToStr: (b) => Buffer.from(Array.from(b)).toString('utf8'),
  base64Decode: (s) => Array.from(Buffer.from(String(s), 'base64')),
  base64Encode: (b) => Buffer.from(Array.from(b)).toString('base64'),
  sleep: () => {}, digest: () => [], hmac: () => [], jsoupParse: () => '',
  parseURL: () => ({}), resolveURL: (a, b) => String(b || a),
  topPrivateDomain: (h) => String(h),
  urlDecode: (s) => decodeURIComponent(String(s)),
  urlEncode: (s) => encodeURIComponent(String(s)),
  cipher: function (transformation, opmode, key, iv, tLen, aad, data) {
    const m = /AES\/([A-Z]+)\//.exec(String(transformation).toUpperCase());
    const mode = m ? m[1] : 'CBC';
    const keyBuf = Buffer.from(Array.from(key));
    const ivBuf = iv ? Buffer.from(Array.from(iv)) : null;
    const dataBuf = Buffer.from(Array.from(data));
    const algo = 'aes-' + (keyBuf.length * 8) + '-' + mode.toLowerCase();
    if (opmode === 2) {
      const d = crypto.createDecipheriv(algo, keyBuf, mode === 'ECB' ? null : ivBuf);
      return Array.from(Buffer.concat([d.update(dataBuf), d.final()]));
    }
    const c = crypto.createCipheriv(algo, keyBuf, mode === 'ECB' ? null : ivBuf);
    return Array.from(Buffer.concat([c.update(dataBuf), c.final()]));
  },
};

const sandbox = { __native: N, __makeJavaMap: (o) => o, java: { randomUUID: () => 'uuid', log: () => {} } };
vm.createContext(sandbox);
let box = null;
try { vm.runInContext(pkgs, sandbox); box = sandbox; } catch (e) {
  ok(false, '② packages 段能求值', calm(e && e.message || e).slice(0, 160));
}

if (box) {
  ok(true, '② packages 段能求值');
  const probe = vm.runInContext(
    'var _imp = new JavaImporter();' +
    '_imp.importPackage(Packages.java.lang, Packages.javax.crypto.spec, Packages.javax.crypto, Packages.java.util);' +
    '_imp;', box);
  const need = ['Base64', 'Arrays', 'String', 'SecretKeySpec', 'IvParameterSpec', 'Cipher'];
  for (const n of need) {
    ok(typeof probe[n] !== 'undefined', '③ ⭐⭐⭐ 导入后有 ' + n + '（实际 ' + typeof probe[n] + '）');
  }

  const KEY = '242ccb8230d709e1';
  const plain = '开门见山，先澄清一下读者看完书后可能会产生的两个误会。';
  const iv = crypto.randomBytes(16);
  const c = crypto.createCipheriv('aes-128-cbc', Buffer.from(KEY, 'utf8'), iv);
  const ct = Buffer.concat([c.update(Buffer.from(plain, 'utf8')), c.final()]);
  box.__enc = Buffer.concat([iv, ct]).toString('base64');
  let out = '';
  let err = null;
  try {
    out = vm.runInContext(
      'var _javaImport = new JavaImporter();' +
      '_javaImport.importPackage(Packages.java.lang, Packages.javax.crypto.spec, Packages.javax.crypto, Packages.java.util);' +
      'var _p = ' + DQ + DQ + ';' +
      'with (_javaImport) {' +
      '  var _ivEncData = Base64.getDecoder().decode(String(__enc));' +
      '  var _k = SecretKeySpec(String(' + DQ + KEY + DQ + ').getBytes(), ' + DQ + 'AES' + DQ + ');' +
      '  var _v = IvParameterSpec(Arrays.copyOfRange(_ivEncData, 0, 16));' +
      '  var _c = Cipher.getInstance(' + DQ + 'AES/CBC/PKCS5Padding' + DQ + ');' +
      '  _c.init(2, _k, _v);' +
      '  _p = String(_c.doFinal(Arrays.copyOfRange(_ivEncData, 16, _ivEncData.length)));' +
      '}' +
      '_p;', box);
  } catch (e) { err = calm(e && e.message || e); }
  ok(err === null && out === plain,
     '④ ⭐⭐⭐ 七猫式解密往返成功（with 作用域里真能跑）',
     err === null ? '解出 ' + String(out).slice(0, 40) : err.slice(0, 160));
}

{
  const SQ = String.fromCharCode(39);
  const bad = pkgs.split('if (typeof c.__javaName === ' + SQ + 'string' + SQ + ')').join('if (c.__javaName)');
  ok(bad.indexOf('typeof c.__javaName') === -1,
     '⑤ 变异：退回 truthy 判断（桩函数也算）');
  const sb2 = { __native: N, __makeJavaMap: (o) => o, java: { randomUUID: () => 'uuid', log: () => {} } };
  vm.createContext(sb2);
  let mutated = 'unknown';
  try {
    vm.runInContext(bad, sb2);
    const p2 = vm.runInContext(
      'var _i2 = new JavaImporter();' +
      '_i2.importPackage(Packages.java.lang, Packages.javax.crypto.spec, Packages.javax.crypto, Packages.java.util);' +
      '_i2;', sb2);
    mutated = typeof p2.Base64;
  } catch (err2) { mutated = 'eval-failed'; }
  ok(mutated === 'undefined',
     '⑤ ⭐⭐⭐ 变异后 Base64 真的丢了（实测 ' + mutated + '）⇒ ③ 会红');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
