#!/usr/bin/env node
/**
 * ===== 门禁：漫画取图必须【看得见】+ 【不会无限转圈】 =====
 *
 * 起因（2026-12-10 真机）：用户报「漫客栈图片出不来」⇒ 截图 = 白页 + 一直转圈 + 页码 1/8。
 *   ⇒ 章节正文已解析出 8 个 <img>（页码能显示）⇒ 失败点在【图片字节下载】这一步
 *   ⇒ 但这一步原本一点反馈都没有：既不报原因，也没有超时 ⇒ 卡住与失败分不开
 *
 * 三条铁律：
 *   ① 取图必须进日志（请求 / 字节数 / 失败原因）⇒ 真机一次实测就能定案
 *   ② 响应必须打状态码 + 字节数 ⇒ 「只有 → 没有 ←」＝请求挂住；「← 200」＝拿到了但解不开
 *   ③ 取图必须有比引擎 30 秒更短的超时 ⇒ 站方图床卡住时出现【重试】按钮，不再无限转圈
 *
 * 跑法：node test/comic-image-diagnostics.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

/**
 * 去掉行注释再断言。
 * ⚠️ 为什么必须去：**注释里出现代码原文 ⇒ 断言命中注释 ⇒ 门禁假绿**
 *   （已踩过：注释里写「← 响应」⇒ 变异把代码里的那行删了，门禁照样绿）
 */
const stripComments = (s) => s.split('\n').map((line) => {
  const i = line.indexOf('//');
  return i >= 0 ? line.slice(0, i) : line;
}).join('\n');

const webBook = read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift');
const analyze = read('LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');
const model = read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift');
const env = read('LegadoEngine/Sources/ChaiyueEngine/Engine/SourceEnvironment.swift');

console.log('\n── ① 取图要有诊断（请求 / 成功 / 失败）──');
{
  const fetchImage = stripComments(webBook.split('public func fetchImage')[1] || '');
  ok(/\[图片\] 请求/.test(fetchImage), '① 取图请求进日志');
  ok(/\[图片\] 成功/.test(fetchImage), '① 取图成功（字节数）进日志');
  ok(/\[图片\] 失败/.test(fetchImage), '① 取图失败（原因）进日志');
  ok(/catch \{[\s\S]{0,400}?\[图片\] 失败[\s\S]{0,200}?throw error/.test(fetchImage),
     '① 失败时先记日志再抛（不能悄悄吞掉）');
}

console.log('\n── ② 响应要打状态码 + 字节数 ──');
{
  const perform = stripComments(analyze.split('private func perform()')[1] || '');
  ok(/← /.test(perform), '② 请求后有「← 响应」这一行');
  ok(/statusCode/.test(perform) && /body\.count/.test(perform), '② 响应行带状态码与字节数');
}

console.log('\n── ③ 取图超时必须比引擎的 30 秒更短 ──');
{
  ok(/withTimeout\(\.seconds\((\d+)\)\)/.test(model), '③ 取图有 withTimeout 包裹');
  const m = model.match(/withTimeout\(\.seconds\((\d+)\)\)/);
  const sec = m ? parseInt(m[1], 10) : 999;
  const eng = env.match(/requestTimeout: TimeInterval = ([0-9.]+)/);
  const engSec = eng ? parseFloat(eng[1]) : 0;
  ok(engSec > 0 && sec < engSec, '③ 取图超时(' + sec + 's) < 引擎超时(' + engSec + 's) ⇒ 先于引擎报错');
  ok(/failures\.insert\(page\)/.test(model), '③ 取图失败要记成失败（格子出现重试按钮，而不是一直转圈）');
}

console.log('\n── ④ 失败要看得见（格子写原因 + 一键复制诊断）──');
{
  ok(/diagnosticsText/.test(model), '④ 有可复制的取图诊断文本');
  ok(/failureMessage/.test(model), '④ 有按页的失败原因');
  ok(/note\(/.test(model), '④ 每张图都记一条诊断（成功/失败都记）');
  // ⚠️ 菜单/格子两处都要先剥注释：注释里写着「复制取图诊断」⇒ 删掉菜单项也测不出来
  const chrome = stripComments(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicChrome.swift'));
  ok(/复制取图诊断/.test(chrome) && /UIPasteboard/.test(chrome),
     '④ 漫画「…」菜单里有一键复制取图诊断（用户不用翻日志面板）');
  const stage = stripComments(read('LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicStage.swift'));
  ok(/messageLabel/.test(stage), '④ 格子里有失败原因标签（不只一枚重试图标）');
  ok(/diagLines\.append\(line\)/.test(stripComments(model)),
     '④ 诊断真的 append 进数组（不是有个空壳函数）');
}

console.log('\n── ⑤ Cookie 不许跨站串 + 非图片响应要打日志 ──');
{
  const analyze = stripComments(read('LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift'));
  ok(/domain = URLUtils\.subDomain\(url\)/.test(analyze),
     '⑤ Cookie 按【本次请求的域名】取（不是源站域名 ⇒ 站方 cookie 不会串到图床）');
  ok(!/domain = URLUtils\.subDomain\(session\.source\.key/.test(analyze),
     '⑤ 不许再按源站域名取 cookie（那会把站方 cookie 发给第三方图床）');
  const web = stripComments(read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift'));
  ok(/looksLikeImage/.test(web), '⑤ 有「是不是图片」的判定');
  // ⚠️ 判据要落在【条件】上：只看日志文字的话，把 if 改成 false 也照样命中（假绿）
  ok(/if !Self\.looksLikeImage\(data\)/.test(web),
     '⑤ 响应不是图片时进分支（把正文打进日志 ⇒ 云存储报错里能看到它实际要的路径）');
}

console.log('\n── ⑥ 不是图 ⇒ 裸请求兜底 ──');
{
  const web = stripComments(read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift'));
  ok(/fetchBareImage/.test(web), '⑥ 有「裸请求取图」（不带书源头/Cookie/登录头）');
  ok(/headerMapF: \["User-Agent": session\.env\.userAgent\], hasLoginHeader: false/.test(web),
     '⑥ 裸请求只带 UA（不要书源请求头、不要登录头）');
  ok(/if let bare = try\? Self\.fetchBareImage\(url, session: session\), Self\.looksLikeImage\(bare\)/.test(web),
     '⑥ 第一次拿回的不是图 ⇒ 自动换裸请求再试一次（真机 449 字节就是这么来的）');
}

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail === 0 ? 0 : 1);
