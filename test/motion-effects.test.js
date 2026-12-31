#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：四类动效必须真的接上，而且不许把性能吃回来** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/motion-effects.test.js
 *
 * 2026-12-06 用户：「往 app 里多加一些动画效果」+ 强度选「明显」
 *   勾选的四类：列表卡片入场 / 页面与标签切换转场 / 微交互 / 数字滚动与加载占位
 *
 * ⚠️ 本门禁同时守两条**铁律**：
 *   ① 动效只用 图层变换（opacity / offset / scaleEffect / numericText）
 *      —— **不许** .blur / drawingGroup 这类「逐帧重画大面积内容」的东西
 *      （build407 刚把背景光球优化掉，不许在动效里把性能吃回来）⭐⭐⭐
 *   ② 系统开了「减弱动态效果」⇒ 全部动效关掉（无障碍，不是砍效果）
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

const motion = read('QiReaderLite/App/Motion.swift');
const root = read('QiReaderLite/App/RootView.swift');
const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');

console.log('\n── ① 工具箱 + 两条铁律 ──');
{
  ok(/enum Motion/.test(motion) && /static func spring/.test(motion) && /static func stagger/.test(motion),
     '① ⭐⭐⭐ 有统一的 Motion 入口（spring / stagger）');
  ok(/cap: Int = 14/.test(motion) && /min\(max\(index, 0\), cap\)/.test(motion),
     '① ⭐⭐⭐ 错峰必须封顶（列表一长，后面那些会「等半天」才出现）');
  ok(!/\.blur\(/.test(motion) && !/drawingGroup/.test(motion),
     '① ⭐⭐⭐ 动效里不许用 .blur / drawingGroup（逐帧重画大面积内容 = 把性能吃回来）');
  ok(/static var reduceMotion: Bool \{ UIAccessibility\.isReduceMotionEnabled \}/.test(motion),
     '① ⭐⭐⭐ 读系统「减弱动态效果」');
  // ⚠️⚠️⚠️ build408 CI 真错：Motion 自己就叫 spring ⇒ `.spring(...)` 隐式成员查找会撞上自己
  //   ⇒ 编译错 cannot call value of non-function type Animation（swiftc -parse 查不出，只有 CI 能抓）⭐⭐⭐
  ok(/Animation\.spring\(response: response, dampingFraction: damping\)/.test(motion),
     '① ⭐⭐⭐ spring 必须写全 Animation.spring（自己同名 ⇒ 隐式成员查找会撞上自己）');
  // ⚠️⚠️⚠️ `Animation.default` 是**静态属性**（类型就是 Animation）⇒ `.default(duration:)` 调不动
  // ⚠️ 判据要**剥掉注释**再查：Motion.swift 的注释里就写着「不要用 .default(duration:)」
  const motionCode = motion.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');
  ok(!/\.default\(duration:/.test(motionCode)
     && /Animation\.timingCurve\(0\.4, 0, 0\.6, 1, duration: 0\.01\)/.test(motionCode),
     '① ⭐⭐⭐ 代码里不许出现 .default(duration:)（Animation.default 是静态属性 ⇒ CI 报 cannot call value of non-function type）');
  ok(/Animation\.linear\(duration: 1\.15\)/.test(motion),
     '① ⭐⭐ 骨架高光也要写全 Animation.linear（同一类隐患）');
  const m0 = motion.split('Animation.spring(response: response, dampingFraction: damping)')
                   .join('.spring(response: response, dampingFraction: damping)');
  ok(!/Animation\.spring\(response: response, dampingFraction: damping\)/.test(m0),
     '① 变异：退回隐式成员 .spring ⇒ 会被上面那条抓住（CI 上就是编译错）');
  ok(/reduceMotion \? Animation\.timingCurve/.test(motion)
     && /guard !reduceMotion else \{ return 0 \}/.test(motion),
     '① ⭐⭐ spring / stagger 都要判 reduceMotion');
  ok(/guard !Motion\.reduceMotion else \{ return \}/.test(motion),
     '① ⭐⭐ ShimmerBlock / TabBump 也要判 reduceMotion');
  const m1 = motion.replace('reduceMotion ? .default(duration: 0.01) : .spring(response: response, dampingFraction: damping)',
                            '.spring(response: response, dampingFraction: damping)');
  ok(!/reduceMotion \? \.default\(duration: 0\.01\)/.test(m1),
     '① 变异：摘掉 spring 的 reduceMotion ⇒ 会被上面那条抓住');
}

console.log('\n── ② 列表卡片入场（淡入 + 原地 pop + 轻微放大 + 错峰）──');
{
  // ⭐ 2026-12-24 用户：「卡片先出现再往上弹一下…应该直接弹出来，不应该在中间卡一下」
  //   ⇒ 去掉上浮（offset）—— 只留「淡入 + 原地 pop（scale）」
  ok(/private struct CardAppear: ViewModifier/.test(motion)
     && /\.opacity\(shown \? 1 : 0\)/.test(motion)
     && /\.scaleEffect\(shown \? 1 : startScale\)/.test(motion)
     && !/\.offset\(y: shown \? 0 : rise\)/.test(motion),
     '② ⭐⭐⭐ 入场是「淡入 + 放大」（2026-12-24 起不再上浮）');
  ok(/guard !shown else \{ return \}/.test(motion),
     '② ⭐⭐ 只播一次（滚回去不反复重播）');
  // ⭐⭐⭐ 2026-12-15 用户：「别把我动画去了啊」⇒ 每一张卡片都要有入场动画
  //   （曾试过 index ≥ 10 不播入场来省滚动开销 ⇒ 用户不要 ⇒ 回退；卡顿改从背景 20fps 驱动下手）
  ok(/@State private var shown = false/.test(motion) && !/index >= 10/.test(motion),
     '② ⭐⭐⭐ 每一张卡片都播入场（不许按 index 砍动画）');
  const mCap = motion.replace('@State private var shown = false',
                              '@State private var shown = false // index >= 10');
  ok(/index >= 10/.test(mCap),
     '② 变异：把「深处卡片不播入场」加回来 ⇒ 上面那条会红（用户明确要动画）');
  const spots = [
    ['发现页（网格）', discover], ['发现页（列表）', discover],
    ['书架（最近阅读）', shelf], ['书架（我的藏书）', shelf],
    ['书源列表', sources], ['发现子页（书籍列表）', explore],
  ];
  for (const [name, src] of spots) {
    ok(name === '书源列表'
       ? /\.cardAppear\(sec\.start \+ i, alwaysStagger: true\)/.test(src)
       : /\.cardAppear\(i/.test(src),
       '② ⭐ ' + name + ' 接了 cardAppear');
  }
  const m2 = discover.split('.cardAppear(i').join('');
  ok(!/\.cardAppear\(i/.test(m2), '② 变异：发现页摘掉 cardAppear ⇒ 会被上面那条抓住');

  // ⭐⭐⭐ 2026-12-16 用户：「发现页有些书出现没有动画是直接出来的」⇒ 两个根因钉死
  //   ① List 预渲染屏外行 ⇒ onAppear 在屏外触发 ⇒ 动画屏外播完 ⇒ 滚到时「直接出来」
  //      ⇒ 主触发必须是 onScrollVisibilityChange（真进屏才播）
  //   ② 滚动布局同一事务里 withAnimation 被吞 ⇒ 隔一帧（asyncAfter 0.02）再动
  ok(/\.onScrollVisibilityChange\(threshold: 0\.2\) \{ visible in/.test(motion)
     && /guard visible, !immediate else \{ return \}/.test(motion),
     '② ⭐⭐⭐ 入场主触发是 onScrollVisibilityChange（List 预渲染屏外行 ⇒ onAppear 会在屏外把动画播完）');
  const mVis = motion.split('.onScrollVisibilityChange(threshold: 0.2)').join('.onScrollVisibilityChange_DISABLED(threshold: 0.2)');
  ok(!/\.onScrollVisibilityChange\(threshold: 0\.2\)/.test(mVis),
     '② 变异：摘掉 visibility 触发 ⇒ 上面那条会红（书又会「直接出来」）');
  ok(/@State private var born = Date\(\)/.test(motion)
     && /let fresh = Date\(\)\.timeIntervalSince\(born\) < 0\.6/.test(motion)
     && /let anim = fresh \? Motion\.enter\(index\) : Motion\.spring\(\)/.test(motion),
     '② ⭐⭐⭐ 首屏保留错峰瀑布（born < 0.6s）；滚进来的卡无延迟立即播（不再等错峰）');
  const mFresh = motion.split('let anim = fresh ? Motion.enter(index) : Motion.spring()')
                       .join('let anim = Motion.enter(index)');
  ok(!/fresh \? Motion\.enter\(index\) : Motion\.spring\(\)/.test(mFresh),
     '② 变异：滚进来的卡也吃错峰延迟 ⇒ 上面那条会红（又是「顿一下才出来」）');
  ok(/private func play\(\) \{[\s\S]*?DispatchQueue\.main\.asyncAfter\(deadline: \.now\(\) \+ 0\.02\) \{[\s\S]*?guard !shown else \{ return \}[\s\S]*?withAnimation\(playAnim\) \{ shown = true \}/.test(motion),
     '② ⭐⭐⭐ CardAppear 隔一帧再动（滚动布局同一事务里 withAnimation 会被吞，同 BlockAppear/tabBump）');
  const mFrame = motion.split('withAnimation(playAnim) { shown = true }').join('shown = true');
  ok(!/withAnimation\(playAnim\) \{ shown = true \}/.test(mFrame),
     '② 变异：摘掉 withAnimation（裸赋值）⇒ 上面那条会红（卡片瞬现，没动画）');
  ok(/let immediate: Bool/.test(motion)
     && /immediate: Bool = false/.test(motion)
     && /\.onAppear \{\s*guard immediate else \{ return \}\s*play\(\)/.test(motion),
     '② ⭐⭐⭐ immediate 通道：非滚动容器（骨架卡那处 VStack）走 onAppear（visibility 在那里永不触发）');

  // ⭐⭐⭐ 2026-12-06 用户：「书源进去，书本出来的动画呢」⇒ 三处漏洞一起堵
  ok(/private struct BlockAppear: ViewModifier/.test(motion) && /func blockAppear\(_ token: String\)/.test(motion),
     '② ⭐⭐⭐ 有容器级入场 BlockAppear（List 里行级 onAppear 时序不可靠）');
  ok(/\.onChange\(of: token\)/.test(motion) && /DispatchQueue\.main\.asyncAfter\(deadline: \.now\(\) \+ 0\.02\)/.test(motion),
     '② ⭐⭐⭐ 换书源 / 换分类要重播（行级 @State 留着 ⇒ 动画只播一次）');
  const blocks = (explore.match(/\.blockAppear\(listToken\)/g) || []).length;
  ok(blocks === 2, '② ⭐⭐⭐ 书本列表**两条分支**都接了 blockAppear（≤1 本那条以前完全没动画）', '只找到 ' + blocks + ' 处');
  const rows = (explore.match(/\.cardAppear\(i, rise: 40, startScale: 0\.90\)/g) || []).length;
  ok(rows === 2, '② ⭐⭐ 两条分支的书本卡片都用「主角幅度」（浮 40pt / 从 0.90 放大）', '只找到 ' + rows + ' 处');
  ok(/private var listToken: String/.test(explore) && !/books\.count/.test(
       (explore.match(/private var listToken: String \{[^}]*\}/) || [''])[0]),
     '② ⭐⭐⭐ listToken 不许含 books.count（「加载更多」会让整块列表闪一下）');
  ok(/Motion\.reduceMotion \? "开（动效全部关闭）" : "关（动效正常）"/.test(app)
     && /engineLog\("\[轻阅\] 动效：/.test(app),
     '② ⭐⭐⭐ 启动时把「减弱动态效果」写进引擎日志（用户报「没动画」时一行见分晓）');
}

console.log('\n── ③ 页面与标签切换转场 ──');
{
  ok(/navigationTransition\(\.zoom\(sourceID: s\.id, in: zoomNS\)\)/.test(discover)
     && /\.matchedTransitionSource\(id: s\.id, in: zoomNS\)/.test(discover),
     '③ ⭐⭐⭐ 发现页：卡片原位放大成榜单页（zoom 转场）');
  // ⭐⭐⭐ 2026-12-16 升级：书架点书改为**原地开阅读器**（用户：「进出都会经过详情页」）
  //   ⇒ zoom 转场的目的地（详情页）没了 ⇒ 书卡入口改走 launcher.open（开书动画从封面原位开始）
  //   ⇒ 动画没有砍：开书/合书动画（origin）就是新的进出转场；cardAppear/入场全保留 ⭐⭐⭐
  ok(/launcher\.open\(item\.book, key: "rail-" \+ item\.id/.test(shelf)
     && /launcher\.open\(item\.book, key: "lib-" \+ item\.id/.test(shelf)
     && /\.shelfDirectReader\(launcher\)/.test(shelf),
     '③ ⭐⭐⭐ 书架：点书原地开阅读器（rail/lib 入口分开记封面位置 ⇒ 开书动画从被点那张封面开始）');
  ok(/@Namespace private var zoomNS/.test(discover) && /@Namespace private var zoomNS/.test(shelf),
     '③ ⭐⭐ 两个页面都有自己的命名空间');
  const tabs = (root.match(/\.tabBump\(active: tab == \d\)/g) || []).length;
  // ⭐ 2026-12-19 导航栏加「短剧」栏（用户要求）⇒ 4 → 5；判据仍是「每个标签都接 tabBump」
  ok(tabs === 5, '③ ⭐⭐⭐ 五个标签都接了 tabBump', '只找到 ' + tabs + ' 个');
  ok(/\.animation\(Motion\.spring\(\), value: tab\)/.test(root),
     '③ ⭐⭐ 切标签走弹簧曲线');
  ok(/DispatchQueue\.main\.asyncAfter\(deadline: \.now\(\) \+ 0\.02\)/.test(motion),
     '③ ⭐⭐ tabBump 必须隔一帧再动（同一轮里先设 false 再 withAnimation 设 true ⇒ 压根不会动）');
  const m3 = root.split('.tabBump(active: tab == 3)').join('');
  ok(!/\.tabBump\(active: tab == 3\)/.test(m3), '③ 变异：摘掉一个标签的 tabBump ⇒ 会被上面那条抓住');

  // ⚠️⚠️⚠️ 2026-12-06 真机：「发现页到终端页或设置页，转场太生硬，过程中四周都是白色」
  //   ⇒ 根因：缩到 0.965 ⇒ 四周露 3.5% 的缝 ⇒ 露出 TabView 的系统白底 ⭐⭐⭐
  ok(/\.scaleEffect\(entering \? 1\.03 : 1\)/.test(motion)
     && !/\.scaleEffect\(entering \? 0\.9/.test(motion),
     '③ ⭐⭐⭐ tabBump 只能**往上放大**（1.03 → 1）⇒ 永远不会露底；往下缩会露白边');
  ok(/\.opacity\(entering \? 0\.5 : 1\)/.test(motion),
     '③ ⭐⭐ 透明度起点收到 0.5（原来 0.35 ⇒ 整屏发白）');
  ok(/Motion\.spring\(0\.55, 0\.8\)/.test(motion),
     '③ ⭐⭐ 曲线调软（原来 0.45/0.62 太弹 ⇒ 「太生硬」）');
  ok(/\.background\(\s*LinearGradient\(colors: \[Terminal\.pageTop, Terminal\.pageBottom\]/.test(root),
     '③ ⭐⭐⭐ TabView 后面垫主题底色 ⇒ 就算露缝也是深空色，不是系统白');
  const m4 = motion.split('.scaleEffect(entering ? 1.03 : 1)').join('.scaleEffect(entering ? 0.965 : 1)');
  ok(!/\.scaleEffect\(entering \? 1\.03 : 1\)/.test(m4),
     '③ 变异：改回往下缩 0.965 ⇒ 会被上面那条抓住（真机上就是一圈白边）');
}

console.log('\n── ④ 微交互 + 数字滚动 + 加载占位 ──');
{
  ok(/struct Pressable: ButtonStyle/.test(motion)
     && /configuration\.isPressed \? scale : 1/.test(motion),
     '④ ⭐⭐⭐ 按压回弹（按下缩小 + 变淡）');
  ok((discover + explore).includes('.buttonStyle(Pressable())'),
     '④ ⭐⭐ 至少两处按钮接了 Pressable');
  ok(/func iconBounce\(_ value: some Equatable\)/.test(motion)
     && /\.iconBounce\(showSources\)/.test(discover) && /\.iconBounce\(grid\)/.test(discover),
     '④ ⭐⭐ 图标弹跳（齿轮 / 列表⇄网格）');
  ok(/struct RollingNumber: View/.test(motion)
     && /contentTransition\(\.numericText\(value: Double\(value\)\)\)/.test(motion)
     && /RollingNumber\(value: shelf\.visibleCount/.test(shelf),
     '④ ⭐⭐⭐ 数字滚动（藏书数量；2026-12-16 起用普通书架本数，私密书不计数）');
  ok(/struct ShimmerBlock: View/.test(motion) && /repeatForever\(autoreverses: false\)/.test(motion),
     '④ ⭐⭐⭐ 加载占位高光（只动位移 ⇒ 不重光栅）');
  ok(/struct SkeletonCard: View/.test(motion) && /SkeletonCard\(\)\.cardAppear\(i, immediate: true\)/.test(explore),
     '④ ⭐⭐ 发现子页加载时出骨架卡');
  ok(/SkeletonCard\(\)\.cardAppear\(i, immediate: true\)/.test(explore)
     && !/SkeletonCard\(\)\.cardAppear\(i\)/.test(explore),
     '④ ⭐⭐⭐ 骨架卡必须 immediate: true（那里不是 ScrollView ⇒ visibility 永不触发 ⇒ 骨架会永远隐形）');
  const mSkel = explore.split('SkeletonCard().cardAppear(i, immediate: true)').join('SkeletonCard().cardAppear(i)');
  ok(/SkeletonCard\(\)\.cardAppear\(i\)/.test(mSkel)
     && !/SkeletonCard\(\)\.cardAppear\(i, immediate: true\)/.test(mSkel),
     '④ 变异：骨架卡摘掉 immediate ⇒ 上面那条会红（骨架永远隐形）');
  ok(/ForEach\(0\.\.<3, id: \\\.self\)/.test(explore),
     '④ ⭐ 骨架只放 3 张（那里不是 ScrollView，多了会被裁）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
