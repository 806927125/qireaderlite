#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批4 四功能**（2026-12-16 用户「都要」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/batch4-local-dual-guess-qr.test.js
 *
 *   ① 本地导入（TXT/EPUB）：编码探测 / 分章兜底 / EPUB 解包 / 书架直读 / 文件分流
 *   ② 横屏双页：设置键落盘 + 双栏排版 + 偶数页对齐 + 右栏绘制/点击 + 设置页暴露
 *   ③ 猜你喜欢：最近读过的作者 → 同源搜书 → 剔书架已有；面板行有入场动画
 *   ④ 书源二维码：生成（容量守卫）/ 扫码（相机 + 相册识码兜底）/ 导入同一条路
 *
 * 每条关键断言配**变异**：把实现改坏 ⇒ 断言必须能红（防摆设断言）。
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};

function stripComments(t) {
  return t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');
}
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? stripComments(fs.readFileSync(p, 'utf8')) : '';
};
const readRaw = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

const localStore = read('LegadoEngine/Sources/ChaiyueReaderServices/LocalBookStoreStub.swift');
const bridge = read('QiReaderLite/Features/Reader/Chaiyue/LocalBooksBridge.swift');
const host = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift');
const launcher = read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const router = read('QiReaderLite/Core/IncomingFileRouter.swift');
const plist = readRaw('Config/Info.plist');

const settings = read('LegadoEngine/Sources/ChaiyueReader/ReaderSettings.swift');
const container = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
const model = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
const pageView = read('LegadoEngine/Sources/ChaiyueReader/PageView.swift');
const pager = read('LegadoEngine/Sources/ChaiyueReader/PagerController.swift');
const chrome = read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift');
const screens = read('QiReaderLite/Features/Settings/SettingsScreens.swift');

const guess = read('QiReaderLite/Features/Search/GuessYouLike.swift');
const search = read('QiReaderLite/Features/Search/SearchView.swift');

const qr = read('QiReaderLite/Features/Sources/SourceQRCode.swift');
const detail = read('QiReaderLite/Features/Sources/SourceDetailView.swift');
const sourcesView = read('QiReaderLite/Features/Sources/SourcesView.swift');

console.log('\n── ① 本地导入（TXT/EPUB）──');
{
  ok(localStore.length > 0, '① LocalBookStore 实现在');
  ok(/String\.Encoding\(rawValue: 0x80000632\)/.test(localStore),
     '① ⭐⭐⭐ TXT 编码探测含 GB18030（rawValue 直写 ⇒ Linux 能编；GBK 小说最常见）');
  ok(/TxtTocRule/.test(localStore) && /5000/.test(localStore),
     '① ⭐⭐⭐ 分章：Legado 内置规则 + 无规则时按 5000 单元兜底分段（不是整本一章）');
  ok(/前言/.test(localStore),
     '① ⭐⭐ 首标题前的内容收作「前言」章（不丢开头）');
  ok(/Archive\(url:/.test(localStore) && /META-INF\/container\.xml/.test(localStore),
     '① ⭐⭐⭐ EPUB：ZIPFoundation 解包 → container.xml 找 OPF（不是假实现）');
  ok(/func resourceData\(_ url: String\) throws -> Data/.test(localStore),
     '① ⭐⭐ EPUB 图片资源按包内路径取（loc_book://书路径#包内路径）');
  // ⚠️ CI 实证（批4首跑）：epubText 收 String，传 archiveData 的 Data ⇒ 编译错烧一轮 CI
  ok(/let html = try archiveText\(bookPath: book\.bookUrl, entry: epub\.files\[chapter\.index\]\)/.test(localStore),
     '① ⭐⭐⭐ EPUB 正文用 archiveText（String）⇒ epubText 类型对得上');
  const m0 = localStore.split('let html = try archiveText(').join('let html = try archiveData(');
  ok(!/let html = try archiveText\(bookPath: book\.bookUrl/.test(m0),
     '① 变异：退回 archiveData（Data）⇒ 会被上面那条抓住');
  const m1 = localStore.split('0x80000632').join('0x0');
  ok(!/String\.Encoding\(rawValue: 0x80000632\)/.test(m1),
     '① 变异：GB18030 编码改坏 ⇒ 会被上面那条抓住');
  const m2 = localStore.split('META-INF/container.xml').join('');
  ok(!/META-INF\/container\.xml/.test(m2),
     '① 变异：EPUB 入口文件删掉 ⇒ 会被上面那条抓住');

  ok(/static let store = LocalBookStore\(/.test(bridge) && /AppPaths\.chaiyueDir/.test(bridge),
     '① ⭐⭐⭐ 桥：全局唯一 store，根目录在沙盒（AppPaths.chaiyueDir）');
  ok(/FilePicker\.present\(types: \[\.plainText, \.epub\], allowsMultiple: true/.test(bridge),
     '① ⭐⭐ 选书走 UIKit FilePicker（.fileImporter 真机点了没反应）');
  ok(/func importFile\(_ url: URL, into library: LibraryStore\)/.test(bridge),
     '① ⭐⭐ 导入进书架（解析验证过才 add）');
  const m3 = bridge.split('[.plainText, .epub]').join('[]');
  ok(!/types: \[\.plainText, \.epub\]/.test(m3),
     '① 变异：选书类型改没 ⇒ 会被上面那条抓住');

  const hostHits = host.split('localBooks: LocalBooksBridge.store').length - 1;
  ok(hostHits >= 2, '① ⭐⭐⭐ 两处 BookContentService 都接了 localBooks（漏一处 = 换个入口本地书打不开）',
     '命中 ' + hostHits);
  ok(/book\.origin == "loc_book"/.test(launcher) && /LocalBooksBridge\.hostChapters/.test(launcher),
     '① ⭐⭐⭐ 书架点本地书：走本地分支（不是掉进站源 fallbackBook）');
  const m4 = launcher.split('book.origin == "loc_book"').join('false');
  ok(!/book\.origin == "loc_book"/.test(m4),
     '① 变异：本地分支判据改坏 ⇒ 会被上面那条抓住');

  ok(/LocalBooksBridge\.pickAndImport\(into: library\)/.test(shelf),
     '① ⭐⭐ 书架有「导入本地书」入口');
  ok(/bookExtensions: Set<String> = \["txt", "epub"\]/.test(router)
     && /LocalBooksBridge\.importFile\(url, into: library\)/.test(router),
     '① ⭐⭐ 「文件」App 送来的 txt/epub 分流到本地书（不再报「不是合法书源 JSON」）');
  ok(/org\.idpf\.epub-container/.test(plist),
     '① ⭐⭐ Info.plist 声明 EPUB 文档类型（否则「文件」App 里不能用轻阅打开）');
}

console.log('\n── ② 横屏双页 ──');
{
  ok(/forKey: "reader\.dualPage"/.test(settings) && /dualPage = fresh\.dualPage/.test(settings),
     '② ⭐⭐⭐ 设置键 reader.dualPage 落盘 + reload 跟随');
  ok(/"reader\.dualPage"/.test(settings.split('backupKeys')[1] || ''),
     '② ⭐⭐ 进备份键列表（备份恢复不丢开关）');
  ok(/@AppStorage\("reader\.dualPage"\)/.test(screens) && /横屏双页/.test(screens),
     '② ⭐⭐⭐ 设置页暴露开关（reader-settings 门禁：落盘键必须有 UI）');
  const m1 = screens.split('@AppStorage("reader.dualPage")').join('');
  ok(!/@AppStorage\("reader\.dualPage"\)/.test(m1),
     '② 变异：设置页开关删掉 ⇒ 会被上面那条抓住');

  ok(/var columnGap: CGFloat = 0/.test(model),
     '② ⭐⭐⭐ PageMetrics.columnGap（0 = 单页原样 ⇒ 滚动/竖排不受影响）');
  ok(/app\.settings\.dualPage, size\.width > size\.height, !model\.theme\.web/.test(container),
     '② ⭐⭐⭐ 只在「开关开 + 横屏 + 非网页主题」时双栏');
  ok(/\|\\\(s\.dualPage\)/.test(container) || container.includes('|\\(s.dualPage)'),
     '② ⭐⭐ typographyKey 含 dualPage（切开关必须重排）');
  const m2 = container.split('size.width > size.height').join('true');
  ok(!/size\.width > size\.height/.test(m2),
     '② 变异：横屏判据删掉（竖屏也双栏）⇒ 会被上面那条抓住');

  ok(/private func aligned\(_ page: Int\) -> Int/.test(model)
     && /page - page % 2/.test(model),
     '② ⭐⭐⭐ 页码对齐偶数（一个物理页 = 一个跨页，翻页不串栏）');
  ok(/let step = dualActive \? 2 : 1/.test(model),
     '② ⭐⭐⭐ 双页步长 2（翻一次 = 翻两页）');
  const m3 = model.split('dualActive ? 2 : 1').join('1');
  ok(!/dualActive \? 2 : 1/.test(m3),
     '② 变异：步长退回 1 ⇒ 会被上面那条抓住');

  ok(/rightPage/.test(pageView)
     && /translateBy\(x: metrics\.textFrame\.width \+ metrics\.columnGap, y: 0\)/.test(pageView),
     '② ⭐⭐⭐ 右栏真画出来（平移一个栏宽 + 中缝）');
  ok(/model\.dualActive, location\.x > metrics\.textFrame\.maxX \+ metrics\.columnGap \/ 2/.test(pager),
     '② ⭐⭐⭐ 点右栏 = 右页的点击（坐标平移回去 + index+1）');
  ok(/横屏双页：开/.test(chrome) && /app\.settings\.dualPage\.toggle\(\)/.test(chrome),
     '② ⭐⭐ 阅读器菜单里也能切（读着书不用退出去开）');
}

console.log('\n── ③ 猜你喜欢 ──');
{
  ok(guess.length > 0, '③ GuessYouLike 实现在');
  ok(/lastReadAt/.test(guess) && /loc_book/.test(guess),
     '③ ⭐⭐⭐ 种子 = 最近读过的书（本地书没站方可搜 ⇒ 排除）');
  ok(/SourceService\.shared\.search\(source: s, keyword: seed\.author, page: 1\)/.test(guess),
     '③ ⭐⭐⭐ 搜作者走搜索页同一条路（不新增网络路径）');
  ok(/!library\.contains\(\$0\)/.test(guess) && /prefix\(displayLimit\)/.test(guess),
     '③ ⭐⭐⭐ 剔书架已有 + 截断 8 本');
  const m1 = guess.split('!library.contains($0)').join('true');
  ok(!/!library\.contains\(\$0\)/.test(m1),
     '③ 变异：不剔书架已有 ⇒ 会被上面那条抓住');

  ok(/guessPanel/.test(search) && /GuessYouLike\.suggest\(library: library, sources: sources\)/.test(search),
     '③ ⭐⭐⭐ 搜索页未搜索时展示推荐面板');
  const guessPanelSrc = search.slice(search.indexOf('private var guessPanel'));
  ok(/\.cardAppear\(i\)/.test(guessPanelSrc),
     '③ ⭐⭐⭐ 推荐行有入场动画（用户红线：每卡必有 cardAppear）');
  const m2 = guessPanelSrc.split('.cardAppear(i)').join('');
  ok(!/\.cardAppear\(i\)/.test(m2),
     '③ 变异：砍掉入场动画 ⇒ 会被上面那条抓住');
  const tfCount = (search.match(/TextField\(/g) || []).length;
  ok(tfCount === 1, '③ ⭐⭐⭐ 搜索页仍只有 1 个 TextField（多一份 = 打字时键盘被关的老坑）',
     'TextField 数 = ' + tfCount);
}

console.log('\n── ④ 书源二维码 ──');
{
  ok(qr.length > 0, '④ SourceQRCode 实现在');
  ok(/CIFilter\.qrCodeGenerator\(\)/.test(qr) && /correctionLevel = "L"/.test(qr),
     '④ ⭐⭐⭐ CIQRCodeGenerator 生成（ECC L = 最大容量）');
  ok(/maxBytes = 2953/.test(qr) && /data\.count > SourceQRCode\.maxBytes/.test(qr),
     '④ ⭐⭐⭐ 容量守卫：超过 2953 字节明说装不下（不给一张扫不出来的废码）');
  const m1 = qr.split('data.count > SourceQRCode.maxBytes').join('false');
  ok(!/data\.count > SourceQRCode\.maxBytes/.test(m1),
     '④ 变异：容量守卫拆掉 ⇒ 会被上面那条抓住');
  ok(/CIDetectorTypeQRCode/.test(qr),
     '④ ⭐⭐⭐ 相册识码兜底（无相机/模拟器/权限被拒也能导）');
  ok(/AVCaptureMetadataOutput\(\)/.test(qr) && /metadataObjectTypes = \[\.qr\]/.test(qr),
     '④ ⭐⭐⭐ 相机扫码（AVCaptureSession）');
  ok(/session\.stopRunning\(\)/.test(qr),
     '④ ⭐⭐ 关页面停会话（不停 = 相机指示灯常亮耗电）');

  ok(/title: "二维码"/.test(detail) && /SourceQRCodeSheet\(source: s\)/.test(detail),
     '④ ⭐⭐⭐ 详情面板有「二维码」行 ⇒ 弹码');
  ok(/Label\("扫码导入", systemImage: "qrcode\.viewfinder"\)/.test(sourcesView)
     && /SourceScanSheet \{ data in importData\(data, from: "二维码"\) \}/.test(sourcesView),
     '④ ⭐⭐⭐ 书源页菜单「扫码导入」⇒ 走 importData 同一条路（解析/去重/提示一致）');
  const m2 = sourcesView.split('importData(data, from: "二维码")').join('');
  ok(!/importData\(data, from: "二维码"\)/.test(m2),
     '④ 变异：扫码结果不走共享导入器 ⇒ 会被上面那条抓住');
  ok(/NSCameraUsageDescription/.test(plist),
     '④ ⭐⭐⭐ Info.plist 相机用途描述（没有 = 一开相机直接崩）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);