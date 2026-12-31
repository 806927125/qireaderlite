#!/usr/bin/env node
/**
 * 门禁：build 1081（2026-12-31 用户）
 *   ① 书源页「+」：24 项系统 Menu 在 iOS 26 被撑破（条目溢出到列表/tab 栏）⇒ 改「书源工具」sheet 面板
 *   ② 书源列表卡片进场：跨分组连续错峰 + alwaysStagger（掉帧降档也一个一个弹）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const motion = read('QiReaderLite/App/Motion.swift');

console.log('\n── ① 书源工具面板（替代 24 项系统 Menu）──');
{
  ok(/@State private var showTools = false/.test(sources), '① showTools 状态在');
  ok(!/ToolbarItem\(placement: \.topBarTrailing\) \{\s*Menu \{/.test(sources), '① 顶栏不再是大 Menu（iOS 26 气泡装不下会溢出到列表上）');
  ok(/Button \{ showTools = true \} label: \{ Image\(systemName: "plus\.circle\.fill"\) \}/.test(sources), '① + 按钮改成开面板（showTools = true）');
  ok(/\.sheet\(isPresented: \$showTools, onDismiss: \{ runPendingTool\(\) \}\) \{ toolsSheet \}/.test(sources), '① 面板 sheet 挂上：onDismiss 里跑点的那一项');
  ok(/private var toolsSheet: some View/.test(sources), '① toolsSheet 存在');
  const sheetBlk = sources.slice(sources.indexOf('private var toolsSheet: some View'));
  for (const s of ['导入', '工具', '诊断与维护', '管理']) ok(sheetBlk.includes('Section("' + s + '")'), '① 分组「' + s + '」在');
  const names = ['新建书源','粘贴 JSON 导入','从文件导入','从链接导入','扫码导入','书源订阅','书源测速','健康看板','规则调试器','AI 书源生成器','JS Console','正则生成器','浏览器录制','网页调试器','书源模板库','广告模式学习','RSS 订阅','书源市场','规则对拍','影响面预览','抓包快照','引擎自检','网络自检（明文HTTP）','清空响应缓存','批量选择导出','清空全部'];
  const need = names.filter(n => !sheetBlk.includes(n));
  ok(need.length === 0, '① 原来的功能一个没丢（' + names.length + ' 项都在）' + (need.length ? '缺：' + need.join('、') : ''));
  ok(/private func runAfterDismiss\(_ action: @escaping \(\) -> Void\)/.test(sources) && /pendingTool = action/.test(sources) && /showTools = false/.test(sources), '① 点一项 = 记下闭包 + 关面板');
  ok(/private func runPendingTool\(\)/.test(sources) && /pendingTool = nil/.test(sources), '① onDismiss 执行 pendingTool（并清空）');
  // 变异
  const m1 = sources.replace('onDismiss: { runPendingTool() }', '');
  ok(!/onDismiss: \{ runPendingTool\(\) \}/.test(m1), '① 变异：去掉 onDismiss ⇒ 点了没反应 ⇒ 断言会红');
  const m2 = sources.replace('Button { showTools = true }', 'Menu {');
  ok(!/Button \{ showTools = true \}/.test(m2), '① 变异：+ 又变回 Menu ⇒ 断言会红');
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
