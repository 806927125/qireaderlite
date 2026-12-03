#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐ **门禁：凭据必须落进【源变量】——「所有要登录的源」通用**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
 *
 * 跑法：node test/credential-vault.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户原话**：「还有要登录的源，token 都要保存进源变量里啊，之前让你修修的只有那一个源可用，
 *   其他重启 app 还是掉登录」
 *
 * **根因（实测）**：
 *   宿主以前只在「站方变量是【标量】」时才把凭据补写进源变量，而且**写死 `token` 一个键**
 *   ⇒ **只有 ✿UAA（凭据形态 + 读 `source.get('token')`）那一个源能用**⭐⭐⭐
 *   ⇒ **别的源**（NovelHub 读 `nhUaaToken` / `nhMyToken` / `nhCyjJwt`…）⇒ 键对不上
 *     ⇒ 令牌**根本没进源变量** ⇒ ⇒ **重启后掉登录** ⭐⭐⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉四件事**：
 *   ① ★ **真跑真值表**：凭据键判定 / 扫 jsLib / 站方变量两种形态 / 登录信息 / 落盘项 / 兜底
 *   ② ★ **真实书源覆盖**：拿仓库里每个要登录的源 ⇒ 断言「站方读的凭据键」**全都**被宿主覆盖
 *   ③ **每种形态都落**（不再只落标量）+ **登录信息也落** + 兜底键
 *   ④ 变异必须能打红（见 `test/mutation-credential-mirror.sh`）
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.join(__dirname, '..');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const read = (p) => (fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '');

/** 剥掉注释（判据不能被注释文字命中） */
function codeOnly(src) {
  return src.split('\n').map(line => {
    let out = '', inStr = false, quote = '';
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (inStr) { out += c; if (c === quote && line[i - 1] !== '\\') inStr = false; continue; }
      if (c === '"' || c === "'") { inStr = true; quote = c; out += c; continue; }
      if (c === '/' && line[i + 1] === '/' && line[i - 1] !== ':') break;
      out += c;
    }
    return out;
  }).join('\n');
}

function findSwiftc() {
  const cands = [
    '/tmp/swift/usr/bin/swiftc',
    '/workspace/.toolchain/swift/usr/bin/swiftc',
    '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc',
  ];
  for (const c of cands) { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; }
  try {
    const p = execFileSync('sh', ['-c', 'command -v swiftc || true'], { encoding: 'utf8' }).trim();
    return (p && fs.existsSync(p)) ? p : '';
  } catch (e) { return ''; }
}

function prepareSwiftEnv(swiftc) {
  if (!fs.existsSync('/tmp/swift/usr/bin/swiftc')) {
    try {
      fs.mkdirSync('/tmp', { recursive: true });
      fs.symlinkSync(path.dirname(path.dirname(swiftc)), '/tmp/swift');
    } catch (e) {}
  }
  const libDir = path.join(path.dirname(path.dirname(swiftc)), 'usr/lib/swift/linux');
  if (fs.existsSync(libDir)) {
    process.env.LD_LIBRARY_PATH = libDir + ':' + (process.env.LD_LIBRARY_PATH || '');
  }
}

function runVault(swiftc) {
  prepareSwiftEnv(swiftc);
  const TMP = fs.mkdtempSync('/tmp/cv-');
  try {
    const main = path.join(TMP, 'main.swift');
    fs.copyFileSync(path.join(ROOT, 'test/credential-vault-test.swift'), main);
    const files = [
      'QiReaderLite/Core/CredentialVault.swift',
      'QiReaderLite/Core/StationVarForm.swift',
      'QiReaderLite/Core/SourceStateMerge.swift',
    ].map(f => path.join(ROOT, f));
    const bin = path.join(TMP, 'vault');
    execFileSync(swiftc, ['-O', main, ...files, '-o', bin],
                 { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    return execFileSync(bin, [path.join(ROOT, 'sources')], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } finally {
    try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
  }
}

const vars = codeOnly(read(path.join(ROOT, 'QiReaderLite/Core/SourceVariables.swift')));
const service = codeOnly(read(path.join(ROOT, 'QiReaderLite/Core/SourceService.swift')));
const vault = read(path.join(ROOT, 'QiReaderLite/Core/CredentialVault.swift'));

console.log('\n── ① ★ 真跑：凭据落源变量通则的真值表 ──');
let out = '';
const swiftc = findSwiftc();
if (!swiftc) {
  console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
} else {
  try {
    out = runVault(swiftc);
    ok(/VAULT OK/.test(out), '① ★ 真跑：通则真值表全对');
    if (!/VAULT OK/.test(out)) {
      console.log(out.split('\n').filter(x => x.includes('✗')).join('\n'));
    }
  } catch (e) {
    ok(false, '① ★ 真跑：通则真值表',
       String((e.stdout || '') + (e.message || e)).slice(0, 300));
  }
}

console.log('\n── ② ★ 真实书源：站方读的凭据键，宿主【全都】覆盖 ──');
{
  const lines = (out || '').split('\n').filter(l => l.startsWith('SOURCE|'));
  ok(lines.length > 0, '② 扫到真实书源', String(lines.length) + ' 个');
  const parse = (l) => {
    const p = l.split('|');
    return { name: p[1], login: p[2] === 'true', cred: (p[3] || '').split(',').filter(Boolean),
             target: (p[4] || '').split(',').filter(Boolean), covered: p[5] === 'true' };
  };
  const rows = lines.map(parse);
  const novel = rows.find(r => r.name.indexOf('NovelHub') >= 0);
  ok(!!novel, '② 扫到 NovelHub（★ 用户反馈的就是这类源）');
  if (novel) {
    ok(novel.cred.indexOf('nhUaaToken') >= 0, '② NovelHub 的凭据键里有 nhUaaToken');
    ok(novel.target.indexOf('nhUaaToken') >= 0,
       '② ★ 宿主的落点键包含 nhUaaToken（★ 旧实现只写 token ⇒ 键对不上 ⇒ 重启掉登录）');
    ok(novel.covered, '② ★ NovelHub 的凭据键全部被覆盖');
  }
  const uaa = rows.find(r => r.name.indexOf('UAA') >= 0);
  ok(!!uaa && uaa.cred.indexOf('token') >= 0 && uaa.target.indexOf('token') >= 0,
     '② ✿UAA（★ 之前唯一能用的那个）仍然被覆盖（不许修坏）');
  const bad = rows.filter(r => r.login && !r.covered);
  ok(bad.length === 0, '② ★ 每个要登录的源，凭据键都被覆盖',
     bad.map(r => r.name).join(','));
}

console.log('\n── ③ 每种形态都落 + 登录信息也落 + 兜底键 ──');
{
  ok(vault.length > 0, '③ CredentialVault.swift 在');
  ok(/CredentialVault\.credentials\(inStationVariable:/.test(vars),
     '③ 站方变量的凭据走 CredentialVault（不再是写死 token）');
  ok(/CredentialVault\.targetKeys\(inJsLib:/.test(vars),
     '③ 落点键由站方 jsLib 决定');
  ok(!/if !isMap, !current\.isEmpty/.test(vars),
     '③ ★ 不再只落「标量」形态（★ map 形态的源以前根本走不到 ⇒ 掉登录）');
  ok(/mirrorCredentialToVars\(current, for: sourceUrl, jsLib: jsLib\)/.test(vars),
     '③ 每个 op 灌变量时都会落一次（存量也能自动迁移）');
  ok(/func mirrorCredentialToVars/.test(vars),
     '③ 补写走 mirrorCredentialToVars（★ 2026-12-03：书源变量改成每项一键 ⇒ 补写只在写回时做）');
  ok((service.match(/SourceVariables\.mirrorLoginInfoCredentials\(/g) || []).length >= 1,
     '③ 登录信息里的凭据也落进源变量（★ 数【调用点】⇒ 全删掉必须被抓）');
  const loginAt = service.indexOf('func login(');
  const loginSlice = loginAt >= 0 ? service.slice(loginAt, loginAt + 3000) : '';
  ok(/mirrorLoginInfoCredentials/.test(loginSlice),
     '③ ★ 【登录那一步】也落（不是只有普通 op 落）');
  ok(/mirrorLoginInfoCredentials/.test(vars), '③ 落源变量的函数在');
  ok(/return keys\.isEmpty \? \["token"\] : keys/.test(vault),
     '③ 扫不到凭据键 ⇒ 兜底 token（老规矩不丢）');
  ok(/func writeVaultEntries/.test(vars), '③ 有 writeVaultEntries（落盘那一步）');
  ok(/CredentialVault\.vaultEntries\(/.test(vars), '③ 落盘项由 CredentialVault 算');
  ok(/private static func writeVaultEntries[\s\S]{0,900}setItemValue\(/.test(vars),
     '③ ★ 真的写进了源变量（★ 精确到 writeVaultEntries 内 ⇒ 注释掉它必须被抓）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
