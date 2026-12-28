#!/usr/bin/env node
/**
 * 门禁：P4（build 1046）
 *
 *   ① 从阅读/Legado 迁移（Core/MigrationImport + BackupExtrasCard）
 *   ② 配置分享码（Core/ShareCode + ShareCodeSupport + ShareCodeSheet）
 *   ③ 进度码 / 二维码传进度（Core/ProgressCode + ProgressQRSheet）
 *   ④ 剪贴板识别（Core/ClipboardDetect + ClipboardImport + ClipboardBanner + App 钩子）
 *   ⑤ EPUB 导出（Core/EPUBBuilder + ExportEPUBSheet）
 *   ⑥ 加密备份（Core/EncryptedBackup + BackupExtrasCard）
 *   ⑦ 录制→书源草稿（Core/RecordedSourceGen + WebRecorderView）
 *   ⑧ 接线 + 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 从阅读/Legado 迁移 ──');
const mig = read('QiReaderLite/Core/MigrationImport.swift');
ok(/struct MigratedBook: Hashable/.test(mig) && /struct MigrationPlan/.test(mig), '迁移结果模型');
ok(/static func parse\(_ data: Data\) -> MigrationPlan\?/.test(mig), 'parse：吃整库 / 书源数组 / 书架数组');
ok(/for key in \["durChapterIndex", "chapterIndex", "lastChapterIndex"\]/.test(mig), '章号字段兼容（durChapterIndex）');
ok(/bookmarkCount: Int/.test(mig) && /readRecordCount: Int/.test(mig), '书签 / 阅读记录计数');
ok(/static func summary\(sources: Int, shelf: Int\) -> String/.test(mig), '摘要文案');
const extra = read('QiReaderLite/Features/Settings/BackupExtrasCard.swift');
ok(/struct BackupExtrasCard: View/.test(extra) && /@EnvironmentObject private var store: SourceStore/.test(extra) && /@EnvironmentObject private var library: LibraryStore/.test(extra), '备份扩展卡（源仓 + 书架都拿到）');
ok(extra.includes('title: "从「阅读」备份迁移"') && /FilePicker\.present\(types: \[\.json\]/.test(extra), '入口 + 文件选择器');
// ⭐⭐⭐ 2026-12-28（build 1059）：解析不许写存档 + 元组解包
ok(/guard let plan = MigrationImport\.parse\(data\)/.test(extra)
   && /store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(extra)
   && /BookSourceParser\.parse\(sData, archive: false\)/.test(extra), '书源走 store.importSources（新增/更新/未变口径，解析不碰存档）');
ok(/library\.add\(b\)/.test(extra) && /library\.saveProgress\(bookID: item\.book\.id, chapterIndex: mb\.chapterIndex, ratio: 0,/.test(extra), '书架加书 + 章号进度写进去');

console.log('── ② 配置分享码 ──');
const sc = read('QiReaderLite/Core/ShareCode.swift');
ok(/static let prefix = "QY1:"/.test(sc) && /static func encode\(_ settings: \[String: String\]\) -> String\?/.test(sc), 'QY1 前缀 + encode');
ok(/static let allowedKeys: \[String\] = \[/.test(sc) && /"reader\.fontSize"/.test(sc) && /"speech\.rate"/.test(sc), '白名单在（字号 / 语音 / 限速…）');
ok(!/"ai\.key"/.test(sc) && !/"webdav\.pass"/.test(sc) && !/"ai\.apiKey"/.test(sc), '白名单里没有 AI Key / WebDAV 密码');
ok(/for \(k, v\) in settings where allowedKeys\.contains\(k\)/.test(sc), 'filter：只留白名单');
ok(/guard let data = Data\(base64Encoded: s\), fnv1a\(data\) == check else \{ return nil \}/.test(sc), 'decode：校验位不对直接拒');
const scs = read('QiReaderLite/Features/Settings/ShareCodeSupport.swift');
ok(/static func collect\(\) -> \[String: String\]/.test(scs) && /for k in ShareCode\.allowedKeys/.test(scs), 'collect：只收白名单键');
ok(/for \(k, v\) in dict where ShareCode\.allowedKeys\.contains\(k\)/.test(scs), 'apply：只写白名单键');
ok(/struct ShareCodeSheet: View/.test(extra) && /ShareCode\.encode\(ShareCodeSupport\.collect\(\)\)/.test(extra), '分享码面板（生成）');
ok(/guard let dict = ShareCode\.decode\(importText\)/.test(extra) && /ShareCodeSupport\.apply\(dict\)/.test(extra), '分享码面板（导入）');
ok(/UIPasteboard\.general\.string = myCode/.test(extra), '能复制分享码');

console.log('── ③ 进度码 / 二维码传进度 ──');
const pc = read('QiReaderLite/Core/ProgressCode.swift');
ok(/struct ReadingProgressPayload: Hashable/.test(pc) && /static let prefix = "QYP1:"/.test(pc), 'QYP1 前缀 + 载荷模型');
ok(/static func encode\(_ p: ReadingProgressPayload\) -> String\?/.test(pc) && /static func decode\(_ code: String\) -> ReadingProgressPayload\?/.test(pc), 'encode / decode');
ok(/static func summary\(_ p: ReadingProgressPayload\) -> String/.test(pc) && /第 \\\(p\.chapterIndex \+ 1\) 章/.test(pc), 'summary：第 N 章');
const bes = read('QiReaderLite/Features/BookDetail/BookExtraSheets.swift');
ok(/struct ProgressQRSheet: View/.test(bes), '传进度二维码面板');
ok(/code = ProgressCode\.encode\(payload\)/.test(bes) && /SourceQRCode\.image\(from: Data\(code\.utf8\)/.test(bes), '生成码 + 生二维码（复用书源二维码）');
ok(/QRScannerRepresentable\(onFound: \{ text in/.test(bes) && /ProgressCode\.decode\(text\)/.test(bes), '扫码 / 粘贴都能导入');
ok(/library\.saveProgress\(bookID: item\.book\.id, chapterIndex: p\.chapterIndex, ratio: p\.ratio,/.test(bes), '导入后真的改进度');
ok(/书架上没有《/.test(bes), '书架上没这本书时说人话');
const sq = read('QiReaderLite/Features/Sources/SourceQRCode.swift');
ok(/struct QRScannerRepresentable: UIViewControllerRepresentable/.test(sq) && !/private struct QRScannerRepresentable/.test(sq), '扫码器已开放给别的文件复用（非 private）');
ok(/final class QRScannerViewController/.test(sq) && !/private final class QRScannerViewController/.test(sq), '扫码 VC 也非 private');

console.log('── ④ 剪贴板识别 ──');
const cd = read('QiReaderLite/Core/ClipboardDetect.swift');
ok(/enum ClipboardKind: String/.test(cd) && /case sourceJSON, shareCode, progressCode, bookLink, none/.test(cd), '五类判定');
ok(/if t\.hasPrefix\(ShareCode\.prefix\) \{ return \.shareCode \}/.test(cd) && /if t\.hasPrefix\(ProgressCode\.prefix\) \{ return \.progressCode \}/.test(cd), '分享码 / 进度码先认');
ok(/static func prompt\(_ kind: ClipboardKind\) -> String\?/.test(cd) && /case \.bookLink, \.none: return nil/.test(cd), '普通链接 / 普通文本不弹窗');
const ci = read('QiReaderLite/Features/Settings/ClipboardImport.swift');
ok(/static func readText\(\) -> String\?/.test(ci) && /guard pb\.hasStrings else \{ return nil \}/.test(ci), '读剪贴板先 hasStrings（少弹粘贴授权）');
// ⭐⭐⭐ 2026-12-28（build 1059）：剪贴板导入同样解析不碰存档 + 元组解包
ok(/case \.sourceJSON:/.test(ci)
   && /BookSourceParser\.parse\(data, archive: false\)/.test(ci)
   && /store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(ci), '书源 JSON => 源仓');
ok(/case \.shareCode:/.test(ci) && /ShareCodeSupport\.apply\(dict\)/.test(ci), '分享码 => 写设置');
ok(/case \.progressCode:/.test(ci) && /library\.saveProgress\(bookID: item\.book\.id/.test(ci), '进度码 => 改书架进度');
const cb = read('QiReaderLite/Features/Settings/ClipboardBanner.swift');
ok(/struct ClipboardPrompt: Identifiable/.test(cb) && /struct ClipboardBanner: View/.test(cb) && cb.includes('Button("导入")') && cb.includes('Button("忽略")'), '顶部提示条（导入 / 忽略）');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
ok(/@State private var clipPrompt: ClipboardPrompt\?/.test(app) && /ClipboardBanner\(prompt: p, onImport:/.test(app), 'App 挂了提示条');
ok(/if phase == \.active \{ checkClipboard\(\) \}/.test(app), '回前台就检查剪贴板');
ok(/let kind = ClipboardDetect\.detect\(t\)/.test(app) && /ClipboardDetect\.prompt\(kind\)/.test(app) && /ClipboardImport\.handle\(p\.text, kind: p\.kind, store: sources, library: library\)/.test(app), '判定 / 弹窗 / 执行都接上');

console.log('── ⑤ EPUB 导出 ──');
const ep = read('QiReaderLite/Core/EPUBBuilder.swift');
ok(/enum EPUBBuilder/.test(ep) && /static func crc32\(_ data: Data\) -> UInt32/.test(ep) && /0xEDB8_8320/.test(ep), 'CRC32（标准多项式）');
ok(/static func build\(title: String, author: String, chapters: \[Chapter\],/.test(ep), 'build(title:author:chapters:)');
ok(/entries\.append\(\(name: "mimetype", data: Data\("application\/epub\+zip"\.utf8\)\)\)/.test(ep), 'mimetype 第一条');
ok(/META-INF\/container\.xml/.test(ep) && /OEBPS\/content\.opf/.test(ep) && /OEBPS\/nav\.xhtml/.test(ep), 'EPUB3 目录结构齐全');
ok(/static func zip\(entries: \[\(name: String, data: Data\)\]\) -> Data/.test(ep) && /0x50, 0x4b, 0x03, 0x04/.test(ep) && /0x50, 0x4b, 0x05, 0x06/.test(ep), '自写最小 ZIP（存储法 + EOCD）');
ok(/struct ExportEPUBSheet: View/.test(bes) && /OfflineCenter\.shared\.chapterStore/.test(bes), '导出面板读离线缓存');
ok(/let data = EPUBBuilder\.build\(title: book\.name, author: book\.author, chapters: chapters\)/.test(bes), '用书名作者组书');
ok(/\.appendingPathComponent\(\(safe\.isEmpty \? "book" : safe\) \+ "\.epub"\)/.test(bes) && /ShareSheet\(items: \[u\]\)/.test(bes), '写 .epub 并走分享面板（可发 Kindle）');

console.log('── ⑥ 加密备份 ──');
const eb = read('QiReaderLite/Core/EncryptedBackup.swift');
ok(/enum EncryptedBackup/.test(eb) && /static let prefix = "QYB1:"/.test(eb), 'QYB1 前缀');
ok(/static func deriveKey\(password: String, salt: \[UInt8\], iterations: Int = defaultIterations\) -> \[UInt8\]/.test(eb), '密钥派生（迭代 SHA-512）');
ok(/let framed = checksum8\(plain\) \+ Array\(plain\)/.test(eb) && /guard Array\(framed\.prefix\(8\)\) == checksum8\(plain\) else \{ return nil \}/.test(eb), '明文带校验（密码错 => nil）');
ok(/HGAES128\.ctrCrypt\(framed, key: key, iv: s\)/.test(eb) && /HGSHA512\.hash/.test(eb), '复用 HongguoCrypto 的 SHA-512 / AES-128-CTR');
ok(/guard !password\.isEmpty else \{ return nil \}/.test(eb), '空密码不加密');
ok(/WebDAVBackup\.makePayload\(\)/.test(extra) && /EncryptedBackup\.encrypt\(payload, password: pwd\)/.test(extra), '导出：包装普通备份 payload');
ok(/EncryptedBackup\.decrypt\(blob, password: pwd\)/.test(extra) && /WebDAVBackup\.restore\(plain\)/.test(extra), '导入：解密后走 WebDAVBackup.restore');
ok(/title: "加密备份（密码）导出"/.test(extra) && /title: "加密备份 导入"/.test(extra), '备份页两个入口都在');
ok(/Password/.test(extra) || /SecureField\("密码"/.test(extra), '密码用 SecureField 输入');

console.log('── ⑦ 录制 → 书源草稿 ──');
const rg = read('QiReaderLite/Core/RecordedSourceGen.swift');
ok(/struct SourceDraft: Hashable/.test(rg) && /enum RecordedSourceGen/.test(rg), '草稿模型 + 逻辑');
ok(/static func searchRequest\(in reqs: \[Req\]\) -> Req\?/.test(rg) && /static let searchWords = \[/.test(rg), '认搜索请求（search/keyword/wd=…）');
ok(/\.replacingOccurrences\(of: "%7B%7Bkey%7D%7D", with: "{{key}}"\)/.test(rg), 'URL 里的 {{key}} 还原（不被编码）');
ok(rg.includes('method') && rg.includes('POST') && rg.includes('templatizeBody(s.body)'), 'POST 搜索写成 method/body 后缀');
ok(/hasAPI \? \]/.test(rg) || /isJSON = hay\.contains\("\/api\/"\)/.test(rg), '带 /api/ => JSON 模板');
const wr = read('QiReaderLite/Features/Sources/WebRecorderView.swift');
ok(wr.includes('@State private var draftTemplate: SourceTemplate?') && wr.includes('Button("生成书源草稿")'), '录制页有「生成书源草稿」');
ok(/RecordedSourceGen\.draft\(siteURL: site, requests: reqs\)/.test(wr) && /draftTemplate = SourceTemplate\(id: "recorded-draft"/.test(wr), '真的调核心生成草稿');
ok(/\.sheet\(item: \$draftTemplate\) \{ t in SourceTemplateDetailSheet\(template: t\) \}/.test(wr), '草稿用模板详情面板展示（能复制 / 导入）');
const srcv = read('QiReaderLite/Features/Sources/SourcesView.swift');
ok(/WebRecorderView\(\)\.environmentObject\(store\)/.test(srcv), '书源页注入 store（草稿能导入）');

console.log('── ⑧ 接线 + 门禁登记 ──');
const ss = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
ok(/BackupExtrasCard\(\)/.test(ss), '备份页嵌了扩展卡');
const bdv = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
ok(/@State private var showProgressQR = false/.test(bdv) && /@State private var showExportEPUB = false/.test(bdv), '详情页两个状态');
ok(/Label\("传进度二维码", systemImage: "qrcode"\)/.test(bdv) && /Label\("导出 EPUB（已缓存章节）", systemImage: "book.closed"\)/.test(bdv), '更多工具菜单里两个入口');
ok(/\.sheet\(isPresented: \$showProgressQR\) \{\s*ProgressQRSheet\(book: book, chapterIndex: progressChapterIndex/.test(bdv), '传进度面板挂上（带当前章）');
ok(/\.sheet\(isPresented: \$showExportEPUB\) \{\s*ExportEPUBSheet\(book: book\)/.test(bdv), '导出 EPUB 面板挂上');
ok(/private var progressChapterIndex: Int \{ library\.item\(for: book\.id\)\?\.lastChapterIndex \?\? 0 \}/.test(bdv), '进度取书架里的 lastChapterIndex');
const lcg = read('test/linux-compile-gate.sh');
const cores = ['MigrationImport', 'ShareCode', 'ProgressCode', 'ClipboardDetect', 'EPUBBuilder', 'EncryptedBackup', 'RecordedSourceGen', 'HongguoCrypto'];
ok(cores.every((n) => new RegExp('QiReaderLite/Core/' + n + '\\.swift').test(lcg)), 'Linux 编译门禁清单含 7 个新 Core + HongguoCrypto');
const rst = read('test/run-swift-tests.sh');
ok(/test\/p4-test\.swift/.test(rst) && cores.every((n) => rst.includes('Core/' + n + '.swift')), 'swift 原生层门禁注册 p4-test + 8 个 Core');
const rag = read('test/run-all-gates.sh');
ok(/p4:test\/p4\.test\.js/.test(rag), '全量门禁 node 列表登记 p4');
ok(/mutation-p4\.sh/.test(rag), '全量门禁变异循环登记 mutation-p4.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
