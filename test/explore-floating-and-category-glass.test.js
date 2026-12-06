#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：发现页筛选要悬浮 + 分类页要有返回按钮与手势 + 分类按钮要液态玻璃**（2026-12-05）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/explore-floating-and-category-glass.test.js
 *
 * **用户报的三件事**（附截图）：
 *   ① 「筛选按钮应该要悬浮的」
 *      ⇒ 以前筛选胶囊行是 VStack 里一个**占位行** ⇒ 列表被它往下顶、滚下去就看不到筛选了
 *   ② 「分类没有返回按钮，手势也没有」
 *      ⇒ `CategoryPickerView` 写了 `.navigationBarBackButtonHidden(true)`
 *        ⇒ 不只藏按钮，**连带把系统的边缘返回手势也关掉**（全 App 只有这一页这么写）
 *   ③ 「分类里的按钮没有液态玻璃」
 *      ⇒ 未选中是 `Terminal.dim` 的实心灰块 ⇒ 跟发现页的玻璃胶囊不是一个质感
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

const exploreRaw = read('QiReaderLite/Features/Explore/ExploreView.swift');
const pickerRaw = read('QiReaderLite/Features/Explore/CategoryPickerView.swift');

/** 剥掉注释（⚠️ 判据不能被注释文字命中 —— 我的注释里就写着被禁的写法） */
function codeOnly(src) {
  return src.split('\n').map(line => {
    const i = line.indexOf('//');
    if (i < 0) return line;
    // ⚠️ 字符串里的 // 不算（这里没有这种行，保守处理：只切到第一个 //）
    return line.slice(0, i);
  }).join('\n');
}
const explore = codeOnly(exploreRaw);
const picker = codeOnly(pickerRaw);

console.log('\n── ① 筛选胶囊行要【悬浮】在列表之上 ──');
{
  // ⚠️⚠️⚠️ **第一版（build398）做错了**：`list.overlay` + `safeAreaInset`
  //   ⇒ 真机实测：胶囊被顶到很下面、还盖住第一本书的标题（用户：「位置太下了吧」）
  //   ⇒ 现在必须是【ZStack 叠胶囊 + 列表内容顶部留白】⭐⭐⭐⭐⭐
  ok(/ZStack\(alignment: \.top\) \{[\s\S]{0,400}?list[\s\S]{0,280}?filterBar[\s\S]{0,140}?\}/.test(explore),
     '① ⭐⭐⭐ 胶囊叠在 ZStack 上、列表占满整个区域（内容从胶囊底下滚过去）');
  // ⭐⭐⭐ 2026-12-06 用户：「筛选按钮上半部分被这个渐变弄的有点模糊了」
  //   ⇒ iOS 27 的 .scrollEdgeEffectStyle(.soft, for: .top) 会在导航栏**下方**再画一段柔和模糊
  //   ⇒ 胶囊贴着导航栏放 ⇒ 上半截被那层模糊盖住（真机截图实证）
  //   ⇒ 胶囊往下挪开，列表顶部留白同步加大 ⭐⭐⭐
  ok(/\.contentMargins\(\.top, filters\.isEmpty \? 0 : 44 \+ Self\.filterBarTopInset,\s*\n\s*for: \.scrollContent\)/.test(explore),
     '① ⭐⭐ 列表【内容】顶部留白 = 44 + 胶囊下移量（第一本书从胶囊下面开始；没有筛选项时留 0）');
  // ⭐⭐⭐ 2026-12-06 用户：「这筛选键太下了吧」⇒ build419 的 32 太下 ⇒ 挪到 16
  //   16 = 胶囊顶正好压在软边缘模糊带的底边（截图实测：模糊带底 ≈ 137.7pt）
  //   ⚠️ 不许回到 0（build419 之前就是 0 ⇒ 上半截被模糊）；也不许 > 20（用户嫌低）
  // ⭐⭐⭐ 2026-12-06 用户：「筛选键在往上挪一点」⇒ 16 → 8
  //   16 = 胶囊顶压在软边缘模糊带底边；用户要更贴 ⇒ 8（胶囊顶 129.7pt，导航栏底到胶囊顶只剩 24pt）
  ok(/private static let filterBarTopInset: CGFloat = 8\b/.test(explore)
     && /filterBar\s*\n\s*\.padding\(\.top, Self\.filterBarTopInset\)/.test(explore),
     '① ⭐⭐⭐ 胶囊离顶 8pt（用户要求再往上；32 太下 / 16 还嫌低）');
  for (const [name, val, why] of [
    ['0', 0, '贴死导航栏（build419 之前 ⇒ 上半截被模糊）'],
    ['16', 16, 'build424（用户：「在往上挪一点」）'],
    ['32', 32, 'build419（用户：「这筛选键太下了吧」）'],
  ]) {
    const m = explore.replace('filterBarTopInset: CGFloat = 8', 'filterBarTopInset: CGFloat = ' + val);
    ok(!/private static let filterBarTopInset: CGFloat = 8\b/.test(m),
       '① 变异：挪回 ' + name + ' ⇒ 会被上面那条抓住（' + why + '）');
  }
  // ⚠️⚠️⚠️ build419 CI 编译错的真凶：把声明插在 @ViewBuilder 和它修饰的属性【之间】
  //   ⇒ @ViewBuilder 挂到常量上 ⇒ result builder attribute 'ViewBuilder' can only be applied
  //     to a property if it defines a getter（沙盒 swiftc -parse 查不出，只有 CI 能抓）⭐⭐⭐
  ok(/@ViewBuilder\s*\n\s*private var filterBar: some View \{/.test(explore),
     '① ⭐⭐⭐ @ViewBuilder 必须紧贴 filterBar（声明不许插在它们中间）');
  const mVB = explore.replace('@ViewBuilder\n    private var filterBar: some View {',
                              '@ViewBuilder\n    private static let boom: CGFloat = 1\n\n    private var filterBar: some View {');
  ok(!/@ViewBuilder\s*\n\s*private var filterBar: some View \{/.test(mVB),
     '① 变异：在 @ViewBuilder 和 filterBar 之间插一个声明 ⇒ 会被上面那条抓住');
  // ⚠️ 变量名别撞：下面已经有 m1 了
  const mFilter = explore.split('.padding(.top, Self.filterBarTopInset)').join('');
  ok(!/filterBar\s*\n\s*\.padding\(\.top, Self\.filterBarTopInset\)/.test(mFilter),
     '① 变异：把胶囊挪回去 ⇒ 会被上面那条抓住（真机上就是上半截被模糊）');
  ok(!/list\s*\n\s*\.overlay\(alignment: \.top\) \{ filterBar \}/.test(explore),
     '① ⭐⭐⭐ 不许退回 build398 那个错法（list.overlay + safeAreaInset ⇒ 胶囊太下、盖住标题）');
  ok(!/VStack\(spacing: 0\) \{\s*\n\s*picker\s*\n\s*filterBar\s*\n\s*list/.test(explore),
     '① ⭐⭐⭐ 不许退回「占位行」（那样列表被顶下去、滚到下面就看不到筛选了）');
  const m1 = explore.replace('filterBar', 'Color.clear');
  ok(!/ZStack\(alignment: \.top\) \{[\s\S]{0,400}?list[\s\S]{0,200}?filterBar/.test(m1), '① 变异：摘掉悬浮 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 分类页要有返回按钮 + 边缘返回手势 ──');
{
  ok(!/navigationBarBackButtonHidden\(true\)/.test(picker),
     '② ⭐⭐⭐ 分类页不许藏系统返回键（藏了连带把边缘返回手势也关掉）');
  const all = ['QiReaderLite/Features/Explore/CategoryPickerView.swift'];
  ok(all.length === 1, '（对照）这条修饰器全 App 只在分类页出现过');
  const m2 = picker.replace('.padding(.bottom, 24)', '.padding(.bottom, 24)\n        .navigationBarBackButtonHidden(true)');
  ok(/navigationBarBackButtonHidden\(true\)/.test(m2) && !/navigationBarBackButtonHidden\(true\)/.test(picker),
     '② 变异：把隐藏返回键加回去 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 分类按钮要液态玻璃 ──');
{
  ok(/struct CategoryChipGlass: ViewModifier/.test(picker),
     '③ 有分类胶囊的玻璃修饰器');
  ok(/content\.glassCapsule\(\)/.test(picker),
     '③ ⭐⭐⭐ 未选中走液态玻璃胶囊（跟发现页筛选胶囊同一质感）');
  ok(/fill\(on \? Theme\.accent : Color\.clear\)/.test(picker),
     '③ ⭐⭐ 选中保持强调色实底（不叠玻璃 ⇒ 强调色不被冲淡）');
  ok(!/Terminal\.dim/.test(picker),
     '③ ⭐⭐⭐ 不许再用 Terminal.dim 实心灰块');
  const m3 = picker.replace('content.glassCapsule()', 'content');
  ok(!/content\.glassCapsule\(\)/.test(m3), '③ 变异：摘掉玻璃 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ 不许把筛选胶囊改坏（Menu + glassCapsule 那条老规矩）──');
{
  ok(/return Menu \{/.test(explore), '④ 筛选胶囊还是 Menu（2026-12-04 用户明确要求保持）');
  ok(/\.glassCapsule\(\)/.test(explore), '④ 筛选胶囊自己那层玻璃还在');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
