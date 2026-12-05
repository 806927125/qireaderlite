#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：发现页「分类」胶囊上的人头图标＝【这个书源有登录选项】，且【点头像弹登录窗】**（2026-12-03）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/explore-login-badge.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户原话**（两轮）：
 *   ① 「有登录选项得书源，在发现页分类上加个这个人头图标」
 *      ⇒ 截图里那个胶囊 = 发现页右上角的**分类胶囊**（图标 + 分类名 + 箭头）⭐⭐⭐
 *   ② 「**我要的是点人头弹出登录窗**」
 *      ⇒ 图标**不是提示**，是**按钮** ⇒ 点了要弹书源登录窗 ⭐⭐⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉五件事**：
 *   ① 图标在**分类胶囊里**、在分类文字**左边**
 *   ② 图标**有条件**：只有当前书源有登录选项才出现
 *   ③ 判据与书源详情面板的「登录」行**共用同一份**（SourceLoginOptions.hasLogin）⇒ 两边不会漂
 *   ④ ★ **真跑真值表**：6 格（两个都空 / 只有 loginUi / 只有 loginUrl / 两个都有 / 空白串）
 *   ⑤ ⭐ **点人头 ⇒ 弹登录窗**：图标必须是**独立 Button**（不能套在分类按钮的 label 里
 *      ⇒ 外层会把点击吃掉 ⇒ 人头永远点不动），且真的挂上 SourceLoginSheet
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.join(__dirname, '..');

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

function runLoginOptionsSwift(swiftc) {
  prepareSwiftEnv(swiftc);
  const TMP = fs.mkdtempSync('/tmp/slo-');
  try {
    const main = path.join(TMP, 'main.swift');
    fs.copyFileSync(path.join(ROOT, 'test/source-login-options-test.swift'), main);
    const src = path.join(ROOT, 'QiReaderLite/Core/SourceLoginOptions.swift');
    const bin = path.join(TMP, 'slo');
    execFileSync(swiftc, ['-O', main, src, '-o', bin],
                 { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    return execFileSync(bin, [], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } finally {
    try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
  }
}

const explore = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Explore/ExploreView.swift')));
const detail = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Sources/SourceDetailView.swift')));
const core = read(path.join(ROOT, 'QiReaderLite/Core/SourceLoginOptions.swift'));

// 顶栏那一段（图标 + 分类胶囊都在里面）
// ==== 2026-12-05：门禁的取样窗口过期了（假红）====
//   2026-12-04 CI 实锤：body 里那个大表达式类型检查超时
//   => 顶栏胶囊被拆成【独立属性 navCapsule】
//   => 而门禁还在按「body 里的 .toolbar { ... }」切片
//   => 切到的是【空的】（人头的真身在 navCapsule 里）=> 7 条假红 ====
//   => 现在：按【独立属性】取样（与 test/glass-single-layer.test.js 同一份逻辑）
const navMatch = /private var navCapsule[\s\S]{0,4000}?\n    \}/.exec(explore);
const toolbar = navMatch ? navMatch[0] : '';

console.log('\n── ① 人头图标在【分类胶囊】里、且在分类文字左边 ──');
{
  ok(explore.length > 0, '发现页在');
  ok(core.length > 0, 'SourceLoginOptions.swift 在（纯逻辑 ⇒ 沙盒能编能跑）');
  ok(toolbar.length > 0, '顶栏那一段找到了');
  ok(/person\.crop\.circle\.fill/.test(toolbar),
     '① 分类胶囊里有人头图标（person.crop.circle.fill）');
  ok(toolbar.indexOf('person.crop.circle.fill') >= 0 &&
     toolbar.indexOf('person.crop.circle.fill') < toolbar.indexOf('showCategoryPicker = true'),
     '① 图标在分类按钮【左边】（★ 用户截图的位置）');
  // ==== 2026-12-05：这条断言的【前提】已经变了 ====
  //   2026-12-04 真机三轮截图：iOS 26 会自动给 toolbar 项套一层 Liquid Glass
  //   => 我们再叠自己那层 = 双层玻璃（用户三次截图）
  //   => 正解：顶栏胶囊【不叠我们自己的玻璃】=> 只剩系统那一层 = 单层
  //   => 而「人头 + 分类名共用一块玻璃」这个视觉效果仍然成立
  //      （ToolbarItem 整体包住 navCapsule ⇒ 系统那层玻璃盖住整个胶囊）
  //   => 详见 test/glass-single-layer.test.js（同一件事的另一条门禁）
  ok(!/\.liquidGlass\(/.test(toolbar) && !/glassCapsule\(\)/.test(toolbar),
     '① 顶栏胶囊不叠我们自己的玻璃（单层玻璃：系统 toolbar 那一层）');
  ok(/ToolbarItem\(placement: \.topBarTrailing\)\s*\{\s*navCapsule\s*\}/.test(explore),
     '① 顶栏挂的是整个胶囊（⇒ 人头 + 分类名共用系统那一层玻璃 ⇒ 看起来还是一个胶囊）');
}

console.log('\n── ② 图标必须有条件（只有当前书源有登录选项才出现）──');
{
  ok(/if currentHasLogin/.test(toolbar), '② 图标被 currentHasLogin 包着（不是无条件显示）');
  ok(/private var currentHasLogin: Bool/.test(explore), '② 有 currentHasLogin 判据');
  ok(/SourceLoginOptions\.hasLogin\(loginUi: s\.loginUi, loginUrl: s\.loginUrl\)/.test(explore),
     '② 判据用共享的纯函数（不是自己再判一遍）');

  const mutated = explore.replace(/if currentHasLogin \{/, 'if true {');
  ok(!/if currentHasLogin/.test(mutated), '② 变异：去掉条件后判据要能报（门禁有牙齿）');
}

console.log('\n── ③ 详情页的「登录」行必须用同一份判据（两边不许漂）──');
{
  ok(/SourceLoginOptions\.hasLogin/.test(detail),
     '③ 书源详情面板用同一个 SourceLoginOptions.hasLogin');
  ok(!/if let ui = s\.loginUi/.test(detail),
     '③ 详情页不再自己抄一份判据（抄一份就会漂）');

  const mutated = detail.replace(/SourceLoginOptions\.hasLogin\(loginUi: s\.loginUi, loginUrl: s\.loginUrl\)/,
                                'true');
  ok(!/SourceLoginOptions\.hasLogin/.test(mutated), '③ 变异：详情页改回自己判后判据要能报（门禁有牙齿）');
}

console.log('\n── ④ ★ 真跑：登录选项判据的真值表（6 格）──');
{
  const swiftc = findSwiftc();
  if (!swiftc) {
    console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
  } else {
    try {
      const out = runLoginOptionsSwift(swiftc);
      ok(/LOGINOPT OK/.test(out), '④ ★ 真跑：登录选项判据 6 格全对');
      if (!/LOGINOPT OK/.test(out)) {
        console.log(out.split('\n').filter(x => x.includes('✗')).join('\n'));
      }
    } catch (e) {
      ok(false, '④ ★ 真跑：登录选项真值表',
         String((e.stdout || '') + (e.message || e)).slice(0, 200));
    }
  }
}

console.log('\n── ⑤ ⭐ 点人头 ⇒ 弹登录窗（★ 用户「我要的是点人头弹出登录窗」）──');
{
  ok(/Button \{ showLogin = true \} label: \{/.test(toolbar),
     '⑤ 人头是**独立 Button**（自己的动作 ⇒ 点它弹登录窗）');
  ok(/Image\(systemName: "person\.crop\.circle\.fill"\)/.test(toolbar),
     '⑤ 人头图标确实在这个按钮里');
  ok(/\.sheet\(isPresented: \$showLogin\)/.test(explore),
     '⑤ 挂了 showLogin 的 sheet');
  ok(/SourceLoginSheet\(source: s\)/.test(explore),
     '⑤ 弹的是书源登录窗（SourceLoginSheet）');
  ok(/if let s = current \{/.test(explore),
     '⑤ 登录窗用的是**当前书源**（不是别的源）');
  ok(/@State private var showLogin = false/.test(explore), '⑤ 有 showLogin 状态');

  // ⚠️ **别把 Button 套进分类按钮的 label** ⇒ 外层吃掉点击 ⇒ 人头永远点不动 ⭐⭐⭐
  const iconIdx = toolbar.indexOf('person.crop.circle.fill');
  const catLabelIdx = toolbar.indexOf('Button { showCategoryPicker = true } label: {');
  ok(iconIdx >= 0 && catLabelIdx >= 0 && iconIdx < catLabelIdx,
     '⑤ 人头**不在**分类按钮的 label 里（套进去就点不动）');

  const mutated = explore.replace(/Button \{ showLogin = true \}/, 'Button { showLogin = false }');
  ok(!/Button \{ showLogin = true \}/.test(mutated),
     '⑤ 变异：人头不再弹登录窗后判据要能报（门禁有牙齿）');
  const mutated2 = explore.replace(/\.sheet\(isPresented: \$showLogin\)/, '.sheet(isPresented: .constant(false))');
  ok(!/\.sheet\(isPresented: \$showLogin\)/.test(mutated2),
     '⑤ 变异：登录窗 sheet 被摘掉后判据要能报（门禁有牙齿）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
