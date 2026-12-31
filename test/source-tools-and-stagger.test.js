#!/usr/bin/env node
/**
 * 门禁：build 1081 / 1082（2026-12-31 / 2027-01-01 用户）
 *   ① 书源页「+」= 系统 Menu（build 1081 一度改成工具面板，build 1082 用户要求改回去 ⇒ 现在钉住「是 Menu + 26 项都在 + 面板无残留」）
 *   ② 书源列表卡片进场：跨分组连续错峰 + alwaysStagger（掉帧降档也一个一个弹，build 1081 保留）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const motion = read('QiReaderLite/App/Motion.swift');

console.log('\n── ① 书源页「+」还原回系统 Menu（build 1082：用户要求把 build 1081 那条改回去）──');
{
  ok(/ToolbarItem\(placement: \.topBarTrailing\) \{\s*Menu \{/.test(sources), '① 顶栏又是系统 Menu（+ 下拉菜单）');
  ok(/label: \{ Image\(systemName: "plus\.circle\.fill"\) \}/.test(sources), '① + 按钮的 label 还是 plus.circle.fill');
  ok(/Button \{ creatingSource = true \} label: \{/.test(sources) && /Label\("新建书源", systemImage: "doc\.badge\.plus"\)/.test(sources), '① 菜单第一项「新建书源」在');
  const names = ['新建书源','粘贴 JSON 导入','从文件导入','从链接导入','扫码导入','书源订阅','书源测速','健康看板','规则调试器','AI 书源生成器','JS Console','正则生成器','浏览器录制','网页调试器','书源模板库','广告模式学习','RSS 订阅','书源市场','规则对拍','影响面预览','抓包快照','引擎自检','网络自检（明文HTTP）','清空响应缓存','批量选择导出','清空全部'];
  const need = names.filter(n => !sources.includes(n));
  ok(need.length === 0, '① 26 项菜单一个没丢' + (need.length ? '（缺：' + need.join('、') + '）' : ''));
  ok(!/showTools|toolsSheet|pendingTool|runAfterDismiss|runPendingTool/.test(sources), '① 书源工具面板整套清干净了（无残留）');
  // 变异
  const m1 = sources.replace(/ToolbarItem\(placement: \.topBarTrailing\) \{\s*Menu \{/, 'ToolbarItem(placement: .topBarTrailing) {\n                Button { } label: {');
  ok(!/ToolbarItem\(placement: \.topBarTrailing\) \{\s*Menu \{/.test(m1), '① 变异：+ 不再是 Menu ⇒ 断言会红');
  const m2 = sources.replace('Label("新建书源", systemImage: "doc.badge.plus")', 'Label("新建", systemImage: "doc.badge.plus")');
  ok(!/Label\("新建书源", systemImage: "doc\.badge\.plus"\)/.test(m2), '① 变异：菜单项文案没了 ⇒ 断言会红');
}

console.log('\n── ② 书源卡片一个一个弹出来（跨分组连续错峰 + 降档也错峰）──');
{
  ok(/var groupedSections: \[GroupedSection\]/.test(sources) && /let start: Int/.test(sources), '② 分组带「起始序号」');
  ok(/\.cardAppear\(sec\.start \+ i, alwaysStagger: true\)/.test(sources), '② ⭐⭐⭐ 卡片用跨分组连续序号 + alwaysStagger');
  ok(/let alwaysStagger: Bool/.test(motion), '② CardAppear 有新参数 alwaysStagger');
  ok(/let playAnim = \(transformOnly && !alwaysStagger\) \? Motion\.spring\(\) : anim/.test(motion), '② ⭐⭐⭐ 降档（transformOnly）也吃错峰（默认其它页面不变）');
  ok(/alwaysStagger: Bool = false\) -> some View/.test(motion), '② cardAppear 默认 false（其它页面维持原行为）');
  // 变异
  const m3 = sources.replace('.cardAppear(sec.start + i, alwaysStagger: true)', '.cardAppear(i)');
  ok(!/\.cardAppear\(sec\.start \+ i, alwaysStagger: true\)/.test(m3), '② 变异：回到每组从 0 重数 ⇒ 断言会红');
  const m4 = motion.replace('(transformOnly && !alwaysStagger) ? Motion.spring() : anim', 'transformOnly ? Motion.spring() : anim');
  ok(!/\(transformOnly && !alwaysStagger\)/.test(m4), '② 变异：降档不吃错峰 ⇒ 断言会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
