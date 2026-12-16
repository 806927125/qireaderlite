#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：文件选择必须走 UIKit 的 UIDocumentPickerViewController** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/file-picker-uikit.test.js
 *
 * 2026-12-06 用户：「文件管理的文件导不进去……是点了没反应，导入书源那里也是一样的」
 *
 * **根因**（Apple 开发者论坛 775056，真机 iPhone 实证，一年多没修）：
 *   SwiftUI 的 .fileImporter 在**真机 iPhone** 上「选择器弹得出来，但点文件没有任何反应、
 *   sheet 不关、回调永远不触发」；同一个 App 换成 UIKit 的 UIDocumentPickerViewController 就正常。
 *
 * ⇒ **通则**：四处导入（书源 / 主题包 / 主题素材 / 壁纸）**全部**走 Core/FilePicker.swift，
 *   工程里**不许再出现 .fileImporter 修饰符** —— 有人改回去就立刻回到「点了没反应」⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const APP = path.join(ROOT, 'QiReaderLite');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};

function stripComments(t) {
  return t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');
}
function walk(dir, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (e.name.endsWith('.swift')) out.push(p);
  }
  return out;
}
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? stripComments(fs.readFileSync(p, 'utf8')) : '';
};

const picker = read('QiReaderLite/Core/FilePicker.swift');
const router = read('QiReaderLite/Core/IncomingFileRouter.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const appTheme = read('QiReaderLite/Features/Settings/AppThemeScreen.swift');
const editor = read('QiReaderLite/Features/Settings/ReaderThemeEditorView.swift');
const screens = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
const plistRaw = fs.existsSync(path.join(ROOT, 'Config/Info.plist'))
  ? fs.readFileSync(path.join(ROOT, 'Config/Info.plist'), 'utf8') : '';

console.log('\n── ① 选择器本体：必须是 UIKit 的 UIDocumentPickerViewController ──');
{
  ok(/UIDocumentPickerViewController\(/.test(picker) && /forOpeningContentTypes:/.test(picker),
     '① ⭐⭐⭐ 用 UIDocumentPickerViewController(forOpeningContentTypes:)');
  ok(/asCopy:\s*true/.test(picker),
     '① ⭐⭐⭐ asCopy: true（系统把文件拷进沙盒 ⇒ 不依赖安全作用域 ⇒ iOS 26 权限问题也没了）');
  ok(/picker\.delegate\s*=\s*delegate/.test(picker) && /live\.append\(delegate\)/.test(picker),
     '① ⭐⭐⭐ delegate 必须被强引用（delegate 是 weak ⇒ 一释放回调永远不来 = 「点了没反应」）');
  ok(/allowsMultipleSelection\s*=/.test(picker), '① ⭐ 多选开关要透传');
  ok(/attempt\s*<\s*3/.test(picker) && /host\.presentedViewController == nil/.test(picker),
     '① ⭐⭐ 弹不出来要自动重试（toolbar Menu 收起的那一瞬间 present 会被系统静默丢掉）');
  ok(/nonisolated static func present/.test(picker)
     && /DispatchQueue\.main\.asyncAfter/.test(picker) && /MainActor\.assumeIsolated/.test(picker),
     '① ⭐⭐ present 入口自己切主线程（谁调都行，不会因为隔离域编译不过）');
  const m1 = picker.split('asCopy: true').join('asCopy: false');
  ok(!/asCopy:\s*true/.test(m1), '① 变异：退回 asCopy: false ⇒ 会被上面那条抓住');
  const m2 = picker.split('live.append(delegate)').join('');
  ok(!/live\.append\(delegate\)/.test(m2), '① 变异：不再强引用 delegate ⇒ 会被上面那条抓住');
}

console.log('\n── ② 通则：全工程零 .fileImporter，四处导入都走 FilePicker ──');
{
  const offenders = [];
  for (const f of walk(APP)) {
    const src = stripComments(fs.readFileSync(f, 'utf8'));
    if (/\.fileImporter\s*\(/.test(src)) offenders.push(path.relative(ROOT, f));
  }
  ok(offenders.length === 0,
     '② ⭐⭐⭐ 全工程零 .fileImporter（真机 iPhone 上「点文件没反应」）', offenders.join(', '));

  ok(/FilePicker\.present\(types: \[\.json, \.text, \.data\], allowsMultiple: true/.test(sources),
     '② ⭐ 书源：从文件导入走 FilePicker');
  ok(/FilePicker\.present\(types: \[\.image\]/.test(appTheme),
     '② ⭐ 壁纸：从文件选图片走 FilePicker');
  ok(/FilePicker\.present\(types: \[\.image, \.font, \.data\], allowsMultiple: true/.test(editor),
     '② ⭐ 主题素材：添加走 FilePicker');
  ok(/FilePicker\.present\(types: Self\.themeTypes/.test(screens),
     '② ⭐ 主题包：导入走 FilePicker');

  const mutated = sources.split('FilePicker.present(types: [.json, .text, .data], allowsMultiple: true')
                          .join('FilePicker.present(types: [], allowsMultiple: true');
  ok(!/FilePicker\.present\(types: \[\.json, \.text, \.data\], allowsMultiple: true/.test(mutated),
     '② 变异：书源那条换掉 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 「文件」App 送进来的文件要按类型分流 ──');
{
  ok(/importThemePackage/.test(router) && /setWallpaper/.test(router) && /importBookSources/.test(router),
     '③ ⭐⭐⭐ 主题包 / 图片 / 书源 三条路都在');
  ok(/startAccessingSecurityScopedResource/.test(router),
     '③ ⭐⭐ 整个处理过程都要开安全作用域');
  ok(/IncomingFileRouter\.handle\(url, sources: sources, library: library\)/.test(app),
     '③ ⭐⭐ App 的 onOpenURL 走分流器（以前一律当书源 JSON 解析 ⇒ 主题包只报「不是合法书源」）');
}

console.log('\n── ④ Info.plist：自定类型要声明，否则选择器里置灰选不中 ──');
{
  ok(/UTExportedTypeDeclarations/.test(plistRaw) && /com\.qireaderlite\.chaiyuetheme/.test(plistRaw),
     '④ ⭐⭐⭐ 声明导出的 UTI（否则 UTType(filenameExtension:) 只能拿到 dyn.xxx ⇒ 文件置灰）');
  ok(/<string>chaiyuetheme<\/string>/.test(plistRaw),
     '④ ⭐⭐ 绑定 .chaiyuetheme 扩展名');
  ok(/public\.zip-archive/.test(plistRaw) && /public\.image/.test(plistRaw),
     '④ ⭐ 主题包 / 图片 都能从「文件」App 用轻阅打开');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
