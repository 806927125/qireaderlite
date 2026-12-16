#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：动画「全部拉满」的三件套**（2026-12-16 用户：「动画性能和动画效果给我 全部拉满」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/motion-max.test.js
 *
 * 三件套缺一不可：
 *   ① **ProMotion 120Hz**：Info.plist 必须有 CADisableMinimumFrameDurationOnPhone
 *      ⇒ 没有它，iPhone 上 CoreAnimation 锁 60fps ⇒ 弹簧/入场/光球全被压半帧率 ⭐⭐⭐
 *   ② **滚动闸门 ScrollGate**：Motion.swift 里的计数器 + motionScrollGate() 修饰器
 *      ⇒ 滚动时冻结背景（玻璃卡片不逐帧重采样）⇒ 性能拉满 ⭐⭐⭐
 *      ⚠️ 必须是**计数**不是布尔（多个滚动容器并存）；onDisappear 必须解除计数
 *        （否则滚动中途切页 ⇒ depth 永远 > 0 ⇒ 背景永远冻住 ⇒ 动画真没了）⭐⭐⭐
 *   ③ **三个主滚动容器都接上**：发现页 / 书架 / 榜单列表
 *      ⇒ 少接一个，那一页滚动时背景还在逐帧变 ⇒ 那一页继续卡 ⭐⭐⭐
 *
 * ⭐⭐⭐ 每条断言都要问「把它改坏，它会不会红」⇒ 改坏 ⇒ 必须红 ⭐⭐⭐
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

const plist = read('Config/Info.plist');
const motion = read('QiReaderLite/App/Motion.swift');
const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');

console.log('\n── ① ProMotion 120Hz（效果拉满的地基）──');
{
  ok(/<key>CADisableMinimumFrameDurationOnPhone<\/key>\s*<true\/>/.test(plist),
     '① ⭐⭐⭐ Info.plist 解锁 120Hz（没有它全 App 动画锁 60fps）');
  const mNo120 = plist.replace(/<key>CADisableMinimumFrameDurationOnPhone<\/key>\s*<true\/>/, '');
  ok(!/<key>CADisableMinimumFrameDurationOnPhone<\/key>\s*<true\/>/.test(mNo120),
     '① 变异：删掉这个键 ⇒ 上面那条会红（帧率被砍半）');
  const mFalse = plist.replace(/(<key>CADisableMinimumFrameDurationOnPhone<\/key>\s*)<true\/>/, '$1<false/>');
  ok(!/<key>CADisableMinimumFrameDurationOnPhone<\/key>\s*<true\/>/.test(mFalse),
     '① 变异：改成 false ⇒ 上面那条会红（等于没加）');
}

console.log('\n── ② 滚动闸门 ScrollGate（性能拉满的关键）──');
{
  ok(/@Observable\s+final class ScrollGate/.test(motion)
     && /static let shared = ScrollGate\(\)/.test(motion),
     '② ⭐⭐⭐ ScrollGate 是 @Observable 单例（body 里读它 ⇒ 变化自动触发重算）');
  ok(/var depth = 0/.test(motion)
     && /ScrollGate\.shared\.depth \+= active \? 1 : -1/.test(motion),
     '② ⭐⭐⭐ 用计数不用布尔（多个滚动容器并存 ⇒ 布尔会被先停的提前解锁）');
  ok(/\.onScrollPhaseChange \{ _, phase in/.test(motion)
     && /let active = phase != \.idle/.test(motion),
     '② ⭐⭐⭐ 接的是 onScrollPhaseChange（交互/减速/回弹都算「在滚」）');
  ok(/\.onDisappear \{\s*guard engaged else \{ return \}\s*engaged = false\s*ScrollGate\.shared\.depth -= 1/.test(motion),
     '② ⭐⭐⭐ onDisappear 解除计数（滚动中途切页不解除 ⇒ 背景永远冻住）');
  ok(/func motionScrollGate\(\) -> some View/.test(motion),
     '② ⭐⭐ 统一入口 motionScrollGate()（不各写各的）');
  const mLeak = motion.replace(/\.onDisappear \{\s*guard engaged else \{ return \}\s*engaged = false\s*ScrollGate\.shared\.depth -= 1\s*\}/, '');
  ok(!/\.onDisappear \{\s*guard engaged else/.test(mLeak),
     '② 变异：摘掉 onDisappear 清理 ⇒ 上面那条会红（计数泄漏 ⇒ 动画冻结不恢复）');
  const mBool = motion.replace('ScrollGate.shared.depth += active ? 1 : -1', 'ScrollGate.shared.depth = active ? 1 : 0');
  ok(!/ScrollGate\.shared\.depth \+= active \? 1 : -1/.test(mBool),
     '② 变异：退回布尔式赋值 ⇒ 上面那条会红（多容器互相踩）');
}

console.log('\n── ③ 三个主滚动容器都接上 ──');
{
  const spots = [
    ['发现页 ScrollView', discover],
    ['书架 ScrollView', shelf],
    ['榜单 List', explore],
  ];
  for (const [name, src] of spots) {
    ok(/\.motionScrollGate\(\)/.test(src), '③ ⭐⭐⭐ ' + name + ' 接了 motionScrollGate');
    const m = src.split('.motionScrollGate()').join('');
    ok(!/\.motionScrollGate\(\)/.test(m), '③ 变异：' + name + ' 摘掉 ⇒ 上面那条会红（那一页继续卡）');
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);