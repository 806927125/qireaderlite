#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录界面必须是【柴阅形态】，且轻阅的能力一个都不许丢**（2026-12-01）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/reader-login-ui.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户原话（2026-12-01）**：
 *   「你把登录界面的 ui 搬搬完啊，怎么只有按钮搬了，还有登录界面那些以前的东西全删了」
 *
 * ────────────────────────────────────────────────────────────
 * **当时的真实状况**（查出来的事实）：
 *   · 柴阅的 `LoginForm`（上游 `App/Sources/Screens/Sources/SourceSheet.swift`）= **整页**：
 *     大标题（衬线 24）+ CardGroup 卡片 + 按钮网格 + **底部吸底主按钮条** + onGlass + 半屏/大卡 ⭐⭐⭐
 *   · 而轻阅只 vendor 了**表单那一块**（`ChaiyueLoginForm`）⇒ 外面还套着轻阅自己的壳：
 *     `NavigationStack` + 导航标题「登录」+ 右上角「好」+ **外层 `ScrollView`** ⭐⭐⭐
 *   ⇒ 结果：**两个标题**、**底部主按钮条不吸底**（被塞进滚动流里）、**嵌套滚动** ⭐⭐⭐
 *   ⇒ 而轻阅的能力（站方原文 / 书源变量 / 番茄兜底 / 登录状态检测 / 退出登录 / 引擎急救）**还在**，
 *     只是**风格不统一**（一堆旧玻璃卡片挂在柴阅表单下面）⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉的四件事**：
 *   ① **整页是柴阅的** ⇒ 宿主不许再有 `NavigationStack` / `navigationTitle("登录")` / 右上角「好」/ 外层 `ScrollView` ⭐⭐⭐
 *   ② **柴阅表单是唯一的滚动容器** ⇒ 宿主不许自己再套 `ScrollView` ⭐⭐⭐
 *   ③ **能力一个都不丢**（都走插槽进柴阅的布局）：
 *      按钮 → `extraActions`：退出登录 / 检测登录状态 / 重置引擎 ⭐⭐⭐
 *      卡片 → `extraCards`：站方原文 / 书源变量 / 番茄兜底 / 登录状态检测 / 检测结果 ⭐⭐⭐
 *      关闭 → `bottomLeading` ⭐⭐⭐
 *   ④ **三个插槽在包里是【默认空】** ⇒ 柴阅原版行为一字不变（扩展是轻阅自己的）⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const read = (rel) => {
  const p = path.join(root, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log(`  ✓ ${m}`); }
  else { fail++; console.log(`  ✗ ${m}${extra ? '  → ' + extra : ''}`); }
};

// 剥注释（项目纪律：注释里写的东西不算代码）
const stripComments = (src) => src
  .split('\n')
  .map((l) => {
    const t = l.trim();
    if (t.startsWith('//')) return '';
    const i = l.indexOf('//');
    return i >= 0 ? l.slice(0, i) : l;
  })
  .join('\n');

const HOST_REL = 'QiReaderLite/Features/Sources/SourceLoginSheet.swift';
const FORM_REL = 'LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift';
const BRIDGE_REL = 'LegadoEngine/Sources/LegadoEngine/ChaiyueLoginFormBridge.swift';

const host = stripComments(read(HOST_REL));
const form = stripComments(read(FORM_REL));
const bridge = stripComments(read(BRIDGE_REL));

console.log('=== ① 整页 = 柴阅的（轻阅那层旧壳不许再有）===');
ok(host.length > 0, `① ${HOST_REL} 在`);
ok(!/NavigationStack/.test(host),
   '⭐ 宿主登录界面没有 NavigationStack（⇒ 不会有第二个导航标题）');
ok(!/navigationTitle\(/.test(host),
   '⭐ 宿主没有 navigationTitle（⇒ 标题只有柴阅那个大标题）');
ok(!/placement:\s*\.confirmationAction/.test(host),
   '⭐ 宿主没有右上角「好」按钮（⇒ 关闭改到柴阅的底部条）');
ok(!/\bScrollView\b/.test(host),
   '⭐ 宿主没有自己套 ScrollView（⇒ 柴阅表单是唯一的滚动容器 ⇒ 没有嵌套滚动）');
ok(/ChaiyueLoginFormBridge\(/.test(host),
   '⭐ 宿主整页用的就是柴阅的登录表单');

console.log('\n=== ② 轻阅的能力一个都不丢（都走插槽）===');
ok(/extraActions:\s*loginActions/.test(host), '⭐ 宿主把自有按钮走 extraActions 插槽');
ok(/extraCards:\s*AnyView\(extraCards\)/.test(host), '⭐ 宿主把自有卡片走 extraCards 插槽');
ok(/bottomLeading:\s*AnyView\(closeButton\)/.test(host), '⭐ 宿主把「关闭」走 bottomLeading 插槽');
// ⭐⭐⭐ 层级归位（2026-12-01 用户截图实证）：「变量设置」在**书源详情面板**里，不在登录页
ok(!/entryRow\(icon: "slider\.horizontal\.3"/.test(host)
   && !/title: "变量设置"/.test(host),
   '⭐⭐⭐ 登录页没有「变量设置」入口行（⇒ 变量设置归【书源详情面板】，柴阅层级）');
ok(/Text\("当前状态"\)/.test(host) && /点击复制/.test(host),
   '⭐ 柴阅同款【「当前状态」卡】（标题 + 右侧「点击复制」）在');
ok(/report\.text/.test(host),
   '⭐ 「当前状态」显示的就是检测全文（【结论】+ 明细 + 站方原文，带分隔线排版）');
// 三个动作收在「当前状态」卡里（柴阅截图里没有它们 ⇒ 不占主界面）
for (const [name, needle] of [
  ['退出登录', 'title: "退出登录"'],
  ['检测登录状态', 'title: probing ? "检测中…" : "检测登录状态"'],
  ['重置引擎', 'title: "重置引擎"'],
]) {
  ok(host.includes(needle), `⭐ 能力动作「${name}」还在（收在「当前状态」卡里）`);
}
// 卡片区的老能力还在（变量编辑那块已搬到【书源详情面板 → 变量设置】⇒ 这里查那边）
for (const [name, needle] of [
  ['站方原文', 'stationMessages'],
  ['番茄 sessionid', 'fqTokenBox'],
  ['检测结果', 'report'],
]) {
  ok(host.includes(needle), `⭐ 能力「${name}」还在（进了卡片区）`);
}
const varsSheet = read('QiReaderLite/Features/Sources/SourceVariablesSheet.swift');
ok(varsSheet.length > 0 && varsSheet.includes('varsBox')
   && varsSheet.includes('proxyBinding') && varsSheet.includes('probeLines'),
   '⭐ 能力「书源变量 / 抓取方式 / 线路测速」搬到【书源详情面板 → 变量设置】了（一个都没丢）');
// ⭐ 主界面不该再挂柴阅没有的按钮（它们挪进「当前状态」卡了）
ok(/private var loginActions: \[ChaiyueLoginAction\] \{ \[\] \}/.test(host),
   '⭐ 主界面的自有按钮列表是空的（⇒ 只剩柴阅那套：大标题 + 表单 + 当前状态 + 底部按钮）');

console.log('\n=== ②B UI 配色：整页必须是【柴阅那套】（浅色玻璃 + 明黄），不许混进轻阅深色 ===');
ok(!/Theme\./.test(host),
   '⭐ 登录界面里不再出现轻阅的 Theme.*（⇒ 整页配色都是柴阅的，不是两套皮）');
ok(!/glassCard/.test(host),
   '⭐ 登录界面里不再用轻阅的 glassCard（⇒ 卡片也是柴阅观感：card 底 + separator 描边）');
ok(!/PageBackdrop/.test(host),
   '⭐ 登录界面不再用轻阅的 PageBackdrop（⇒ 底色换成柴阅的 Tok.bg）');
ok(/ChaiyueLoginPalette/.test(host) && /palette\.fill/.test(host)
   && /palette\.field/.test(host) && /palette\.accent/.test(host),
   '⭐ 用的是柴阅的 ChaiyueLoginPalette（fill / field / secondary / accent 全套）');
// ⭐⭐⭐⭐⭐ **必须是【玻璃】**（2026-12-01 用户：「柴阅的登录 ui 是一块大玻璃……你搬过来的不是玻璃」）⭐⭐⭐⭐⭐
ok(!/palette\.card/.test(host),
   '⭐⭐⭐⭐⭐ 登录界面没有不透明底 card（⇒ 玻璃透得出来；柴阅玻璃卡 = Tok.gFill 半透明底）');
ok(!/palette\.bg\.ignoresSafeArea/.test(host),
   '⭐⭐⭐⭐⭐ 登录界面没有铺不透明底（⇒ 柴阅 presentSheet 就是「直接呈现不加背景」⇒ 系统玻璃透出下面的书源列表页）');
ok(/palette\.fill/.test(host),
   '⭐⭐⭐⭐⭐ 卡片底用柴阅的玻璃色 fill（= Tok.gFill）+ separator（= Tok.gLine）描边');
// ⚠️⚠️⚠️ **2026-12-01 改判**：不再强制浅色 ⭐⭐⭐
//   ⇒ 柴阅/栖阅的玻璃是**动态色**（`Tok` 随系统深浅）⇒ 深色 App 下就是深色玻璃 ⭐⭐⭐
//   ⇒ 轻阅以前强制浅色 ⇒ **浅色玻璃压深色底** ⇒ 不通透 ⇒ 「不像一块大玻璃」⭐⭐⭐
//   ⇒ 现在**跟随 App 主题** ⇒ 玻璃与字色自洽（深色玻璃 + 浅色字）⭐⭐⭐
ok(!/preferredColorScheme\(\.light\)/.test(host),
   '⭐⭐⭐ 登录页**跟随 App 主题**（★ 强制浅色 ⇒ 浅色玻璃压深色底 ⇒ 不通透）');
ok(/public typealias ChaiyueLoginPalette = ChaiyueReader\.ChaiyueLoginPalette/.test(bridge),
   '⭐ 门面转出了 ChaiyueLoginPalette（宿主不能 import ChaiyueReader ⇒ 必须转出）');
ok(/public var bg: Color/.test(form) && /public var card: Color/.test(form),
   '⭐ 柴阅 palette 里有页面底色(bg)与卡片底色(card)');
// ⭐⭐⭐⭐⭐ **public API 的默认参数不许引用 internal 类型**（CI645 实锤过的错）⭐⭐⭐⭐⭐
const paletteInit = (form.match(/public init\(title:[\s\S]*?\n    \}/) || [''])[0];
ok(!/Tok\./.test(paletteInit),
   '⭐⭐⭐⭐⭐ ChaiyueLoginPalette 的 init 签名里不引用 Tok'
   + '（★ CI645 实锤：「public API 的默认参数属于 API 面 ⇒ 不许引用 internal 类型」）');
ok(/bg: Color, card: Color/.test(paletteInit),
   '⭐⭐⭐⭐⭐ bg / card 是【必填参数】⇒ 在同模块的 chaiyue 静态量里显式传 Tok.bg / Tok.card');
ok(/bg: Tok\.bg/.test(form) && /card: Tok\.card/.test(form),
   '⭐⭐⭐⭐⭐ chaiyue 静态量里显式传了 Tok.bg / Tok.card（⇒ 静态量的初始化表达式不是 API 面 ⇒ 合法）');

// ⚠️⚠️ **文件级 extension 拿不到实例成员**（CI646 实锤：「cannot find 'palette' in scope」）⭐⭐⭐⭐⭐
const extPart = host.slice(host.indexOf('\nextension View {'));
ok(!/\bpalette\b/.test(extPart),
   '⭐⭐⭐⭐⭐ 文件级 extension 里不出现实例成员 palette（⇒ 用静态的 ChaiyueLoginPalette.chaiyue）');

console.log('\n=== ③ 包内插槽：默认空 ⇒ 柴阅原版行为一字不变 ===');
ok(/public struct ChaiyueLoginAction/.test(form), '⭐ 包里有 ChaiyueLoginAction（轻阅扩展的动作类型）');
ok(/public var extraActions:\s*\[ChaiyueLoginAction\]\s*=\s*\[\]/.test(form),
   '⭐ extraActions 默认空（⇒ 柴阅原版不画任何额外按钮）');
ok(/public var extraCards:\s*AnyView\?\s*=\s*nil/.test(form),
   '⭐ extraCards 默认 nil（⇒ 柴阅原版没有额外卡片区）');
ok(/public var bottomLeading:\s*AnyView\?\s*=\s*nil/.test(form),
   '⭐ bottomLeading 默认 nil（⇒ 柴阅原版底部条只有主按钮）');
ok(/if !extraActions\.isEmpty/.test(form) && /if let extraCards/.test(form) && /if let bottomLeading/.test(form),
   '⭐ 三个插槽都被真正渲染了（不是摆设）');
// ⭐⭐⭐⭐⭐ **插槽必须写进 init**（这个类有自定义 init ⇒ Swift **不再生成成员wise init**）
//   ⇒ 忘了写 ⇒ 编译器报「extra arguments at positions #7,#8,#9」⇒ **CI640 实锤过** ⭐⭐⭐⭐⭐
const formInit = (form.match(/public init\(rows:[\s\S]*?\n    \}/) || [''])[0];
ok(/extraActions:\s*\[ChaiyueLoginAction\]\s*=\s*\[\]/.test(formInit),
   '⭐⭐⭐ init 里也有 extraActions（⇒ 有自定义 init 时不会生成成员wise init ⇒ 漏了就编译不过）');
ok(/extraCards:\s*AnyView\?\s*=\s*nil/.test(formInit),
   '⭐⭐⭐ init 里也有 extraCards');
ok(/bottomLeading:\s*AnyView\?\s*=\s*nil/.test(formInit),
   '⭐⭐⭐ init 里也有 bottomLeading');
ok(/self\.extraActions\s*=\s*extraActions/.test(formInit)
   && /self\.extraCards\s*=\s*extraCards/.test(formInit)
   && /self\.bottomLeading\s*=\s*bottomLeading/.test(formInit),
   '⭐⭐⭐ init 里把三个插槽都赋了值（⇒ 不会漏）');
ok(/public typealias ChaiyueLoginAction = ChaiyueReader\.ChaiyueLoginAction/.test(bridge),
   '⭐ 桥接模块转出了 ChaiyueLoginAction（宿主不能 import ChaiyueReader ⇒ 必须转出）');
ok(/extraActions:\s*extraActions/.test(bridge) && /extraCards:\s*extraCards/.test(bridge)
   && /bottomLeading:\s*bottomLeading/.test(bridge),
   '⭐ 桥接层把三个插槽都透传了（没丢）');

console.log('\n=== ②C ⭐⭐⭐⭐⭐ 柴阅的【一块大玻璃】：onGlass + 半屏/大卡（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐');
// ⚠️⚠️⚠️ **用户原话**：「你看柴阅的是一块大玻璃」⇒ 差的就是下面这几件 ⭐⭐⭐
//   ① 柴阅上游 `LoginForm` 结尾有 `.environment(\.onGlass, true)` ⇒ `CardGroup` 走
//      **玻璃上的玻璃**（`Tok.gFill` 半透明）⇒ 而**不是**不透明卡 ⭐⭐⭐
//   ② 柴阅上游有 `.qSheet([.medium, .large])` ⇒ **可拖成半屏** ⇒ 透出下面的书源列表页 ⭐⭐⭐
//   ⇒ 我们移植时把这两行剥掉了 ⇒ 轻阅的登录页 = 「满屏 + 不透明卡」⇒ **一眼就不是柴阅** ⭐⭐⭐
ok(/\.environment\(\\\.onGlass, true\)/.test(form),
   '⭐⭐⭐⭐⭐ 柴阅的登录表单开了 `onGlass`（★ 表单卡片才是玻璃上的玻璃）');
ok(/\.qSheet\(\[\.medium, \.large\]\)/.test(form),
   '⭐⭐⭐⭐⭐ 柴阅的登录表单是【半屏 / 大卡】（★ 能拖成半屏、透出下面的页面）');
// ⚠️ 宿主侧也要有（双保险：柴阅那份被谁删了，宿主侧还在）
ok(/\.presentationDetents\(\[\.medium, \.large\]\)/.test(host),
   '⭐⭐⭐ 宿主登录页也声明了半屏 / 大卡（★ 柴阅那份是内部修饰符 ⇒ 宿主侧兜底）');
ok(/\.presentationDragIndicator\(\.visible\)/.test(host),
   '⭐⭐⭐ 宿主登录页有顶部拖拽条（★ 与柴阅同款）');
const detailView = stripComments(read('QiReaderLite/Features/Sources/SourceDetailView.swift'));
ok(/\.presentationDetents\(\[\.medium, \.large\]\)/.test(detailView),
   '⭐⭐⭐ 书源详情面板也是半屏 / 大卡（★ 柴阅那块大玻璃）');
// ⭐⭐⭐ 柴阅的详情面板本来就自带这两行（照搬上游 ⇒ 别被删掉）
const panel = stripComments(read('LegadoEngine/Sources/ChaiyueReader/ChaiyueSourceDetailPanel.swift'));
ok(/\.environment\(\\\.onGlass, true\)/.test(panel),
   '⭐⭐⭐ 柴阅的书源详情面板开了 `onGlass`');
ok(/\.qSheet\(\[\.medium, \.large\]\)/.test(panel),
   '⭐⭐⭐ 柴阅的书源详情面板是半屏 / 大卡');

// ── ②D ⭐⭐⭐⭐⭐ **诊断行**：build 号 + 玻璃状态（2026-12-01 用户连着说「还是一样」）⭐⭐⭐⭐⭐
//   ⇒ 教训：连续几轮都在**猜**「玻璃开没开 / 装的是哪一版」⇒ ⇒ 猜错就白改一轮 ⭐⭐⭐
//   ⇒ 正解：**让 App 自己说** —— build 号（装的是哪一版）+ 「玻璃：开/关」（柴阅的 onGlass 真值）⭐⭐⭐
console.log('\n=== ②D 诊断行（★ 别再猜：App 自己报版本 + 玻璃状态）===');
ok(/AppPaths\.appVersionLine/.test(host),
   '⭐⭐⭐⭐⭐ 登录页底部显示 App 版本行（★ 一眼确认装的是哪一版）');
ok(/ChaiyueGlassBadge\(\)/.test(host),
   '⭐⭐⭐⭐⭐ 登录页底部显示「玻璃：开/关」（★ 读的是柴阅的 `onGlass` 真值）');
// ⭐⭐⭐⭐⭐ **槽位诊断**（2026-12-01 用户报「UAA 口令一重启就没了」）⭐⭐⭐⭐⭐
//   ⇒ 口令/令牌可能落在**四个槽**里 ⇒ 哪个被清了一眼就能看出来 ⭐⭐⭐
ok(/槽位：登录信息/.test(host) && /表单值/.test(host)
   && /书源变量/.test(host) && /站方变量/.test(host),
   '⭐⭐⭐⭐⭐ 登录页底部显示四个槽的条目数（★ 一眼看出哪个槽被清了）');
// ⚠️⚠️⚠️ **徽章必须定义在【柴阅模块】里**（2026-12-01 CI 实锤过的错）⭐⭐⭐
//   ⇒ `onGlass` 是柴阅的 **internal EnvironmentKey** ⇒ 跨模块读不到 ⭐⭐⭐
//   ⇒ 曾经把它放在宿主门面模块里 ⇒ CI 报「'onGlass' is inaccessible due to
//     'internal' protection level」⇒ ⇒ 白跑一轮 CI ⇒ ⇒ 这里钉住**文件位置** ⭐⭐⭐
const badgeFile = 'LegadoEngine/Sources/ChaiyueReader/ChaiyueGlassBadge.swift';
const badgeSrc = stripComments(read(badgeFile));
ok(badgeSrc.length > 0, `⭐⭐⭐ 玻璃徽章在柴阅模块里（${badgeFile}）`);
ok(/@Environment\(\\\.onGlass\)/.test(badgeSrc),
   '⭐⭐⭐⭐⭐ 徽章读的就是柴阅的 `onGlass`（★ 不是自己编的状态）');
const badgeFacade = stripComments(read('LegadoEngine/Sources/LegadoEngine/ChaiyueLoginFormBridge.swift'));
ok(/public typealias ChaiyueGlassBadge = ChaiyueReader\.ChaiyueGlassBadge/.test(badgeFacade),
   '⭐⭐⭐ 门面只做 typealias 转发（★ 定义不能放门面 ⇒ internal key 跨模块不可见）');
ok(!/@Environment\(\\\.onGlass\)/.test(badgeFacade),
   '⭐⭐⭐⭐⭐ 门面里**不**直接读 `onGlass`（★ CI 实锤：跨模块 internal 不可见）');

// ── ②E ⭐⭐⭐⭐⭐ **外面那一层也要是玻璃**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
//   ⇒ 用户原话：「现在是玻璃了，但是**外面这一层没有**」⭐⭐⭐
//   ⇒ 里面的卡片玻璃生效了（`onGlass` ⇒ `Tok.gFill`）⇒ 但**面板整体**还是
//     SwiftUI sheet 的浅色不透明底 ⇒ 不通透 ⇒ 不像柴阅那块「一整块大玻璃」⭐⭐⭐
//   ⇒ 柴阅那块 = **整个 sheet 一块系统玻璃**（它是 UIKit `present`）⭐⭐⭐
console.log('\n=== ②E 外面那一层也要是玻璃（★ 一整块大玻璃）===');
ok(/\.presentationBackground\(\.clear\)/.test(host),
   '⭐⭐⭐⭐⭐ 登录页 sheet 背景透明（★ 玻璃才采得到下面的书源列表页）');
ok(/\.liquidGlass\(cornerRadius: 38, variant: \.clear/.test(host),
   '⭐⭐⭐⭐⭐ 登录页整体套【系统玻璃】（★ iOS 26 的 `.glassEffect` ⇒ 柴阅那套）');
// ⚠️⭐⭐⭐ **2026-12-01 改判：玻璃要【贴合内容高度】，不铺满** ⭐⭐⭐
//   ⇒ 铺满 ⇒ 内容少的源（没有「发现」「登录」行）⇒ **面板下半截是一块空玻璃**
//     ⇒ 用户：「下面显示的有 bug」⭐⭐⭐ ⇒ 柴阅那边玻璃是贴内容的 ⇒ 两边要一致 ⭐⭐⭐
ok(/\.frame\(maxWidth: \.infinity\)/.test(host),
   '⭐⭐⭐ 玻璃宽度铺满（★ 横条排版需要）');
ok(!/maxHeight: \.infinity/.test(host),
   '⭐⭐⭐⭐⭐ 登录页玻璃**不铺满高度**（★ 铺满 ⇒ 内容少时底部一截空玻璃）');
// ⚠️ **详情面板也要单独查**（★ 变异 Q 实锤：只查登录页 ⇒ 门禁有洞 ⇒ 变异抓不住）⭐⭐⭐
const detailTxt0 = stripComments(read('QiReaderLite/Features/Sources/SourceDetailView.swift'));
ok(!/maxHeight: \.infinity/.test(detailTxt0),
   '⭐⭐⭐⭐⭐ 书源详情面板玻璃**不铺满高度**（★ 用户截图实证过的 bug）');
ok(/preferredColorScheme\(\.light\)/.test(host) === false,
   '⭐⭐⭐⭐⭐ 登录页**不强制浅色**（★ 柴阅的玻璃是动态色 ⇒ 浅色玻璃压深色底就不通透）');
const detailTxt = stripComments(read('QiReaderLite/Features/Sources/SourceDetailView.swift'));
ok(/\.presentationBackground\(\.clear\)/.test(detailTxt)
   && /\.liquidGlass\(cornerRadius: 38, variant: \.clear/.test(detailTxt),
   '⭐⭐⭐⭐⭐ 书源详情面板同样是「一整块大玻璃」');

// ── ②F ⭐⭐⭐⭐⭐ **玻璃底边要跟面板底对齐**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐
//   ⇒ 用户原话：「你只要把玻璃往下挪挪，跟下面对齐不就行了。。。」⭐⭐⭐
//   ⇒ 症状（截图实测）：玻璃底边那条高光**横切在「分享」行中间**，下面还漏出
//     【底部安全区】一条 124px 深色带 ⇒ 玻璃底边停在屏幕 **95.68%**（安全区上沿）
//   ⇒ 对照组（柴阅 App 同款面板）：玻璃**一路铺到屏幕底** ⇒ 实测无此横线
//   ⇒ 差的就是这 34pt ⇒ 修法：**玻璃忽略底部安全区**（`.ignoresSafeArea`）⭐⭐⭐⭐⭐
//   ⇒ ⚠️ **不许钉死 `.large` 档位**（用户原话：「不要默认大卡啊」）⭐⭐⭐⭐⭐
//     ⇒ 柴阅上游是 `qSheet([.medium, .large])`（**没有 selection**）⇒ 照搬上游
console.log('\n=== ②F 玻璃底边跟面板底对齐（★ 不钉死大卡）===');
// ⚠️⭐⭐⭐⭐⭐ **2026-12-02 修正断言**（build351 的 `.ignoresSafeArea` 写法**实测无效**：亮线位置一模一样）⭐⭐⭐⭐⭐
//   ⇒ 原因：`.ignoresSafeArea` 只改【布局】，玻璃形状仍按**被修饰视图的 frame** 画 ⇒ 底边原地不动 ⭐⭐⭐⭐⭐
//   ⇒ 正解：**玻璃形状自己**改成「底角 0 + 往下延伸到屏底」⇒ `bleedBottom: true` ⭐⭐⭐⭐⭐
const glassBottomAligned = (src) =>
   /\.liquidGlass\(cornerRadius: 38, variant: \.clear, minVeil: 0, bleedBottom: true\)/.test(src);
ok(glassBottomAligned(host),
   '⭐⭐⭐⭐⭐ 登录页玻璃**底边延伸到屏底**（★ `bleedBottom` ⇒ 没有底边高光线横切内容）');
ok(glassBottomAligned(detailTxt),
   '⭐⭐⭐⭐⭐ 书源详情面板玻璃**底边延伸到屏底**（★ `bleedBottom` ⇒ 没有底边高光线横切内容）');
// ⚠️⭐⭐⭐ **不许退回上一版的无效写法**（它看着对、其实不改玻璃形状）⭐⭐⭐
ok(!/\.ignoresSafeArea\(\.container, edges: \.bottom\)\s*\n\s*\.liquidGlass/.test(host)
   && !/\.ignoresSafeArea\(\.container, edges: \.bottom\)\s*\n\s*\.liquidGlass/.test(detailTxt),
   '⭐⭐⭐⭐⭐ 两个面板都**不用**「内容加 ignoresSafeArea」的写法（★ 实测无效 ⇒ 底边不动）');
ok(!/PresentationDetent = \.large/.test(host)
   && !/PresentationDetent = \.large/.test(detailTxt)
   && !/presentationDetents\(\[\.medium, \.large\], selection:/.test(host)
   && !/presentationDetents\(\[\.medium, \.large\], selection:/.test(detailTxt),
   '⭐⭐⭐⭐⭐ 两个面板都**不钉死大卡**（★ 用户原话「不要默认大卡啊」⇒ 照搬柴阅上游）');

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
