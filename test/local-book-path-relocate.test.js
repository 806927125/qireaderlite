#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：本地书路径「沙盒搬家」兜底**（2026-12-16 真机「本地阅读导进去正文出不来」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/local-book-path-relocate.test.js
 *
 * **根因**：导入时 bookUrl 记的是**绝对沙盒路径**（…/Application/<UUID>/…/LocalBooks/x.txt）
 *   ⇒ iOS 每次升级/重装 App，容器 UUID 会变 ⇒ 旧绝对路径失效
 *   ⇒ LocalBookStore 读文件（Data(contentsOf:) / Archive(url:)）抛错 ⇒ 目录/正文都出不来 ⭐⭐⭐
 *
 * **修法**：resolvedURL(bookPath) —— 原路径存在就用；不在就**按文件名回 root 兜底找回**
 *   （文件导入时就拷在 root 里，文件名不变）⇒ 升级后照样读得到 ⭐⭐⭐
 *   所有读文件入口（TXT decodedText / EPUB archiveData）都必须走 resolvedURL ⭐⭐⭐
 *
 * ⚠️ 纯 Foundation（Linux 能编）⇒ 静态断言 + 变异对照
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

const store = read('LegadoEngine/Sources/ChaiyueReaderServices/LocalBookStoreStub.swift');

console.log('\n── ① 路径解析器：原路径不在 ⇒ 按文件名回 root 兜底 ──');
{
  ok(/func resolvedURL\(_ bookPath: String\) -> URL/.test(store),
     '① ⭐⭐⭐ 有 resolvedURL(bookPath) 解析器');
  ok(/FileManager\.default\.fileExists\(atPath: direct\.path\)/.test(store),
     '① ⭐⭐ 先查原路径在不在（在就直接用 ⇒ 新导入的书零开销）');
  ok(/let name = \(bookPath as NSString\)\.lastPathComponent/.test(store)
     && /root\.appendingPathComponent\(name\)/.test(store),
     '① ⭐⭐⭐⭐⭐ 原路径不在 ⇒ 按文件名回 root 兜底（沙盒搬家后照样找得到文件）');
  ok(/FileManager\.default\.fileExists\(atPath: fallback\.path\)/.test(store),
     '① ⭐⭐ 兜底路径也先验存在（不在就维持原路径让上层抛可读错误，不静默吞）');
  const mNoFallback = store.split('root.appendingPathComponent(name)').join('direct');
  ok(!/root\.appendingPathComponent\(name\)/.test(mNoFallback),
     '① 变异：去掉 root 兜底 ⇒ 会被上面那条抓住（升级后本地书又打不开）');
}

console.log('\n── ② 所有读文件入口都走 resolvedURL ──');
{
  // TXT 全文读取
  ok(/let data = try Data\(contentsOf: resolvedURL\(book\.bookUrl\)\)/.test(store),
     '② ⭐⭐⭐⭐⭐ TXT decodedText 走 resolvedURL（不再直读绝对路径）');
  ok(!/Data\(contentsOf: URL\(fileURLWithPath: book\.bookUrl\)\)/.test(store),
     '② ⭐⭐⭐ 不许直读 URL(fileURLWithPath: book.bookUrl)（沙盒搬家即失效的真凶）');
  const mTxt = store.split('Data(contentsOf: resolvedURL(book.bookUrl))').join('Data(contentsOf: URL(fileURLWithPath: book.bookUrl))');
  ok(/Data\(contentsOf: URL\(fileURLWithPath: book\.bookUrl\)\)/.test(mTxt),
     '② 变异：TXT 退回直读绝对路径 ⇒ 会被上面那条抓住');
  // EPUB ZIP 读取（archiveData 覆盖 EPUB 目录/正文/插图）
  ok(/let archive = try Archive\(url: resolvedURL\(bookPath\), accessMode: \.read\)/.test(store),
     '② ⭐⭐⭐⭐⭐ EPUB archiveData 走 resolvedURL（目录/正文/插图同一条兜底）');
  ok(!/Archive\(url: URL\(fileURLWithPath: bookPath\)/.test(store),
     '② ⭐⭐⭐ 不许直读 URL(fileURLWithPath: bookPath)');
  const mEpub = store.split('Archive(url: resolvedURL(bookPath), accessMode: .read)').join('Archive(url: URL(fileURLWithPath: bookPath), accessMode: .read)');
  ok(/Archive\(url: URL\(fileURLWithPath: bookPath\)/.test(mEpub),
     '② 变异：EPUB 退回直读绝对路径 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 百分号编码的路径：解码后再找一遍（2026-12-16「未能打开文件 “%E5%A4%9C…”」）──');
{
  // 根因：宿主 cleanBookUrl 的 URL(string:).absoluteString 把中文文件名编码成 %E5%A4%9C…
  //   ⇒ 编码串当路径找文件必然找不到 ⇒ resolvedURL 必须解码后再兜一次
  ok(/if let decoded = bookPath\.removingPercentEncoding, decoded != bookPath/.test(store),
     '③ ⭐⭐⭐⭐⭐ resolvedURL 有百分号解码兜底（removingPercentEncoding + 变了才走）');
  ok(/let decodedDirect = URL\(fileURLWithPath: decoded\)/.test(store)
     && /FileManager\.default\.fileExists\(atPath: decodedDirect\.path\)/.test(store),
     '③ ⭐⭐⭐ 解码后的原路径先验存在');
  ok(/root\.appendingPathComponent\(\(decoded as NSString\)\.lastPathComponent\)/.test(store)
     && /FileManager\.default\.fileExists\(atPath: decodedFallback\.path\)/.test(store),
     '③ ⭐⭐⭐⭐⭐ 解码后的文件名回 root 兜底（编码串 + 沙盒搬家双重失效也救得回）');
  const mNoDecode = store.split('bookPath.removingPercentEncoding').join('bookPath');
  ok(!/removingPercentEncoding, decoded != bookPath/.test(mNoDecode),
     '③ 变异：去掉解码兜底 ⇒ 会被上面那条抓住（中文文件名本地书又打不开）');
  const mNoRootDecoded = store.split('root.appendingPathComponent((decoded as NSString).lastPathComponent)').join('decodedDirect');
  ok(!/root\.appendingPathComponent\(\(decoded as NSString\)\.lastPathComponent\)/.test(mNoRootDecoded),
     '③ 变异：解码后不回 root 兜底 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ 根修：宿主 normalizeURL 对本地文件路径原样返回 ──');
{
  const book = read('QiReaderLite/Core/Book.swift');
  ok(/if s\.hasPrefix\("\/"\) \{ return s \}/.test(book),
     '④ ⭐⭐⭐⭐⭐ normalizeURL：/ 开头（文件路径）原样返回，不进 URL(string:) 编码');
  // 必须在绝对化之前拦下（顺序错了照样被编码）
  const guardPos = book.indexOf('if s.hasPrefix("/") { return s }');
  const absPos = book.indexOf('return u.absoluteString');
  ok(guardPos >= 0 && absPos >= 0 && guardPos < absPos,
     '④ ⭐⭐⭐ 路径拦截在 u.absoluteString 之前（放后面等于没拦）');
  const mNoGuard = book.split('if s.hasPrefix("/") { return s }').join('');
  ok(!/if s\.hasPrefix\("\/"\) \{ return s \}/.test(mNoGuard),
     '④ 变异：去掉路径拦截 ⇒ 会被上面那条抓住（中文文件名又被编码成 %E5%A4%9C…）');
  // 适配层仍走 cleanBookUrl（缓存键一致性不许被这次修复破坏）
  const adapter = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift');
  ok(/b\.cleanBookUrl\.isEmpty \? b\.bookUrl : b\.cleanBookUrl/.test(adapter),
     '④ ⭐⭐ 适配层仍用 cleanBookUrl（修的是 normalizeURL，不是绕开它）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);