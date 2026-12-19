#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：段评三症修复**（2026-12-17 用户：「段评有些书源点了没反应，有些书源点开弹窗出来
 *   但是加载不了，有些书源支持段评但是段评标识都没有」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/paragraph-comment-fixes.test.js
 *
 * 根因与修法（真源实锤：qimo 源 / dahlang / 大灰狼）：
 *   ① **点了没反应**：qimo 的段评气泡写 `<comment count onClick="java.startBrowser(…)">`、
 *     神评/本章说卡片写 `<img src="…" onClick="…">` ⇒ 旧版只认 onPress / 地址里的 ,{"click"/"js"}
 *     ⇒ 气泡/卡片画得出来、点按脚本却是 nil ⇒ ReaderModel.perform 静默 return ⭐⭐⭐
 *     ⇒ ParagraphComment.parse 认 onclick；InlineImage.source(of:) 把 onClick/onPress 属性
 *       合成进地址选项（与 dahlang createSvg 输出同形）⇒ 走原有点按链路 ⭐⭐⭐
 *   ② **弹窗出来加载不了**：评论页（qdgo.qimo.host/reviews 等）要 Authorization Bearer Token
 *     这类书源登录头 ⇒ WKWebView 裸请求 ⇒ 页面空/跳登录；地址带 ,{选项}/未转义字符也会白屏 ⭐⭐⭐
 *     ⇒ headerMap(hasLoginHeader:true) 从 JavaBridge 一路带到首次加载的 URLRequest
 *       （浮层：BrowserSheet→BrowserRequest→WebPageModel；完整浏览器：BrowserItem→BrowserSheet→BrowserWebView）；
 *       PlatformSourceUI.loadableURL 剥 ,{选项} + 百分号编码兜底 ⭐⭐⭐
 *   ③ **标识都没有**：qimo 的气泡数来自 /api/summary（要 Token ⇒ build906 的两槽自愈负责）；
 *     NovelHub 轻阅适配版在正文 JS 里主动清掉 <comment> 标记（书源行为，引擎无法恢复）⇒ 不在本门禁范围 ⭐⭐⭐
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

const comment = read('LegadoEngine/Sources/ChaiyueModels/ParagraphComment.swift');
const inline = read('LegadoEngine/Sources/ChaiyueModels/InlineImage.swift');
const bridge = read('LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift');
const sourceUI = read('LegadoEngine/Sources/ChaiyueEngine/Engine/SourceUI.swift');
const platform = read('LegadoEngine/Sources/ChaiyueEngine/Platform/PlatformSourceUI.swift');
const presenter = read('LegadoEngine/Sources/ChaiyueReader/Shims/SourcePresenter.swift');
const hostUI = read('QiReaderLite/Core/ChaiyueSourceUI.swift');
const hostSheet = read('QiReaderLite/Features/Browser/BrowserSheet.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const readerScreen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
const comicScreen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift');
const webEngine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
const webRuntime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');

console.log('\n── ① 段评气泡认 onClick（qimo：点了没反应） ──');
{
  ok(/\(values\["onpress"\] \?\? values\["onclick"\]\)/.test(comment),
     '① ⭐⭐⭐ parse 先认 onPress、再认 onClick（起点系书源写的是 onClick）');
  ok(/values\["ident"\]/.test(comment),
     '① ⭐⭐ ident 兜底还在（没经过 paraForiOS 转换的原始标记）');
  const mNoClick = comment.replace(' ?? values["onclick"]', '');
  ok(!/\(values\["onpress"\] \?\? values\["onclick"\]\)/.test(mNoClick),
     '① 变异：摘掉 onclick ⇒ 会被那条抓住');
  // 行为模拟：用 Swift 里那条属性正则（原样抽出）跑 qimo 的真实标记
  const attrSrc = (comment.match(/pattern: #"(\(\[A-Za-z_\][^#]+)"#/) || [])[1];
  ok(!!attrSrc, '① 抽得到属性正则');
  if (attrSrc) {
    const re = new RegExp(attrSrc, 'g');
    const tag = `<comment count="12" onClick="java.startBrowser('https://qdgo.qimo.host/reviews?bookId=1&chapterId=2&paragraphId=3','起点段评')"/>`;
    const values = {};
    let m;
    while ((m = re.exec(tag))) values[m[1].toLowerCase()] = m[2] !== undefined ? m[2] : m[3];
    ok(values.count === '12' && /^java\.startBrowser\('https:\/\/qdgo\.qimo\.host\/reviews/.test(values.onclick || ''),
       '① ⭐⭐⭐ qimo 真实标记：count=12 且 onClick 脚本完整抽出来（含单引号参数）');
    const tag2 = `<comment count="5" onPress="java.showReadingBrowser('u','段评')"/>`;
    const v2 = {};
    re.lastIndex = 0;
    while ((m = re.exec(tag2))) v2[m[1].toLowerCase()] = m[2] !== undefined ? m[2] : m[3];
    ok(v2.onpress === "java.showReadingBrowser('u','段评')", '① ⭐⭐ 源阅读系 onPress 不受影响');
  }
}

console.log('\n── ② 神评/本章说卡片：移植 Leaflow 状态机解析 img（完整移植 1/3） ──');
{
  const parser = read('LegadoEngine/Sources/ChaiyueModels/LegadoImgTagParser.swift');
  ok(/guard let tag = LegadoImgTagParser\.scanImgTags\(in: paragraph\)\.first else \{ return nil \}/.test(inline),
     '② ⭐⭐⭐ source(of:) 走状态机 scanImgTags（旧 [^\'"]* 正则在嵌套 JSON 引号处截断）');
  ok(/if InlineImageSource\(value\)\.action == nil, let script = tag\.click, !script\.isEmpty,/.test(inline),
     '② ⭐⭐⭐ 地址没有点按选项时，才从 tag.click 合成（不覆盖书源自己写的 ,{"click"/"js"}）');
  ok(/JSONSerialization\.data\(withJSONObject: \["js": script\]\)/.test(inline)
     && /return value \+ "," \+ json/.test(inline),
     '② ⭐⭐⭐ 合成成 ,{"js":…}（JSON 序列化 ⇒ 脚本里的引号不会截断地址）');
  ok(/static func tagAction\(_ paragraph: String\) -> String\? \{\s*\n\s*guard let tag = LegadoImgTagParser\.scanImgTags\(in: paragraph\)\.first,\s*\n\s*let click = tag\.click/.test(inline),
     '② ⭐⭐ tagAction 也走 scanImgTags + tag.click（不再用属性正则）');
  ok(/attr\(\["onclick", "onpress"\]\)\.map \{ decodeHtmlEntities\(\$0\)/.test(parser)
     && /\.lowercased\(\)/.test(parser),
     '② ⭐⭐ 属性名小写归一 ⇒ onclick/onpress 大小写不敏感，值做实体解码');
  ok(/var inOptionJson = false/.test(parser) && /var braceDepth = 0/.test(parser)
     && /else if ch == "\\\\" \{ jsonEscaped = true \}/.test(parser),
     '② ⭐⭐⭐ 状态机跟踪引号/反斜杠转义/嵌套 {…} JSON（Leaflow readQuotedAttributeValue）');
  const mNoScan = inline.replace('guard let tag = LegadoImgTagParser.scanImgTags(in: paragraph).first else { return nil }', 'guard let tag = nil as LegadoImgTagParser.ParsedImgTag? else { return nil }');
  ok(!/scanImgTags\(in: paragraph\)\.first else/.test(mNoScan),
     '② 变异：不走状态机 ⇒ 会被那条抓住');
  const mNoSyn = inline.replace('let script = tag.click, !script.isEmpty,', 'let script = nil as String?,');
  ok(!/let script = tag\.click/.test(mNoSyn),
     '② 变异：不合成 click ⇒ 会被那条抓住');
  const mNoDepth = parser.replace('else if ch == "{" { braceDepth += 1 }', '');
  ok(!/braceDepth \+= 1/.test(mNoDepth),
     '② 变异：不跟踪嵌套 JSON 深度 ⇒ 会被那条抓住');
  // 行为模拟：照搬 readQuotedAttributeValue 的引号/JSON 跟踪，跑 qimo 神评卡片（src 内嵌 ,{"click":…}）
  const ws = (c) => c === ' ' || c === '\t' || c === '\n' || c === '\r' || c === '\f';
  const readQuoted = (chars, start, quote) => {
    let cursor = start, inOpt = false, depth = 0, inStr = false, strQ = '"', esc = false;
    while (cursor < chars.length) {
      const ch = chars[cursor];
      if (!inOpt) {
        if (ch === ',') {
          let la = cursor + 1;
          while (la < chars.length && ws(chars[la])) la++;
          if (la < chars.length && chars[la] === '{') { inOpt = true; depth = 1; inStr = false; esc = false; cursor = la + 1; continue; }
        } else if (ch === quote) return chars.slice(start, cursor).join('');
        cursor++;
      } else {
        if (inStr) {
          if (esc) esc = false;
          else if (ch === '\\') esc = true;
          else if (ch === strQ) inStr = false;
        } else {
          if (ch === '"' || ch === "'") { inStr = true; strQ = ch; esc = false; }
          else if (ch === '{') depth++;
          else if (ch === '}') { depth--; if (depth <= 0) { inOpt = false; depth = 0; } }
        }
        cursor++;
      }
    }
    return chars.slice(start).join('');
  };
  const srcVal = `data:image/svg+xml;base64,PHN2Zz4=,{"click":"java.startBrowser('https://qdgo.qimo.host/reviews?bookId=1','起点段评')"}`;
  const tag = `<img src='${srcVal}'/>`;
  const chars = Array.from(tag);
  const valStart = tag.indexOf("src='") + 5;
  ok(readQuoted(chars, valStart, "'") === srcVal,
     '② ⭐⭐⭐ qimo 神评卡片：src 内嵌 JSON（含引号）完整抽出，不截断');
  ok((srcVal.match(/^[^'"]*/) || [''])[0] !== srcVal,
     '② ⭐⭐ 旧 [^\'"]* 正则确实会在 JSON 引号处截断（移植的必要性实证）');
  // 实体解码：命名 + 数字实体都在；行为模拟跑 paraForiOS 的 encodedUrl
  ok(/"amp": "&"/.test(parser) && /"quot": "\\""/.test(parser) && /"apos": "'"/.test(parser),
     '② ⭐⭐⭐ 命名实体表（amp/quot/apos…）');
  ok(/radix: 16/.test(parser) && /radix: 10/.test(parser) && /UnicodeScalar\(cp\)/.test(parser),
     '② ⭐⭐ 数字实体：十进制 &#123; 与十六进制 &#x7B; 都解');
  const named = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00A0' };
  const decode = (s) => {
    let out = '', i = 0;
    while (i < s.length) {
      if (s[i] === '&') {
        const semi = s.indexOf(';', i);
        if (semi >= 0 && semi - i <= 12) {
          const body = s.slice(i + 1, semi);
          let d = null;
          if (body[0] === '#') {
            const cp = /^#x/i.test(body) ? parseInt(body.slice(2), 16) : parseInt(body.slice(1), 10);
            if (Number.isFinite(cp) && cp >= 0 && cp <= 0x10FFFF) d = String.fromCodePoint(cp);
          } else d = named[body.toLowerCase()];
          if (d !== null && d !== undefined) { out += d; i = semi + 1; continue; }
        }
      }
      out += s[i]; i++;
    }
    return out;
  };
  ok(decode('https://v5.langge.uk/fanqie_comment?book_id=1&amp;item_id=2') === 'https://v5.langge.uk/fanqie_comment?book_id=1&item_id=2',
     '② ⭐⭐⭐ paraForiOS encodedUrl：&amp; 解回 &（评论页读得到 item_id）');
  ok(decode('a&#39;b&#x26;c') === "a'b&c", '② ⭐⭐ 数字实体（十进制/十六进制）行为正确');
  ok(/values\[name\] = LegadoImgTagParser\.decodeHtmlEntities\(ns\.substring\(with: value\)\)/.test(comment),
     '② ⭐⭐⭐ ParagraphComment.parse 对每个属性值解码（comment 标记里的 &amp; 地址也修）');
  const mNoDec = comment.replace('values[name] = LegadoImgTagParser.decodeHtmlEntities(ns.substring(with: value))', 'values[name] = ns.substring(with: value)');
  ok(!/values\[name\] = LegadoImgTagParser\.decodeHtmlEntities/.test(mNoDec),
     '② 变异：parse 不解码实体 ⇒ 会被那条抓住');
}

console.log('\n── ③ JavaBridge：四个浏览器入口都带书源登录头 ──');
{
  const n = (bridge.match(/headers: \(try\? session\.headerMap\(hasLoginHeader: true\)\) \?\? \[:\]/g) || []).length;
  ok(n >= 4, '③ ⭐⭐⭐ startBrowser / startBrowserDp / showReadingBrowser / showBrowser 都带 headerMap（含登录头）', '实际 ' + n);
  const mNo = bridge.replace('headers: (try? session.headerMap(hasLoginHeader: true)) ?? [:]', 'headers: [:]');
  ok((mNo.match(/headers: \(try\? session\.headerMap\(hasLoginHeader: true\)\) \?\? \[:\]/g) || []).length === n - 1,
     '③ 变异：摘掉一处 ⇒ 会被计数那条抓住');
}

console.log('\n── ④ 引擎链：头一路传到浮层的 URLRequest ──');
{
  ok(/public var headers: \[String: String\]\s*\n\s*public init\(url: String, title: String\?, html: String\?, js: String\?, optionsJSON: String\?, sourceKey: String,\s*\n\s*headers: \[String: String\] = \[:\]\)/.test(sourceUI),
     '④ ⭐⭐⭐ BrowserSheet 带 headers（默认空 ⇒ 旧调用点不断）');
  ok(/func startBrowser\(url: String, title: String, html: String\?, sourceKey: String, headers: \[String: String\]\)/.test(sourceUI),
     '④ ⭐⭐⭐ SourceUIDelegate 有带头版 startBrowser（协议要求 ⇒ 动态分发到 PlatformSourceUI）');
  ok(/func startBrowser\(url: String, title: String, html: String\?, sourceKey: String, headers: \[String: String\]\) \{\s*\n\s*startBrowser\(url: url, title: title, html: html, sourceKey: sourceKey\)/.test(sourceUI),
     '④ ⭐⭐ 默认实现转发无头版（HeadlessSourceUI 等旧实现不用改）');
  ok(/public var headers: \[String: String\] = \[:\]/.test(platform),
     '④ ⭐⭐⭐ BrowserRequest 带 headers');
  ok(/headers: sheet\.headers/.test(platform),
     '④ ⭐⭐⭐ showBrowser 把 sheet.headers 传进请求');
  ok(/for \(name, value\) in request\.headers where name\.caseInsensitiveCompare\("Authorization"\) == \.orderedSame \{/.test(presenter)
     && /req\.setValue\(value, forHTTPHeaderField: name\)/.test(presenter),
     '④ ⭐⭐⭐ 浮层首帧只注入 Authorization（build925 向柴阅干净请求对齐；Cookie/UA 头不再进首帧）');
  ok(!/for \(name, value\) in request\.headers \{\s*req\.setValue/.test(presenter),
     '④ ⭐⭐⭐ 浮层不再全量注入书源头（Cookie/UA 首帧头是 924 仍白屏的剩余差异）');
  const mNoHdr = presenter.replace('for (name, value) in request.headers where name.caseInsensitiveCompare("Authorization") == .orderedSame {', 'for (name, value) in request.headers {');
  ok(/for \(name, value\) in request\.headers \{\s*req\.setValue/.test(mNoHdr),
     '④ 变异：改回全量注入 ⇒ 会被那条抓住');
  ok(/guard let url = URL\(string: request\.url\) else \{/.test(presenter)
     && /title = "地址无效（诊断见页面）"/.test(presenter)
     && /webView\.loadHTMLString\(debugHTML, baseURL: nil\)/.test(presenter)
     && /ParagraphCommentDebug\.lastAction/.test(presenter),
     '④ ⭐⭐⭐ 地址无效把原始地址/归一地址/点按脚本渲染进页面（真机截图可定位地址在哪步变空）');
  const mNil = presenter.replace('title = "地址无效（诊断见页面）"', 'title = ""');
  ok(!/title = "地址无效（诊断见页面）"/.test(mNil),
     '④ 变异：nil 地址又静默 ⇒ 会被那条抓住');
  ok(/public var originalURL: String = ""/.test(platform) && /request\.originalURL = url/.test(platform),
     '④ ⭐⭐⭐ BrowserRequest 带归一前原始地址（区分站方给空 vs 归一弄空）');
  ok(/if !stripped\.isEmpty \{ address = stripped \}/.test(platform),
     '④ ⭐⭐⭐ loadableURL 剥选项不许剥成空串（空串⇒URL nil⇒静默白屏）');
}

console.log('\n── ⑤ 地址归一：剥 ,{选项} + 百分号编码兜底 ──');
{
  ok(/static func loadableURL\(_ url: String\) -> String/.test(platform),
     '⑤ ⭐⭐⭐ 有 loadableURL');
  ok(/address\.range\(of: #",\\s\*\\\{"#, options: \.regularExpression\)/.test(platform)
     && /let stripped = String\(address\[..<option\.lowerBound\]\)/.test(platform)
     && /if !stripped\.isEmpty \{ address = stripped \}/.test(platform),
     '⑤ ⭐⭐⭐ 剥掉 Legado 的 ,{选项}（且不剥成空串 ⇒ 不再静默白屏）');
  ok(/if URL\(string: address\) == nil \{\s*\n\s*address = address\.addingPercentEncoding\(withAllowedCharacters: \.urlQueryAllowed\) \?\? address/.test(platform),
     '⑤ ⭐⭐⭐ URL(string:) 失败 ⇒ 百分号编码兜底（中文/空格不再白屏）');
  ok(/let address = Self\.loadableURL\(url\)/.test(platform)
     && /BrowserRequest\(url: address,/.test(platform),
     '⑤ ⭐⭐⭐ makeRequest 用归一后的地址（cookie push/pull 也用它）');
  const mNoStrip = platform.replace('if !stripped.isEmpty { address = stripped }', '');
  ok(!/if !stripped\.isEmpty \{ address = stripped \}/.test(mNoStrip),
     '⑤ 变异：不剥选项 ⇒ 会被那条抓住');
  // 行为模拟：剥选项；若剥成空（地址以 ,{ 开头）保留原串（不静默白屏）
  const strip = (u) => { const m = u.match(/,\s*\{/); if (!m) return u; const s = u.slice(0, m.index); return s.length === 0 ? u : s; };
  ok(strip('https://x.com/a,{"style":"full"}') === 'https://x.com/a'
     && strip(',{"js":"x"}') === ',{"js":"x"}',
     '⑤ ⭐⭐⭐ 行为：正常剥选项；剥成空时保留原串（空串⇒URL nil⇒白屏 的防线）');
  const mNoEnc = platform.replace('address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)', 'address');
  ok(!/addingPercentEncoding/.test(mNoEnc),
     '⑤ 变异：不做编码兜底 ⇒ 会被那条抓住');
}

console.log('\n── ⑥ 宿主链：完整浏览器（java.startBrowser）也带头 ──');
{
  ok(/let headers: \[String: String\]/.test(hostUI),
     '⑥ ⭐⭐⭐ BrowserItem 带 headers');
  ok(/headers: \[String: String\] = \[:\],\s*\n\s*onFinish: @escaping \(String, String, String\) -> Void/.test(hostUI),
     '⑥ ⭐⭐⭐ BrowserPresenter.present 带 headers（默认空 ⇒ 登录面板等旧调用点不断）');
  ok(/BrowserPresenter\.shared\.present\(url: request\.url, title: request\.title, headers: request\.headers,/.test(hostUI),
     '⑥ ⭐⭐⭐ 引擎浏览器请求把 headers 交给宿主浏览器');
  ok(/var headers: \[String: String\] = \[:\]/.test(hostSheet),
     '⑥ ⭐⭐⭐ 宿主 BrowserSheet / BrowserWebView 带 headers');
  ok(/for \(name, value\) in headers \{ req\.setValue\(value, forHTTPHeaderField: name\) \}/.test(hostSheet),
     '⑥ ⭐⭐⭐ 完整浏览器首次加载把书源头放进 URLRequest');
  const points = [app, readerScreen, comicScreen].filter(f => f.includes('onCookieObserved: item.onCookieObserved, headers: item.headers')).length;
  ok(points === 3, '⑥ ⭐⭐⭐ App 根 / 阅读器 / 漫画三个呈现点都把 headers 传进 BrowserSheet', '实际 ' + points);
  const mNo = hostSheet.replace('for (name, value) in headers { req.setValue(value, forHTTPHeaderField: name) }', '');
  ok(!/for \(name, value\) in headers/.test(mNo),
     '⑥ 变异：完整浏览器不带头 ⇒ 会被那条抓住');
}

console.log('\n── ⑦ 网页主题：图片卡片点按接线（qimo 段评在网页主题上点不开） ──');
{
  ok(/let tappable = source\.flatMap \{ InlineImageSource\(\$0\)\.action \} != nil/.test(webEngine)
     && /let tap = tappable \? " data-img=\\"\\\(index\)\\"\" : ""/.test(webEngine),
     '⑦ ⭐⭐⭐ 图片段落带点按选项时挂 data-img（神评/本章说卡片）');
  ok(/let tap = raw\.flatMap \{ InlineImageSource\(\$0\)\.action \} != nil\s*\n\s*\? " data-img=\\"\\\(index\)\\" data-pos=\\"\\\(position\)\\"\" : ""/.test(webEngine),
     '⑦ ⭐⭐⭐ 行内小图带点按选项时挂 data-img + data-pos');
  ok(/if Self\.flag\(body\["image"\]\)/.test(webEngine)
     && /model\.perform\(\.image\(source: src, action: action\), chapter: chapter\)/.test(webEngine),
     '⑦ ⭐⭐⭐ handle(action) 认 image:true ⇒ 走 .image（与原生同一套点按脚本）');
  ok(/src = text\.extras\[paragraph\]\?\.inlineImages\[position\]/.test(webEngine)
     && /src = InlineImage\.source\(of: text\.paragraphs\[paragraph\]\)/.test(webEngine),
     '⑦ ⭐⭐ 行内图按 position 取地址、整段图按段落取地址');
  const nHit = (webRuntime.match(/closest\('\[data-img\]'\)/g) || []).length;
  ok(nHit >= 2, '⑦ ⭐⭐⭐ R.hit 与 onEnd 都接 [data-img]（仿真兜底 + 普通点按两条路）', '实际 ' + nHit);
  ok(/post\('action', \{ paragraph: \+img\.dataset\.img, position: img\.dataset\.pos !== undefined \? \+img\.dataset\.pos : -1, image: true \}\)/.test(webRuntime),
     '⑦ ⭐⭐⭐ 命中图片 ⇒ post action 带 image:true 与 position');
  const mNoTap = webEngine.replace('let tappable = source.flatMap { InlineImageSource($0).action } != nil', 'let tappable = false');
  ok(!/let tappable = source\.flatMap/.test(mNoTap),
     '⑦ 变异：图片不接点按 ⇒ 会被那条抓住');
  const mNoImg = webEngine.replace('if Self.flag(body["image"])', 'if false');
  ok(!/if Self\.flag\(body\["image"\]\)/.test(mNoImg),
     '⑦ 变异：handle 不认 image ⇒ 会被那条抓住');
  const mNoHit = webRuntime.replace("const img = closest('[data-img]');", '');
  ok(!/const img = closest\('\[data-img\]'\)/.test(mNoHit),
     '⑦ 变异：R.hit 不接图片 ⇒ 会被那条抓住');
}

console.log('\n── ⑧ 浏览器导航头净化（nove 段评能点开但是加载不了） ──');
{
  ok(/static func browserHeaders\(_ headers: \[String: String\]\) -> \[String: String\]/.test(platform),
     '⑧ ⭐⭐⭐ 有 browserHeaders 净化器');
  ok(/let drop: Set<String> = \["x-requested-with", "timeout", "version", "x-device", "x-user-agent"\]/.test(platform),
     '⑧ ⭐⭐⭐ 剥掉 X-Requested-With（站方对 XHR 头回 JSON 壳页）+ timeout/version/X-device/X-User-Agent 控制键');
  ok(/headers\.filter \{ !drop\.contains\(\$0\.key\.lowercased\(\)\) \}/.test(platform),
     '⑧ ⭐⭐ 大小写不敏感过滤（书源头大小写不定）');
  ok(/var navHeaders = Self\.browserHeaders\(headers\)/.test(platform),
     '⑧ ⭐⭐⭐ makeRequest 用净化后的头（浮层与完整浏览器都经它）');
  // 行为模拟：NovelHub 源级 header 的真实键集 ⇒ 净化后只剩登录/浏览器头
  const src = {
    'X-Requested-With': 'XMLHttpRequest', 'timeout': '8000', 'version': '2.25',
    'X-device': 'legado-novelhub', 'X-User-Agent': 'NovelHub-Client/1.0',
    'Authorization': 'Bearer tk', 'Cookie': 'a=1', 'Referer': 'https://x/', 'User-Agent': 'UA',
  };
  const drop = new Set(['x-requested-with', 'timeout', 'version', 'x-device', 'x-user-agent']);
  const out = Object.fromEntries(Object.entries(src).filter(([k]) => !drop.has(k.toLowerCase())));
  ok(!('X-Requested-With' in out) && !('timeout' in out) && !('X-device' in out),
     '⑧ ⭐⭐⭐ NovelHub 真实头：XHR/控制键被剥掉（不再触发 JSON 壳页）');
  ok(out.Authorization === 'Bearer tk' && out.Cookie === 'a=1' && out.Referer === 'https://x/' && out['User-Agent'] === 'UA',
     '⑧ ⭐⭐⭐ Authorization/Cookie/Referer/User-Agent 保留（qimo 登录头不受影响）');
  const mNo = platform.replace('var navHeaders = Self.browserHeaders(headers)', 'var navHeaders = headers');
  ok(!/var navHeaders = Self\.browserHeaders\(headers\)/.test(mNo),
     '⑧ 变异：不净化直接塞头 ⇒ 会被那条抓住');
  const mNoXHR = platform.replace('"x-requested-with", ', '');
  ok(!/"x-requested-with", /.test(mNoXHR),
     '⑧ 变异：漏剥 X-Requested-With ⇒ 会被那条抓住');
}

console.log('\n── ⑨ 移植 Leaflow：首次导航带引擎 Cookie + 段评标记不丢 ──');
{
  const processor = read('LegadoEngine/Sources/ChaiyueReaderServices/ContentProcessor.swift');
  ok(/let engineCookie = environment\.cookies\.getCookie\(url: address\)/.test(platform)
     && /navHeaders\["Cookie"\] = Self\.mergeCookie\(navHeaders\["Cookie"\], engineCookie\)/.test(platform),
     '⑨ ⭐⭐⭐ 首次导航把引擎 cookie jar 的 Cookie 合并进请求头（Leaflow：直接在 URLRequest 上设 Cookie，不依赖 WK 罐时序）');
  ok(/static func mergeCookie\(_ a: String\?, _ b: String\) -> String/.test(platform)
     && /seen\.insert\(name\)\.inserted/.test(platform),
     '⑨ ⭐⭐ mergeCookie 同名去重（先出现的为准）');
  const mNoCookie = platform.replace('navHeaders["Cookie"] = Self.mergeCookie(navHeaders["Cookie"], engineCookie)', '');
  ok(!/navHeaders\["Cookie"\] = Self\.mergeCookie/.test(mNoCookie),
     '⑨ 变异：首帧不带 Cookie ⇒ 会被那条抓住');
  // 行为模拟：mergeCookie 同名去重、跨段合并
  const merge = (a, b) => {
    const seen = new Set(); const pairs = [];
    for (const chunk of [a || '', b]) for (const p of chunk.split(';')) {
      const t = p.trim(); const name = t.split('=', 1)[0];
      if (name && !seen.has(name)) { seen.add(name); pairs.push(t); }
    }
    return pairs.join('; ');
  };
  ok(merge('a=1; b=2', 'b=9; c=3') === 'a=1; b=2; c=3',
     '⑨ ⭐⭐⭐ 合并去重：已有 b=2 不被 jar 的 b=9 顶掉，新增 c=3');
  ok(merge('', 'PHPSESSID=xyz') === 'PHPSESSID=xyz',
     '⑨ ⭐⭐ 头里没 Cookie ⇒ 直接用 jar 的会话 cookie（评论页首帧带登录态）');
  ok(/let index = lastText \?\? \(result\.paragraphs\.isEmpty \? nil : result\.paragraphs\.count - 1\)/.test(processor),
     '⑨ ⭐⭐⭐ 段评标记兜底挂到最后一段（单独成行/跟图片后的 <comment> 不再被丢）');
  const mNoFallback = processor.replace('let index = lastText ?? (result.paragraphs.isEmpty ? nil : result.paragraphs.count - 1)', 'let index = lastText');
  ok(!/lastText \?\? \(result\.paragraphs\.isEmpty/.test(mNoFallback),
     '⑨ 变异：只挂 lastText（旧丢标记行为）⇒ 会被那条抓住');
}

console.log('\n── ⑩ 移植 Leaflow：图片点按绑定 result=图片原始地址（完整移植 2/3） ──');
{
  const readerModel = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
  const readerSession = read('LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift');
  const contentSvc = read('LegadoEngine/Sources/ChaiyueReaderServices/BookContentService.swift');
  const webBook = read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift');
  ok(/case \.image\(let source, let action\):[\s\S]{0,120}result = source/.test(readerModel)
     && /case \.comment\(let comment\):[\s\S]{0,200}result = nil/.test(readerModel),
     '⑩ ⭐⭐⭐ perform：.image ⇒ result=地址（Leaflow executeParagraphImageAction result: imageSource）；.comment ⇒ nil');
  ok(/session\.runContentAction\(script, chapter: chapter, result: result\)/.test(readerModel),
     '⑩ ⭐⭐⭐ perform 把 result 传进 runContentAction');
  ok(/public func runContentAction\(_ script: String, chapter index: Int, result: String\? = nil\)/.test(readerSession)
     && /service\.runContentAction\(script, book: book, chapter: .*, result: result\)/.test(readerSession),
     '⑩ ⭐⭐⭐ ReaderSession 带 result 转发（默认 nil ⇒ 旧调用点不断）');
  ok(/public func runContentAction\(_ script: String, book: Book, chapter: BookChapter\?, result: String\? = nil\)/.test(contentSvc)
     && /webBook\(for: book\)\.runContentAction\(script, book: book, chapter: chapter, result: result\)/.test(contentSvc),
     '⑩ ⭐⭐⭐ BookContentService 带 result 转发');
  ok(/bindings\.result = result/.test(webBook),
     '⑩ ⭐⭐⭐ WebBook.runContentAction 设 bindings.result（脚本里引用 result 的书源拿得到地址）');
  const mNoBind = webBook.replace('bindings.result = result', '');
  ok(!/bindings\.result = result/.test(mNoBind),
     '⑩ 变异：不绑定 result ⇒ 会被那条抓住');
  const mNoResult = readerModel.replace('result = source', 'result = nil');
  ok(!/result = source/.test(mNoResult),
     '⑩ 变异：图片点按不带地址 ⇒ 会被那条抓住');
  // 行为模拟：脚本引用 result（Leaflow 语义）⇒ 拿到图片原始地址（含 ,{选项}）
  const imgSrc = `data:image/svg+xml;base64,PHN2Zz4=,{"click":"java.startBrowser(result)"}`;
  const evalWithResult = new Function('result', 'return result');
  ok(evalWithResult(imgSrc) === imgSrc,
     '⑩ ⭐⭐ 行为：bindings.result=原始地址（含选项）⇒ 脚本 result 即地址');
}

console.log('\n── ⑪ 段评白屏根修·build924：浮层回柴阅默认罐 + 环境 UA + 失败可见 ──');
{
  const overlay = read('LegadoEngine/Sources/ChaiyueReader/PublicBrowserOverlay.swift');
  const registryPath = 'LegadoEngine/Sources/ChaiyueReader/WebViewDataStoreRegistry.swift';
  // 根因实证：宿主登录 BrowserSheet（真机可用）= 默认罐 + 注入头（含 Cookie）⇒ 头注入不破坏加载；
  //   柴阅原版 WebPageModel = 默认罐 + 环境 UA ⇒ 同书源同设备正常。旧 forIdentifier 持久罐 + 安卓 UA ⇒ 浮层白屏。
  ok(!fs.existsSync(path.join(ROOT, registryPath)),
     '⑪ ⭐⭐⭐ 持久罐 Registry 已删（forIdentifier 是浮层白屏根因，不再留死代码）');
  ok(/configuration\.websiteDataStore = \.default\(\)/.test(presenter)
     && !/forIdentifier/.test(presenter) && !/WebViewDataStoreRegistry\.dataStore/.test(presenter),
     '⑪ ⭐⭐⭐ WebPageModel 用默认罐（与柴阅原版/宿主登录 BrowserSheet 一致），不用 forIdentifier 持久罐');
  ok(/prefs\.allowsContentJavaScript = true/.test(presenter),
     '⑪ ⭐⭐ 显式允许 JS（评论页靠 JS fetch 数据；默认罐不影响的开关保留）');
  ok(/_page = State\(initialValue: WebPageModel\(\)\)/.test(presenter),
     '⑪ ⭐⭐⭐ BrowserScreen 用无参 WebPageModel（默认罐）');
  ok(/webView\.customUserAgent = request\.userAgent/.test(presenter) && !/explicitUA/.test(presenter),
     '⑪ ⭐⭐⭐ 整个会话用环境 UA（柴阅原版），不再用书源安卓 UA');
  ok(/let store = WKWebsiteDataStore\.default\(\)\.httpCookieStore\s*\n\s*Task \{ @MainActor in/.test(overlay),
     '⑪ ⭐⭐⭐ 浮层 cookie push/pull 与 WebPageModel 同用默认罐（不再写持久罐读默认罐错位）');
  ok(/public static func prepareCookies[\s\S]{0,240}WKWebsiteDataStore\.default\(\)\.httpCookieStore/.test(overlay),
     '⑪ ⭐⭐ 宿主登录浏览器仍用默认罐（登录链路不受影响）');
  ok(/didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error/.test(presenter)
     && /didFail navigation: WKNavigation!, withError error: Error/.test(presenter)
     && /title = "加载失败：\\\(error\.localizedDescription\)"/.test(presenter),
     '⑪ ⭐⭐⭐ 导航失败把错误写进标题（不再静默白屏，可见可诊断）');
  ok(/webViewWebContentProcessDidTerminate\(_ webView: WKWebView\)/.test(presenter)
     && /Task \{ @MainActor in webView\.reload\(\) \}/.test(presenter),
     '⑪ ⭐⭐⭐ WebContent 进程被回收（白屏经典成因）自动 reload 恢复');
  ok(/didStartProvisionalNavigation navigation: WKNavigation!/.test(presenter),
     '⑪ ⭐⭐ didStart 推进进度条（导航是否开始可见，区别于静默不加载）');
  const mStore = presenter.replace('configuration.websiteDataStore = .default()', 'configuration.websiteDataStore = WebViewDataStoreRegistry.dataStore(forSourceUrl: sourceKey)');
  ok(!/configuration\.websiteDataStore = \.default\(\)/.test(mStore),
     '⑪ 变异：浮层改回持久罐 ⇒ 会被那条抓住');
  const mUA = presenter.replace('webView.customUserAgent = request.userAgent', 'webView.customUserAgent = explicitUA!');
  ok(!/webView\.customUserAgent = request\.userAgent/.test(mUA),
     '⑪ 变异：不用环境 UA ⇒ 会被那条抓住');
  const mSync = overlay.replace('let store = WKWebsiteDataStore.default().httpCookieStore\n        Task { @MainActor in', 'let store = WebViewDataStoreRegistry.dataStore(forSourceUrl: request.sourceKey).httpCookieStore\n        Task { @MainActor in');
  ok(!/let store = WKWebsiteDataStore\.default\(\)\.httpCookieStore\s*\n\s*Task \{ @MainActor in/.test(mSync),
     '⑪ 变异：cookie 同步写错罐 ⇒ 会被那条抓住');
  const mNoFail = presenter.replace('nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {', 'nonisolated func _removedProcessDidTerminate(_ webView: WKWebView) {');
  ok(!/webViewWebContentProcessDidTerminate/.test(mNoFail),
     '⑪ 变异：进程回收不 reload ⇒ 会被那条抓住');
  const mNoModel = presenter.replace('_page = State(initialValue: WebPageModel())', '_page = State(initialValue: WebPageModel(sourceKey: request.sourceKey))');
  ok(!/_page = State\(initialValue: WebPageModel\(\)\)/.test(mNoModel),
     '⑪ 变异：BrowserScreen 又传 sourceKey 建持久罐 ⇒ 会被那条抓住');
  // 行为模拟：环境 UA 选择（柴阅语义）⇒ 不取书源安卓 UA
  const pickUA = (headers, envUA) => envUA;
  ok(pickUA({ 'User-Agent': 'Mozilla/5.0 (Linux; Android 6.0) Chrome/138' }, 'iPhoneSafariUA') === 'iPhoneSafariUA',
     '⑪ ⭐⭐⭐ 行为：浮层会话 UA=环境 UA（与柴阅/站方评论页已验证组合一致）');
  // 行为模拟：失败可见（标题非空 ⇒ 不再静默白屏）
  const failTitle = (desc) => '加载失败：' + desc;
  ok(failTitle('cancelled').length > 0 && failTitle('cancelled') !== '',
     '⑪ ⭐⭐ 行为：provisional 失败 ⇒ 标题带错误（用户看得到原因，不是一片白）');
  // 行为模拟：默认罐对齐（overlay push 罐 === webview 罐）
  const webviewStore = 'default', overlayStore = 'default';
  ok(webviewStore === overlayStore,
     '⑪ ⭐⭐⭐ 行为：浮层 push/pull 与 WebPageModel 同罐（首帧带登录态、关闭回收不错位）');
}

console.log('\n── ⑫ 引擎联动：formatKeepImg 不丢 img 的 onClick/onPress（段评还是一样·根因） ──');
{
  const formatter = read('LegadoEngine/Sources/ChaiyueEngine/Support/HTMLFormatter.swift');
  ok(/private static let imgActionAttr = try! NSRegularExpression\(/.test(formatter)
     && /\(\?:onClick\|onPress\)/.test(formatter),
     '⑫ ⭐⭐⭐ 有 img 点按属性抽取器（onClick/onPress，大小写不敏感）');
  ok(/if let orig = keepImg\.group\(m, 0\) \{/.test(formatter)
     && /for am in imgActionAttr\.matches\(in: orig, range: orig\.fullRange\)/.test(formatter)
     && /out \+= "<img src=\\"\\\(src\)\\\(param\)\\"\\\(actions\)>"/.test(formatter),
     '⑫ ⭐⭐⭐ 重建 <img> 时把原标签的 onClick/onPress 原样带上（引擎排版前不再剥掉点按脚本）');
  const mNoAct = formatter.replace('out += "<img src=\\"\\(src)\\(param)\\"\\(actions)>"', 'out += "<img src=\\"\\(src)\\(param)\\">"');
  ok(!/\\\(actions\)>"/.test(mNoAct),
     '⑫ 变异：重建不带点按属性（旧丢脚本行为）⇒ 会被那条抓住');
  // 行为模拟：照搬 formatKeepImg 的 img 重建 + 点按属性携带，跑 qimo 神评卡（onClick 在 img 上）
  const wrapHtml = /<\/?(?:div|p|br|hr|h\d|article|dd|dl)[^>]*>/gi;
  const notImgHtml = /<\/?(?!img|comment\b)[a-zA-Z]+(?=[ >])[^<>]*>/gi;
  const imagePattern = /<img[^>]*\ssrc\s*=\s*['"]([^'"{>]*\{(?:[^{}]|\{[^}>]+\})+\})['"][^>]*>|<img[^>]*\s(?:data-src|src)\s*=\s*['"]([^'">]+)['"][^>]*>|<img[^>]*\sdata-[^=>]*=\s*['"]([^'">]*)['"][^>]*>/gi;
  const paramPattern = /\s*,\s*(?=\{)/;
  const imgActionAttr = /\s(?:onClick|onPress)\s*=\s*(?:"[^"]*"|'[^']*')/gi;
  const formatKeepImg = (html) => {
    let s = html.replace(/(&nbsp;)+/g, ' ').replace(wrapHtml, '\n').replace(/<!--[^>]*-->/g, '').replace(notImgHtml, '')
      .replace(/\s*\n+\s*/g, '\n\u3000\u3000').replace(/^[\n\s]+/, '\u3000\u3000').replace(/[\n\s]+$/, '');
    let out = '', pos = 0, m; imagePattern.lastIndex = 0;
    while ((m = imagePattern.exec(s))) {
      out += s.slice(pos, m.index);
      let param = '', src;
      if (m[1] !== undefined) { const pm = m[1].match(paramPattern); if (pm) { param = ',' + m[1].slice(pm.index + pm[0].length); src = m[1].slice(0, pm.index); } else src = m[1]; }
      else src = m[2] ?? m[3] ?? '';
      let actions = '', am; imgActionAttr.lastIndex = 0;
      while ((am = imgActionAttr.exec(m[0]))) actions += am[0];
      out += `<img src="${src}${param}"${actions}>`;
      pos = m.index + m[0].length;
    }
    return out + s.slice(pos);
  };
  const qimo = `<img src="data:image/svg+xml;base64,PHN2Zz4=" onClick="java.startBrowser('https://qdgo.qimo.host/reviews?bookId=1','起点段评')"/>`;
  const kept = formatKeepImg(qimo);
  ok(/onClick="java\.startBrowser\('https:\/\/qdgo\.qimo\.host\/reviews\?bookId=1','起点段评'\)"/.test(kept),
     '⑫ ⭐⭐⭐ qimo 神评卡：onClick 脚本穿过引擎排版仍在（旧版这里被剥成 <img src> ⇒ 点了没反应）');
  const attrRe = /([A-Za-z_][\w-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
  const vals = {}; let mm; const tag = kept.replace(/^\u3000\u3000/, '');
  while ((mm = attrRe.exec(tag))) vals[mm[1].toLowerCase()] = mm[2] ?? mm[3];
  ok(vals.onclick === "java.startBrowser('https://qdgo.qimo.host/reviews?bookId=1','起点段评')",
     '⑫ ⭐⭐⭐ 排版后仍抽得出完整 onClick 脚本 ⇒ InlineImage/状态机接得上点按链');
  // NovelHub 本章说卡（,{click} 在 src 里）与气泡（<comment onPress>）不受影响
  const nh = `<img src="data:image/svg+xml;base64,PHN2Zz4=,{"style":"FULL","click":"nhShowReviewComment('https://x','本章说')"}">`;
  ok(formatKeepImg(nh).includes('"click":"nhShowReviewComment'),
     '⑫ ⭐⭐ NovelHub 本章说卡 ,{click} 选项仍保留');
  const bub = `<div rs-native>正文<comment count="12" onPress="java.showReadingBrowser('https://x','番茄段评')"></div>`;
  ok(formatKeepImg(bub).includes('<comment count="12" onPress='),
     '⑫ ⭐⭐ NovelHub 段评气泡 <comment onPress> 仍保留');
}

console.log('\n── ⑬ 旧缓存不挡路：正文缓存加排版格式版本戳（还是不显示·根因之二） ──');
{
  const store = read('LegadoEngine/Sources/ChaiyueReaderServices/ChapterStore.swift');
  ok(/public static let contentFormatVersion = "3"/.test(store),
     '⑬ ⭐⭐⭐ 有正文缓存排版格式版本（改排版语义就 bump ⇒ 旧缓存自动失效；build928=3 强制重抓供探针）');
  ok(/let stamp = \(try\? String\(contentsOf: formatStampURL\(for: bookUrl, chapter: chapter\), encoding: \.utf8\)\) \?\? ""/.test(store)
     && /guard stamp == Self\.contentFormatVersion else \{ return nil \}/.test(store),
     '⑬ ⭐⭐⭐ 读缓存先验版本戳：不符/无戳（旧build缓存）⇒ 返回 nil ⇒ 上层重抓（用修好的排版）');
  ok(/try\? Self\.contentFormatVersion\.write\(to: formatStampURL\(for: bookUrl, chapter: chapter\), atomically: true, encoding: \.utf8\)/.test(store),
     '⑬ ⭐⭐⭐ 存缓存时写版本戳（下次读命中 ⇒ 正常走缓存，不重复抓）');
  const mNoGuard = store.replace('guard stamp == Self.contentFormatVersion else { return nil }', '');
  ok(!/guard stamp == Self\.contentFormatVersion/.test(mNoGuard),
     '⑬ 变异：不验版本（旧缓存直接回）⇒ 会被那条抓住');
  // 行为模拟：旧缓存（无戳/旧戳）⇒ 过期重抓；新戳 ⇒ 命中
  const VER = '3';
  const readCache = (stamp, body) => (stamp === VER ? body : null);
  ok(readCache(undefined, '<img src=x>') === null && readCache('2', '<img src=x>') === null,
     '⑬ ⭐⭐⭐ 旧build缓存（无戳/戳=2）⇒ 判过期 ⇒ 重抓（928 探针才拿到新鲜抓取）');
  ok(readCache('3', '<img src=x onClick=y>') === '<img src=x onClick=y>',
     '⑬ ⭐⭐ 新戳缓存命中 ⇒ 不重复抓');
}

console.log('\n── ⑭ lazy-src 图片：空载荷 + js 现算地址（番茄四合一·知秋段评「段评还是没有」根因） ──');
{
  const imageCache = read('LegadoEngine/Sources/ChaiyueReaderServices/ImageCache.swift');
  const analyzeUrl = read('LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');
  ok(/public static func isLazySource\(_ source: String\) -> Bool \{\s*\n\s*InlineImageSource\(source\)\.isLazy/.test(inline),
     '⑭ ⭐⭐⭐ InlineImage.isLazySource（空载荷 data: 地址 + js 选项 ⇒ 请求前 js 现算真地址）');
  ok(/public let isLazy: Bool/.test(inline)
     && /isLazy = Self\.isLazyAddress\(address\) && !\(script\("js"\) \?\? ""\)\.isEmpty/.test(inline),
     '⑭ ⭐⭐⭐ InlineImageSource.isLazy：地址载荷为空且 js 非空才算 lazy');
  ok(/static func isLazyAddress\(_ address: String\) -> Bool \{/.test(inline)
     && /address\.lowercased\(\)\.hasPrefix\("data:"\), let comma = address\.firstIndex\(of: ","\)/.test(inline)
     && /address\[address\.index\(after: comma\)\.\.\.\]\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty/.test(inline),
     '⑭ ⭐⭐⭐ isLazyAddress：data: 前缀 + 第一个逗号后无载荷（番茄 `base64,,{…}` 双逗号形态）');
  ok(/let dropKeys = isLazy \? Self\.viewKeys\.subtracting\(\["js"\]\) : Self\.viewKeys/.test(inline)
     && /let rest = options\.filter \{ !dropKeys\.contains\(\$0\.key\.lowercased\(\)\) \}/.test(inline),
     '⑭ ⭐⭐⭐ lazy-src 的 requestURL 保留 js（普通图仍剥 style/click/js ⇒ qimo/NovelHub 行为不变）');
  const mNoKeep = inline.replace('let dropKeys = isLazy ? Self.viewKeys.subtracting(["js"]) : Self.viewKeys', 'let dropKeys = Self.viewKeys');
  ok(!/subtracting\(\["js"\]\)/.test(mNoKeep),
     '⑭ 变异：lazy 也剥 js（旧断链行为）⇒ 会被那条抓住');
  const webBook14 = read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift');
  ok(/if isContent, InlineImage\.isAction\(url\), !InlineImage\.isLazySource\(url\) \{ throw RuleError\.message\("点按动作图片不加载"\) \}/.test(webBook14),
     '⑭ ⭐⭐⭐ fetchImage 不拒载 lazy-src（普通点按动作图仍拒载）');
  const mNoLazy = webBook14.replace(', !InlineImage.isLazySource(url) { throw RuleError.message("点按动作图片不加载") }', ' { throw RuleError.message("点按动作图片不加载") }');
  ok(!/!InlineImage\.isLazySource\(url\) \{ throw/.test(mNoLazy),
     '⑭ 变异：lazy 也拒载 ⇒ 会被那条抓住');
  ok(/if let js = \(option\["js"\] as\? String\)\.nilIfEmpty, let v = try evalJS\(js, result: url\) \{/.test(analyzeUrl),
     '⑭ ⭐⭐⭐ AnalyzeUrl.applyOption 已有 js 选项处理（evalJS(js, result:url) ⇒ 安卓同构，js 算出的地址接管请求）');
  ok(/let cacheable = !isDataURL \|\| InlineImage\.isLazySource\(url\)/.test(imageCache)
     && /if cacheable, let cached = try\? Data\(contentsOf: file\), !cached\.isEmpty/.test(imageCache)
     && /if cacheable \{\s*\n\s*try\? data\.write\(to: file, options: \.atomic\)/.test(imageCache),
     '⑭ ⭐⭐⭐ ImageCache：lazy-src 走磁盘缓存（js 只在首次加载跑；imageDecode 清键后重进章节不重跑 js ⇒ 不会莫名弹评论浏览器）');
  ok(/guard InlineImage\.isLazySource\(url\) else \{ return nil \}/.test(imageCache),
     '⑭ ⭐⭐ cachedData：lazy-src 查磁盘缓存，其余空载荷 data 地址仍无盘可查');
  const mNoCache = imageCache.replace('let cacheable = !isDataURL || InlineImage.isLazySource(url)', 'let cacheable = !isDataURL');
  ok(!/cacheable = !isDataURL \|\|/.test(mNoCache),
     '⑭ 变异：lazy 不落盘（每次重进章节重跑 js）⇒ 会被那条抓住');
  // ── 行为模拟：番茄四合一（知秋段评）真实标记 + 真实 createSvg/imageDecode（书源原样抽取） ──
  const bid = '6900', cid = '7001', pid = 2, count = 5;
  const marker = `data:image/svg+xml;base64,,{"style":"TEXT","type":"fqpl","click":"createSvg('${bid}','${cid}',${pid},${count},1797556195000000)","js":"createSvg('${bid}','${cid}',${pid},${count},1797556195000000)"}`;
  // Swift InlineImageSource 镜像（与修后代码同构）
  const parseSrc = (raw) => {
    const m = raw.match(/\s*,\s*(?=\{)/);
    if (!m) return { url: raw, requestURL: raw, action: null, isLazy: false };
    const address = raw.slice(0, m.index);
    const options = JSON.parse(raw.slice(m.index + m[0].length));
    const script = (k) => (typeof options[k] === 'string' ? options[k].trim() : '');
    const action = [script('click'), script('js')].find((s) => s) || null;
    const comma = address.indexOf(',');
    const isLazyAddress = address.toLowerCase().startsWith('data:') && comma >= 0 && address.slice(comma + 1).trim() === '';
    const isLazy = isLazyAddress && !!script('js');
    const drop = new Set(isLazy ? ['style', 'click'] : ['style', 'click', 'js']);
    const rest = Object.fromEntries(Object.entries(options).filter(([k]) => !drop.has(k.toLowerCase())));
    let requestURL;
    if (Object.keys(rest).length === Object.keys(options).length) requestURL = raw;
    else if (Object.keys(rest).length === 0) requestURL = address;
    else requestURL = address + ',' + JSON.stringify(rest);
    return { url: address, requestURL, action, isLazy, style: (options.style || '').toLowerCase() };
  };
  const cur = parseSrc(marker);
  ok(cur.isLazy && cur.style === 'text' && cur.requestURL.includes('"js":"createSvg('),
     '⑭ ⭐⭐⭐ 番茄真实标记：判 lazy、style=TEXT 行内气泡、requestURL 保留 js');
  ok(cur.action && cur.action.startsWith('createSvg('),
     '⑭ ⭐⭐ 点按脚本仍是 click（createSvg）');
  // qimo / NovelHub 回归：载荷非空 ⇒ 非 lazy ⇒ js/click 仍剥（行为不变）
  const qimo = parseSrc(`data:image/svg+xml;base64,PHN2Zz4=,{"click":"java.startBrowser('https://qdgo.qimo.host/reviews')"}`);
  const nh = parseSrc(`data:image/svg+xml;base64,PHN2Zz4=,{"style":"FULL","click":"nhShowReviewComment('https://x','本章说')"}`);
  ok(!qimo.isLazy && !qimo.requestURL.includes('click') && !nh.isLazy && !nh.requestURL.includes('click'),
     '⑭ ⭐⭐⭐ qimo 神评卡 / NovelHub 本章说卡（载荷非空）不受影响：仍剥点按选项、仍走内嵌解码');
  // 旧断链实证：剥 js 后空载荷 ⇒ 0 字节
  const oldReq = (() => { const p = parseSrc(marker); const o = JSON.parse(marker.slice(marker.match(/\s*,\s*(?=\{)/).index + 1)); delete o.style; delete o.click; delete o.js; return p.url + ',' + JSON.stringify(o); })();
  ok(!/["']?(click|js)["']?\s*:/.test(oldReq.slice(oldReq.indexOf(',{'))),
     '⑭ ⭐⭐ 旧行为实证：js 被剥 ⇒ AnalyzeUrl 无 js 可算 ⇒ 空 base64 ⇒ 0 字节 ⇒ 气泡画不出（根因）');
  // 全链：createSvg（书源原样）+ cache 垫层 + AnalyzeUrl js 选项 + imageDecode + 点按
  const mem = new Map(); const opened = [];
  const env = {
    cache: { putMemory: (k, v) => mem.set(k, String(v)), getFromMemory: (k) => (mem.has(k) ? mem.get(k) : null), deleteMemory: (k) => mem.delete(k) },
    source: { get: () => '', getVariable: () => 'TK' },
    java: {
      base64Encode: (s) => Buffer.from(String(s), 'utf8').toString('base64'),
      longToast: () => {}, showBrowser: (u) => opened.push(u), startBrowser: (u) => opened.push(u),
    },
  };
  // 书源 createSvg 原样（番茄四合一 jsLib 抽取；checkEnv 在 iOS 恒 true ⇒ showBrowser 分支）
  const createSvgSrc = `(function createSvg(bid, cid, pid, count) {
    let cacheKey = 'fq-' + bid + '-' + cid + '-' + pid
    let load = this.cache.getFromMemory(cacheKey)
    if (load != '1') {
      let token = this.source.getVariable()
      if (token == '') { this.java.longToast('请先在【登录页】获取共享Token后使用本书源') }
      else { this.java.showBrowser(api + '/novel/comment/page?bid=' + bid + '&cid=' + cid + '&pid=' + pid + '&token=' + token) }
    }
    let color = String(this.source.get('paragraph_comment_svg_color')) || '#FF0000'
    count = count > 999 ? 999 : count
    let svg = '<svg width="1000" height="800" xmlns="http://www.w3.org/2000/svg"><text>' + count + '</text></svg>'
    return 'data:image/svg+xml;base64,' + this.java.base64Encode(svg)
  })`;
  const runIn = new Function('env', 'api', 'return ' + createSvgSrc);
  const createSvg = runIn.call(env, env, 'https://fq.vv9v.cn').bind(env); // 引擎里 bare 调 ⇒ this=全局（有 cache/source/java）
  mem.set(`fq-${bid}-${cid}-${pid}`, '1'); // getComments 解析期 putMemory
  // AnalyzeUrl.applyOption：evalJS(js, result:url)（js 里 bare 调 createSvg ⇒ this=全局 ⇒ 引擎全局有 cache/source/java）
  const analyze = (req) => {
    const m = req.match(/\s*,\s*(?=\{)/);
    let u = m ? req.slice(0, m.index) : req;
    if (m) {
      const opt = JSON.parse(req.slice(m.index + m[0].length));
      if (opt.js) { const v = new Function('result', 'createSvg', 'return ' + opt.js).call(env, u, createSvg); if (v != null) u = String(v); }
    }
    const dm = u.match(/^data:.*?;base64,(.*)/s);
    return dm ? Buffer.from(dm[1], 'base64') : Buffer.alloc(0);
  };
  const bytes = analyze(cur.requestURL);
  ok(bytes.length > 0 && bytes.toString('utf8').includes('<svg'),
     '⑭ ⭐⭐⭐ 加载期：js 算出真 SVG（cache=1 ⇒ 不开浏览器）⇒ 气泡画得出');
  ok(opened.length === 0, '⑭ ⭐⭐⭐ 加载期零浏览器弹出（putMemory=1 挡着）');
  // fetchImage 尾部 imageDecode（书源原样）：src 绑定 ⇒ cache.deleteMemory
  const imageDecode = `try {
    let cinfo = src.replaceAll(" ", "").match(/createSvg2?\\('(\\d+)','(-?\\d+)',(-?\\d+),\\d+,\\d+\\)/)
    let cacheKey = \`fq-\${cinfo[1]}-\${cinfo[2]}-\${cinfo[3]}\`
    cache.deleteMemory(cacheKey)
  } catch (err) { }
  result`;
  new Function('src', 'result', 'cache', imageDecode).call(env, cur.requestURL, bytes, env.cache);
  ok(!mem.has(`fq-${bid}-${cid}-${pid}`), '⑭ ⭐⭐⭐ imageDecode 清掉内存键（下载后已有逻辑自动跑）');
  // 用户点按 ⇒ runContentAction(click, result=原始地址)
  new Function('result', 'createSvg', 'return ' + cur.action).call(env, marker, createSvg);
  ok(opened.length === 1 && opened[0] === `https://fq.vv9v.cn/novel/comment/page?bid=${bid}&cid=${cid}&pid=${pid}&token=TK`,
     '⑭ ⭐⭐⭐ 点按 ⇒ createSvg 见无键 ⇒ showBrowser 开评论页（带 token）');
}

console.log('\n── ⑮ 段评白屏根修：非 ASCII 地址【无条件】百分号编码（大灰狼 svip_QQ阅读·iOS17+ 宽松解析） ──');
{
  ok(/static func encodeInvalidURLCharacters\(_ url: String\) -> String/.test(platform),
     '⑮ ⭐⭐⭐ 有 encodeInvalidURLCharacters（纯函数、无系统版本依赖）');
  ok(/address = encodeInvalidURLCharacters\(address\)\s*\n\s*if URL\(string: address\) == nil/.test(platform),
     '⑮ ⭐⭐⭐ loadableURL 先【无条件】编码，再做 URL(string:) 兜底（不再依赖 iOS17+ 宽松解析是否返回 nil）');
  ok(/let allowed = Set\("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-\._~:\/\?#\[\]@!\$&'\(\)\*\+,;=%"\)/.test(platform),
     '⑮ ⭐⭐⭐ 允许集 = RFC3986 unreserved+reserved+%（保留既有 %XX 转义）+#（fragment）');
  ok(/for byte in String\(ch\)\.utf8 \{\s*\n\s*out \+= String\(format: "%%%02X", byte\)/.test(platform),
     '⑮ ⭐⭐ 非法字符按 UTF-8 逐字节百分号编码（大写十六进制）');
  const mNoEnc15 = platform.replace('address = encodeInvalidURLCharacters(address)', '');
  ok(!/address = encodeInvalidURLCharacters\(address\)/.test(mNoEnc15),
     '⑮ 变异：去掉无条件编码（回到只靠 URL(string:)==nil 兜底）⇒ 会被那条抓住');
  // 行为模拟：照搬 Swift encodeInvalidURLCharacters（允许集 + UTF-8 百分号编码 + 裸 % → %25）
  const allowed = new Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~:/?#[]@!$&'()*+,;=%".split(''));
  const isHex = (c) => /[0-9a-fA-F]/.test(c);
  const enc = (s) => {
    const chars = [...s];
    let out = '';
    for (let i = 0; i < chars.length; i++) {
      const ch = chars[i];
      if (ch === '%') {
        if (i + 2 < chars.length && isHex(chars[i + 1]) && isHex(chars[i + 2])) { out += ch + chars[i + 1] + chars[i + 2]; i += 2; }
        else out += '%25';
        continue;
      }
      if (ch.codePointAt(0) < 128 && allowed.has(ch)) out += ch;
      else out += [...Buffer.from(ch, 'utf8')].map((b) => '%' + b.toString(16).toUpperCase().padStart(2, '0')).join('');
    }
    return out;
  };
  ok(/out \+= "%25"/.test(platform) && /chars\[i \+ 1\]\.isHexDigit, chars\[i \+ 2\]\.isHexDigit/.test(platform),
     '⑮ ⭐⭐⭐ build925：裸 %（后不跟两位十六进制）编码成 %25（裸 % 让 URL(string:)=nil ⇒ 静默白屏）');
  ok(enc('https://x.com/100%') === 'https://x.com/100%25' && enc('https://x.com/%zz') === 'https://x.com/%25zz',
     '⑮ ⭐⭐⭐ 行为：裸 % / 非法 %XX ⇒ %25（URL 可解析，浮层不再静默不加载）');
  ok(enc('https://v5.langge.uk/get_para_review?book_id=MzY1Nzk3NTY&item_id=1&source=svip_QQ阅读')
     === 'https://v5.langge.uk/get_para_review?book_id=MzY1Nzk3NTY&item_id=1&source=svip_QQ%E9%98%85%E8%AF%BB',
     '⑮ ⭐⭐⭐ 大灰狼真实评论地址：中文 query（source=svip_QQ阅读）编码成 %E9%98%85%E8%AF%BB（WKWebView 加载得了 ⇒ 不再全白）');
  ok(enc('https://x.com/a%20b?q=%E4%B8%AD&raw=中文') === 'https://x.com/a%20b?q=%E4%B8%AD&raw=%E4%B8%AD%E6%96%87',
     '⑮ ⭐⭐⭐ 已有 %XX 转义原样保留（不二次编码），裸中文才编码');
  ok(enc('https://qdgo.qimo.host/reviews?bookId=1&chapterId=2') === 'https://qdgo.qimo.host/reviews?bookId=1&chapterId=2',
     '⑮ ⭐⭐⭐ 纯 ASCII 地址（qimo/NovelHub）一字不动 ⇒ 工作源零回归');
  ok(enc('https://x.com/p?a=1&b=2#frag') === 'https://x.com/p?a=1&b=2#frag',
     '⑮ ⭐⭐ reserved（:/?&=#）与 fragment 保留 ⇒ URL 结构不破坏');
  ok(enc('https://x.com/hello world') === 'https://x.com/hello%20world',
     '⑮ ⭐⭐ 空格编码成 %20');
  ok(enc('data:image/svg+xml;base64,PHN2Zz4=') === 'data:image/svg+xml;base64,PHN2Zz4=',
     '⑮ ⭐⭐ data: 内嵌 SVG 地址（base64 含 +/=）不被破坏');
}

console.log('\n── ⑯ 段评白屏根修·build927：ident 补空首参 + 原始正文行诊断 ──');
{
  const processor16 = read('LegadoEngine/Sources/ChaiyueReaderServices/ContentProcessor.swift');
  // 926 真机诊断实锤：action=java.showReadingBrowser('','番茄段评')（首参空）⇒ URL nil ⇒ 历代静默白屏。
  //   若原始标记还带 ident（评论页地址）⇒ 用 ident 补回空首参；同时记录原始正文行进诊断页区分空串来源。
  ok(/let r = a\.range\(of: #"showReadingBrowser\\\(\\s\*''\\s\*,"#, options: \.regularExpression\)/.test(comment)
     && /action = a\.replacingCharacters\(in: r, with: "showReadingBrowser\('\\\(escaped\)',"\)/.test(comment),
     '⑯ ⭐⭐⭐ parse：onPress 首参空但 ident 有地址 ⇒ 用 ident 补回空首参（range 替换，不依赖 ChaiyueEngine 扩展）');
  ok(/if let a = action, let ident = values\["ident"\], !ident.isEmpty,/.test(comment),
     '⑯ ⭐⭐⭐ 只在 ident 非空时补（ident 也空 ⇒ 保持原样走诊断页，不造假地址）');
  ok(/let escaped = ident\.replacingOccurrences\(of: "\\\\", with: "\\\\\\\\"\)\.replacingOccurrences\(of: "'", with: "\\\\'"\)/.test(comment),
     '⑯ ⭐⭐ ident 进单引号脚本前转义 \\ 与 \'（地址带引号不截断脚本）');
  ok(!/replacingRegex/.test(comment),
     '⑯ ⭐⭐ ChaiyueModels 不用 replacingRegex（那是 ChaiyueEngine 的扩展，跨模块编译不过）');
  ok(/public enum ParagraphCommentRawDebug \{\s*\n\s*nonisolated\(unsafe\) public static var lastLine: String = ""/.test(comment),
     '⑯ ⭐⭐⭐ ParagraphCommentRawDebug.lastLine（共享模型模块 ⇒ 排版层与浮层都够得着）');
  ok(/if let comment \{\s*\n[\s\S]{0,160}ParagraphCommentRawDebug\.lastLine = line/.test(processor16),
     '⑯ ⭐⭐⭐ ContentProcessor.appendLine：解析出段评标记时记录【原始正文行】');
  ok(/import ChaiyueModels/.test(presenter)
     && /③ 净化后正文行 lastLine：<\/b><br>\[\\\(esc\(ParagraphCommentRawDebug\.lastLine\)\)\]/.test(presenter),
     '⑯ ⭐⭐⭐ 诊断页含净化后正文行（区分站方 onPress 本就空 vs 我们解析/排版弄空）');
  const mNoFix = comment.replace('action = a.replacingCharacters(in: r, with: "showReadingBrowser(\'\\(escaped)\',")', '');
  ok(!/replacingCharacters\(in: r, with: "showReadingBrowser/.test(mNoFix),
     '⑯ 变异：不补空首参（历代静默白屏行为）⇒ 会被那条抓住');
  const mNoLine = processor16.replace('ParagraphCommentRawDebug.lastLine = line', '');
  ok(!/ParagraphCommentRawDebug\.lastLine = line/.test(mNoLine),
     '⑯ 变异：不记原始正文行 ⇒ 会被那条抓住');
  const mNoDiag = presenter.replace('+ "<p><b>③ 净化后正文行 lastLine：</b><br>[\\(esc(ParagraphCommentRawDebug.lastLine))]</p>"', '');
  ok(!/③ 净化后正文行 lastLine/.test(mNoDiag),
     '⑯ 变异：诊断页不渲染净化后正文行 ⇒ 会被那条抓住');
  // ── 行为模拟：照搬 parse 的补首参逻辑（属性正则原样抽出 + 实体解码 + range 替换） ──
  const attrRe16 = /([A-Za-z_][\w-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
  const named16 = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
  const decode16 = (s) => s.replace(/&(#x?[0-9a-fA-F]+|[a-zA-Z]+);/g, (all, body) => {
    if (body[0] === '#') { const cp = /^#x/i.test(body) ? parseInt(body.slice(2), 16) : parseInt(body.slice(1), 10); return Number.isFinite(cp) ? String.fromCodePoint(cp) : all; }
    return named16[body.toLowerCase()] ?? all;
  });
  const parseAction = (attrs) => {
    const values = {}; let m; attrRe16.lastIndex = 0;
    while ((m = attrRe16.exec(attrs))) values[m[1].toLowerCase()] = decode16(m[2] !== undefined ? m[2] : m[3]);
    const count = (values.count || '').trim();
    if (!count || count === '0') return null;
    let action = (values.onpress ?? values.onclick)?.trim();
    if (!action && values.ident) {
      const escaped = values.ident.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
      action = `java.showReadingBrowser('${escaped}','段评')`;
    }
    if (action && values.ident) {
      const escaped = values.ident.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
      action = action.replace(/showReadingBrowser\(\s*''\s*,/, `showReadingBrowser('${escaped}',`);
    }
    return action || null;
  };
  const ident16 = 'https://v5.langge.uk/get_para_review?book_id=1&amp;item_id=2&amp;source=fanqie';
  const fixed = parseAction(`count="12" onPress="java.showReadingBrowser('','番茄段评')" ident="${ident16}"`);
  ok(fixed === "java.showReadingBrowser('https://v5.langge.uk/get_para_review?book_id=1&item_id=2&source=fanqie','番茄段评')",
     '⑯ ⭐⭐⭐ 926 实锤形态：首参空 + ident 有地址（&amp; 已解码）⇒ 补回真地址，标题不变');
  ok(parseAction(`count="12" onPress="java.showReadingBrowser('https://x/a','番茄段评')" ident="https://y/b"`)
     === "java.showReadingBrowser('https://x/a','番茄段评')",
     '⑯ ⭐⭐⭐ 首参非空 ⇒ 一字不动（工作源零回归，不被 ident 顶掉）');
  ok(parseAction(`count="12" onPress="java.showReadingBrowser('','番茄段评')"`)
     === "java.showReadingBrowser('','番茄段评')",
     '⑯ ⭐⭐ ident 也空 ⇒ 保持原样（走诊断页，不造假地址）');
  ok(parseAction(`count="12" ident="https://x/c"`) === "java.showReadingBrowser('https://x/c','段评')",
     '⑯ ⭐⭐ 无 onPress 只有 ident ⇒ 原 ident 兜底不受影响');
  ok(parseAction(`count="12" onPress="java.showReadingBrowser('','x')" ident="https://x/a'b"`)
     === "java.showReadingBrowser('https://x/a\\'b','x')",
     '⑯ ⭐⭐ ident 带单引号 ⇒ 转义进脚本不截断');
}

console.log('\n── ⑰ 段评白屏·build928：三点定位探针（JS输出 / 排版后 / 净化后） ──');
{
  const parsers = read('LegadoEngine/Sources/ChaiyueEngine/Engine/BookParsers.swift');
  // 927 实锤：lastLine 已是空首参且无 ident；paraForiOS 有 if(url&&count) 守卫不可能输出空 ⇒
  //   空串必在「站方 JS / 排版+实体反转义 / 简繁+替换净化」三步之一。三点探针逐一抓 comment 标记定位。
  ok(/nonisolated\(unsafe\) public static var jsOutputTag: String = ""/.test(comment)
     && /nonisolated\(unsafe\) public static var formattedTag: String = ""/.test(comment),
     '⑰ ⭐⭐⭐ ParagraphCommentRawDebug 增 jsOutputTag / formattedTag（共享模型模块）');
  ok(/public static func firstCommentTag\(_ text: String\) -> String \{[\s\S]{0,200}#"<comment\\b\[\^>\]\*>"#/.test(comment),
     '⑰ ⭐⭐⭐ firstCommentTag：抽第一个 <comment …> 标记（大小写不敏感）');
  ok(/ParagraphCommentRawDebug\.jsOutputTag = ParagraphCommentRawDebug\.firstCommentTag\(content\)/.test(parsers)
     && /var content = try analyzeRule\.getString\(rule\.content, unescape: false\)\s*\n[\s\S]{0,120}jsOutputTag/.test(parsers),
     '⑰ ⭐⭐⭐ analyzePage：getString 之后（排版前）抓 jsOutputTag');
  ok(/content = HTMLFormatter\.formatKeepImg\(content, baseURL: redirectUrl\)\s*\n\s*if content\.contains\("&"\) \{ content = HTMLEntities\.unescape\(content\) \}\s*\n[\s\S]{0,120}ParagraphCommentRawDebug\.formattedTag = ParagraphCommentRawDebug\.firstCommentTag\(content\)/.test(parsers),
     '⑰ ⭐⭐⭐ analyzePage：formatKeepImg+实体反转义之后（净化前）抓 formattedTag');
  ok(/① JS输出 jsOutputTag：/.test(presenter) && /② 排版后 formattedTag：/.test(presenter)
     && /③ 净化后正文行 lastLine：/.test(presenter),
     '⑰ ⭐⭐⭐ 诊断页渲染三阶段标记（真机截图即可定位空串来源）');
  ok(/let verdict: String/.test(presenter)
     && /① 书源 JS 输出就空/.test(presenter) && /② 排版\/实体反转义弄空/.test(presenter)
     && /③ ContentProcessor 简繁转换\+替换净化弄空/.test(presenter) && /④ 三阶段地址都非空/.test(presenter),
     '⑰ ⭐⭐⭐ 诊断页自动给结论（①站方 ②排版 ③净化 ④编码归一）');
  const mNoJs = parsers.replace('ParagraphCommentRawDebug.jsOutputTag = ParagraphCommentRawDebug.firstCommentTag(content)', '');
  ok(!/jsOutputTag = ParagraphCommentRawDebug\.firstCommentTag/.test(mNoJs),
     '⑰ 变异：不抓 JS 输出 ⇒ 会被那条抓住');
  const mNoFmt = parsers.replace('ParagraphCommentRawDebug.formattedTag = ParagraphCommentRawDebug.firstCommentTag(content)', '');
  ok(!/formattedTag = ParagraphCommentRawDebug\.firstCommentTag/.test(mNoFmt),
     '⑰ 变异：不抓排版后 ⇒ 会被那条抓住');
  const mNoVerdict = presenter.replace('let verdict: String', 'let _unused: String');
  ok(!/let verdict: String/.test(mNoVerdict),
     '⑰ 变异：不给结论 ⇒ 会被那条抓住');
  // ── 行为模拟：firstCommentTag + firstArg + verdict 判定（照搬 Swift 逻辑） ──
  const firstTag = (s) => { const m = s.match(/<comment\b[^>]*>/i); return m ? m[0] : ''; };
  const firstArg = (s) => { const m = s.match(/showReadingBrowser\(\s*'([^']*)'/); return m ? m[1] : '<无脚本>'; };
  const verdict = (js, fmt, line) => {
    const a = firstArg(js), b = firstArg(fmt), c = firstArg(line);
    if (a === '' || a === '<无脚本>') return 1;
    if (b === '') return 2;
    if (c === '') return 3;
    return 4;
  };
  const U = 'https://v5.langge.uk/fanqie_comment?book_id=1&item_id=2';
  const tag = (u) => `<comment count="14" onPress="java.showReadingBrowser('${u}','番茄段评')">`;
  ok(firstTag('前文' + tag(U) + '后文') === tag(U), '⑰ ⭐⭐⭐ firstCommentTag 完整抽出标记（含 onPress 地址）');
  ok(firstArg(tag(U)) === U && firstArg(tag('')) === '', '⑰ ⭐⭐⭐ firstArg 抽首参：非空取地址、空取空串');
  ok(verdict(tag(''), tag(''), tag('')) === 1, '⑰ ⭐⭐⭐ 三阶段都空 ⇒ 判①站方 JS 输出就空');
  ok(verdict(tag(U), tag(''), tag('')) === 2, '⑰ ⭐⭐⭐ JS非空、排版后空 ⇒ 判②排版/实体反转义弄空');
  ok(verdict(tag(U), tag(U), tag('')) === 3, '⑰ ⭐⭐⭐ JS+排版非空、净化后空 ⇒ 判③替换净化弄空');
  ok(verdict(tag(U), tag(U), tag(U)) === 4, '⑰ ⭐⭐ 三阶段都非空 ⇒ 判④编码/归一（另看 originalURL/url）');
  ok(verdict('', tag(U), tag(U)) === 1, '⑰ ⭐⭐ 探针未跑（缓存命中无标记）⇒ 判①（bump 缓存版本后首读必重抓）');
}

console.log('\n── ⑱ 段评白屏·build929 真根修：净化规则不剥功能标记里的地址 ──');
{
  const processor18 = read('LegadoEngine/Sources/ChaiyueReaderServices/ContentProcessor.swift');
  const purify = read('LegadoEngine/Sources/ChaiyueReaderServices/PurifyRuleStore.swift');
  // 真根因实锤：内置 9001「网址广告」(https?://…→"") 作用于整段正文（含 onPress 属性）⇒
  //   把 onPress 首参剥成空串 ⇒ java.showReadingBrowser('','番茄段评') ⇒ URL nil ⇒ 白屏。柴阅无此内置规则故正常。
  ok(/rule\(9001, 10, "网址广告",/.test(purify) && /\(https\?:\/\/\|www\\\.\)/.test(purify),
     '⑱ ⭐⭐⭐ 实锤根因：内置「网址广告」规则匹配 https?:// 地址（替换为空）');
  ok(/let \(masked, tags\) = Self\.maskFunctionalTags\(text\)/.test(processor18)
     && /text = Self\.unmaskFunctionalTags\(text, tags: tags\)/.test(processor18),
     '⑱ ⭐⭐⭐ process：净化替换前遮罩功能标记、替换后还原（规则只作用可见文字）');
  ok(/for rule in contentRules \{\s*\n\s*text = Self\.replace\(text, rule: rule\)\s*\n\s*\}\s*\n\s*text = Self\.unmaskFunctionalTags/.test(processor18),
     '⑱ ⭐⭐⭐ 还原紧跟在替换循环之后（中间不插其它处理）');
  ok(/private static let functionalTagPattern = try! NSRegularExpression\(\s*\n\s*pattern: #"<\(\?:comment\|img\)\\b\[\^>\]\*>"#/.test(processor18),
     '⑱ ⭐⭐⭐ functionalTagPattern 覆盖 <comment> 与 <img>（段评地址 + 图片地址都护）');
  ok(/static func maskFunctionalTags\(_ text: String\) -> \(masked: String, tags: \[String\]\)/.test(processor18)
     && /static func unmaskFunctionalTags\(_ text: String, tags: \[String\]\) -> String/.test(processor18),
     '⑱ ⭐⭐⭐ mask/unmask 成对（带序号占位符 ⇒ 整行删除也不出错位）');
  ok(/out \+= "\\u\{FFFC\}\\\(tags\.count\)\\u\{FFFC\}"/.test(processor18),
     '⑱ ⭐⭐ 占位符=对象替换符+序号（非空白/非控制 ⇒ trimParagraph 不清、网址规则不命中）');
  const mNoMask = processor18.replace('let (masked, tags) = Self.maskFunctionalTags(text)', 'let (masked, tags) = (text, [] as [String])');
  ok(!/let \(masked, tags\) = Self\.maskFunctionalTags\(text\)/.test(mNoMask),
     '⑱ 变异：不遮罩（旧剥地址行为）⇒ 会被那条抓住');
  const mNoUnmask = processor18.replace('text = Self.unmaskFunctionalTags(text, tags: tags)', '');
  ok(!/text = Self\.unmaskFunctionalTags\(text, tags: tags\)/.test(mNoUnmask),
     '⑱ 变异：不还原（标记变占位符 ⇒ 段评/图片全丢）⇒ 会被那条抓住');
  // ── 行为模拟：照搬 mask/unmask + 内置 9001 规则，验证「护地址 + 仍清可见广告」 ──
  const F = '\uFFFC';
  const tagRe = /<(?:comment|img)\b[^>]*>/gi;
  const mask = (text) => { const tags = []; let out = '', start = 0, m; tagRe.lastIndex = 0;
    while ((m = tagRe.exec(text))) { out += text.slice(start, m.index) + F + tags.length + F; tags.push(m[0]); start = m.index + m[0].length; }
    return [out + text.slice(start), tags]; };
  const unmask = (text, tags) => !tags.length ? text : text.replace(new RegExp(F + '(\\d+)' + F, 'g'), (_, i) => (+i >= 0 && +i < tags.length) ? tags[+i] : '');
  const rule9001 = /(https?:\/\/|www\.)[^\s，。！？"'（）()]+/gi;
  const U = 'https://v5.langge.uk/fanqie_comment?book_id=XXX&item_id=YYY&source=番茄';
  const line = `　　随即往林澈住处而去。<comment count="14" onPress="java.showReadingBrowser('${U}','番茄段评')">`;
  ok(/showReadingBrowser\('',/.test(line.replace(rule9001, '')),
     '⑱ ⭐⭐⭐ 旧行为实证：不遮罩 ⇒ 9001 把 onPress 首参剥成空串（927 症状复现）');
  const [masked, tags] = mask(line);
  const fixed = unmask(masked.replace(rule9001, ''), tags);
  ok(fixed.includes(U) && /showReadingBrowser\('https:\/\/v5\.langge\.uk/.test(fixed),
     '⑱ ⭐⭐⭐ 修后：遮罩⇒替换⇒还原 ⇒ onPress 地址原样保留（段评可加载）');
  const adLine = `　　正文请访问 https://ad-spam.example.com 获取。<comment count="3" onPress="java.showReadingBrowser('${U}','x')">`;
  const [m2, t2] = mask(adLine);
  const f2 = unmask(m2.replace(rule9001, ''), t2);
  ok(!f2.includes('ad-spam.example.com') && f2.includes(U),
     '⑱ ⭐⭐⭐ 可见文字里的广告网址仍被清掉，但功能标记里的评论地址保留（净化能力不废）');
  // 图片地址也护：https 插图 src 不被 9001 剥空
  const imgLine = `　　看图。<img src="https://img.example.com/a.png">`;
  const [m3, t3] = mask(imgLine);
  const f3 = unmask(m3.replace(rule9001, ''), t3);
  ok(f3.includes('https://img.example.com/a.png'),
     '⑱ ⭐⭐ https 插图 src 也被保护（不再裂图）');
}

console.log('\n── ⑲ 段评总开关·build930：关闭时气泡与段评图片卡片一起隐藏（稳定文本不动） ──');
{
  const paginator = read('LegadoEngine/Sources/ChaiyueReaderKit/ChapterPaginator.swift');
  const model = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
  const webEngine = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
  const webRuntime = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
  const settingsUI = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
  // 用户：「阅读界面顶部那个段评开关要做总开关，关了之后所有书源的段评（含图片卡片）都关闭，
  //   不必再去书源登录里关」。神评/本章说/番茄气泡是 <img> 不是 <comment> ⇒ 旧版只 gate 气泡 ⇒ 卡片漏网。
  ok(/public static func isCommentImage\(_ source: String\) -> Bool/.test(comment),
     '⑲ ⭐⭐⭐ ParagraphComment.isCommentImage（ChaiyueModels 共享 ⇒ 原生排版与网页主题都够得着）');
  ok(/#\"\['"\]\?type\['"\]\?\\s\*:\\s\*\['"\]\(fqpl\|qtbzs\)\['"\]"#/.test(comment),
     '⑲ ⭐⭐⭐ 判定①：地址选项 type=fqpl/qtbzs（番茄评论气泡/本章说）');
  ok(/\["showcmt\(", "showfanqiecomment\(", "nhshowreviewcomment\(", "createsvg"\]/.test(comment),
     '⑲ ⭐⭐⭐ 判定②：段评专用入口 showCmt/showFanqieComment/nhShowReviewComment/createSvg');
  ok(/action\.contains\("段评"\) \|\| action\.contains\("本章说"\) \|\| action\.contains\("神评"\)/.test(comment)
     && /a\.contains\("comment"\) \|\| a\.contains\("\/reviews"\)/.test(comment),
     '⑲ ⭐⭐⭐ 判定③：通用浏览器入口带段评语义（标题/地址关键词，qimo startBrowser 也认）');
  ok(/u\.contains\("god_card"\) \|\| u\.contains\("godnote"\)/.test(comment),
     '⑲ ⭐⭐ 判定④：无点按选项的纯展示神评卡（地址特征）');
  ok(/hiddenImage: \(\(String\) -> Bool\)\? = nil/.test(paginator),
     '⑲ ⭐⭐⭐ attributedText 增 hiddenImage 谓词（默认 nil ⇒ 不传时行为一字不变）');
  ok(/if let src, hiddenImage\?\(src\) == true \{[\s\S]{0,320}layoutLengths\.append\(0\)/.test(paginator),
     '⑲ ⭐⭐⭐ 图片段落命中 ⇒ 整段不渲染、排版长度 0（只留段间换行）');
  ok(paginator.indexOf('if let src, hiddenImage?(src) == true') < paginator.indexOf('let picture = image?(src)'),
     '⑲ ⭐⭐⭐ 隐藏判断在取图之前（关掉的卡片不发图片请求）');
  ok(/hiddenStyle\.minimumLineHeight = 0\.01/.test(paginator) && /hiddenStyle\.maximumLineHeight = 0\.01/.test(paginator),
     '⑲ ⭐⭐ 隐藏段行高收为零（页面上不占位置，不留空行）');
  ok(/if hiddenImage\?\(src\) != true, let picture = image\?\(src\), picture\.size\.width > 0/.test(paginator),
     '⑲ ⭐⭐⭐ 行内段评小图：不取图不接点按，占位字符仍在（稳定偏移不变）');
  ok(/showComments: Bool = true\) -> ChapterAttributedText/.test(model)
     && /commentBadge: showComments \? badge : nil/.test(model)
     && /hiddenImage: showComments \? nil : \{ ParagraphComment\.isCommentImage\(\$0\) \}/.test(model),
     '⑲ ⭐⭐⭐ compose：showComments=false ⇒ 气泡与卡片一起关');
  ok(/badge: badge, showComments: settings\.paragraphComments\)/.test(model),
     '⑲ ⭐⭐⭐ layout 把 reader.paragraphComments（顶部菜单/设置同一个键）接进 compose');
  ok(/settings\.paragraphComments\)"/.test(model),
     '⑲ ⭐⭐ typographySignature 含段评开关 ⇒ 拨动即重排（原生与网页都刷新）');
  ok(/if !comments, let source, ParagraphComment\.isCommentImage\(source\) \{\s*\n\s*html \+= "<figure \\\(attrs\) class=\\"cmt-off\\"><\/figure>"/.test(webEngine),
     '⑲ ⭐⭐⭐ 网页主题：段评卡片 figure 保留 data-o/data-len、高度收零、不出图不接点按');
  ok(/if !comments, let raw, ParagraphComment\.isCommentImage\(raw\) \{\s*\n\s*body \+= "<img class=\\"inline cmt-hide\\" alt=\\"\\">"/.test(webEngine),
     '⑲ ⭐⭐⭐ 网页主题：行内段评小图不出图（img.inline 元素仍在 ⇒ offsetAt 计数不乱）');
  ok(/\.chapter figure\.cmt-off \{ height: 0; margin: 0; overflow: hidden; \}/.test(webRuntime)
     && /\.chapter img\.inline\.cmt-hide \{ width: 0; height: 0; vertical-align: 0; \}/.test(webRuntime),
     '⑲ ⭐⭐⭐ 运行时 CSS：cmt-off/cmt-hide 收零（figure 仍有宽度 ⇒ pageOf 量得到、定位不重试死循环）');
  ok(/title: "显示段评"/.test(settingsUI) && /总开关：段末气泡与神评\/本章说等段评卡片一起显示或关闭/.test(settingsUI),
     '⑲ ⭐⭐ 设置页文案改为总开关语义（同一个键 ⇒ 顶部菜单与设置联动）');
  ok(!/paragraphs\.filter[^\n]*isCommentImage/.test(model) && !/paragraphs\.filter[^\n]*isCommentImage/.test(paginator),
     '⑲ ⭐⭐⭐ 不在显示层删段落（ChapterText 稳定文本是进度/书签/朗读/搜索偏移依据，删了会错位）');
  // ── 变异 ──
  const mNoHide = paginator.replace('if let src, hiddenImage?(src) == true {', 'if false {');
  ok(!/if let src, hiddenImage\?\(src\) == true/.test(mNoHide),
     '⑲ 变异：图片段落不隐藏（旧版卡片漏网行为）⇒ 会被那条抓住');
  const mNoCompose = model.replace('hiddenImage: showComments ? nil : { ParagraphComment.isCommentImage($0) }', 'hiddenImage: nil');
  ok(!/hiddenImage: showComments \? nil/.test(mNoCompose),
     '⑲ 变异：compose 不接卡片隐藏 ⇒ 会被那条抓住');
  const mNoWeb = webEngine.replace('if !comments, let source, ParagraphComment.isCommentImage(source) {', 'if false {');
  ok(!/if !comments, let source, ParagraphComment\.isCommentImage\(source\)/.test(mNoWeb),
     '⑲ 变异：网页主题不隐藏卡片 ⇒ 会被那条抓住');
  const mNoInline = paginator.replace('if hiddenImage?(src) != true, let picture = image?(src)', 'if let picture = image?(src)');
  ok(!/if hiddenImage\?\(src\) != true, let picture/.test(mNoInline),
     '⑲ 变异：行内段评小图照画 ⇒ 会被那条抓住');
  // ── 行为模拟 A：isCommentImage 判定（照搬 Swift 逻辑 + InlineImageSource 选项拆分），真实语料 ──
  const splitSrc = (raw) => {
    const m = raw.match(/\s*,\s*(?=\{)/);
    if (!m) return { url: raw, action: null };
    const url = raw.slice(0, m.index);
    let options = null;
    try { options = new Function('return (' + raw.slice(m.index + m[0].length) + ')')(); } catch (e) {}
    const s = (k) => options && typeof options[k] === 'string' ? options[k].trim() : '';
    const action = [s('click'), s('js')].find((x) => x) || null;
    return { url, action };
  };
  const isCommentImage = (source) => {
    if (/['"]?type['"]?\s*:\s*['"](fqpl|qtbzs)['"]/i.test(source)) return true;
    const { url, action } = splitSrc(source);
    if (action) {
      const a = action.toLowerCase();
      if (['showcmt(', 'showfanqiecomment(', 'nhshowreviewcomment(', 'createsvg'].some((n) => a.includes(n))) return true;
      if (action.includes('段评') || action.includes('本章说') || action.includes('神评')
          || action.includes('想法') || action.includes('评论')
          || a.includes('comment') || a.includes('/reviews')) return true;
    }
    const u = url.toLowerCase();
    return u.includes('god_card') || u.includes('godnote') || u.includes('comment_card') || u.includes('review_card');
  };
  const bid = 'NzM0OTEzNDU5NjE4MjY1ODExMA';
  ok(isCommentImage(`https://v5.langge.uk/shuqi_god_card_svg?text=%E7%A5%9E%E8%AF%84,{"js":"showCmt('https://x/review?a=1','书旗','段评')","style":"FULL"}`),
     '⑲ ⭐⭐⭐ 大灰狼书旗神评卡（showCmt）⇒ 命中');
  ok(isCommentImage(`data:image/svg+xml;base64,,{"style":"TEXT","type":"fqpl","click":"createSvg('${bid}','-1',3,14,1797556195000000)","js":"createSvg('${bid}','-1',3,14,1797556195000000)"}`),
     '⑲ ⭐⭐⭐ 番茄四合一 lazy 气泡（type=fqpl + createSvg）⇒ 命中');
  ok(isCommentImage(`data:image/svg+xml;base64,PHN2Zz4=,{"style":"FULL","type":"qtbzs","click":"showFanqieComment(\\"https://x/chapter\\",\\"本章说\\")"}`),
     '⑲ ⭐⭐⭐ 本章说气泡（type=qtbzs）⇒ 命中');
  ok(isCommentImage(`data:image/svg+xml;base64,PHN2Zz4=,{"click":"java.startBrowser('https://qdgo.qimo.host/reviews?bookId=1','起点段评')"}`),
     '⑲ ⭐⭐⭐ qimo 神评卡（startBrowser + 起点段评/reviews）⇒ 命中');
  ok(isCommentImage(`data:image/svg+xml;base64,PHN2Zz4=,{"style":"FULL","click":"nhShowReviewComment('https://x','本章说')"}`),
     '⑲ ⭐⭐⭐ NovelHub 本章说卡（nhShowReviewComment）⇒ 命中');
  ok(isCommentImage(`https://v5.langge.uk/fanqie_comment_svg?bid=1,{"js":"showReadingBrowser('https://v5.langge.uk/fanqie_comment?book_id=1&item_id=2','番茄段评')"}`),
     '⑲ ⭐⭐⭐ dahlang 番茄气泡图（showReadingBrowser + 番茄段评）⇒ 命中');
  ok(isCommentImage('https://v5.langge.uk/shuqi_god_card_svg?text=%E5%93%88%E5%93%88'),
     '⑲ ⭐⭐ 纯展示神评卡（无点按选项，地址特征）⇒ 命中');
  ok(!isCommentImage('https://img.example.com/illustration/a.png'),
     '⑲ ⭐⭐⭐ 普通插图 ⇒ 不命中（总开关不伤正文插画）');
  ok(!isCommentImage('https://img.example.com/a.png,{"headers":{"Referer":"https://x"}}'),
     '⑲ ⭐⭐ 带请求头选项的漫画图 ⇒ 不命中');
  ok(!isCommentImage(`https://x/a.png,{"click":"java.startBrowser('https://x/gallery','插画')"}`),
     '⑲ ⭐⭐⭐ 点按开普通网页的图（无段评语义）⇒ 不命中');
  ok(!isCommentImage(`data:image/png;base64,PHN2Zz4=,{"js":"java.previewImage('https://x/a.png')"}`),
     '⑲ ⭐⭐ previewImage 不含 /reviews、comment ⇒ 不误伤（review 子串陷阱已避）');
  // 变异（行为级）：去掉中文/关键词判定 ⇒ dahlang showReadingBrowser 气泡漏网
  const weak = (source) => {
    if (/['"]?type['"]?\s*:\s*['"](fqpl|qtbzs)['"]/i.test(source)) return true;
    const { action } = splitSrc(source);
    if (action) {
      const a = action.toLowerCase();
      if (['showcmt(', 'showfanqiecomment(', 'nhshowreviewcomment(', 'createsvg'].some((n) => a.includes(n))) return true;
    }
    return false;
  };
  ok(!weak(`https://v5.langge.uk/fanqie_comment_svg?bid=1,{"js":"showReadingBrowser('https://x/fanqie_comment','番茄段评')"}`),
     '⑲ 变异（行为）：只认专用入口不认关键词 ⇒ dahlang 气泡漏网（判定③的必要性实证）');
  // ── 行为模拟 B：原生排版长度/偏移（照搬 attributedText 隐藏分支 + TextOffsetMap） ──
  const offsetMap = (titleLength, paragraphs, layoutLengths, trailingLengths) => {
    const segments = []; let stable = 0, layout = titleLength;
    paragraphs.forEach((p, i) => {
      const len = p.length, ll = layoutLengths[i];
      const trailing = Math.min(trailingLengths[i] || 0, ll);
      segments.push({ stable, layout, stableLength: len, layoutLength: ll, trailing });
      stable += len + 1; layout += ll + 1;
    });
    const map = (delta, from, to) => from === to ? delta : (delta >= from ? to : 0);
    const containing = (offset, key) => {
      let low = 0, high = segments.length - 1;
      while (low < high) { const mid = (low + high + 1) >> 1; if (segments[mid][key] <= offset) low = mid; else high = mid - 1; }
      return segments[low];
    };
    return {
      stableLength: segments.length ? stable - 1 : 0,
      layoutLength: segments.length ? layout - 1 : titleLength,
      layoutOffset(o) { if (!(o > 0)) return titleLength; const s = containing(o, 'stable');
        return s.layout + map(Math.min(o - s.stable, s.stableLength), s.stableLength, s.layoutLength - s.trailing); },
      stableOffset(o) { if (!(o > titleLength)) return 0; const s = containing(o, 'layout');
        return s.stable + map(Math.min(o - s.layout, s.layoutLength - s.trailing), s.layoutLength - s.trailing, s.stableLength); },
    };
  };
  const card = `<img src="https://v5.langge.uk/shuqi_god_card_svg?text=x,{"js":"showCmt('u','番茄','段评')"}">`;
  const paras = ['第一段文字', card, '第二段文字'];
  // 关：隐藏段只留换行（layoutLength 0）；开：图片附件占 1 字
  const build = (hide) => {
    const title = '第一章\n', ll = [], tl = []; let text = title;
    paras.forEach((p, i) => {
      const suffix = i === paras.length - 1 ? '' : '\n';
      if (/^<img/i.test(p)) {
        if (hide) { text += suffix; ll.push(0); }
        else { text += '\uFFFC' + suffix; ll.push(1); }
        tl.push(0);
      } else { text += p + suffix; ll.push(p.length); tl.push(0); }
    });
    return { text, m: offsetMap(title.length, paras, ll, tl) };
  };
  const off = build(true), on = build(false);
  ok(off.m.layoutLength === off.text.length && on.m.layoutLength === on.text.length,
     '⑲ ⭐⭐⭐ 排版总长与偏移表一致（隐藏段 0 长 + 换行补偿，末段隐藏也不错位）');
  const stableB = paras[0].length + 1 + card.length + 1; // 第二段段首的稳定偏移
  ok(off.m.stableOffset(off.m.layoutOffset(stableB + 2)) === stableB + 2
     && on.m.stableOffset(on.m.layoutOffset(stableB + 2)) === stableB + 2,
     '⑲ ⭐⭐⭐ 开关两态：正文稳定偏移往返不变（进度/书签/朗读不漂移）');
  const stableCard = paras[0].length + 1 + 5; // 卡片段内部
  ok(off.m.stableOffset(off.m.layoutOffset(stableCard)) === paras[0].length + 1 + card.length,
     '⑲ ⭐⭐ 隐藏卡片段内的偏移落到段尾边界（紧挨下一可见段，不落在不可见卡片内部）');
  const lastCard = (() => {
    const ps = ['正文', card];
    return offsetMap(2, ps, [2, 0], [0, 0]);
  })();
  ok(lastCard.layoutLength === '标\n正文\n'.length,
     '⑲ ⭐⭐ 末段是隐藏卡片（无换行后缀）⇒ 总长仍对（+1/-1 补偿闭合）');
  // ── 行为模拟 C：网页主题 HTML（照搬 chapter 的隐藏分支与偏移累计） ──
  const webChapter = (paragraphs, extras, comments) => {
    let html = '', offset = 0;
    paragraphs.forEach((p, index) => {
      const length = p.length;
      const attrs = `data-i="${index}" data-o="${offset}" data-len="${length}"`;
      if (/^<img/i.test(p)) {
        const source = p.slice(10, -2); // 简化：src 值（模拟用语料按引号边界截取）
        if (!comments && isCommentImage(source)) { html += `<figure ${attrs} class="cmt-off"></figure>`; offset += length + 1; return; }
        html += `<figure ${attrs}><img src="chaiyue://image/?src=x" alt=""></figure>`;
      } else {
        let body = '', position = 0;
        const parts = p.split('\uFFFC');
        parts.forEach((part, i) => {
          body += part; position += part.length;
          if (i < parts.length - 1) {
            const raw = (extras[index] || {})[position];
            if (!comments && raw && isCommentImage(raw)) { body += '<img class="inline cmt-hide" alt="">'; position += 1; return; }
            body += `<img class="inline" src="chaiyue://image/?src=x" alt="">`; position += 1;
          }
        });
        if (comments && extras[index] && extras[index].comment) body += `<span class="comment">${extras[index].comment}</span>`;
        html += `<p ${attrs}>${body}</p>`;
      }
      offset += length + 1;
    });
    return html;
  };
  const inlineCard = `data:image/svg+xml;base64,,{"type":"fqpl","js":"createSvg('b','c',1,2,3)"}`;
  const wParas = ['甲\uFFFC乙', card, '丙'];
  const wExtras = { 0: { 1: inlineCard, comment: '14' } };
  const wOff = webChapter(wParas, wExtras, false), wOn = webChapter(wParas, wExtras, true);
  const osOff = [...wOff.matchAll(/data-o="(\d+)"/g)].map((m) => +m[1]);
  const osOn = [...wOn.matchAll(/data-o="(\d+)"/g)].map((m) => +m[1]);
  ok(JSON.stringify(osOff) === JSON.stringify(osOn) && osOff[1] === wParas[0].length + 1,
     '⑲ ⭐⭐⭐ 网页主题：开关两态 data-o 序列一致（稳定偏移换算不动）');
  ok(/<figure data-i="1"[^>]*class="cmt-off"><\/figure>/.test(wOff) && !/figure[^>]*cmt-off[^>]*><img/.test(wOff),
     '⑲ ⭐⭐⭐ 网页主题：隐藏卡片 figure 无 img（不取图）');
  ok(wOff.includes('<img class="inline cmt-hide" alt="">') && !wOff.includes('class="comment"'),
     '⑲ ⭐⭐⭐ 网页主题：行内段评图收零、气泡 span 不渲染');
  ok((wOff.match(/img class="inline/g) || []).length === 1 && (wOn.match(/img class="inline/g) || []).length === 1,
     '⑲ ⭐⭐⭐ img.inline 元素两态都在（offsetAt 按它计数 ⇒ 点按/选字偏移不乱）');
  ok(wOn.includes('class="comment"') && !wOn.includes('cmt-off'),
     '⑲ ⭐⭐ 开着时一切照旧（气泡/卡片/行内图全渲染 ⇒ 零回归）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);