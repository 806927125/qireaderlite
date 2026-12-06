#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：window 底色必须是主题色，不许是系统白** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/window-backdrop.test.js
 *
 * 2026-12-06 用户（真机截图）：「返回的时候周围有白框」
 *
 * ⚠️ 根因：iOS 26/27 的 push/pop 转场把页面渲染成「带圆角的内缩卡片」，
 *   页与页之间、屏幕四周露出来的是 **UIWindow 的 backgroundColor**
 *   ⇒ 浅色模式下系统默认是**白** ⇒ 真机上就是一圈白框 ⭐⭐⭐
 *   ⇒ 设成 Terminal.pageTop（页面渐变顶色，动态色 ⇒ 深浅外观自动跟）
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};
const strip = (t) => t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const app = strip(read('QiReaderLite/App/QiReaderLiteApp.swift'));

console.log('\n── window 底色 ──');
{
  ok(/enum WindowBackdrop \{/.test(app) && /@MainActor\s*\n\s*static func apply\(\)/.test(app),
     '① ⭐⭐⭐ 有 WindowBackdrop.apply()（@MainActor ⇒ 不会在后台线程碰 UIKit）');
  ok(/for scene in UIApplication\.shared\.connectedScenes/.test(app)
     && /guard let ws = scene as\? UIWindowScene else \{ continue \}/.test(app)
     && /for w in ws\.windows \{ w\.backgroundColor = color \}/.test(app),
     '① ⭐⭐⭐ 遍历所有 window 场景的所有 window 都要设（不止 keyWindow）');
  ok(/let color = UIColor\(Terminal\.pageTop\)/.test(app),
     '① ⭐⭐⭐ 底色 = Terminal.pageTop（页面渐变顶色；动态色 ⇒ 深浅外观自动跟）');
  ok(!/w\.backgroundColor = \.white/.test(app) && !/UIColor\.white/.test(app),
     '① ⭐⭐⭐ 不许设成白');
  ok(/\.task \{ WindowBackdrop\.apply\(\) \}/.test(app),
     '① ⭐⭐⭐ App 入口真的调了（挂在 RootView 上）');
  const m1 = app.split('let color = UIColor(Terminal.pageTop)').join('let color = UIColor.white');
  ok(!/let color = UIColor\(Terminal\.pageTop\)/.test(m1),
     '① 变异：改回白底 ⇒ 会被上面那条抓住（真机上就是那圈白框）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
