#!/usr/bin/env node
/**
 * 门禁：build 1092 —— 全局主题补全（用户：「看下 app 主题有什么可以加的功能，感觉还不完善」）
 *   ① 强调色预设色板（10 色，一点就换；不用翻系统色盘）
 *   ② 壁纸遮罩强度可调（0–70%，默认 28% = 旧版写死值；PageBackdrop 实时用）
 *   ③ 内置壁纸 5 → 10 套（浅色 / 深色 / 纯色都有）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const store = read('QiReaderLite/App/AppThemeStore.swift');
const screen = read('QiReaderLite/Features/Settings/AppThemeScreen.swift');
const components = read('QiReaderLite/App/Components.swift');
const whatsnew = read('QiReaderLite/Core/WhatsNew.swift');

console.log('\n── ① 预设强调色（10 色，一点就换）──');
{
  ok(/struct AccentPreset: Identifiable, Hashable/.test(store) && /static let accentPresets: \[AccentPreset\]/.test(store),
     '① AccentPreset + accentPresets 清单');
  const n = (store.match(/AccentPreset\(id: "/g) || []).length;
  ok(n === 10, '① 恰好 10 个预设色（实际 ' + n + '）');
  ok(/func setAccentHex\(_ hex: UInt32\)/.test(store) && /setAccentHex\(hex\)/.test(store),
     '① setAccentHex + 色盘 setAccent 也走它（一份落盘）');
  ok(/var currentAccentHex: UInt32 \{ accentHex == 0 \? 0x7DD3FC : accentHex \}/.test(store),
     '① currentAccentHex（没改过 = 默认青，高亮用）');
  ok(/ForEach\(AppThemeStore\.accentPresets\)/.test(screen)
     && /private func accentDot\(_ p: AppThemeStore\.AccentPreset\) -> some View/.test(screen)
     && /theme\.setAccentHex\(p\.hex\)/.test(screen),
     '① 主题页渲染预设色板 + 点击 setAccentHex');
  // 变异
  const m1 = store.replace('setAccentHex(hex)', '');
  ok(!/setAccentHex\(hex\)/.test(m1), '① 变异：色盘不走 setAccentHex ⇒ 上面 ① 会红');
  const m2 = screen.replace('theme.setAccentHex(p.hex)', '');
  ok(!/theme\.setAccentHex\(p\.hex\)/.test(m2), '① 变异：预设点下去不设色 ⇒ 上面 ① 会红');
}

console.log('\n── ② 壁纸遮罩可调（默认 0.28 = 旧值）──');
{
  ok(/static let wallpaperMask = "appTheme\.wallpaperMask"/.test(store), '② 遮罩存 UserDefaults（appTheme.wallpaperMask）');
  ok(/@Published private\(set\) var wallpaperMask: Double = 0\.28/.test(store), '② 默认 0.28（与旧版写死一致）');
  ok(/static let maskRange: ClosedRange<Double> = 0\.\.\.0\.9/.test(store), '② 可调范围 0...0.9（build 1093 从 0.7 放到 0.9：.qitheme 深色档要压到 0.9）');
  ok(/func setWallpaperMask\(_ v: Double\) \{[\s\S]{0,220}min\(Self\.maskRange\.upperBound, max\(Self\.maskRange\.lowerBound, v\)\)/.test(store),
     '② setWallpaperMask 夹在范围内再落盘');
  ok(/func resetAll\(\) \{[\s\S]{0,220}resetWallpaperMask\(\)/.test(store), '② 全部恢复默认也复位遮罩');
  ok(/Terminal\.pageBottom\.opacity\(appTheme\.mask\(dark: scheme == \.dark\)\)/.test(components)
     && !/Terminal\.pageBottom\.opacity\(0\.28\)/.test(components),
     '② PageBackdrop 用可调遮罩（build 1093：深浅各一档；旧写死 0.28 已删）');
  ok(/Slider\(value: Binding\(get: \{ theme\.wallpaperMask \},\s*\n\s*set: \{ theme\.setWallpaperMask\(\$0\) \}\),\s*\n\s*in: AppThemeStore\.maskRange/.test(screen),
     '② 主题页有遮罩滑块（绑定 store 的 maskRange）');
  ok(/Terminal\.pageBottom\.opacity\(theme\.wallpaperMask\)/.test(screen), '② 预览也叠遮罩（拖滑块立刻看得到）');
  // 变异
  const m3 = components.replace('Terminal.pageBottom.opacity(appTheme.mask(dark: scheme == .dark))', 'Terminal.pageBottom.opacity(0.28)');
  ok(!/Terminal\.pageBottom\.opacity\(appTheme\.mask\(dark: scheme == \.dark\)\)/.test(m3), '② 变异：PageBackdrop 退回写死 0.28 ⇒ 上面 ② 会红');
  const m4 = store.replace('static let maskRange: ClosedRange<Double> = 0...0.9', 'static let maskRange: ClosedRange<Double> = 0...0.28');
  ok(!/= 0\.\.\.0\.9/.test(m4), '② 变异：范围砍回 0.28 ⇒ 上面 ② 会红');
}

console.log('\n── ③ 内置壁纸 5 → 10 套 ──');
{
  const n = (store.match(/BuiltinWallpaper\(id: "/g) || []).length;
  ok(n === 10, '③ 恰好 10 套内置壁纸（实际 ' + n + '）');
  ok(['晴空', '樱粉', '琥珀', '墨夜', '石墨'].every((nm) => store.includes('name: "' + nm + '"')),
     '③ 新增 5 套（晴空 / 樱粉 / 琥珀 / 墨夜 / 石墨）都在');
  const m5 = store.replace('BuiltinWallpaper(id: "graphite", name: "石墨", top: 0x111827, bottom: 0x374151),\n', '');
  ok(((m5.match(/BuiltinWallpaper\(id: "/g) || []).length) === 9, '③ 变异：删掉一套 ⇒ 上面 ③ 会红');
  ok(/WhatsNewEntry\(build: 1092,/.test(whatsnew) && /全局主题/.test(whatsnew), '③ 更新日志有 1092（全局主题增强）这条');
  const reg = read('test/run-all-gates.sh');
  ok(/app-theme-plus:test\/app-theme-plus\.test\.js/.test(reg), '③ 全量门禁注册 app-theme-plus');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
