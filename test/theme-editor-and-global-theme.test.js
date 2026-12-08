#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：柴阅主题功能（编辑器+管理）+ 发现页改版 + 全局主题**（2026-12-05）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/theme-editor-and-global-theme.test.js
 *
 * **用户要的三件**：
 *   ① 把柴阅的主题功能挪过来 —— **编辑器 + 管理都要**
 *   ② 发现页界面改成截图那样，**上排按钮也要有**
 *   ③ app 的全局主题 —— **自定义：自己选壁纸 + 调强调色**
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

const api = read('LegadoEngine/Sources/ChaiyueReader/PublicThemeEditor.swift');
const editor = read('QiReaderLite/Features/Settings/ReaderThemeEditorView.swift');
const screens = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
const store = read('QiReaderLite/App/AppThemeStore.swift');
const appTheme = read('QiReaderLite/Features/Settings/AppThemeScreen.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const components = read('QiReaderLite/App/Components.swift');
const root = read('QiReaderLite/App/RootView.swift');
const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');

console.log('\n── ① 引擎包的 public 出口（宿主才调得到柴阅的内部主题仓）──');
{
  ok(/public enum ChaiyueThemeEditor/.test(api), '① 有 ChaiyueThemeEditor 出口');
  ok(/public struct Snapshot/.test(api) && /public var css: String/.test(api),
     '① ⭐ 快照带 css / js / html（柴阅的 CustomReaderTheme 这三个字段是 internal）');
  for (const [name, re] of [['创建', /public static func create\(/], ['保存', /public static func save\(/],
                            ['复制', /public static func duplicate\(/], ['删除', /public static func remove\(/],
                            ['导出', /public static func exportData\(/], ['导入', /public static func importData\(/],
                            ['素材', /public static func addAsset\(/], ['校验', /public static func issues\(/],
                            ['预览', /public static func renderPreview\(/]]) {
    ok(re.test(api), `① ⭐⭐ 有 ${name}`);
  }
  ok(/store\.importFile\(url\)/.test(api) && /store\.exportData\(t\)/.test(api),
     '① 真接柴阅的 importFile / exportData（不是自己另写一套）');
  const m1 = api.replace('public static func save(_ s: Snapshot) -> Snapshot? {', 'func save_disabled(_ s: Snapshot) {');
  ok(!/public static func save\(_ s: Snapshot\)/.test(m1), '① 变异：摘掉保存 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 主题编辑器 UI ──');
{
  ok(/struct ReaderThemeEditorView: View/.test(editor), '② 有编辑器');
  ok(/ChaiyueThemeEditor\.renderPreview\(/.test(editor), '② ⭐ 实时预览（原生模式渲染一页）');
  ok(/ChaiyueThemeEditor\.issues\(/.test(editor) || /result\.issues/.test(editor), '② ⭐ 校验问题会显示');
  ok(/case assets = "素材"/.test(editor) && /ChaiyueThemeEditor\.addAsset\(/.test(editor), '② ⭐ 素材管理');
  ok(/private func save\(apply: Bool\)/.test(editor) && /reader\.customTheme/.test(editor),
     '② ⭐ 保存 / 保存并使用（写柴阅同一套键）');
  ok(/\.task\(id: renderKey\)/.test(editor) && /Task\.sleep/.test(editor), '② 预览防抖（打字不卡）');
}

console.log('\n── ③ 主题管理（新建 / 导入 / 编辑 / 复制 / 导出 / 删除）──');
{
  ok(/ChaiyueThemeEditor\.create\(\)\.id/.test(screens), '③ ⭐ 新建主题');
  // ⭐⭐⭐ 2026-12-06：SwiftUI 的 .fileImporter 在真机 iPhone 上「点文件没反应」⇒ 改走 UIKit 选择器
  // ⭐⭐⭐ 2026-12-06 用户：「深浅色两套独立主题」⇒ 柴阅本来就有 lightTheme / darkTheme 两个槽，
  //   原来 UI 只有一个「选用」动作、还把两个槽写成同一个 ⇒ 深浅永远同一个主题
  ok(/@AppStorage\("appearance"\) private var appearance: String = "system"/.test(screens)
     && /@State private var slot: String = "dark"/.test(screens)
     && /private var slotIsLight: Bool \{ slot == "light" \}/.test(screens),
     '③ ⭐⭐⭐ 主题页有「浅色档 / 深色档」两档状态');
  ok(/Text\("浅色档"\)\.tag\("light"\)/.test(screens) && /Text\("深色档"\)\.tag\("dark"\)/.test(screens),
     '③ ⭐⭐⭐ 分段选择器有浅色档 / 深色档');
  ok(/return slotIsLight \? lightTheme : darkTheme/.test(screens),
     '③ ⭐⭐⭐ currentId 按当前档取对应槽（原来恒取 darkTheme）');
  ok(/if slotIsLight \{ lightTheme = t\.id \} else \{ darkTheme = t\.id \}/.test(screens),
     '③ ⭐⭐⭐ select 只写**当前档**的槽（原来两个槽都写 ⇒ 深浅永远同一个）');
  ok(!/onTapGesture \{\s*\n\s*customTheme = t\.id\s*\n\s*darkTheme = t\.id/.test(screens),
     '③ ⭐⭐⭐ 自定义主题行不再顺手写 darkTheme（它盖过两个内置槽，spec 按深浅各出一套）');
  const m7 = screens.split('if slotIsLight { lightTheme = t.id } else { darkTheme = t.id }')
                    .join('darkTheme = t.id; lightTheme = t.id');
  ok(!/if slotIsLight \{ lightTheme = t\.id \} else \{ darkTheme = t\.id \}/.test(m7),
     '③ 变异：退回「两个槽都写」⇒ 会被上面那条抓住');
  ok(/private func pickThemePackage/.test(screens) && /private func importTheme/.test(screens)
     && /FilePicker\.present\(types: Self\.themeTypes/.test(screens),
     '③ ⭐ 导入主题包（走 UIKit 的 FilePicker，不是 .fileImporter）');
  const m3 = screens.split('FilePicker.present(types: Self.themeTypes').join('FilePicker.present(types: []');
  ok(!/FilePicker\.present\(types: Self\.themeTypes/.test(m3), '③ 变异：换掉类型表 ⇒ 会被上面那条抓住');
  ok(/private func exportTheme/.test(screens) && /ShareSheet\(items: \[u\]\)/.test(screens), '③ ⭐ 导出主题包');
  ok(/ChaiyueThemeEditor\.duplicate\(t\.id\)/.test(screens), '③ ⭐ 复制');
  ok(/ChaiyueThemeEditor\.remove\(t\.id\)/.test(screens), '③ ⭐ 删除');
  ok(/editingID = t\.id/.test(screens) && /ReaderThemeEditorView\(id: id\)/.test(screens), '③ ⭐ 行上有编辑入口');
  ok(/UTType\(filenameExtension: \$0\)/.test(screens) || /"chaiyuetheme"/.test(screens),
     '③ ⭐ 认 .chaiyuetheme 这个自定义扩展名');
}

console.log('\n── ④ 全局主题（自定义壁纸 + 强调色）──');
{
  ok(/final class AppThemeStore: ObservableObject/.test(store), '④ 有 AppThemeStore');
  ok(/func setWallpaper\(_ image: UIImage\?\)/.test(store) && /app-wallpaper\.jpg/.test(store), '④ ⭐ 壁纸落盘');
  ok(/func setAccent\(_ color: Color\)/.test(store) && /AppThemeKeys\.accent/.test(store), '④ ⭐ 强调色落 UserDefaults');
  ok(/static var accent: Color/.test(app) && /UserDefaults\.standard\.integer\(forKey: AppThemeKeys\.accent\)/.test(app),
     '④ ⭐⭐ Theme.accent 改成读用户设置（默认还是青）');
  ok(/appTheme\.wallpaper/.test(components), '④ ⭐⭐ PageBackdrop 用自定义壁纸');
  ok(/\.id\(appTheme\.revision\)/.test(root) && /@ObservedObject private var appTheme/.test(root),
     '④ ⭐⭐ 改动后整棵重画（静态色不会自己刷新）');
  ok(/struct AppThemeScreen: View/.test(appTheme) && /PhotosPicker/.test(appTheme) && /ColorPicker/.test(appTheme),
     '④ ⭐ 设置页：相册选壁纸 + 色盘调强调色');
  ok(/theme\.bump\(\)/.test(appTheme) && /onDisappear/.test(appTheme),
     '④ ⭐⭐ 离开页面才 bump（拖色盘时不会把设置页自己重建掉）');
  // ⭐⭐⭐ 2026-12-06：用户「全局主题我要的是可以更换壁纸」⇒ 内置壁纸 + 壁纸立即生效
  ok(/static let builtins: \[BuiltinWallpaper\]/.test(store) && /func setBuiltin/.test(store),
     '④ ⭐⭐⭐ 有内置壁纸（不用进相册也能换）');
  ok(/ForEach\(AppThemeStore\.builtins\)/.test(appTheme) && /theme\.setBuiltin\(w\)/.test(appTheme),
     '④ ⭐⭐⭐ 设置页有内置壁纸一栏（一点就换）');
  ok(/@ObservedObject private var appTheme = AppThemeStore\.shared/.test(components)
     && /if let wp = appTheme\.wallpaper/.test(components),
     '④ ⭐⭐⭐ PageBackdrop 盯住主题 ⇒ 换壁纸**立刻**生效（不用等离开设置页）');
  // ⭐⭐⭐ 2026-12-06 真机实证：壁纸把整页安全区吃掉 ⇒ 所有页面顶栏被状态栏盖住
  ok(/GeometryReader \{ geo in[\s\S]{0,300}?Image\(uiImage: wp\)[\s\S]{0,300}?\.frame\(width: geo\.size\.width, height: geo\.size\.height\)[\s\S]{0,80}?\.clipped\(\)/.test(components),
     '④ ⭐⭐⭐ 壁纸必须 GeometryReader 定尺寸 + clipped（scaledToFill 会溢出 ⇒ 吃掉整页安全区）');
  ok(!/Image\(uiImage: wp\)[\s\S]{0,200}?\.scaledToFill\(\)\s*\n\s*\.ignoresSafeArea\(\)/.test(components),
     '④ ⭐⭐⭐ 不许「scaledToFill 之后直接 ignoresSafeArea」（图片 frame 会被当布局尺寸）');
  // ⭐⭐⭐ 2026-12-06 真机实证：SettingsRow 自己是 Button ⇒ 塞进 Picker/Button 的 label 会把点按吃掉
  ok(/struct SettingsRowLabel: View/.test(screens),
     '④ ⭐⭐⭐ 有【不可点】的 SettingsRowLabel（SettingsRow 自己是 Button）');
  const pickerLabels = (appTheme.match(/PhotosPicker[\s\S]{0,220}?SettingsRowLabel/g) || []).length
     + (appTheme.match(/ColorPicker[\s\S]{0,220}?SettingsRowLabel/g) || []).length;
  ok(pickerLabels >= 2, '④ ⭐⭐⭐ 相册 / 色盘的 label 用的是不可点那版（否则点了没反应）', `只找到 ${pickerLabels} 处`);
  ok(!/PhotosPicker[\s\S]{0,220}?SettingsRow\(/.test(appTheme) && !/ColorPicker[\s\S]{0,220}?SettingsRow\(/.test(appTheme),
     '④ ⭐⭐⭐ 不许把 SettingsRow（Button）塞进 Picker 的 label');
  ok(/从相册选图片/.test(appTheme) && /从文件选图片/.test(appTheme)
     && /private func pickWallpaperFile/.test(appTheme)
     && /FilePicker\.present\(types: \[\.image\]/.test(appTheme),
     '④ ⭐⭐⭐ 自己的图片：相册 + 文件两条路都能选（文件那条走 UIKit 选择器）');
  const m4 = app.replace('static var accent: Color {', 'static let accent_disabled = Terminal.cyan');
  ok(!/static var accent: Color/.test(m4), '④ 变异：退回写死 ⇒ 会被上面那条抓住');
}

console.log('\n── ⑤ 发现页改版（上排按钮 + 搜索框 + 卡片）──');
{
  // ⭐⭐⭐ 2026-12-06 用户：「发现上面按钮显示 bug」⇒ 自绘顶栏被状态栏/灵动岛盖住
  //   ⇒ 改用【系统导航栏 toolbar】⇒ 安全区由系统管
  ok(/ToolbarItem\(placement: \.topBarLeading\)/.test(discover)
     && /ToolbarItem\(placement: \.topBarTrailing\)/.test(discover),
     '⑤ ⭐⭐⭐ 上排按钮放进系统导航栏（安全区由系统管 ⇒ 不会被状态栏盖住）');
  ok(/\.navigationTitle\("发现"\)/.test(discover) && /navigationBarTitleDisplayMode\(\.inline\)/.test(discover),
     '⑤ ⭐ 标题也在导航栏里');
  ok(!/private var topBar: some View/.test(discover),
     '⑤ ⭐⭐⭐ 不许退回自绘顶栏（那会被状态栏盖住）');
  for (const [name, re] of [['齿轮', /"gearshape"/], ['分组筛选「全部▾」', /chevron\.down/],
                            ['列表/网格切换', /square\.grid\.2x2/], ['加号', /"plus"/]]) {
    ok(re.test(discover), `⑤ ⭐ 上排按钮：${name}`);
  }
  ok(/搜索站点或配置/.test(discover), '⑤ ⭐ 搜索框（截图那句提示）');
  ok(/pin\.fill/.test(discover) && /togglePin/.test(discover), '⑤ ⭐ 名字后面的 📌（长按置顶）');
  ok(/Image\(systemName: "folder"\)/.test(discover) && /private func hostOf/.test(discover),
     '⑤ ⭐ 第二行：文件夹 + 分组 + 站点');
  ok(!/\.toolbar\(\.hidden, for: \.navigationBar\)/.test(discover), '⑤ ⭐⭐⭐ 不许隐藏导航栏');
  // ⭐⭐⭐ 2026-12-06：卡片 → 榜单页现在包了一层**放大转场**（zoomDestination），两级结构本身没变
  ok(/NavigationLink \{ zoomDestination\(s\) \}/.test(discover) && /ExploreView\(source: s\)/.test(discover),
     '⑤ 点卡片进那个书源的榜单（两级结构没变；现在多了一层 zoom 转场）');
  const m5 = discover.split('ExploreView(source: s)').join('Text("榜单")');
  ok(!/ExploreView\(source: s\)/.test(m5), '⑤ 变异：把榜单页换掉 ⇒ 会被上面那条抓住');
  // ⭐⭐⭐ 2026-12-06：用户「圆角弧度跟截图不一致」「下拉的右边方块条不在边缘上」
  ok(/\.glassCard\(cornerRadius: 24\)/.test(discover),
     '⑤ ⭐⭐⭐ 卡片圆角 24（照截图；原来 18）');
  // ⚠️ 窗口要够大：2026-12-06 加了 cardAppear / matchedTransitionSource 之后这个块变长了
  // ⚠️⚠️ 2026-12-08：列表块改名成 content（搜索框被提到 body 的那个 ScrollView 里，
  //   ⇒ 避免「空/非空」分支切换时 TextField 被销毁重建 ⇒ 真机录屏实证：打字会被打断）⭐⭐⭐
  const listBlock = (discover.match(/private var content: some View \{[\s\S]{0,3600}?\n    \}/) || [''])[0];
  ok(listBlock.length > 0, '⑤ 能定位到列表块');
  // ⭐⭐⭐ 2026-12-06 用户：「发现页的搜索栏不要固定住」
  //   ⇒ 原来搜索栏在 ScrollView **外面**（VStack 第一项）⇒ 列表滚动时它钉在顶上不动
  //   ⇒ 必须挪进 ScrollView 的第一项 ⭐⭐⭐
  // ⭐⭐⭐ 2026-12-08：而且**只能有一处**（两处 ⇒ 切分支时重建 ⇒ 键盘被关、字被清空）⭐⭐⭐
  ok(/ScrollView \{\s*\n\s*searchField\s*\n\s*content\s*\n\s*\}/.test(discover),
     '⑤ ⭐⭐⭐ 搜索栏必须在 ScrollView 里面（跟着卡片一起滚走，不钉在顶上）');
  const m6 = discover.split('searchField\n                content').join('placeholderOnly');
  ok(!/ScrollView \{\s*\n\s*searchField\s*\n\s*content\s*\n\s*\}/.test(m6),
     '⑤ 变异：把搜索栏从 ScrollView 里拿掉 ⇒ 会被上面那条抓住');
  // ⚠️ ScrollView 自己的修饰器是 12 空格缩进（body 里那个）；内容上的是 16 空格
  //   ⇒ 按缩进区分（⚠️ 别扫整个文件：搜索框自己也有 .padding(.horizontal, 14)，那是它自己的内边距）⭐⭐⭐
  const bodyBlock = (discover.match(/var body: some View \{[\s\S]{0,3000}?\n    \}/) || [''])[0];
  ok(!/\n            \.padding\(\.horizontal/.test(bodyBlock),
     '⑤ ⭐⭐⭐ ScrollView 上不许加左右留白（滚动条要贴屏幕边缘）');
  // ⚠️ 变异要打在【ScrollView 的那个右花括号】上（body 里前面还有别的同缩进花括号）
  const m7 = bodyBlock.replace('                content\n            }',
                              '                content\n            }\n            .padding(.horizontal, 14)');
  // ⚠️ 这是**负向规则**（不许有留白）⇒ 变异检查要断言「变异后【违反了】规则」
  ok(/\n            \.padding\(\.horizontal/.test(m7),
     '⑤ 变异：给 ScrollView 加左右留白 ⇒ 会被上面那条抓住');
  ok(/LazyVStack\(spacing: 12\)/.test(discover) && /\.padding\(\.horizontal, 14\)\s*\n\s*\.padding\(\.bottom, 24\)/.test(discover),
     '⑤ ⭐⭐ 留白放在内容上（卡片间距 12）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
