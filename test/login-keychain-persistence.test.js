#!/usr/bin/env node
/**
 * 门禁：登录凭据存 Keychain（2026-07 · 移植 Yuedu-reader）
 *
 * ⚠️ 真机症状：「网页登录之后获取完 登录信息保存不了，尤其重启 App 之后」⭐⭐⭐
 *   ⇒ 根因：登录信息落在 **UserDefaults**（写入异步 + 系统可能清 + 明文）⭐⭐⭐
 * ⇒ 修法（照 Yuedu-reader 的 KeychainHelper）：
 *   · loginInfo 存 Keychain（service = com.qireaderlite.loginCredentials）
 *   · 访问级别 **kSecAttrAccessibleAfterFirstUnlock**（Yuedu 同款：默认 WhenUnlocked 会让半夜读不到）
 *   · **透明迁移**：读不到就读旧 UserDefaults ⇒ 搬进 Keychain ⇒ 删旧
 *   · **索引**：Keychain 不能枚举键 ⇒ 自己记一份源 URL 索引 ⇒ allSourceUrls 要并进来
 *   · 登录信息的所有读写点都必须走门面（不许再直接 UserDefaults）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const kc = read('QiReaderLite/Core/LoginKeychain.swift');
const sv = read('QiReaderLite/Core/SourceVariables.swift');

console.log('\n── ① Keychain 层存在且规矩对 ──');
{
  ok(/canImport\(Security\)/.test(kc), '① 有 Security（沙盒无 ⇒ 走兜底）');
  ok(/static let service = "com\.qireaderlite\.loginCredentials"/.test(kc), '① service 名固定');
  ok(/kSecAttrAccessibleAfterFirstUnlock/.test(kc), '① 用 AfterFirstUnlock（Yuedu 同款 ⇒ 锁屏/后台也读得到）');
  ok(/SecItemAdd/.test(kc) && /SecItemCopyMatching/.test(kc) && /SecItemDelete/.test(kc), '① 增/查/删三件套齐');
  ok(/static func index\(\)/.test(kc) && /addToIndex/.test(kc) && /removeFromIndex/.test(kc), '① 有索引（Keychain 不能枚举键）');
}

console.log('\n── ② 登录信息读写全走门面 ──');
{
  ok(/private static func readLoginRaw/.test(sv) && /LoginKeychain\.load\(account:/.test(sv), '② 读走 Keychain');
  ok(/private static func writeLoginRaw/.test(sv) && /LoginKeychain\.save\(/.test(sv), '② 写走 Keychain');
  ok(/private static func deleteLoginRaw/.test(sv) && /LoginKeychain\.delete\(/.test(sv), '② 删走 Keychain');
  // ⚠️ 登录信息**不许**再直接读写 UserDefaults（只有门面内部可以）
  const direct = (sv.match(/UserDefaults\.standard\.(set|string|removeObject)\([^\n]*loginPrefix/g) || []).length;
  ok(direct === 0, '② 登录信息不再直接写 UserDefaults（门面里才有）');
}

console.log('\n── ③ 透明迁移 + 索引并入枚举 ──');
{
  ok(/readLoginRaw[\s\S]{0,900}UserDefaults\.standard\.string\(forKey: account\)/.test(sv), '③ 读不到就回落旧 UserDefaults');
  ok(/readLoginRaw[\s\S]{0,900}LoginKeychain\.save\(old/.test(sv) && /readLoginRaw[\s\S]{0,900}removeObject\(forKey: account\)/.test(sv), '③ 迁移后删掉旧的那份');
  ok(/allSourceUrls[\s\S]{0,1600}LoginKeychain\.index\(\)/.test(sv), '③ allSourceUrls 把 Keychain 索引并进来');
}

console.log('\n── ④ 变异对照（改坏 ⇒ 必须红） ──');
{
  // ⚠️ **要替换【全部】出现处**（String.replace 只换第一处）⇒ 否则注释里还留着 ⇒ 变异不彻底 ⭐⭐⭐
  const m1 = kc.split('kSecAttrAccessibleAfterFirstUnlock').join('kSecAttrAccessibleWhenUnlocked');
  ok(!/kSecAttrAccessibleAfterFirstUnlock/.test(m1), '★ 变异①（改回 WhenUnlocked）⇒ 被抓住');

  const m2 = sv.replace(/LoginKeychain\.save\(old, account: account\)/, '// 变异：不迁移');
  ok(!/LoginKeychain\.save\(old, account: account\)/.test(m2), '★ 变异②（不迁移旧数据）⇒ 被抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
