#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **红果短剧接入 + 导航栏新栏**（2026-12-19 用户：「这个是红果的接口，你看下能接入吗，可以的话在导航栏再开一栏」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/hongguo-tab.test.js
 *
 * 钉四层：
 *   ① SPM 接线：pbxproj 远程包 openhongguo 钉死 0.4.1 + 产品依赖挂上主 target（widget 不许沾）
 *   ② 导航栏：第五栏「短剧」在，五个标签全接 tabBump，设置挪到 tag(4)，弹簧切换动画不砍
 *   ③ 服务层：SDK 懒创建复用；选流只取未加密非 DASH（AVPlayer 播不了 cenc-aes-ctr）；
 *      错误按哨兵码分流；bestStream 行为模拟（JS 镜像 + 源码钉住镜像忠实性）
 *   ④ 页面：ForEach 撞 id 闪退老坑（跨页去重）、代数守卫丢旧响应、续页守卫、
 *      详情/分集并行拉、DRM 明确提示、播完自动下一集、关播放器暂停；动画件全接
 *
 * ⚠️ 沙盒没有 swiftc ⇒ Swift 断言 = 剥注释后的源码判据 + 行为模拟 + 变异（同仓惯例）。
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/[^\n]*/g, '');

const pbx = read('QiReaderLite.xcodeproj/project.pbxproj');
const root = read('QiReaderLite/App/RootView.swift');
const svcRaw = read('QiReaderLite/Core/HongguoService.swift');
const feedRaw = read('QiReaderLite/Features/Hongguo/HongguoView.swift');
const detailRaw = read('QiReaderLite/Features/Hongguo/HongguoSeriesView.swift');
const svc = strip(svcRaw), feed = strip(feedRaw), detail = strip(detailRaw);

console.log('\n── ① SPM 接线（pbxproj）──');
{
  ok(/repositoryURL = "https:\/\/github\.com\/beilunyang\/openhongguo\.git";/.test(pbx),
     '① ⭐⭐⭐ 远程包指向 beilunyang/openhongguo');
  ok(/kind = exactVersion;\s*version = 0\.4\.1;/.test(pbx),
     '① ⭐⭐⭐ 版本钉死 0.4.1（exactVersion ⇒ CI 不会漂版本）');
  const dep = (pbx.match(/FE0000000000000000000032 \/\* XCSwiftPackageProductDependency "Openhongguo" \*\/ = \{[\s\S]*?\};/) || [''])[0];
  ok(dep.includes('productName = Openhongguo;')
     && /package = FE0000000000000000000022/.test(dep),
     '① ⭐⭐⭐ 产品依赖 Openhongguo 挂到远程包引用');
  const appTarget = (pbx.match(/FE0000000000000000000002 \/\* 轻阅 \*\/ = \{[\s\S]*?productType = "com\.apple\.product-type\.application";/) || [''])[0];
  ok(/FE0000000000000000000032/.test(appTarget),
     '① ⭐⭐⭐ 主 target（轻阅）的 packageProductDependencies 含 Openhongguo');
  ok(/packageReferences = \([\s\S]*?FE0000000000000000000022[\s\S]*?\);/.test(pbx),
     '① ⭐⭐ 工程 packageReferences 登记了远程包');
  const widgetTarget = (pbx.match(/FE0000000000000000000042 \/\* QingYueWidget \*\/ = \{[\s\S]*?productType = "com\.apple\.product-type\.app-extension";/) || [''])[0];
  ok(widgetTarget.length > 0 && !/Openhongguo/.test(widgetTarget),
     '① ⭐⭐ widget target 不沾红果 SDK（小组件用不到，别白拖二进制）');
  // 变异：摘掉主 target 的产品依赖 ⇒ 上面那条抓住
  const m1 = appTarget.split('FE0000000000000000000032').join('');
  ok(!/FE0000000000000000000032/.test(m1),
     '① 变异：主 target 摘掉 Openhongguo 依赖 ⇒ 会被上面那条抓住');
  // 变异：不钉版本 ⇒ exactVersion 断言抓住
  const m2 = pbx.split('kind = exactVersion;').join('kind = upToNextMajorVersion;');
  ok(!/kind = exactVersion;\s*version = 0\.4\.1;/.test(m2),
     '① 变异：改成漂版本 ⇒ 会被钉版本那条抓住');
}

console.log('\n── ② 导航栏第五栏 ──');
{
  ok(/NavigationStack \{ HongguoView\(\) \}/.test(root) && /Label\("短剧"/.test(root),
     '② ⭐⭐⭐ 第五栏「短剧」= HongguoView');
  const tabs = (root.match(/\.tabBump\(active: tab == \d\)/g) || []).length;
  ok(tabs === 5, '② ⭐⭐⭐ 五个标签全接 tabBump（动画不砍）', '找到 ' + tabs + ' 个');
  for (let i = 0; i <= 4; i++) {
    ok(root.includes('.tag(' + i + ')'), `② tag(${i}) 在`);
  }
  ok(/NavigationStack \{ SettingsView\(\) \}\s*\n\s*\.tabBump\(active: tab == 4\)/.test(root),
     '② ⭐⭐ 设置挪到 tag(4)（新栏插在搜索和设置之间）');
  ok(/\.animation\(Motion\.spring\(\), value: tab\)/.test(root),
     '② ⭐⭐⭐ 切标签仍走弹簧曲线');
  ok(/Label\("终端"/.test(root) && /Label\("发现"/.test(root) && /Label\("搜索"/.test(root),
     '② ⭐⭐ 原四栏一个不少');
  // 变异：摘掉短剧栏的 tabBump ⇒ 数量断言抓住
  const m = root.split('.tabBump(active: tab == 3)').join('');
  ok((m.match(/\.tabBump\(active: tab == \d\)/g) || []).length === 4,
     '② 变异：摘掉新栏 tabBump ⇒ 会被数量那条抓住');
}

console.log('\n── ③ 服务层 ──');
{
  ok(/import Openhongguo/.test(svc), '③ ⭐⭐⭐ 服务层 import Openhongguo');
  ok(/@MainActor\s*\nfinal class HongguoService/.test(svc),
     '③ ⭐⭐ HongguoService 是 @MainActor（UI 状态都在主线程）');
  ok(/if let c = client \{ return c \}/.test(svc) && /try OpenhongguoClient\.create\(\)/.test(svc),
     '③ ⭐⭐⭐ 客户端懒创建 + 复用（create 读设备档案，别每请求一个）');
  ok(/func discover\(cursor: String\? = nil\) async throws -> Page<SeriesSummary>/.test(svc)
     && /DiscoverOptions\(cursor: cursor\)/.test(svc),
     '③ ⭐⭐ 推荐流走 discover + 游标');
  ok(/SearchOptions\(cursor: cursor, tab: "剧集"\)/.test(svc),
     '③ ⭐⭐ 搜索钉「剧集」tab（结果就是剧）');
  ok(/resolvePlayback\(episodeId\)/.test(svc), '③ ⭐⭐ 播放走 resolvePlayback');
  ok(/static func bestStream\(_ playback: Playback\) -> Openhongguo\.Stream\?/.test(svc),
     '③ ⭐⭐⭐ Stream 必须带模块名（Foundation.Stream 撞名 ⇒ 裸名 CI 编译错，build936 实证）');
  const m3 = svc.split('-> Openhongguo.Stream?').join('-> Stream?');
  ok(!/-> Openhongguo\.Stream\?/.test(m3),
     '③ 变异：退回裸 Stream ⇒ 会被模块名那条抓住');
  // 选流判据（行为模拟的忠实性钉在这三条上）
  ok(/playback\.streams\.filter \{ !\$0\.protected && !\$0\.dash && !\$0\.url\.isEmpty \}/.test(svc),
     '③ ⭐⭐⭐ 选流过滤：未加密 + 非 DASH + 有地址（AVPlayer 播不了 cenc-aes-ctr）');
  ok(/\(a\.height, a\.bitrate\) < \(b\.height, b\.bitrate\)/.test(svc),
     '③ ⭐⭐ 分辨率优先、同分辨率比码率');
  ok(/case \.rateLimited:/.test(svc) && /case \.anonymousLimited:/.test(svc)
     && /case \.deviceRejected:/.test(svc) && /case \.drmProtected:/.test(svc),
     '③ ⭐⭐ 错误按哨兵码分流（限流/匿名受限/设备被拒/DRM 各有中文提示）');
  const m1 = svc.split('!$0.protected && ').join('');
  ok(!/filter \{ !\$0\.protected/.test(m1),
     '③ 变异：放进加密流 ⇒ 会被过滤那条抓住（真机上就是黑屏没画面）');
  const m2 = svc.split('if let c = client { return c }').join('');
  ok(!/if let c = client/.test(m2),
     '③ 变异：不复用客户端 ⇒ 会被懒创建那条抓住');

  // ── bestStream 行为模拟（JS 镜像；上面的源码断言钉住镜像忠实性）──
  const bestStream = (streams) => {
    const usable = streams.filter(s => !s.protected && !s.dash && s.url.length > 0);
    if (usable.length === 0) return null;
    return usable.reduce((a, b) =>
      (a.height < b.height || (a.height === b.height && a.bitrate < b.bitrate)) ? b : a);
  };
  const S = (o) => Object.assign({ protected: false, dash: false, url: 'https://x/v.mp4', height: 720, bitrate: 1000 }, o);
  ok(bestStream([]) === null, '③ 模拟：没有流 ⇒ nil（上层给「没有可用的播放地址」）');
  ok(bestStream([S({ protected: true })]) === null,
     '③ 模拟：全加密 ⇒ nil（上层给「受 DRM 保护」，不硬塞播放器）');
  ok(bestStream([S({ dash: true, height: 1080 })]) === null,
     '③ 模拟：只有 DASH ⇒ nil（音视频分离，单 item 播不出声）');
  ok(bestStream([S({ url: '' })]) === null, '③ 模拟：空地址不算可用');
  const hi = S({ height: 1080, bitrate: 900 }), lo = S({ height: 720, bitrate: 5000 });
  ok(bestStream([lo, hi]) === hi, '③ 模拟：分辨率优先（720p 高码率也不选）');
  const b1 = S({ bitrate: 1000 }), b2 = S({ bitrate: 3000 });
  ok(bestStream([b1, b2]) === b2, '③ 模拟：同分辨率比码率');
  ok(bestStream([S({ protected: true, height: 1080 }), S({ height: 720 })]).height === 720,
     '③ 模拟：加密的高清流不许抢走未加密的（宁可 720p 也要能播）');
}

console.log('\n── ④ 列表页（HongguoView）──');
{
  ok(/ForEach\(items, id: \\\.id\)/.test(feed), '④ ForEach 按 id');
  ok(/var seen = Set\(items\.map\(\\\.id\)\)/.test(feed)
     && /page\.items\.filter \{ seen\.insert\(\$0\.id\)\.inserted \}/.test(feed),
     '④ ⭐⭐⭐ 跨页去重（ForEach 撞 id 直接闪退 ⇒ BookDedup 同款教训）');
  ok(/guard hasMore, !loading, !cursor\.isEmpty else \{ return \}/.test(feed),
     '④ ⭐⭐⭐ 续页守卫：没有下一页 / 在拉 / 没游标 ⇒ 不发请求');
  ok(/generation \+= 1/.test(feed) && /guard gen == generation else \{ return \}/.test(feed),
     '④ ⭐⭐⭐ 代数守卫：换频道后旧响应直接丢弃（不落进当前列表）');
  ok(/if gen == generation \{ loading = false \}/.test(feed),
     '④ ⭐⭐ 旧代请求不许撤掉新代的 loading');
  ok(/\.onSubmit\(of: \.search\)/.test(feed) && /\.searchable\(text: \$search/.test(feed),
     '④ ⭐⭐ 搜索提交才换结果（打字不重排 ⇒ 输入法不被打断）');
  ok(/if newValue\.isEmpty && !query\.isEmpty/.test(feed),
     '④ ⭐ 清空搜索框回推荐流');
  ok(/navigationDestination\(for: String\.self\)/.test(feed)
     && /HongguoSeriesView\(seriesId: id\)/.test(feed),
     '④ ⭐⭐ 点卡片进详情');
  ok(/PageBackdrop\(\)/.test(feed) && /\.motionScrollGate\(\)/.test(feed)
     && /\.blockAppear\(query\)/.test(feed) && /\.buttonStyle\(Pressable\(\)\)/.test(feed),
     '④ ⭐⭐⭐ 动画件全接（背景/滚动闸门/整块入场/按压回弹）');
  ok(/errorText = HongguoService\.message\(error\)/.test(feed) && /Label\("重试"/.test(feed),
     '④ ⭐⭐ 失败有中文提示 + 重试');
  const m1 = feed.split('seen.insert($0.id).inserted').join('true');
  ok(!/seen\.insert\(\$0\.id\)\.inserted/.test(m1),
     '④ 变异：不去重 ⇒ 会被去重那条抓住');
  const m2 = feed.split('guard gen == generation else { return }').join('');
  ok(!/guard gen == generation/.test(m2),
     '④ 变异：不丢旧响应 ⇒ 会被代数守卫那条抓住');

  // ── 代数守卫行为模拟：搜索↔推荐来回切，旧响应晚到 ──
  const sim = () => {
    let generation = 0, items = [], loading = false;
    const reload = () => { generation += 1; items = []; loading = true; return generation; };
    const land = (gen, page) => {
      if (gen !== generation) return false;          // 旧代丢弃
      items = items.concat(page); loading = false; return true;
    };
    const g1 = reload();                              // 推荐流出发
    const g2 = reload();                              // 用户立刻搜索 ⇒ 换代
    const stale = land(g1, ['旧推荐']);               // 推荐响应晚到
    const fresh = land(g2, ['搜索A']);
    return { stale, fresh, items, loading };
  };
  const r = sim();
  ok(r.stale === false && r.fresh === true && r.items.join() === '搜索A' && r.loading === false,
     '④ 模拟：旧代响应被丢弃，新代正常落地（列表不混频道）');
}

console.log('\n── ⑤ 详情 + 选集播放（HongguoSeriesView）──');
{
  ok(/async let s = HongguoService\.shared\.series\(seriesId\)/.test(detail)
     && /async let e = HongguoService\.shared\.episodes\(seriesId\)/.test(detail)
     && /try await \(s, e\)/.test(detail),
     '⑤ ⭐⭐⭐ 详情 + 第一页分集并行拉（首屏不串行等两个请求）');
  ok(/var seen = Set\(episodes\.map\(\\\.id\)\)/.test(detail)
     && /page\.items\.filter \{ seen\.insert\(\$0\.id\)\.inserted \}/.test(detail),
     '⑤ ⭐⭐⭐ 分集跨页去重（同款闪退坑）');
  ok(/guard hasMore, !loading, !cursor\.isEmpty else \{ return \}/.test(detail),
     '⑤ ⭐⭐ 分集续页守卫');
  ok(/guard ep\.playable else \{/.test(detail),
     '⑤ ⭐⭐⭐ 服务端禁播的集直接提示，不发解析请求');
  ok(/HongguoService\.bestStream\(r\.playback\)/.test(detail)
     && /该集受 DRM 保护，暂不支持播放/.test(detailRaw),
     '⑤ ⭐⭐⭐ 全加密 ⇒ 明确 DRM 提示（不硬塞播放器黑屏）');
  ok(/player\.replaceCurrentItem\(with: AVPlayerItem\(url: url\)\)/.test(detail)
     && /player\.play\(\)/.test(detail),
     '⑤ ⭐⭐ AVPlayer 播放（每次点播重新 resolve ⇒ 不吃过期签名 URL）');
  ok(/AVPlayerItem\.didPlayToEndTimeNotification/.test(detail) && /playNext\(\)/.test(detail),
     '⑤ ⭐⭐ 播完自动下一集（iOS 26 SDK 新名，旧全局名已改名 ⇒ CI build936 实证）');
  const m0 = detail.split('AVPlayerItem.didPlayToEndTimeNotification').join('AVPlayerItemDidPlayToEndTimeNotification');
  ok(!/AVPlayerItem\.didPlayToEndTimeNotification/.test(m0),
     '⑤ 变异：退回旧通知名 ⇒ 会被上面那条抓住（iOS 26 SDK 编译错）');
  ok(/idx \+ 1 < episodes\.count/.test(detail),
     '⑤ ⭐ 最后一集不越界');
  ok(/player\.pause\(\)/.test(detail) && /showPlayer = false/.test(detail),
     '⑤ ⭐⭐ 关播放器暂停（不许后台出声）');
  ok(/guard resolving == nil else \{ return \}/.test(detail),
     '⑤ ⭐ 解析中不许连点（并发 resolve 浪费匿名额度）');
  ok(/PageBackdrop\(\)/.test(detail) && /\.motionScrollGate\(\)/.test(detail)
     && /\.blockAppear\(seriesId\)/.test(detail),
     '⑤ ⭐⭐ 动画件全接');
  const m1 = detail.split('guard ep.playable else {').join('if false {');
  ok(!/guard ep\.playable/.test(m1),
     '⑤ 变异：不挡禁播集 ⇒ 会被 playable 那条抓住');
  const m2 = detail.split('player.pause()').join('');
  ok(!/player\.pause\(\)/.test(m2),
     '⑤ 变异：关播放器不暂停 ⇒ 会被暂停那条抓住');

  // ── 自动续集行为模拟 ──
  const nextOf = (episodes, playing) => {
    const idx = episodes.findIndex(e => e.number === playing);
    return (idx >= 0 && idx + 1 < episodes.length) ? episodes[idx + 1].number : null;
  };
  const eps = [{ number: 1 }, { number: 2 }, { number: 3 }];
  ok(nextOf(eps, 1) === 2 && nextOf(eps, 2) === 3, '⑤ 模拟：播完 1→2、2→3');
  ok(nextOf(eps, 3) === null, '⑤ 模拟：最后一集不续（不越界）');
  ok(nextOf(eps, 9) === null, '⑤ 模拟：当前集不在已加载范围 ⇒ 不瞎续');
}

console.log('\n── ⑥ 通则（新文件不许踩老坑）──');
{
  for (const [name, raw] of [['HongguoService', svcRaw], ['HongguoView', feedRaw], ['HongguoSeriesView', detailRaw]]) {
    ok(!/\btry!|\bas!|\.unsafelyUnwrapped/.test(raw), `⑥ ${name} 无强解包`);
    ok(!/\.fileImporter\s*\(/.test(strip(raw)), `⑥ ${name} 不用 .fileImporter（真机点不开的老坑）`);
    ok(!/supportedInterfaceOrientations|shouldAutorotate|requestGeometryUpdate/.test(raw),
       `⑥ ${name} 不私加转向控制`);
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);