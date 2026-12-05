#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：规则分段必须 trim**（2026-12-05 真机「漫画源目录只剩 1 章」根因）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️ **为什么会有这条门禁**（真实案例：🍙禁漫天堂）⭐⭐⭐
 *   · 站方写的是 Legado 常见写法：`chapterUrl: "tag.a@href || a@href || @href || href"`
 *   · 引擎把规则按 `||` / `&&` / `%%` 拆成多段时，**分隔符前后的空格会粘在末段的属性名上**
 *     （`tag.a@href ` ⇒ 属性名变成 `"href "`）⇒ 属性查不到 ⇒ **整条规则返回空**
 *   · 后果：`chapterUrl` 四种写法全落空 ⇒ 引擎把每章 url 都兜底成 `baseUrl`
 *     ⇒ **按 url 去重后只剩 1 章**（「目录只有一章」）⭐⭐⭐
 *   · Legado 的语义是**每段 trim** ⇒ 引擎必须一样（通则，不是单源补丁）⭐⭐⭐
 *
 * ⭐⭐⭐ 每条断言都要问「把它改坏，它会不会红」⇒ 有变异脚本 `mutation-rule-segment-trim.sh` 对证 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const FILE = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Rule/AnalyzeByJSoup.swift');

let pass = 0, fail = 0;
const ok = (c, m) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m); }
};

ok(fs.existsSync(FILE), '规则解析文件在（AnalyzeByJSoup.swift）');
const code = fs.existsSync(FILE) ? fs.readFileSync(FILE, 'utf8') : '';
const flat = code.replace(/\s+/g, '');

// ── ① getStringList：非 CSS 分支的 part 必须 trim ──
ok(flat.includes('temp=resultList(part.trimmedControl)'),
   '① getStringList 的非 CSS 分支：part 要 trim（否则末段属性名带尾空格）');

// ── ② resultList：拆出来的每一段都要 trim（末段 = 属性名）──
ok(flat.includes('.parts.map{$0.trimmedControl}'),
   '② resultList：按 @ 拆出的每一段都 trim（末段是属性名，带空格就查不到）');

// ── ③ getElements：按 @ 拆出的每一段也要 trim ──
ok((code.match(/\.parts\.map \{ \$0\.trimmedControl \}/g) || []).length >= 2,
   '③ getElements 与 resultList 两处都 trim 了 @ 拆出来的段');

// ── ④ @CSS: 分支的 css 与属性名也要 trim ──
ok(flat.includes('letcss=String(part[..<at]).trimmedControl') &&
   flat.includes('letlast=String(part[part.index(after:at)...]).trimmedControl'),
   '④ @CSS: 分支的 css 与属性名都 trim');

// ── ⑤ 不能再出现「没 trim 的旧写法」──
ok(!flat.includes('temp=resultList(part)}'), '⑤ 旧的 resultList(part) 已经没有了');
ok(!code.includes('let rules = RuleSplitter.split(RuleSplitter.trimLeading(rule), separators: ["@"]).parts\n'),
   '⑤ resultList 里没有残留「不 trim 的段」写法');

// ── ⑥ 随源附带的修复版书源：目录规则不能依赖「空格 || 空格」──
const SRC = path.join(ROOT, 'sources/禁忌漫画-轻阅修复版.json');
if (fs.existsSync(SRC)) {
  const s = JSON.parse(fs.readFileSync(SRC, 'utf8'));
  const one = Array.isArray(s) ? s[0] : s;
  const toc = one.ruleToc || {};
  ok(!!toc.chapterUrl && !/\s\|\|\s/.test(toc.chapterUrl),
     '⑥ 修复版书源的 chapterUrl 不用「空格 || 空格」（那种写法会被引擎切出尾空格）');
  ok(!!toc.chapterList && toc.chapterList.indexOf('detail-list-select') >= 0,
     '⑥ 修复版书源的 chapterList 指向站方的章节列表容器');
} else {
  ok(false, '⑥ 修复版书源在（sources/禁忌漫画-轻阅修复版.json）');
}

console.log(fail === 0 ? `通过 ${pass} / 失败 ${fail}` : `通过 ${pass} / 失败 ${fail}`);
process.exit(fail === 0 ? 0 : 1);
