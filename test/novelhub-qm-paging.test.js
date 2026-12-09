#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：NovelHub 源的七猫接口修复**（2026-12-07 用户：「七猫平台正文没有了…发现页翻页也没了」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/novelhub-qm-paging.test.js
 *
 * **实测结论（2026-12-07 当天从沙盒直连七猫接口验的）**：
 *   ① 签名算法**没坏**：/api/v5/book/detail 带签名 ⇒ HTTP 200 ✅
 *   ② 发现页七猫榜单走 /api/v1/h5/... —— 源里**只带 gender、不带 page**
 *      ⇒ 第 2 页起永远拿不到 ⇒ 「发现页翻页没了」✅
 *      ⇒ h5 带 page=1/2/3 实测都是 200 + 各 10 本 ✅
 *   ③ 动态分类多传了**空的 cache_ver** ⇒ 服务器把空参数剔除后再算签名 ⇒ 签名对不上 ⇒ **HTTP 401**
 *      ⇒ 去掉空 cache_ver 后实测 HTTP 200 + 242 个分类 ✅
 *   ④ 七猫【目录】接口 /api/v1/chapter/chapter-list 仍活着（200）但**只回 1 章「温馨提示」**
 *      ⇒ 七猫正文断在「目录」这一环 ⇒ **站方改了，需要新接口/新参数**（本门禁只钉已修的部分）⚠️
 *
 * ⚠️ 被检文件是【书源 JSON】（不是 App 代码）⇒ 放在 docs/ 里随仓库走，门禁直接读它
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const SRC = path.join(ROOT, 'docs/NovelHub聚合小说-七猫修复版.json');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

if (!fs.existsSync(SRC)) {
  console.log('  ✗ 找不到书源文件：' + SRC);
  console.log('\n❌ 通过 0 / 失败 1\n');
  process.exit(1);
}

const raw = JSON.parse(fs.readFileSync(SRC, 'utf8'));
const src = Array.isArray(raw) ? raw[0] : raw;
const lib = src.jsLib || '';

console.log('\n── ① 发现页七猫榜单：必须带 page（否则第 2 页起永远拿不到）──');
{
  ok(/h5\/hall-of-fame\/list\?gender='\+hg\+'&page='\+hp/.test(lib),
     '① ⭐⭐⭐ 殿堂作品榜 h5 调用带了 page');
  ok(/h5\/book-original-award\/list\?gender='\+ag\+'&year='\+ay\+'&page='\+ap/.test(lib),
     '① ⭐⭐⭐ 原创风云榜 h5 调用带了 page');
  ok(/original-author-master\/list\?page='\+_qmp/.test(lib),
     '① ⭐⭐ 大师作家榜 h5 调用带了 page');
  ok(/var hp = \(baseUrl\.match\(\/page=/.test(lib) && /var ap = \(baseUrl\.match\(\/page=/.test(lib),
     '① ⭐⭐ page 是从 exploreUrl 的 {{page}} 上取的（不是写死 1）');
  const mNoPage = lib.replace(/h5\/hall-of-fame\/list\?gender='\+hg\+'&page='\+hp/, "h5/hall-of-fame/list?gender='+hg");
  ok(!/h5\/hall-of-fame\/list\?gender='\+hg\+'&page='\+hp/.test(mNoPage),
     '① 变异：把 page 去掉 ⇒ 会被上面那条抓住（真机上就是第 2 页起空白）');
  const mHardPage = lib.replace(/var hp = \(baseUrl\.match\(\/page=\(\\d\+\)\/\)\|\|\[\]\)\[1\] \|\| '1';/, "var hp = '1';");
  ok(!/var hp = \(baseUrl\.match\(\/page=/.test(mHardPage),
     '① 变异：把 page 写死 1 ⇒ 会被上面那条抓住（翻页还是没修好）');
}

console.log('\n── ② 动态分类：空 cache_ver 会让签名对不上（401）──');
{
  ok(lib.indexOf('cache_ver') === -1,
     '② ⭐⭐⭐ 动态分类不再传空的 cache_ver');
  // ⚠️ 这段代码在 jsLib 的【字符串字面体】里 ⇒ 引号是转义的（\"0\"）
  //   ⇒ 【不要在源码里写反斜杠字面量】（本项目的工具链会折掉一层）⇒ 用 charCode 拼 ⭐⭐⭐
  const BS = String.fromCharCode(92);
  const Q = String.fromCharCode(34);
  const catParams = 'var _qmcP = { gender: ' + BS + Q + '0' + BS + Q
                 + ', category_id: ' + BS + Q + '0' + BS + Q
                 + ', tab_type: String(_qmcG), imei_ip: ' + BS + Q + '2937357107' + BS + Q + ' };';
  ok(lib.indexOf(catParams) !== -1,
     '② ⭐⭐⭐ 动态分类的参数就剩 gender/category_id/tab_type/imei_ip');
  // ⚠️ 变异要证明【正向断言会红】：干净源里没有 cache_ver，变异后有 ⇒ 正向断言必挂 ⭐⭐⭐
  const mBack = lib.split('tab_type: String(_qmcG), imei_ip:').join(
    'tab_type: String(_qmcG), cache_ver: ' + BS + Q + BS + Q + ', imei_ip:');
  ok(lib.indexOf('cache_ver') === -1 && mBack.indexOf('cache_ver') !== -1,
     '② 变异：把空 cache_ver 加回去 ⇒ 会被上面那条抓住（真机上就是 HTTP 401）');
}

console.log('\n── ③ 菜单那个「解锁章节」按钮不能点了没反应 ──');
{
  ok(/function showFeiliaoTip\(/.test(lib),
     '③ ⭐⭐⭐ showFeiliaoTip 有实现（菜单在调它，缺了就是 ReferenceError）');
  ok(/showFeiliaoTip\(\)/.test(lib) && /function showFeiliaoTip\(/.test(lib),
     '③ ⭐⭐ 有定义也有调用点');
  const mNoFn = lib.replace(/function showFeiliaoTip\(/, 'function showFeiliaoTipX(');
  ok(!/function showFeiliaoTip\(/.test(mNoFn),
     '③ 变异：把定义改名 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ 这份源的整体形态没被改坏 ──');
{
  ok(src.bookSourceName === 'NovelHub聚合小说', '④ 书源名没变');
  ok(typeof lib === 'string' && lib.length > 500000, '④ jsLib 还在（长度 ' + lib.length + '）');
  ok(/nhSlim_nh_searchUrl/.test(lib) && /nhSlim_nh_ruleContent_content/.test(lib),
     '④ slim 薄壳要用的 jsLib 函数都在');
  ok(/@js:/.test(src.exploreUrl || '') && /@js:/.test(src.ruleContent.content || ''),
     '④ 规则仍是薄壳（没被展开成超长文本）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
