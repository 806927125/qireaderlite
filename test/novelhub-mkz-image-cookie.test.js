#!/usr/bin/env node
/**
 * ===== 门禁：漫客栈的图片必须带登录 Cookie（LOGINSIGN），且只给 mkz 的图带 =====
 *
 * 起因（2026-12-10 真机）：用户报「漫客栈图片出不来」。
 *   ⇒ 站点侧的真实缺口：源级 header 的 mkz 分支只在【正文请求】时命中
 *     （baseUrl = 章节页 www.mkzhan.com/…），而【取图】请求走的是图床域名
 *     （oss.mkzcdn.com）⇒ 源级 header 判不到 mkz ⇒ 登录 Cookie 根本没发出去。
 *   ⇒ 正解：正文规则在图片地址上自带 ,{headers}（Legado 同款写法）⇒ 引擎取图时原样带上。
 *
 * 三条铁律：
 *   ① mkz 的图要带 LOGINSIGN
 *   ② 别的平台的图【不许】带（不跨站串 Cookie —— 站方自己的血泪教训）
 *   ③ 没登录（mgck 为空）时【不许】带（空 Cookie 反而可能招站方重置）
 *
 * 跑法：node test/novelhub-mkz-image-cookie.test.js
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..');
const SRC = path.join(ROOT, 'docs/NovelHub聚合小说-七猫修复版.json');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

if (!fs.existsSync(SRC)) {
  console.log('  ✗ 找不到书源文件', SRC);
  console.log('\n通过 ' + pass + ' / 失败 ' + (fail + 1));
  process.exit(1);
}
const src = JSON.parse(fs.readFileSync(SRC, 'utf8'));
const rule = (src.ruleContent && src.ruleContent.content) || '';

/** 在 vm 里真跑一遍正文规则：result 给章节 JSON，mgck 给登录 Cookie */
function runContent(resultText, mgck, baseUrl) {
  const ctx = {
    console, result: resultText, book: { bookUrl: 'https://www.mkzhan.com/1/', name: 'x', type: 2 },
    baseUrl: baseUrl || 'https://comic.mkzcdn.com/chapter/content/?comic_id=1&chapter_id=2',
    page: 1, key: '',
    source: { get: (k) => (k === 'mgck' ? (mgck || '') : ''), put: () => {}, getKey: () => src.bookSourceUrl, getVariable: () => '' },
    java: { ajax: async () => '', log: () => {}, deviceID: () => 'ios' },
    cookie: { getCookie: () => '' }, cache: {}
  };
  ctx.globalThis = ctx;
  vm.createContext(ctx);
  vm.runInContext(src.jsLib, ctx, { filename: 'jsLib' });
  vm.runInContext('function nhAuth(){ return true; }', ctx);
  vm.runInContext(rule.replace(/^@js:/, ''), ctx, { filename: 'rule' });
  return String(ctx.result || '');
}

const mkzJSON = (images) => JSON.stringify({ code: '200', data: images.map((u, i) => ({ page_id: i + 1, image: u })) });

console.log('\n── ① mkz 的图要带 LOGINSIGN ──');
{
  const out = runContent(mkzJSON(['http://oss.mkzcdn.com/image/2023/a-1500x2122.jpg',
                                   'http://oss.mkzcdn.com/image/2023/b-1500x2122.jpg']), 'COOKIE_X', null);
  const lines = out.split('\n').filter((l) => l.indexOf('<img') >= 0);
  ok(lines.length === 2, '① 解析出 2 张图', '实际 ' + lines.length);
  ok(lines.every((l) => l.indexOf('LOGINSIGN=COOKIE_X') >= 0), '① 每张 mkz 图都带上了登录 Cookie', lines[0]);
  ok(lines.every((l) => l.indexOf('oss.mkzcdn.com/image/2023/a-1500x2122.jpg,') >= 0 ||
                  l.indexOf('oss.mkzcdn.com/image/2023/b-1500x2122.jpg,') >= 0),
     '① 图片地址本身没被改坏（只是后面多了 ,{headers}）', lines[0]);
  ok(/,\{"headers":\{"Cookie":"LOGINSIGN=COOKIE_X"\}\}/.test(lines[0] || ''),
     '① 选项形态是 Legado 的 ,{headers}（引擎取图时原样带上）', lines[0]);
}

console.log('\n── ② 别的平台的图不许带 ──');
{
  // ⚠️ 必须用【混排】：一张 mkz 的图 + 一张别的站的图
  //   ⇒ 只含非 mkz 图时，外层那道「整段有没有 mkzcdn.com」的闸门就会挡住
  //   ⇒ 那样即便把「逐张判定 host」删掉也测不出来（变异 B 曾因此假绿）
  const out = runContent(mkzJSON(['http://oss.mkzcdn.com/image/2023/a-1500x2122.jpg',
                                   'http://cdn.other-site.com/x.jpg']), 'COOKIE_X', null);
  const lines = out.split('\n').filter((l) => l.indexOf('<img') >= 0);
  ok(lines.length === 2, '② 解析出 2 张图', '实际 ' + lines.length);
  const other = lines.filter((l) => l.indexOf('other-site.com') >= 0);
  ok(other.length === 1, '② 认得出那张别的站的图', JSON.stringify(lines));
  ok(other.every((l) => l.indexOf('LOGINSIGN') < 0), '② 非 mkz 的图没有 Cookie', other[0]);
  ok(lines.filter((l) => l.indexOf('oss.mkzcdn.com') >= 0).every((l) => l.indexOf('LOGINSIGN') >= 0),
     '② 同一段里 mkz 的图仍然带着 Cookie');
}

console.log('\n── ③ 没登录时不许带 ──');
{
  const out = runContent(mkzJSON(['http://oss.mkzcdn.com/image/2023/a-1500x2122.jpg']), '', null);
  const lines = out.split('\n').filter((l) => l.indexOf('<img') >= 0);
  ok(lines.length === 1, '③ 解析出 1 张图', '实际 ' + lines.length);
  ok(lines.every((l) => l.indexOf('LOGINSIGN') < 0), '③ 没登录就不带 LOGINSIGN（不发空 Cookie）', lines[0]);
}

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail === 0 ? 0 : 1);
