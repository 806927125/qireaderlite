#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：文字输入框所在的玻璃不许有 Material + 打字时别重排下面的列表**（2026-12-07）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/glass-text-input.test.js
 *
 * **用户报的**：「搜索框有bug，打字会自动断掉」（发现页那个「搜索站点或配置」）
 *   表现：字打一半被清掉（输入法的「组合中」被打断）
 *
 * **根因（两条都修）**：
 *   ① 玻璃里那层 Material：它会对**一直在动的背景**反复重采样 ⇒ 文字输入那层被反复重建 ⇒ 输入法组合被打断
 *   ② 搜索框就压在卡片列表**上面**：每敲一个字下面整列卡片就重新过滤 + 重新入场动画 ⇒ 同样打断输入法
 *      （对照：搜索 tab 那个框下面不会动 —— 要按「搜」才搜 ⇒ 它的输入法是好的）
 *
 * ⚠️ SwiftUI 层（沙盒编不了）⇒ 静态断言 + 变异对照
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

const glass = read('QiReaderLite/App/LiquidGlass.swift');
const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
// ⚠️ 数「搜索框渲染了几处」必须**剥掉注释**（我的注释里就写着 searchField）⇒ 否则数出来是 3
function codeOnly(src) {
  return src.split('\n').map(line => {
    const i = line.indexOf('//');
    return i < 0 ? line : line.slice(0, i);
  }).join('\n');
}
const discoverCode = codeOnly(discover);
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
const picker = read('QiReaderLite/Features/Explore/CategoryPickerView.swift');

console.log('\n── ① 玻璃：放文字输入的那层不许有 Material ──');
{
  ok(/var noMaterial: Bool = false/.test(glass),
     '① 玻璃有 noMaterial 开关');
  ok(/if noMaterial \{[\s\S]{0,240}?Rectangle\(\)\.fill\(Color\.black\.opacity\(0\.12\)\)[\s\S]{0,240}?\} else \{[\s\S]{0,240}?Rectangle\(\)\.fill\(\.ultraThinMaterial\)/.test(glass),
     '① ⭐⭐⭐ Material 只在「不要 noMaterial」时才有（Material 跟动画背景反复重采样 ⇒ 打断输入法）');
  ok(/GlassFill\(tint: tint, strength: s, veil: max\(glassTint, floor\), noMaterial: noMaterial\)/.test(glass),
     '① ⭐⭐ noMaterial 一路传到填充层');
  // ⚠️ 窗口要够大（踩过：本项目多个门禁因为窗口不够而假红）⇒ 600
  ok(/func glassCapsule\([\s\S]{0,600}?noMaterial: Bool = false/.test(glass)
     && /func liquidGlass\([\s\S]{0,600}?noMaterial: Bool = false/.test(glass),
     '① ⭐⭐ 两个公开入口都能要「无 Material 版」');
  const mDead = glass.replace('if noMaterial {', 'if false {');
  ok(!/if noMaterial \{/.test(mDead), '① 变异：让 noMaterial 失效 ⇒ 会被上面那条抓住');
  // ⚠️⚠️⚠️ **参数顺序**：LiquidGlass 的 memberwise init 按【声明顺序】⇒ 调用点顺序也必须一致
  //   （2026-12-08 CI 实锤：写反了报「argument 'noMaterial' must precede argument 'bleedBottom」）
  //   ⚠️ 沙盒的 swiftc -parse **查不出这种错**（它不是语法错）⇒ 只能靠门禁 + CI 抓 ⭐⭐⭐
  {
    // ⚠️ 窗口要够大（函数上面还有一长段注释 ⇒ 800 不够，本项目已栽过两次）⇒ 2400
    const liq = glass.slice(glass.indexOf('func liquidGlass('), glass.indexOf('func liquidGlass(') + 2400);
    const iNoMat = liq.indexOf('noMaterial: noMaterial');
    const iBleed = liq.indexOf('bleedBottom: bleedBottom');
    ok(iNoMat > -1 && iBleed > -1 && iNoMat < iBleed,
       '① ⭐⭐⭐ 调用参数顺序：noMaterial 必须排在 bleedBottom 前面（CI 实锤过这个错）');
    const mSwap = glass.replace('noMaterial: noMaterial,\n                             bleedBottom: bleedBottom',
                                 'bleedBottom: bleedBottom,\n                             noMaterial: noMaterial');
    ok(!/noMaterial: noMaterial,\n\s*bleedBottom: bleedBottom/.test(mSwap),
       '① 变异：把两个参数写反 ⇒ 会被上面那条抓住（真机上就是 CI 编译错）');
  }

  // ⚠️ 变异要打在【填充层那一句】上（上面那条断言认的就是它）
  const mDrop = glass.replace('veil: max(glassTint, floor), noMaterial: noMaterial)',
                             'veil: max(glassTint, floor))');
  ok(!/GlassFill\(tint: tint, strength: s, veil: max\(glassTint, floor\), noMaterial: noMaterial\)/.test(mDrop),
     '① 变异：不再往填充层传 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 三个搜索框都要用「无 Material 版」──');
{
  ok(/\.glassCapsule\(noMaterial: true\)/.test(discover), '② ⭐⭐⭐ 发现页搜索框（用户报的就是它）');
  ok(/\.glassCapsule\(noMaterial: true\)/.test(detail), '② ⭐⭐ 详情页章节搜索框');
  ok(/\.liquidGlass\(cornerRadius: 999, noMaterial: true\)/.test(picker), '② ⭐⭐ 分类页搜索框');
  const mBack = discover.replace('.glassCapsule(noMaterial: true)', '.glassCapsule()');
  ok(!/\.glassCapsule\(noMaterial: true\)/.test(mBack),
     '② 变异：退回带 Material 的玻璃 ⇒ 会被上面那条抓住');
  const mDetail = detail.replace('.glassCapsule(noMaterial: true)', '.glassCapsule()');
  ok(!/\.glassCapsule\(noMaterial: true\)/.test(mDetail), '② 变异：详情页退回带 Material ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 发现页：打字时别重排下面的卡片 ──');
{
  ok(/searchApplied/.test(discover),
     '③ ⭐⭐⭐ 过滤用「停手后才更新」的关键词（不是实时那个）');
  ok(/Task\.sleep\(for: \.milliseconds\(200\)\)/.test(discover),
     '③ ⭐⭐⭐ 停手 200ms 才过滤');
  ok(/task\?\.cancel\(\)/.test(discover),
     '③ ⭐⭐ 新的输入会取消上一次待应用的过滤（不会闪旧结果）');
  ok(/\.onChange\(of: search\)/.test(discover),
     '③ ⭐⭐ 挂在搜索词的 onChange 上');
  const mLive = discover.split('searchApplied').join('search');
  ok(!/searchApplied/.test(mLive),
     '③ 变异：改回实时过滤 ⇒ 会被上面那条抓住（真机上就是打字被打断）');
  const mNoCancel = discover.split('task?.cancel()').join('');
  ok(!/task\?\.cancel\(\)/.test(mNoCancel),
     '③ 变异：不取消旧的待应用过滤 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ 发现页：搜索框只渲染【一处】（分支切换会重建 TextField）──');
{
  // ⭐⭐⭐⭐⭐ 2026-12-08 用户真机录屏：「打字会自动断掉」⭐⭐⭐⭐⭐
  //   根因：「有结果」时搜索框在 ScrollView 里、「没结果」时又在一个 VStack 里 ⇒ **两个分支各有一份**
  //     ⇒ 过滤结果在「空/非空」之间切时 TextField 被**销毁重建** ⇒ 键盘被关、字被清空 ⭐⭐⭐
  // ⚠️ 「声明」本身也算一次 ⇒ 真正要看的是**被渲染了几处**（用了几次）
  const decls = (discoverCode.match(/var searchField: some View/g) || []).length;
  const uses = (discoverCode.match(/\bsearchField\b/g) || []).length - decls;
  ok(uses === 1,
     '④ ⭐⭐⭐ 搜索框只被渲染【一处】（两处 ⇒ 切分支时重建 ⇒ 键盘被关、字被清空）',
     '用了 ' + uses + ' 处（声明 ' + decls + ' 处）');
  ok(/ScrollView \{\s*\n\s*searchField\s*\n\s*content\s*\n\s*\}/.test(discover),
     '④ ⭐⭐⭐ 搜索框永远是同一个 ScrollView 的第一项（身份不变 ⇒ 永不重建）');
  ok(!/if usable\.isEmpty \{[\s\S]{0,200}?searchField/.test(discover),
     '④ ⭐⭐ 空态分支里不许再放一份搜索框');
  const mDup = discover.replace('if usable.isEmpty {\n            EmptyHint',
                                'if usable.isEmpty {\n            searchField\n            EmptyHint');
  const mDecls = (codeOnly(mDup).match(/var searchField: some View/g) || []).length;
  const mUses = (codeOnly(mDup).match(/\bsearchField\b/g) || []).length - mDecls;
  ok(mUses === 2,
     '④ 变异：空态分支再放一份搜索框 ⇒ 会被上面「只渲染一处」那条抓住', '变异后用了 ' + mUses + ' 处');
  const mBody = discover.replace('ScrollView {\n                searchField\n                content',
                                'ScrollView {\n                content');
  ok(!/ScrollView \{\s*\n\s*searchField\s*\n\s*content\s*\n\s*\}/.test(mBody),
     '④ 变异：把搜索框挪出 ScrollView ⇒ 会被上面那条抓住（它就得回到「分支里」的老坑）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
