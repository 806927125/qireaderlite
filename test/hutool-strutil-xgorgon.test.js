#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：Hutool StrUtil 必须够用（真跑 X-Gorgon 签名）⭐⭐⭐⭐⭐
 *
 * 真机症状（2026-12-09 · 番茄四合一）：首页推荐 / 猜你喜欢 / 阅读历史 / 我的书架 四个分类
 *   报「JSON Parse error: Unexpected EOF (line 55)」。
 * 根因：xGorgon 算签名要 StrUtil.reverse ⇒ 我们的垫片没有 ⇒ 落 __hStub 返回空串
 *   ⇒ parseInt(空, 16) = NaN ⇒ X-Gorgon 全是垃圾 ⇒ 服务器回空体 ⇒ JSON.parse(空) 报 Unexpected EOF。
 *
 * 这条门禁**真跑**：从 JSPrelude.swift 抽 packages 段 → Node 里挂 __native 桩真求值 →
 *   真建 JavaImporter 导入 → 真算一遍 X-Gorgon → 与独立参考实现（node crypto）逐字比对；
 *   变异：把 reverse 改名 ⇒ 签名必须对不上。
 *
 * 跑法：node test/hutool-strutil-xgorgon.test.js
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const crypto = require('crypto');

const ROOT = path.resolve(__dirname, '..');
const PRELUDE = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift');
const REPLICA = path.join(ROOT, 'test/fixtures/xgorgon-replica.js');
const DQ = String.fromCharCode(34);
const TT = DQ + DQ + DQ;
const NL = String.fromCharCode(10);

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
const replica = fs.readFileSync(REPLICA, 'utf8');

const md5hex = (s) => crypto.createHash('md5').update(String(s), 'utf8').digest('hex');
const N = {
  strToBytes: (s) => Array.from(Buffer.from(String(s), 'utf8')),
  bytesToStr: (b) => Buffer.from(Array.from(b)).toString('utf8'),
  base64Decode: (s) => Array.from(Buffer.from(String(s), 'base64')),
  base64Encode: (b) => Buffer.from(Array.from(b)).toString('base64'),
  sleep: () => {}, hmac: () => [], jsoupParse: () => '',
  parseURL: () => ({}), resolveURL: (a, b) => String(b || a),
  topPrivateDomain: (h) => String(h),
  urlDecode: (s) => decodeURIComponent(String(s)),
  urlEncode: (s) => encodeURIComponent(String(s)),
  digest: (alg, data) => Array.from(crypto.createHash(String(alg).toLowerCase()).update(Buffer.from(Array.from(data))).digest()),
  cipher: () => [],
};

const PARAMS = 'version_name=5.8.9.32&device_id=1024&device_type=114514&iid=2048';
const EXTRA = 'aid=1967&channel=0&os_version=0&app_name=novelapp&version_code=58932&device_platform=android&device_type=unknown';
const CK = 'sessionid=abc123';

function makeBox(code) {
  const box = { __native: N, __makeJavaMap: (o) => o, console: console };
  vm.createContext(box);
  vm.runInContext(code, box);
  vm.runInContext('Date.now = function () { return 1700000000000; };', box);
  box.__params = PARAMS;
  box.__extra = EXTRA;
  box.__ck = CK;
  return box;
}

function reference() {
  const params = [PARAMS, EXTRA].join('&').split('&').sort().join('&').replace(new RegExp('^&+'), '');
  const rStr = (s) => String(s).split('').reverse().join('');
  const Hex = (n) => n.toString(16).padStart(2, '0');
  const rHex = (n) => parseInt(rStr(Hex(n)), 16);
  const rBin = (n) => parseInt(rStr(n.toString(2).padStart(8, '0')), 2);
  const hex = md5hex(params) + '00000000' + md5hex(CK);
  const len = 0x14;
  const key = [0xDF, 0x77, 0xB9, 0x40, 0xB9, 0x9B, 0x84, 0x83, 0xD1, 0xB9, 0xCB, 0xD1, 0xF7, 0xC2, 0xB9, 0x85, 0xC3, 0xD0, 0xFB, 0xC3];
  const pl = [];
  for (let i = 0; i < 9; i += 4) {
    const t = hex.substring(8 * i, 8 * (i + 1));
    for (let q = 0; q < 4; q++) pl.push(parseInt(t.substring(q * 2, (q + 1) * 2), 16));
  }
  pl.push(0x0, 0x6, 0xB, 0x1C);
  const T = Math.floor(1700000000000 / 1000);
  pl.push((T >> 24) & 0xFF, (T >> 16) & 0xFF, (T >> 8) & 0xFF, T & 0xFF);
  const eor = pl.map((v, idx) => v ^ key[idx % len]);
  for (let i = 0; i < len; i++) {
    const A = rHex(eor[i]);
    const B = eor[(i + 1) % len];
    const C = rBin(A ^ B);
    eor[i] = ((C ^ 0xFFFFFFFF) ^ len) & 0xFF;
  }
  return '0404b0d30000' + eor.map(Hex).join('');
}

let box = null;
try { box = makeBox(pkgs); ok(true, '② packages 段能求值'); }
catch (e) { ok(false, '② packages 段能求值', calm(e && e.message || e).slice(0, 160)); }

if (box) {
  const imp = vm.runInContext(
    'var _i = new JavaImporter();' +
    '_i.importPackage(Packages.cn.hutool.crypto.digest, Packages.cn.hutool.core.util, Packages.cn.hutool.core.codec);' +
    '_i;', box);
  for (const n of ['reverse', 'equals', 'contains', 'sub', 'replace', 'split', 'removePrefix', 'removeSuffix']) {
    ok(typeof imp.StrUtil[n] === 'function', '③ StrUtil.' + n + ' 是真函数');
  }
  ok(imp.StrUtil.reverse('abcdef') === 'fedcba', '④ ⭐⭐⭐ reverse 正确');
  ok(imp.DigestUtil.md5Hex('abc') === md5hex('abc'), '④ md5Hex 与 node crypto 一致');
  let sig = '';
  try { sig = vm.runInContext(replica, box); } catch (e) { ok(false, '⑤ 算 X-Gorgon', calm(e && e.message || e).slice(0, 160)); }
  if (sig) {
    const ref = reference();
    ok(sig === ref, '⑤ ⭐⭐⭐ X-Gorgon 与参考实现逐字一致（' + sig + '）');
  }

  const bad = pkgs.split('reverse: function (s)').join('reverseX: function (s)');
  ok(bad.indexOf('reverse: function (s)') === -1, '⑥ 变异：把 reverse 改名');
  let badSig = '';
  try {
    const box2 = makeBox(bad);
    badSig = vm.runInContext(replica, box2);
  } catch (e) { badSig = 'throw'; }
  ok(badSig !== reference(), '⑥ ⭐⭐⭐ 变异后签名对不上（实测 ' + String(badSig).slice(0, 26) + '…）');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
