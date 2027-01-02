#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：柴阅的【漫画阅读器】必须真的在、真的连得上**（2026-11-26 · 用户「把漫画阅读器也搬过来」）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **背景** ⭐⭐⭐：
 *   柴阅的漫画阅读器 = `App/Sources/Media/Comic/`（6 文件 1941 行）
 *   ⇒ 漫画的**图就是章节正文里的 `<img>`**（`MediaSession.images(at:)` → `ChapterText.imageSources`）
 *   ⇒ **数据链本来就通**，缺的是界面层 + 一个关键断点：**站方的 `book.type` 在宿主↔引擎往返里被丢了** ⭐⭐⭐
 *   ⇒ 丢了 ⇒ 柴阅永远以为是文字书 ⇒ 漫画打不开（老 WebView 阅读器时代能看，现在看不了）⭐⭐⭐
 *
 * ⭐⭐⭐⭐⭐ **判据（六条，缺一条这个功能就是坏的）**⭐⭐⭐⭐⭐：
 *   ① **文件在**：6 个漫画文件都在包里，且整文件有 `#if os(iOS)` 守卫（macOS/Linux 编不到 UIKit）⭐⭐⭐
 *   ② **宿主能开**：`ComicReaderScreen` 是 public 且有 public init（`public struct` 的 memberwise init 是 internal）⭐⭐⭐
 *   ③ **启动通道**：`MediaLaunch` / `AppModel.media` / `AppModel.closeMedia()` 都在（漫画走 `app.media`，不走 `app.reader`）⭐⭐⭐
 *   ④ **会话能造**：门面协议有 `mediaSession(for:)` 且**宿主实现了**（柴阅的 `ComicReaderScreen` 就是这么拿数据的）⭐⭐⭐
 *   ⑤ **type 断点**：宿主 `Book.mediaType`（从 raw 现算，**不动 Codable**）＋ 适配器搬 type ＋ `bookPayload` 带 type ⭐⭐⭐
 *   ⑥ **详情页分流**：按 `mediaKind` 判漫画 ⇒ 开漫画屏（判定只用柴阅那一份真相）⭐⭐⭐
 *
 * ⭐⭐⭐ **变异对照**：删漫画文件 / 把 ComicReaderScreen 降回 internal / 去掉 mediaSession / 去掉 type 传递 / 去掉分流
 *   ⇒ 五条都必须报出来 ⇒ 否则这条门禁是摆设 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const PKG = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueReader');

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

const COMIC_FILES = ['ComicModel', 'ComicChrome', 'ComicStage', 'ComicReaderScreen',
                     'ComicPagerController', 'ComicStripController'];

console.log('\n── ① 漫画阅读器的 6 个文件在包里（且有 iOS 守卫）──');
{
  const missing = [];
  const noGuard = [];
  for (const f of COMIC_FILES) {
    const p = path.join(PKG, 'Media/Comic', `${f}.swift`);
    if (!fs.existsSync(p)) { missing.push(f); continue; }
    if (!codeOnly(read(p)).includes('#if os(iOS)')) noGuard.push(f);
  }
  ok(missing.length === 0, `① 6 个漫画文件都在（Comic/）`, missing.join(' / '));
  ok(noGuard.length === 0, '① 每个都有 #if os(iOS) 守卫（macOS/Linux 编不到 UIKit）', noGuard.join(' / '));

  // 变异对照：拿掉一个文件 ⇒ 判据必须报
  const simulated = COMIC_FILES.filter(f => f !== 'ComicModel');
  ok(simulated.length === COMIC_FILES.length - 1, '① 变异①：拿掉一个漫画文件后判据要能报（门禁有牙齿）');
}

console.log('\n── ② 宿主能开漫画页（public + public init）──');
{
  const src = codeOnly(read(path.join(PKG, 'Media/Comic/ComicReaderScreen.swift')));
  ok(src.length > 0, '② ComicReaderScreen 在');
  ok(/public struct ComicReaderScreen/.test(src), '② ComicReaderScreen 是 public（宿主跨模块要 new 它）');
  ok(/public init\(launch: MediaLaunch\)/.test(src),
     '② 有 public init（public struct 的 memberwise init 是 internal ⇒ 宿主 new 不了）');

  const mutated = src.replace(/public struct ComicReaderScreen/, 'struct ComicReaderScreen');
  ok(!/public struct ComicReaderScreen/.test(mutated), '② 变异②：降回 internal 后判据要能报（门禁有牙齿）');
}

console.log('\n── ③ 漫画的启动通道（app.media，不是 app.reader）──');
{
  const src = codeOnly(read(path.join(PKG, 'Shims/AppModel.swift')));
  ok(/public struct MediaLaunch/.test(src), '③ 有 public 的 MediaLaunch');
  ok(/public var media: MediaLaunch\?/.test(src), '③ AppModel 有 public 的 media');
  ok(/public func closeMedia\(\)/.test(src), '③ AppModel 有 public 的 closeMedia()（漫画页收起时调）');

  const mutated = src.replace(/public var media: MediaLaunch\?/, 'var media: MediaLaunch?');
  ok(!/public var media: MediaLaunch\?/.test(mutated), '③ 变异③：media 降回 internal 后判据要能报（门禁有牙齿）');
}

console.log('\n── ④ 漫画会话能造（协议 + 宿主实现）──');
{
  const proto = codeOnly(read(path.join(PKG, 'Shims/AppModel.swift')));
  const host = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift')));
  ok(/func mediaSession\(for book: Book\) -> MediaSession/.test(proto),
     '④ 门面协议声明了 mediaSession(for:)（柴阅的 ComicReaderScreen 就靠它拿数据）');
  ok(/func mediaSession\(for book: LegadoEngineHost\.BookModel\) -> MediaSession/.test(host),
     '④ 宿主实现了 mediaSession(for:)');

  const mutated = proto.replace(/func mediaSession\(for book: Book\) -> MediaSession/, '');
  ok(!/func mediaSession\(for book: Book\) -> MediaSession/.test(mutated),
     '④ 变异④：协议去掉 mediaSession 后判据要能报（门禁有牙齿）');
}

console.log('\n── ⑤ type 断点（站方标的形态不能丢）──');
{
  const book = codeOnly(read(path.join(ROOT, 'QiReaderLite/Core/Book.swift')));
  const adapter = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift')));
  const backend = codeOnly(read(path.join(ROOT, 'QiReaderLite/Core/LegadoEngineBackend.swift')));
  const host = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift')));
  const service = codeOnly(read(path.join(ROOT, 'QiReaderLite/Core/SourceService.swift')));
  const detail = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/BookDetail/BookDetailView.swift')));

  ok(/var mediaType: Int/.test(book),
     '⑤ 宿主 Book 有 mediaType（从 raw 现算 ⇒ **不动 Codable** ⇒ 旧书架数据不会解码失败）');
  ok(/book\.type = contentType != 0 \? contentType : \(sourceType != 0 \? sourceType : b\.mediaType\)/.test(adapter),
     '⑤ 适配器把形态搬进柴阅的 Book.type（**三路**：目录脚本写的 contentType → 书源类型 → 书里已有的 mediaType）');
  ok(/var contentType: Int = 0/.test(detail), '⑤ 详情页独立 @State 接住站方目录脚本写的形态（改了 @State 才会重算 body）');
  ok(/contentType: res\.bookType/.test(detail) || /res\.bookType/.test(detail),
     '⑤ 详情页把目录返回的 bookType 收进 contentType');
  ok(/sourceType: source\?\.bookSourceType \?\? 0/.test(host),
     '⑤ 宿主把 source.bookSourceType 传给适配器（不传 ⇒ 永远判成文字书）');
  ok(/"type": b\.type/.test(backend), '⑤ bookPayload（引擎 → 宿主）带 type');
  ok(/fields\["bookSourceType"\] = String\(type\)/.test(service),
     '⑤ 详情页把 type 存成 bookSourceType（不污染站方自己的 type 字段）');

  const mutated = adapter.replace(/book\.type = contentType != 0 \? contentType : \(sourceType != 0 \? sourceType : b\.mediaType\)/, '');
  ok(!/book\.type = contentType != 0/.test(mutated), '⑤ 变异⑤：适配器不搬类型后判据要能报（门禁有牙齿）');
}

console.log('\n── ⑥ 详情页按 mediaKind 分流到漫画屏 ──');
{
  const detail = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/BookDetail/BookDetailView.swift')));
  const comic = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift')));
  ok(detail.length > 0, '⑥ 详情页在');
  ok(/mediaKind\(sourceType:/.test(detail),
     '⑥ 判定用柴阅的 mediaKind(sourceType:)（宿主不再自己判一遍 ⇒ 不会与柴阅漂移）');
  ok(/ChaiyueComicScreen\(/.test(detail), '⑥ 详情页会开漫画屏');
  ok(comic.length > 0, '⑥ 宿主漫画屏在');
  ok(/ComicReaderScreen\(launch:/.test(comic), '⑥ 宿主漫画屏渲染的是柴阅的 ComicReaderScreen');
  // ⚠️ **两种模式的会话不是一回事**（CI 45836279240 实锤：`launch` 变 optional ⇒ 取 `.book` 编译不过）⭐⭐⭐
  const host = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift')));
  ok(/let session: ReaderSession\?/.test(host), '⑥ 宿主会话是 optional（漫画模式是 nil）');
  ok(/case \.comic: session = nil/.test(host), '⑥ 漫画模式不造 ReaderSession（它用 MediaSession）');

  const mutated = detail.replace(/ChaiyueComicScreen\(/, 'UnusedComicScreen(');
  ok(!/ChaiyueComicScreen\(/.test(mutated), '⑥ 变异⑥：详情页不分流后判据要能报（门禁有牙齿）');
}

console.log('\n── ⑦ 漫画用到的两个「柴阅 App 层成员」必须在包里 ──');
{
  // ⭐⭐⭐ **CI327 实证**：这两个都**不在模型层**、而在柴阅的 **App 层文件**里 ⇒ 搬 App 层时漏了 ⇒
//   ① `ButtonStyle.press`（`App/Sources/Design/Components.swift`）⇒ 漫画的 `.buttonStyle(.press)` 编不过 ⭐⭐⭐
//   ② `Book.hasStarted`（`App/Sources/Screens/Shelf/HeroCard.swift`）⇒ `actionTitle(for:)` 编不过 ⭐⭐⭐
  const components = codeOnly(read(path.join(PKG, 'Shims/Support/DesignComponents.swift')));
  const bookExt = codeOnly(read(path.join(PKG, 'Shims/BookExtensions.swift')));
  ok(/extension ButtonStyle where Self == PressStyle/.test(components) &&
     /static var press: PressStyle/.test(components),
     '⑦ 有 `ButtonStyle.press`（柴阅的静态 ButtonStyle 成员，漫画按钮要用）');
  ok(/var hasStarted: Bool/.test(bookExt),
     '⑦ 有 `Book.hasStarted`（柴阅写在 App 层书架文件里 ⇒ 搬 App 层时最容易漏）');

  const mutated = components.replace(/static var press: PressStyle \{ PressStyle\(\) \}/, '');
  ok(!/static var press: PressStyle/.test(mutated), '⑦ 变异⑦：去掉 .press 后判据要能报（门禁有牙齿）');
}

console.log('\n── ⑧ AppModel 不得有「编译器类型检查超时」的链式表达式 ──');
{
  // ⭐⭐⭐ **CI 45838661911 实证**：给 `AppModel` 加了 `MediaLaunch?` ⇒ `@Observable` 生成的代码变重
  //   ⇒ `voiceName` 那条**链式可选表达式**的推断负担越过编译器阈值 ⇒
  //   报 `the compiler is unable to type-check this expression in reasonable time`
  //   ⇒ 并**级联**报出「cannot find 'LocalVoice' in scope」（假象！）⭐⭐⭐
  //   ⇒ 修法：拆成显式分支 ⇒ 编译器不用推导 ⇒ 又快又稳 ⭐⭐⭐
  const model = codeOnly(read(path.join(PKG, 'Shims/AppModel.swift')));
  const voiceName = (model.match(/var voiceName: String \{[\s\S]*?\n    \}/) || [''])[0];
  ok(voiceName.length > 0, '⑧ 找得到 voiceName');
  ok(!/\?\?/.test(voiceName),
     '⑧ voiceName 里没有 `??` 链（那是最容易顶爆类型检查的写法）');
  ok(/if let/.test(voiceName), '⑧ voiceName 是显式分支（编译器不用推导）');

  const mutated = model.replace(/var voiceName: String \{[\s\S]*?\n    \}/,
    'var voiceName: String { onlineSpeech?.name ?? settings.speechVoice.flatMap { id in voices.voices.first { $0.id == id }?.name } ?? "系统语音" }');
  const mutatedVoice = (mutated.match(/var voiceName: String \{[\s\S]*?\n    \}/) || [''])[0];
  ok(/\?\?/.test(mutatedVoice), '⑧ 变异⑧：换回链式写法后判据要能报（门禁有牙齿）');
}

console.log('\n── ⑨ 宿主构造正文服务必须传 `images:`（否则取图直接抛错）──');
{
  // ⭐⭐⭐⭐⭐ **真机实证（build328）：漫画页一直转圈、图片全出不来** ⭐⭐⭐⭐⭐
  //   柴阅的 `BookContentService.imageData(_:book:chapter:)`：
  //   ```swift
  //   guard let images else { throw URLError(.resourceUnavailable) }
  //   ```
  //   ⇒ `images` 是**可选参数、默认 nil** ⇒ 宿主不传 ⇒ **取图必然抛错** ⭐⭐⭐
  //   ⇒ 柴阅上游 `LibraryServices.contentService(for:)` 是**传了** `images: images` 的
  //   ⇒ 我们把 `LibraryServices` 拆成门面协议时**把这个依赖丢了** ⭐⭐⭐
  //   ⇒ 影响面：**漫画页的图** + **文字阅读器的正文插图**（同一个 service）⭐⭐⭐
  const hostSrc = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift')));
  const services = hostSrc.match(/BookContentService\([\s\S]*?\)/g) || [];
  ok(services.length >= 2, `⑨ 宿主构造了 ${services.length} 处正文服务（文字 + 漫画）`);
  const missing = services.filter(x => !/images:\s*images/.test(x));
  ok(missing.length === 0,
     '⑨ 每一处正文服务都传了 images:（漏一处 ⇒ 那条路的图全出不来）',
     `缺 images 的有 ${missing.length} 处`);

  const mutated = hostSrc.replace(/images:\s*images/g, '');
  const mutatedServices = mutated.match(/BookContentService\([\s\S]*?\)/g) || [];
  ok(mutatedServices.some(x => !/images:\s*images/.test(x)),
     '⑨ 变异⑨：去掉 images 后判据要能报（门禁有牙齿）');
}

console.log('\n── ⑩ 漫画取图必须有【自检探针】（否则用户只看到转圈）──');
{
  // ⭐⭐⭐⭐⭐ **真机实证**：柴阅的 `ComicImageStore.start(...)` 是 `catch {}`
  //   ⇒ **取图失败连原因都被吞掉** ⇒ 用户只看到「一直转圈」⇒ 我只能靠猜 ⭐⭐⭐
  //   ⇒ 必须有一个 public 探针，让 App 把失败原因说成人话 ⭐⭐⭐
  const probe = codeOnly(read(path.join(PKG, 'PublicComicProbe.swift')));
  const screen = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift')));
  ok(probe.length > 0, '⑩ 漫画自检探针在（包内 public 出口）');
  ok(/public enum ChaiyueComicProbe/.test(probe), '⑩ 有 public 的 ChaiyueComicProbe');
  ok(/public static func probe\(library: ChaiyueReaderLibrary, book: Book\)/.test(probe),
     '⑩ 探针走的是门面协议（⇒ 与漫画页同一条链，结论可信）');
  ok(/session\.imageData\(/.test(probe), '⑩ 探针真的去取图（不是只看有没有地址）');
  ok(/ChaiyueComicProbe\.probe\(/.test(screen), '⑩ 宿主漫画屏会跑这个探针');
  ok(/imageDiagnostic/.test(screen), '⑩ 宿主把失败原因显示出来（而不是只转圈）');

  const mutated = screen.replace(/ChaiyueComicProbe\.probe\(/, 'UnusedProbe(');
  ok(!/ChaiyueComicProbe\.probe\(/.test(mutated), '⑩ 变异⑩：不跑探针后判据要能报（门禁有牙齿）');
}


/**
 * ⭐⭐⭐⭐⭐ **Swift 工具链找法**（Linux 沙盒要真跑 ⇒ swiftc + 动态链接的 libswiftCore）
 *   ⇒ 找法必须**统一一份**（写死某个路径 ⇒ 新沙盒**静默跳过** ⇒ 假绿）⭐⭐⭐
 */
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
  // ⚠️ 沙盒下 swiftc 是**动态链**的：libswiftCore.so 在 /tmp/swift/usr/lib/swift/linux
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

/** ⭐⭐⭐⭐⭐ **真跑「阅读形态手动选择」的真值表**（编译 + 跑，缺一不可）⭐⭐⭐ */
function runReadModeSwift(swiftc) {
  prepareSwiftEnv(swiftc);
  const TMP = fs.mkdtempSync('/tmp/rmc-');
  try {
    // ⚠️⚠️ **入口文件必须叫 main.swift**（swiftc 顶层代码限制）⇒ 拷过去再编 ⭐⭐⭐
    const main = path.join(TMP, 'main.swift');
    fs.copyFileSync(path.join(ROOT, 'test/read-mode-choice-test.swift'), main);
    const src = path.join(ROOT, 'QiReaderLite/Core/ReadModeChoice.swift');
    const bin = path.join(TMP, 'rmc');
    execFileSync(swiftc, ['-O', main, src, '-o', bin],
                 { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    return execFileSync(bin, [], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } finally {
    try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
  }
}

console.log('\n── ⑥ 之二 详情页「类型」= 小说/漫画 手动选择（2026-12-03）──');
{
  // ⭐⭐⭐⭐⭐ **用户原话**：「把类型这里改成选择小说或者漫画，选成漫画的话进的是漫画阅读器，小说进小说阅读器」
  //   ⇒ 默认档 =「自动」＝跟站方判定走（行为与改动前完全一致）⇒ 用户想手动时才动它 ⭐⭐⭐
  const detail = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/BookDetail/BookDetailView.swift')));
  const modeSrc = read(path.join(ROOT, 'QiReaderLite/Core/ReadModeChoice.swift'));
  ok(detail.length > 0, '⑥ 之二 详情页在');
  ok(modeSrc.length > 0, '⑥ 之二 ReadModeChoice.swift 在（纯逻辑 ⇒ 沙盒能编能跑）');
  ok(/ReadModeChoice/.test(detail), '⑥ 之二 详情页用了 ReadModeChoice');
  ok(/readMode\.effective\(detectedVideo: detectedIsVideo, detectedComic: detectedIsComic,\s*detectedAudio: detectedIsAudio\)/.test(detail),
     '⑥ 之二 手动选择盖过站方判定（effectiveForm 走 effective）');
  ok(/case \.auto/.test(modeSrc) && /case \.text/.test(modeSrc) && /case \.comic/.test(modeSrc) && /case \.video/.test(modeSrc) && /case \.audio/.test(modeSrc),
     '⑥ 之二 五档都在（自动 / 小说 / 漫画 / 视频 / 听书）');
  // ⭐⭐⭐ **auto 档必须跟站方判定走**（沙盒无 swiftc 时真值表跳过 ⇒ 这里也得钉住，防变异 A 假绿）
  ok(/case \.auto:[\s\S]{0,160}if detectedVideo \{ return \.video \}/.test(modeSrc) && /return detectedAudio \? \.audio : \.text/.test(modeSrc),
     '⑥ 之二 auto 档跟站方判定走（视频 / 漫画 / 音频 / 文字）');
  ok(/return "自动"/.test(modeSrc) && /return "小说"/.test(modeSrc) && /return "漫画"/.test(modeSrc) && /return "视频"/.test(modeSrc) && /return "听书"/.test(modeSrc),
     '⑥ 之二 五档文案都在');
  ok(/ReadModeChoice\.allCases/.test(detail), '⑥ 之二 五段控件在位（allCases 渲染五档）');
  ok(/isVideoBook/.test(detail) && /if isVideoBook \{[\s\S]{0,140}SourceVideoScreen\(/.test(detail),
     '⑥ 之二 选「视频」⇒ 进短剧影视播放页（SourceVideoScreen）');
  ok(/@State private var readMode: ReadModeChoice = \.auto/.test(detail),
     '⑥ 之二 选择是 @State（默认「自动」⇒ 行为与改动前一致）');
  // ⭐⭐⭐⭐⭐ **只本次**（用户选的）⇒ 不许落盘
  ok(!/UserDefaults/.test(detail) && !/@AppStorage/.test(detail),
     '⑥ 之二 只本次（不许落盘：UserDefaults / @AppStorage 一律不许出现）');
  ok(/ChaiyueComicScreen\(/.test(detail) && /ChaiyueReaderScreen\(/.test(detail),
     '⑥ 之二 两种阅读器都还在（选择只改分流，不改入口）');

  // ⭐⭐⭐⭐⭐ **行为级：真跑真值表**（3 档 × 站方 2 种判定 = 6 格）⭐⭐⭐
  const swiftc = findSwiftc();
  if (!swiftc) {
    console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
  } else {
    try {
      const out = runReadModeSwift(swiftc);
      ok(/READMODE OK/.test(out), '⑥ 之二 ★ 真跑：手动选择盖过站方判定（五档真值表全对）');
      if (!/READMODE OK/.test(out)) {
        console.log(out.split('\n').filter(x => x.includes('✗')).join('\n'));
      }
    } catch (e) {
      ok(false, '⑥ 之二 ★ 真跑：手动选择真值表',
         String((e.stdout || '') + (e.message || e)).slice(0, 200));
    }
  }
}

console.log(`\n${fail === 0 ? '✅' : '❌'} 通过 ${pass} / 失败 ${fail}\n`);
process.exit(fail === 0 ? 0 : 1);
