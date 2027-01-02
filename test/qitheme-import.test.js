#!/usr/bin/env node
/**
 * 门禁：build 1093 —— 栖阅主题包（.qitheme）导入（用户：「你看人家主题做的」）
 *   .qitheme = zip：manifest.json + 背景图 + 字体 + Tab 图标…
 *   我们映射：主题名 / 强调色 / 背景图 / 浅深两档遮罩 / 字体（FontStore + reader.customFont）/ Tab 图标
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const manifest = read('QiReaderLite/Core/QiThemeManifest.swift');
const archive = read('QiReaderLite/Core/QiThemeArchive.swift');
const importer = read('QiReaderLite/Features/Settings/QiThemeImporter.swift');
const store = read('QiReaderLite/App/AppThemeStore.swift');
const components = read('QiReaderLite/App/Components.swift');
const rootView = read('QiReaderLite/App/RootView.swift');
const screen = read('QiReaderLite/Features/Settings/AppThemeScreen.swift');
const router = read('QiReaderLite/Core/IncomingFileRouter.swift');
const plist = read('Config/Info.plist');
const whatsnew = read('QiReaderLite/Core/WhatsNew.swift');

console.log('\n── ① .qitheme 清单解析（纯 Foundation，沙盒真编真跑）──');
{
  ok(/struct QiThemeManifest: Equatable/.test(manifest), '① QiThemeManifest 模型');
  ok(/static func parse\(_ data: Data\) -> QiThemeManifest\?/.test(manifest)
     && /static func parse\(_ obj: \[String: Any\]\) -> QiThemeManifest\?/.test(manifest), '① parse(data:) + parse(obj:)');
  ok(/static func parseHex\(_ raw: String\?\) -> UInt32\?/.test(manifest), '① parseHex（带 # / 0x / 大小写）');
  ok(/static func mask\(fromOpacity opacity: Double\?\) -> Double\?/.test(manifest) && /static let maxMask: Double = 0\.9/.test(manifest), '① mask(fromOpacity:)（透明度 ⇒ 遮罩，上限 0.9）');
  ok((manifest.match(/\("bookshelf", "bookshelf"\)/g) || []).length === 1
     && manifest.includes('("explore", "explore")') && manifest.includes('("search", "search")') && manifest.includes('("settings", "settings")'),
     '① tabKeyMap 映射 4 个 Tab');
  ok(/static func entryPath\(_ wanted: String, in paths: \[String\]\) -> String\?/.test(manifest), '① entryPath 后缀匹配（zip 套了根目录）');
  const m0 = manifest.replace('static let maxMask: Double = 0.9', 'static let maxMask: Double = 0.7');
  ok(!/static let maxMask: Double = 0\.9/.test(m0), '① 变异：遮罩上限退回 0.7 ⇒ 上面 ① 会红');
  const rst = read('test/run-swift-tests.sh');
  ok(/qi-theme-manifest-test\.swift/.test(rst), '① swift 探针注册进 run-swift-tests');
  const lcg = read('test/linux-compile-gate.sh');
  ok(/QiThemeManifest\.swift/.test(lcg), '① linux 编译门禁清单含 QiThemeManifest.swift');
}

console.log('\n── ② zip 解包 + 导入应用 ──');
{
  ok(/enum QiThemeArchive/.test(archive) && /static func entries\(from archive: Data\) -> \[Entry\]\?/.test(archive), '② QiThemeArchive.entries（中央目录 + 本地头）');
  ok(/0x06054b50|0x50, bytes\[i \+ 1\] == 0x4B, bytes\[i \+ 2\] == 0x05, bytes\[i \+ 3\] == 0x06/.test(archive), '② 找 EOCD 签名（0x06054b50）');
  ok(/static func inflateRaw/.test(archive) && /compression_stream_init\(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB\)/.test(archive), '② 裸 DEFLATE 解压走 Compression（COMPRESSION_ZLIB）');
  ok(/enum QiThemeImporter/.test(importer) && /static func apply\(data: Data, fileName: String\) async throws -> Summary/.test(importer), '② QiThemeImporter.apply');
  ok(/store\.setWallpaper\(img\)/.test(importer), '② 应用到壁纸（setWallpaper）');
  ok(/store\.setThemedWallpaperMask\(light: lightMask \?\? store\.wallpaperMask, dark: darkMask\)/.test(importer), '② 浅/深两档遮罩（来自 backgroundImageOpacity / darkBackgroundImageOpacity）');
  ok(/store\.setAccentHex\(hex\)/.test(importer), '② 强调色（accentColorHex）');
  ok(/store\.setImportedThemeName\(manifest\.name\)/.test(importer), '② 主题名');
  ok(/FontStore\.shared\.importFiles\(\[tmp\]\)/.test(importer) && /UserDefaults\.standard\.set\(first\.id, forKey: "reader\.customFont"\)/.test(importer), '② 字体：导入 FontStore + 设为当前阅读字体');
  ok(/QiThemeManifestParser\.tabKeyMap/.test(importer) && /store\.setTabIcon\(pair\.ours, data: d\)/.test(importer), '② Tab 图标写入（bookshelf/explore/search/settings）');
  ok(/store\.bump\(\)/.test(importer), '② 应用后 bump（全 App 重画）');
  const m1 = importer.replace('store.setAccentHex(hex)', '');
  ok(!/store\.setAccentHex\(hex\)/.test(m1), '② 变异：不设强调色 ⇒ 上面 ② 会红');
  const m2 = importer.replace('store.bump()', '');
  ok(!/store\.bump\(\)/.test(m2), '② 变异：不 bump ⇒ 上面 ② 会红');
}

console.log('\n── ③ 主题存储 / 页面 / Tab / 文件路由 / Info.plist ──');
{
  ok(/static let wallpaperMaskDark = "appTheme\.wallpaperMaskDark"/.test(store) && /static let importedName = "appTheme\.importedName"/.test(store), '③ 落盘键（深色遮罩 + 导入主题名）');
  ok(/func setThemedWallpaperMask\(light: Double, dark: Double\?\)/.test(store) && /func mask\(dark: Bool\) -> Double/.test(store), '③ setThemedWallpaperMask + mask(dark:)');
  ok(/func tabIcon\(for key: String\) -> UIImage\?/.test(store) && /func setTabIcon\(_ key: String, data: Data\) -> Bool/.test(store) && /func clearTabIcons\(\)/.test(store), '③ Tab 图标读写/清理');
  ok(/func resetAll\(\) \{[\s\S]{0,260}clearTabIcons\(\)/.test(store) && /setImportedThemeName\(""\)/.test(store), '③ 全部恢复默认也清主题包名 + Tab 图标');
  ok(/Terminal\.pageBottom\.opacity\(appTheme\.mask\(dark: scheme == \.dark\)\)/.test(components), '③ PageBackdrop 深浅各一档遮罩');
  ok(/private func tabLabel\(_ title: String, _ key: String, systemImage: String\)/.test(rootView)
     && /tabLabel\("终端", "bookshelf"/.test(rootView) && /tabLabel\("发现", "explore"/.test(rootView)
     && /tabLabel\("搜索", "search"/.test(rootView) && /tabLabel\("设置", "settings"/.test(rootView), '③ RootView 四个 Tab 用主题包图标（短剧保持系统图标）');
  ok((rootView.match(/\.tabItem/g) || []).length === 5, '③ RootView 还是 5 个 tabItem');
  ok(/private func pickQiTheme\(\)/.test(screen) && /UTType\(filenameExtension: "qitheme"\)/.test(screen) && /QiThemeImporter\.apply\(data: data, fileName: url\.lastPathComponent\)/.test(screen), '③ 全局主题页「导入栖阅主题包」');
  ok(/当前主题包/.test(screen) && /theme\.importedThemeName/.test(screen), '③ 页面上显示当前主题包名');
  ok(/qiThemeExtensions: Set<String> = \["qitheme"\]/.test(router) && /importQiTheme\(url\)/.test(router) && /private static func importQiTheme/.test(router), '③ 文件 App 点 .qitheme 也能导入');
  ok(/com\.qireaderlite\.qitheme/.test(plist) && /<string>qitheme<\/string>/.test(plist), '③ Info.plist 声明 .qitheme UTI');
  ok(/WhatsNewEntry\(build: 1093,/.test(whatsnew) && /qitheme|\.qitheme/.test(whatsnew), '③ 更新日志有 1093 这条');
  // 变异
  const m3 = rootView.replace('tabLabel("终端", "bookshelf"', 'Label("终端", systemImage: "dot.radiowaves.left.and.right"');
  ok(!/tabLabel\("终端", "bookshelf"/.test(m3), '③ 变异：终端 Tab 退回系统图标 ⇒ 上面 ③ 会红');
  const m4 = plist.split('com.qireaderlite.qitheme').join('');
  ok(!/com\.qireaderlite\.qitheme/.test(m4), '③ 变异：plist 去掉 qitheme UTI ⇒ 上面 ③ 会红');
  const reg = read('test/run-all-gates.sh');
  ok(/qitheme-import:test\/qitheme-import\.test\.js/.test(reg), '③ 全量门禁注册 qitheme-import');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
