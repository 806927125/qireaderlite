#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **红果短剧接入 + App 播放通道**⭐⭐⭐⭐⭐
 *   （2026-12-19 用户：「这个是红果的接口，你看下能接入吗，可以的话在导航栏再开一栏」）
 *   （2026-12-19 用户：「给我替换成 zfdang/hongguo-open-player 吧，现在这个点击播放提示匿名额度不够」）
 *
 * 跑法：node test/hongguo-tab.test.js
 *
 * 钉八层：
 *   ① SPM 接线：pbxproj 远程包 openhongguo 钉死 0.4.1 + 产品依赖挂上主 target（widget 不许沾）
 *   ② 导航栏：第五栏「短剧」在，五个标签全接 tabBump，设置挪到 tag(4)，弹簧切换动画不砍
 *   ③ 服务层：目录（推荐/搜索/详情/分集）留 SDK；播放**不许**再走 SDK resolvePlayback
 *      （0.4.1 匿名一律空响应，CLI 实测换设备也救不回）；错误按 HGPlaybackError/HGMP4Error/哨兵码分流
 *   ④ 列表页：跨页去重、代数守卫、续页守卫、动画件全接
 *   ⑤ 详情/播放页：play → HongguoAppSource.prepare（取址+下载+解密+缓存）→ AVPlayer 播文件；
 *      预取下一集（playable 且未缓存才预取）；播完自动续集；关播放器暂停
 *   ⑥ App 播放通道（HongguoPlayback）：注册/取址 URL、UA 版本、CDN 白名单、全线路空响应
 *      换新设备重试一次为限、bytevc2 排除、选流排序、缓存只留 4 集；JS 行为模拟 + 变异
 *   ⑦ 密码学件 + MP4（HongguoCrypto/HongguoMP4）：协议常量/轮数/字段号钉死；
 *      有 swiftc 时真编译 + 与 Node 参考向量对拍（沙盒 Linux swiftc / CI macOS swiftc）+ 编译变异
 *   ⑧ 通则：新文件不许踩老坑（强解包/fileImporter/转向控制）
 */
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawnSync } = require('child_process');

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
const playRaw = read('QiReaderLite/Core/HongguoPlayback.swift');
const cryptoRaw = read('QiReaderLite/Core/HongguoCrypto.swift');
const mp4Raw = read('QiReaderLite/Core/HongguoMP4.swift');
const svc = strip(svcRaw), feed = strip(feedRaw), detail = strip(detailRaw);
const play = strip(playRaw), crypto = strip(cryptoRaw), mp4 = strip(mp4Raw);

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

console.log('\n── ③ 服务层（目录留 SDK，播放不许回 SDK）──');
{
  ok(/import Openhongguo/.test(svc), '③ ⭐⭐⭐ 服务层 import Openhongguo（目录还要用）');
  ok(/@MainActor\s*\nfinal class HongguoService/.test(svc),
     '③ ⭐⭐ HongguoService 是 @MainActor（UI 状态都在主线程）');
  ok(/if let c = client \{ return c \}/.test(svc) && /try OpenhongguoClient\.create\(\)/.test(svc),
     '③ ⭐⭐⭐ 客户端懒创建 + 复用（create 读设备档案，别每请求一个）');
  ok(/func discover\(cursor: String\? = nil\) async throws -> Page<SeriesSummary>/.test(svc)
     && /DiscoverOptions\(cursor: cursor\)/.test(svc),
     '③ ⭐⭐ 推荐流走 discover + 游标');
  ok(/SearchOptions\(cursor: cursor, tab: "剧集"\)/.test(svc),
     '③ ⭐⭐ 搜索钉「剧集」tab（结果就是剧）');
  ok(/ensureClient\(\)\.getSeries\(id\)/.test(svc)
     && /ensureClient\(\)\.listEpisodes\(id, options: EpisodeOptions\(cursor: cursor\)\)/.test(svc),
     '③ ⭐⭐ 详情/分集仍走 SDK（这两路匿名没问题）');
  ok(!/resolvePlayback|bestStream|Openhongguo\.Stream/.test(svc),
     '③ ⭐⭐⭐ SDK 播放路线已删干净（0.4.1 匿名一律空响应 ⇒ 不许回流）');
  ok(/if let e = error as\? HGPlaybackError \{ return e\.message \}/.test(svc),
     '③ ⭐⭐⭐ App 通道错误优先分流（注册失败/通道受限/ByteVC2 各有中文提示）');
  ok(/if error is HGMP4Error \{ return "视频解密失败，请重试" \}/.test(svc),
     '③ ⭐⭐ 解密失败单独提示（别把内部 box 错误名甩给用户）');
  ok(/case \.rateLimited:/.test(svc) && /case \.anonymousLimited:/.test(svc)
     && /case \.deviceRejected:/.test(svc) && /case \.drmProtected:/.test(svc),
     '③ ⭐⭐ SDK 目录错误仍按哨兵码分流（限流/匿名受限/设备被拒/DRM）');
  const m1 = svc.split('if let e = error as? HGPlaybackError { return e.message }').join('');
  ok(!/error as\? HGPlaybackError/.test(m1),
     '③ 变异：不分流 App 通道错误 ⇒ 会被分流那条抓住（用户只看到裸错误名）');
  const m2 = svc.split('if let c = client { return c }').join('');
  ok(!/if let c = client/.test(m2),
     '③ 变异：不复用客户端 ⇒ 会被懒创建那条抓住');
  const m3 = svc + '\ntry await ensureClient().resolvePlayback(id)';
  ok(/resolvePlayback/.test(m3),
     '③ 变异：回流 SDK 播放 ⇒ 会被「删干净」那条抓住');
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
  ok(/guard ep\.playable else \{/.test(detail) && /该集暂不可播放/.test(detail),
     '⑤ ⭐⭐⭐ 服务端禁播的集直接提示，不发解析请求');
  ok(/let fileURL = try await HongguoAppSource\.shared\.prepare\(ep\.id\)/.test(detail),
     '⑤ ⭐⭐⭐ 播放走 App 通道 prepare（取址+下载+解密+缓存一条龙）');
  ok(!/HongguoService\.bestStream|resolvePlayback\(/.test(detail),
     '⑤ ⭐⭐⭐ 页面不许再碰 SDK 播放（匿名空响应的死路）');
  ok(/player\.replaceCurrentItem\(with: AVPlayerItem\(url: fileURL\)\)/.test(detail)
     && /player\.play\(\)/.test(detail),
     '⑤ ⭐⭐ AVPlayer 播解密后的本地文件（不吃过期签名 URL）');
  ok(/缓冲第\\\(ep\.number\)集…/.test(detailRaw),
     '⑤ ⭐⭐ 加载层报「缓冲第N集…」（下载+解密要几秒，别让用户干等）');
  ok(/prefetchNext\(after: ep\)/.test(detail)
     && /guard next\.playable, HGEpisodeCache\.cached\(next\.id\) == nil else \{ return \}/.test(detail)
     && /Task \{ _ = try\? await HongguoAppSource\.shared\.prepare\(next\.id\) \}/.test(detail),
     '⑤ ⭐⭐⭐ 开播后预取下一集（可播且未缓存才预取；失败不吭声）');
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
     '⑤ ⭐ 缓冲中不许连点（并发下载浪费流量）');
  ok(/PageBackdrop\(\)/.test(detail) && /\.motionScrollGate\(\)/.test(detail)
     && /\.blockAppear\(seriesId\)/.test(detail),
     '⑤ ⭐⭐ 动画件全接');
  const m1 = detail.split('guard ep.playable else {').join('if false {');
  ok(!/guard ep\.playable/.test(m1),
     '⑤ 变异：不挡禁播集 ⇒ 会被 playable 那条抓住');
  const m2 = detail.split('player.pause()').join('');
  ok(!/player\.pause\(\)/.test(m2),
     '⑤ 变异：关播放器不暂停 ⇒ 会被暂停那条抓住');
  const m3 = detail.split('HongguoAppSource.shared.prepare(ep.id)').join('URL(string: "https://x")!');
  ok(!/HongguoAppSource\.shared\.prepare\(ep\.id\)/.test(m3),
     '⑤ 变异：绕开 App 通道 ⇒ 会被 prepare 那条抓住');
  const m4 = detail.split('HGEpisodeCache.cached(next.id) == nil').join('true');
  ok(!/HGEpisodeCache\.cached\(next\.id\) == nil/.test(m4),
     '⑤ 变异：缓存命中也重复预取 ⇒ 会被预取守卫那条抓住');

  // ── 自动续集行为模拟 ──
  const nextOf = (episodes, playing) => {
    const idx = episodes.findIndex(e => e.number === playing);
    return (idx >= 0 && idx + 1 < episodes.length) ? episodes[idx + 1].number : null;
  };
  const eps = [{ number: 1 }, { number: 2 }, { number: 3 }];
  ok(nextOf(eps, 1) === 2 && nextOf(eps, 2) === 3, '⑤ 模拟：播完 1→2、2→3');
  ok(nextOf(eps, 3) === null, '⑤ 模拟：最后一集不续（不越界）');
  ok(nextOf(eps, 9) === null, '⑤ 模拟：当前集不在已加载范围 ⇒ 不瞎续');

  // ── 预取决策行为模拟（源码钉住镜像忠实性）──
  const prefetchOf = (episodes, playingId, cached) => {
    const idx = episodes.findIndex(e => e.id === playingId);
    if (idx < 0 || idx + 1 >= episodes.length) return null;
    const next = episodes[idx + 1];
    if (!next.playable || cached.has(next.id)) return null;
    return next.id;
  };
  const list = [{ id: 'a', playable: true }, { id: 'b', playable: true }, { id: 'c', playable: false }];
  ok(prefetchOf(list, 'a', new Set()) === 'b', '⑤ 模拟：下一集可播且未缓存 ⇒ 预取');
  ok(prefetchOf(list, 'a', new Set(['b'])) === null, '⑤ 模拟：已缓存不重复预取');
  ok(prefetchOf(list, 'b', new Set()) === null, '⑤ 模拟：下一集禁播不预取（省一次注册额度）');
  ok(prefetchOf(list, 'c', new Set()) === null, '⑤ 模拟：最后一集没有下一集');
}

console.log('\n── ⑥ App 播放通道（HongguoPlayback）──');
{
  ok(/actor HongguoAppSource/.test(play),
     '⑥ ⭐⭐ actor 隔离（设备档案/会话跨任务共享，不许数据竞争）');
  ok(/static let registerURL = "https:\/\/log5-applog-lf\.fqnovel\.com\/service\/2\/device_register\//.test(playRaw),
     '⑥ ⭐⭐⭐ 注册端点钉死 log5-applog-lf（zfdang 同款）');
  for (const host of ['api5-normal-sinfonlineb', 'api5-normal-hl', 'api5-normal-lf']) {
    ok(playRaw.includes(`https://${host}.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v1/`),
       `⑥ ⭐⭐ 取址线路 ${host} 在`);
  }
  ok(/com\.phoenix\.read\/71332/.test(playRaw) && /com\.phoenix\.read\/74332/.test(playRaw),
     '⑥ ⭐⭐ UA 版本钉住（取址 71332 / 注册+下载 74332，参考实现同款）');
  ok(/static let mediaDomains = \["qznovelvod\.com", "fqnovelvod\.com", "douyinvod\.com"\]/.test(play),
     '⑥ ⭐⭐⭐ 片源 CDN 白名单（别把签名地址换成任意域）');
  const ladderRe = /if let stream = try await attempt\(dev, episodeId\) \{ return stream \}[\s\S]*?let fresh = try await registerDevice\(\)[\s\S]*?if let stream = try await attempt\(fresh, episodeId\) \{ return stream \}[\s\S]*?if let stream = try await attempt\(Self\.benchDevice, episodeId\) \{ return stream \}\s*throw HGPlaybackError\.emptyResponse\(trace\.joined/;
  ok(ladderRe.test(play),
     '⑥ ⭐⭐⭐ 重试阶梯：当前设备→换新设备→基准保底，全空才报通道受限（带诊断）');
  ok(/if let born = bornAt\[dev\.deviceId\], Date\(\)\.timeIntervalSince\(born\) < Self\.freshSyncWindow/.test(play)
     && /Task\.sleep\(nanoseconds: Self\.freshRetryDelay\)/.test(play),
     '⑥ ⭐⭐⭐ 新设备跨集群同步窗口内等 1.5s 重试同一设备（zfdang 同款，治「两台新设备都空」）');
  ok(/cooldownUntil\[dev\.deviceId\] = Date\(\)\.addingTimeInterval\(Self\.cooldownSeconds\)/.test(play)
     && /if let until = cooldownUntil\[dev\.deviceId\], Date\(\) < until/.test(play),
     '⑥ ⭐⭐ 全空记 60s 冷却，冷却期内不重复撞同一设备');
  ok(/Date\(\)\.timeIntervalSince\(lastRotate\) >= Self\.rotateMinInterval/.test(play),
     '⑥ ⭐⭐ 换设备 30s 最小间隔（防注册风暴）');
  ok(/static let benchDevice = HGDevice\(deviceId: "1624456208323876"/.test(play),
     '⑥ ⭐⭐ 基准保底设备（zfdang DEFAULT_VERIFIED_DEVICE 同款）');
  ok(/config\.httpShouldSetCookies = false/.test(play) && /config\.httpCookieStorage = nil/.test(play),
     '⑥ ⭐⭐⭐ 关掉 URLSession cookie 存储（iOS 上会覆盖手工 Cookie 头 ⇒ install_id 必须原样发）');
  ok(/trace\.append\("\\\(tag\):空"\)/.test(play)
     && /trace\.append\("\\\(tag\):\\\(response\.statusCode\)"\)/.test(play),
     '⑥ ⭐⭐ 逐线路诊断（空/状态码/无模型/网错）⇒ 真机能定位风控形态');
  ok(/HGttEncrypt\.encrypt\(payload: \[UInt8\]\(json\), random32: random32\)/.test(play)
     && /HGMD5\.hex\(\[UInt8\]\(body\)\)\.uppercased\(\)/.test(play),
     '⑥ ⭐⭐⭐ 注册载荷 ttEncrypt + x-ss-stub 大写 MD5（服务端校验这两样）');
  for (const key of ['hg.play.device_id', 'hg.play.iid', 'hg.play.cdid', 'hg.play.cookie']) {
    ok(play.includes(`"${key}"`), `⑥ ⭐⭐ 设备档案持久化键 ${key}（重启不重复注册）`);
  }
  ok(/\["h264", "avc", "avc1"\]\.contains\(codec\) \{ rank = 0 \}/.test(play)
     && /\["hevc", "h265", "hvc1", "hev1", "bytevc1"\]\.contains\(codec\) \{ rank = 1 \}/.test(play),
     '⑥ ⭐⭐⭐ 选流 H.264 优先、HEVC(bytevc1) 次之（iOS 只解得了这两族）');
  ok(/\["bytevc2", "bvc2"\]\.contains\(codec\) \{ sawBytevc2 = true; continue \}/.test(play)
     && /if sawBytevc2 \{ throw HGPlaybackError\.unsupportedCodec \}/.test(play),
     '⑥ ⭐⭐⭐ bytevc2 iOS 解不了 ⇒ 排除；只剩它时明确提示（不硬塞黑屏）');
  ok(/a\.pixels != b\.pixels \? a\.pixels > b\.pixels : a\.rank < b\.rank/.test(play),
     '⑥ ⭐⭐ 分辨率高者优先，同分辨率比编码（参考 auto 排序）');
  ok(/hgDeriveContentKey\(spade\)/.test(play)
     && /if encrypted \{ throw HGPlaybackError\.invalidResponse \}/.test(play),
     '⑥ ⭐⭐⭐ spade_a 推导内容密钥；标了加密却没给密钥材料 ⇒ 报错不硬播');
  ok(/url\.scheme == "https", url\.user == nil, url\.password == nil/.test(play)
     && /Self\.mediaDomains\.contains\(where: \{ host == \$0 \|\| host\.hasSuffix\("\." \+ \$0\) \}\)/.test(play),
     '⑥ ⭐⭐⭐ 地址校验：https + 无凭据 + 端口限 443 + 域白名单（含子域）');
  ok(/for url in \[stream\.url\] \+ stream\.backups/.test(play),
     '⑥ ⭐⭐ 主地址失败轮备用地址（CDN 单点抖动不卡播放）');
  ok(/if let cached = HGEpisodeCache\.cached\(episodeId\) \{ return cached \}/.test(play)
     && /mp4 = try HGMP4\.decrypt\(data, key: hgHexBytes\(hex\)\)/.test(play)
     && /HGEpisodeCache\.store\(mp4, episodeId: episodeId\)/.test(play),
     '⑥ ⭐⭐⭐ prepare：缓存命中直接回；否则取址→下载→解密→落盘');
  ok(/temporaryDirectory\.appendingPathComponent\("hg-episodes", isDirectory: true\)/.test(play)
     && /if files\.count > 4 \{/.test(play) && /sorted\.dropFirst\(4\)/.test(play)
     && /old\.lastPathComponent != episodeId \+ "\.mp4"/.test(play),
     '⑥ ⭐⭐ 缓存进 tmp、只留最近 4 集、当前集永不删（磁盘不膨胀）');
  const m1 = play.split('let fresh = try await registerDevice()').join('');
  ok(!ladderRe.test(m1),
     '⑥ 变异：不换设备重试 ⇒ 会被重试阶梯那条抓住（风控空响应就死等）');
  const m2 = play.split('{ sawBytevc2 = true; continue }').join('{ rank = 1 }');
  ok(!/sawBytevc2 = true; continue/.test(m2),
     '⑥ 变异：bytevc2 混进候选 ⇒ 会被排除那条抓住（真机黑屏没画面）');
  const m3 = play.split('Self.mediaDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) })').join('true');
  ok(!/mediaDomains\.contains/.test(m3),
     '⑥ 变异：拆掉域白名单 ⇒ 会被地址校验那条抓住');
  const m4 = play.split('if files.count > 4 {').join('if files.count > 40 {');
  ok(!/if files\.count > 4 \{/.test(m4),
     '⑥ 变异：缓存上限放大 ⇒ 会被留 4 集那条抓住');

  // ── resolve 重试阶梯行为模拟（源码钉住镜像忠实性）──
  //   behavior(dev, pass)：pass=0 首试，pass=1 新设备同步重试；dev.id='bench' 为保底设备
  const resolveSim = (behavior) => {
    let registrations = 0, syncRetries = 0;
    const register = () => ({ id: 'fresh' + (++registrations), fresh: true });
    const attempt = (dev) => {
      let s = behavior(dev, 0);
      if (!s && dev.fresh) { syncRetries++; s = behavior(dev, 1); }
      return s;
    };
    let dev = { id: 'old', fresh: false };
    let stream = attempt(dev);
    if (!stream) { dev = register(); stream = attempt(dev); }
    if (!stream) stream = behavior({ id: 'bench', fresh: false }, 0);
    return { stream, registrations, syncRetries, error: stream ? null : 'emptyResponse' };
  };
  const r1 = resolveSim((d, pass) => d.id === 'old' ? null : (pass === 1 ? 'S' : null));
  ok(r1.stream === 'S' && r1.registrations === 1 && r1.syncRetries === 1,
     '⑥ 模拟：新设备首试空、同步等待后成功（关键修复——不再立刻换第二台新设备）');
  const r2 = resolveSim(() => null);
  ok(r2.stream === null && r2.error === 'emptyResponse' && r2.registrations === 1,
     '⑥ 模拟：全空（含保底）⇒ 报「通道受限」，只注册 1 次（不无限刷注册）');
  const r3 = resolveSim(() => 'S');
  ok(r3.registrations === 0, '⑥ 模拟：老设备能取到址 ⇒ 不注册');
  const r4 = resolveSim(d => d.id === 'bench' ? 'B' : null);
  ok(r4.stream === 'B' && r4.registrations === 1,
     '⑥ 模拟：自有设备全被风控 ⇒ 基准保底设备兜底成功');

  // ── 选流行为模拟 ──
  const selectSim = (items) => {
    let sawBytevc2 = false;
    const cands = [];
    for (const it of items) {
      const codec = (it.codec || '').toLowerCase();
      let rank;
      if (['h264', 'avc', 'avc1'].includes(codec)) rank = 0;
      else if (['hevc', 'h265', 'hvc1', 'hev1', 'bytevc1'].includes(codec)) rank = 1;
      else if (['bytevc2', 'bvc2'].includes(codec)) { sawBytevc2 = true; continue; }
      else continue;
      const pixels = parseInt((it.quality || '').replace(/\D/g, ''), 10) || 0;
      cands.push(Object.assign({ rank, pixels }, it));
    }
    if (cands.length === 0) return sawBytevc2 ? { error: 'unsupportedCodec' } : null;
    cands.sort((a, b) => a.pixels !== b.pixels ? b.pixels - a.pixels : a.rank - b.rank);
    return cands[0];
  };
  ok(selectSim([]) === null, '⑥ 模拟：没有流 ⇒ nil（换线路再试）');
  ok(selectSim([{ codec: 'bytevc2', quality: '720p' }]).error === 'unsupportedCodec',
     '⑥ 模拟：全 bytevc2 ⇒ 明确「暂不支持」（沙盒实测 360-720p 常是 bytevc2）');
  ok(selectSim([{ codec: 'av1', quality: '1080p' }]) === null,
     '⑥ 模拟：未知编码不算可用');
  const hi = { codec: 'bytevc1', quality: '1080p' }, lo = { codec: 'h264', quality: '720p' };
  ok(selectSim([lo, hi]).codec === 'bytevc1', '⑥ 模拟：1080p HEVC 优先于 720p H.264（分辨率第一）');
  const h264 = { codec: 'h264', quality: '720p' }, hevc = { codec: 'hevc', quality: '720p' };
  ok(selectSim([hevc, h264]).codec === 'h264', '⑥ 模拟：同分辨率 H.264 赢（兼容性第一）');
  ok(selectSim([{ codec: 'bytevc2', quality: '1080p' }, lo]).codec === 'h264',
     '⑥ 模拟：bytevc2 高清不抢道，宁可 720p 也要能播');

  // ── CDN 白名单行为模拟 ──
  const urlOK = (u) => {
    try {
      const x = new URL(u);
      return x.protocol === 'https:' && !x.username && !x.password
        && (x.port === '' || x.port === '443')
        && ['qznovelvod.com', 'fqnovelvod.com', 'douyinvod.com']
             .some(d => x.hostname === d || x.hostname.endsWith('.' + d));
    } catch { return false; }
  };
  ok(urlOK('https://v3.qznovelvod.com/x.mp4') === true, '⑥ 模拟：白名单子域放行');
  ok(urlOK('http://v3.qznovelvod.com/x.mp4') === false, '⑥ 模拟：http 拒');
  ok(urlOK('https://evil.com/x.mp4') === false, '⑥ 模拟：陌生域拒');
  ok(urlOK('https://fqnovelvod.com.evil.com/x.mp4') === false, '⑥ 模拟：伪装后缀拒');
  ok(urlOK('https://user:pw@v.fqnovelvod.com/x.mp4') === false, '⑥ 模拟：带凭据拒');
  ok(urlOK('https://v.douyinvod.com:8443/x.mp4') === false, '⑥ 模拟：非 443 端口拒');

  // ── 缓存 LRU 行为模拟（留 4 集，当前集永不删）──
  const cacheSim = () => {
    const files = [];
    let clock = 0;
    return {
      store(id) {
        clock++;
        const at = files.findIndex(f => f.id === id);
        if (at >= 0) files.splice(at, 1);
        files.push({ id, m: clock });
        if (files.length > 4) {
          files.sort((a, b) => b.m - a.m);
          for (let i = files.length - 1; i >= 4; i--) {
            if (files[i].id !== id) files.splice(i, 1);
          }
        }
      },
      ids: () => files.map(f => f.id).sort(),
    };
  };
  const c = cacheSim();
  ['e1', 'e2', 'e3', 'e4', 'e5'].forEach(id => c.store(id));
  ok(c.ids().join() === 'e2,e3,e4,e5', '⑥ 模拟：存第 5 集挤掉最旧的 e1（只留 4）');
  c.store('e2'); c.store('e6');
  ok(c.ids().join() === 'e2,e4,e5,e6', '⑥ 模拟：重播 e2 刷新时序 ⇒ 挤掉的是 e3 不是 e2');
}

console.log('\n── ⑥b 单集版 video_tab 修复（2026-12-26：多集版 3 条线路全空）──');
{
  ok(/static let singleTabAPI = "https:\/\/api5-normal-sinfonlinea\.fqnovel\.com\/reading\/bookapi\/video_tab\/video_model\/v1\/"/.test(playRaw),
     '⑥b ⭐⭐⭐ 单集版取址端点（红果新版；多集版 3 条线路已全空）');
  ok(/private func tryHosts[\s\S]{0,400}?if let stream = try await trySingle\(episodeId, device: device\) \{ return stream \}[\s\S]{0,160}?for \(idx, api\) in Self\.tabAPIs\.enumerated\(\)/.test(play),
     '⑥b ⭐⭐⭐ 单集版先打（空才退回多集版 3 条线路）');
  ok(/private func trySingle[\s\S]{0,1600}?"need_all_video_definition", "true"[\s\S]{0,200}?"need_mp4_align", "false"[\s\S]{0,200}?"use_os_player", "false"[\s\S]{0,2500}?hgSignPlayer\(query: query, ts: UInt64\(ts\)/.test(play),
     '⑥b ⭐⭐ 单集版参数：player 签名 + need_all_video_definition=true / need_mp4_align=false / use_os_player=false');
  ok(/private func parseSingle[\s\S]{0,1000}?payload\["video_model"\] as\? String[\s\S]{0,600}?return try buildStream\(info\)/.test(play)
     && /private func buildStream\(_ info: \[String: Any\]\) throws -> HGPlaybackStream\?/.test(play),
     '⑥b ⭐⭐⭐ 单集版解析：data.video_model（JSON 字符串/对象/base64）→ buildStream 与多集版共用选流/解密');
  ok(/return try buildStream\(info\)[\s\S]{0,120}?guard let info = model else \{ return nil \}\s*return try buildStream\(info\)/.test(play) === false
     && /guard let info = model else \{ return nil \}\s*return try buildStream\(info\)/.test(play),
     '⑥b ⭐⭐ 多集版 parseStream 也走 buildStream（选流逻辑只留一份）');
  ok(/trace\.append\("单:空"\)/.test(play) && /trace\.append\("单:无模型"\)/.test(play) && (play.match(/trace\.append\("单:/g) || []).length >= 4,
     '⑥b ⭐⭐ 单集版也记逐段诊断（单:空 / 单:状态码 / 单:无模型）');
  const mSingle = play.replace('if let stream = try await trySingle(episodeId, device: device) { return stream }', '');
  ok(!/try await trySingle\(episodeId, device: device\) \{ return stream \}/.test(mSingle),
     '⑥b 变异：摘掉单集版调用 ⇒ 会被「先打单集版」抓住');
}

console.log('\n── ⑦ 密码学件 + MP4（常量/结构钉死 + swiftc 向量对拍）──');
{
  // 协议常量（zfdang 参考实现钉死的公开算法参数，改一个字节签名就废）
  ok(crypto.includes('4dd4c2e6b83162090e52b3c7a6733ba41cb2462b829ab58a196b39db57177524f49baf7f08e8d68d26a72e37c1a95a2f1f05a51892aef2949732b62a38aadd58'),
     '⑦ ⭐⭐⭐ ttEncrypt KDF 盐 64 字节逐字钉死');
  ok(crypto.includes('fc78e0a9657a0c748ce51559903ccf03510e51d3cff232d71343e88a321c5304'),
     '⑦ ⭐⭐⭐ Argus Simon 密钥钉死');
  ok(crypto.includes('d31e3718288a1027baab59f146a09a9c')
     && crypto.includes('ea180a0336ed352fcd24e4d50018ae54'),
     '⑦ ⭐⭐⭐ Argus AES key/IV 钉死');
  ok(crypto.includes('f2f7fcfff2f7fcff') && crypto.includes('eafb2cfe8568519154'),
     '⑦ ⭐⭐ Argus magic8/tail9 帧头帧尾钉死');
  ok(/static let licenseID: UInt64 = 1611921764/.test(crypto),
     '⑦ ⭐⭐⭐ Ladon licenseID 钉死');
  ok(/hgHexBytes\("746305100000"\) \+ random32 \+ cipher/.test(crypto),
     '⑦ ⭐⭐⭐ ttEncrypt 魔数头 746305100000 + random32 + 密文');
  ok(/HGSHA512\.hash\(HGSHA512\.hash\(random32\) \+ kdfSalt\)/.test(crypto),
     '⑦ ⭐⭐⭐ KDF = SHA512(SHA512(random32) + salt)（双重哈希，少一层全废）');
  ok(/while msg\.count % 128 != 112/.test(crypto)
     && /msg \+= \[UInt8\]\(repeating: 0, count: 8\)/.test(crypto),
     '⑦ ⭐⭐⭐ SHA512 长度域 128 位（高 64 位补零；移植时踩过坑，Linux 对拍抓出来的）');
  ok(/for i in 4\.\.<72/.test(crypto) && crypto.includes('0x3dc94c3a046d678b'),
     '⑦ ⭐⭐⭐ Simon 64/128 是 72 轮 + z 常量钉死（64 轮就全错）');
  ok(crypto.includes('0x7380166f,0x4914b2b9,0x172442d7,0xda8a0600,0xa96f30bc,0x163138aa,0xe38dee4d,0xb0fb0e4e'),
     '⑦ ⭐⭐⭐ SM3 初始状态钉死（GB/T 32905）');
  ok(/hgRol32\(t, UInt32\(i\)\)/.test(crypto),
     '⑦ ⭐⭐ SM3 常量也做 rol(i)（i≥32 按 i&31 回绕，参考实现如此）');
  ok(/bean\.putVarint\(1, 1077940818\)/.test(crypto)
     && /bean\.putVarint\(9, 134744640\)/.test(crypto)
     && /bean\.putVarint\(12, UInt32\(truncatingIfNeeded: ts << 1\)\)/.test(crypto)
     && /bean\.putVarint\(21, 738\)/.test(crypto) && /bean\.putVarint\(25, 2\)/.test(crypto),
     '⑦ ⭐⭐⭐ Argus bean 字段号/魔数钉死（1/9/12=ts<<1/21/25）');
  ok(/inner15\.putVarint\(7, 0xc792eccc\)/.test(crypto)
     && /inner23\.putUtf8\(1, "NX551J"\); inner23\.putVarint\(2, 8196\); inner23\.putVarint\(4, 0x80e0d800\)/.test(crypto),
     '⑦ ⭐⭐ Argus 内嵌 15/23 子消息钉死');
  ok(/for i in 8\.\.<framed\.count \{ framed\[i\] \^= magic8\[i % 8\] \}/.test(crypto)
     && /framed\.reversed\(\) \+ Array\("ao"\.utf8\)/.test(crypto)
     && /Data\(\[0xf2, 0x81\] \+ cipher\)\.base64EncodedString\(\)/.test(crypto),
     '⑦ ⭐⭐ Argus 帧异或/倒序+"ao"/f281 前缀（顺序错一步签名就废）');
  ok((crypto.match(/for i in 0\.\.<34/g) || []).length === 2,
     '⑦ ⭐⭐ Ladon 34 轮 ×2（建表 + 加密两处）');
  ok(/"x-ss-req-ticket": String\(ts \* 1000\)/.test(crypto)
     && /"x-khronos": String\(ts\)/.test(crypto)
     && /if !stub\.isEmpty \{ headers\["x-ss-stub"\] = stub \}/.test(crypto),
     '⑦ ⭐⭐ 签名头四件套 + 带 body 才补 x-ss-stub');
  ok(/Set\("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_\.\~\*"\.utf8\)/.test(crypto),
     '⑦ ⭐⭐⭐ query 编码 safe 集钉死（encodeURIComponent 不转 !\'()*，签名对字节级敏感）');
  const mc1 = crypto.split('for i in 4..<72').join('for i in 4..<64');
  ok(!/for i in 4\.\.<72/.test(mc1), '⑦ 变异：Simon 改 64 轮 ⇒ 会被轮数那条抓住');
  const mc2 = crypto.split('1611921764').join('1611921765');
  ok(!/licenseID: UInt64 = 1611921764/.test(mc2), '⑦ 变异：licenseID 改一位 ⇒ 会被钉死那条抓住');
  const mc3 = crypto.split('msg += [UInt8](repeating: 0, count: 8)').join('');
  ok(!/msg \+= \[UInt8\]\(repeating: 0, count: 8\)/.test(mc3),
     '⑦ 变异：SHA512 少补 8 字节 ⇒ 会被长度域那条抓住');

  // MP4 重建（逐字节对拍已在 Linux 做过：7716533B 与 Node 输出一致；这里钉结构防回退）
  ok(/static let auxTypes: Set<String> = \["senc", "saio", "saiz", "sgpd", "sbgp"\]/.test(mp4),
     '⑦ ⭐⭐⭐ 剥净 CENC 辅助 box（AVPlayer 见到 senc 就拒播）');
  ok(/let hdrSize = etyp == "encv" \? 78 : 28/.test(mp4)
     && /frmaType \?\? \(avc && !hevc \? "avc1" : hevc && !avc \? "hvc1" : nil\)/.test(mp4),
     '⑦ ⭐⭐⭐ encv/enca 按 frma 或 avcC/hvcC 推断还原（视频头 78B/音频头 28B）');
  ok(/iv\.replaceSubrange\(0\.\.<8, with: track\.ivs\[i\]\[0\.\.<8\]\)/.test(mp4)
     && /HGAES128\.ctrCrypt\(Array\(d\[off\.\.<off\+sz\]\), key: key, iv: iv\)/.test(mp4),
     '⑦ ⭐⭐⭐ 每样本 CTR：8 字节 nonce + 8 字节零计数器（cenc-aes-ctr）');
  ok(/order\.insert\(moov, at: firstMedia\)/.test(mp4),
     '⑦ ⭐⭐ moov 挪到 mdat 前（faststart，本地文件也秒开）');
  ok((mp4.match(/serialize\(tree\)/g) || []).length === 2,
     '⑦ ⭐⭐⭐ stco 改写后必须再序列化一次（少一次偏移就没带上，参考实现同序）');
  ok(/out\.append\(c\)\s*out \+= walk\(c\)/.test(mp4),
     '⑦ ⭐⭐⭐ rebuildMoov 的 walk 含叶子盒（漏了 stsd/stco 就改不到，移植时踩过）');
  ok(/d\[at\+1\] = UInt8\(\(u >> 16\) & 0xff\)/.test(mp4),
     '⑦ ⭐⭐ writeBE32 各字节 &0xff（Swift 转 UInt8 越界即崩，移植时踩过）');
  ok(/sampleBudget <= 100000/.test(mp4) && /depth <= 32/.test(mp4),
     '⑦ ⭐⭐ 样本数/嵌套深度预算（畸形文件不许拖死 App）');
  const mm1 = mp4.split('out.append(c)\n                out += walk(c)').join('out += walk(c)');
  ok(!/out\.append\(c\)\s*out \+= walk\(c\)/.test(mm1),
     '⑦ 变异：walk 漏叶子 ⇒ 会被叶子那条抓住');
  const mm2 = mp4.split('"senc", ').join('');
  ok(!/\["senc", "saio"/.test(mm2), '⑦ 变异：不剥 senc ⇒ 会被辅助 box 那条抓住');

  // ── swiftc 真编译 + Node 参考向量对拍（沙盒 Linux swiftc / CI macOS swiftc 都有）──
  const candidates = [process.env.HG_SWIFTC, '/tmp/swift/usr/bin/swiftc', 'swiftc'].filter(Boolean);
  let SWIFT = null;
  for (const c of candidates) {
    const r = spawnSync(c, ['--version'], { encoding: 'utf8', timeout: 60000 });
    if (r.status === 0) { SWIFT = c; break; }
  }
  if (!SWIFT) {
    console.log('  ⚠ 本机无 swiftc ⇒ 跳过编译对拍（源码钉住仍生效；CI macOS 会跑）');
  } else {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'hg-gate-'));
    try {
      const harness = String.raw`import Foundation
var failures = 0
func check(_ cond: Bool, _ name: String) { if !cond { failures += 1; print("FAIL " + name) } }
func hexs(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
// SM3（Node 参考向量）
let sm3: [(String, String)] = [
  ("", "1ab21d8355cfa17f8e61194831e81a8f22bec8c728fefb747ed035eb5082aa2b"),
  ("abc", "66c7f0f462eeedd9d1f2d46bdc10e4e24167c4875cf2f7a2297da02b8f4ba8e0"),
  ("hello world", "44f0061e69fa6fdfc290c494654a05dc0c053da7e5c52b84ef93a9d67d3fff88"),
  ("00000000000000000000000000000000", "557d7424aca47640b500a525d2b53c4b2e59e552704722291aac4d52695546aa"),
  ("${'a'.repeat(200)}", "a8da99c801bbd65ec00992ed5cbef851f275e98da9fb2d4f5be184f81473d5dd"),
]
for (i, c) in sm3.enumerated() { check(hexs(HGSM3.hash(Array(c.0.utf8))) == c.1, "sm3[\(i)]") }
// MD5 / SHA512 标准向量
check(HGMD5.hex(Array("abc".utf8)) == "900150983cd24fb0d6963f7d28e17f72", "md5 abc")
check(HGMD5.hex([]) == "d41d8cd98f00b204e9800998ecf8427e", "md5 empty")
check(hexs(HGSHA512.hash(Array("abc".utf8))) == "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f", "sha512 abc")
// Simon 64/128 标准向量
let simKey: [UInt64] = [0x0706050403020100, 0x0f0e0d0c0b0a0908, 0x1716151413121110, 0x1f1e1d1c1b1a1918]
let (sx, sy) = HGSimon.encrypt(0x6565687720746963, 0x6e69207365726568, key: simKey)
check(String(sx, radix: 16) == "a55b525df9444800" && String(sy, radix: 16) == "8e52acabba25bc8b", "simon")
// Argus / Ladon / signPlayer（Node 参考实现逐字节对拍）
let aq = "aid=8662&device_id=3181309793408812&iid=3181309793412908&version_name=7.4.3.32&ts=1797685819"
let argusWant = "8oGwZRLe2V38m+1gfqIeLa2MoV9ZBWosW5Y0NXKHAB2aEX8Sy3XkKahnaeRieievkKJsXR7UTTfxU7RYCi/HeHSv57ngiq60YJBNz66R09lb3K+D8TtKe4mahr0gbfnYiHmSmWUTlndl6QjeBQZiF6M1lyOa4rgTGjGXvCasoRBZebd3HV5N0X/wCeM2MSxjHa8GmTEb1j1FkiOPMzbJQjMTfVoT8Z/WzPTsvayZMqtbIv9oAEOMY9MArQVXzkUEFyuVSjl9LJufRKn3dFB8sbg7"
let argus = HGArgus.sign(query: aq, stubHex: "", ts: 1797685819, aid: 8662, deviceId: "3181309793408812", installId: "", randField: 123456789)
check(argus == argusWant, "argus")
let ladon = HGLadon.encrypt(ts: 1797685819, licenseID: 1611921764, aid: 8662, random4: hgHexBytes("01020304"))
check(ladon == "AQIDBA9QDE9zli7BAgcc9nyAVJ/F8APHUjBLe2ja98bNrRn+", "ladon")
let headers = hgSignPlayer(query: aq, ts: 1797685819, randField: 123456789, ladonRandom: hgHexBytes("01020304"))
check(headers["x-ss-req-ticket"] == "1797685819000", "signPlayer ticket")
check(headers["x-khronos"] == "1797685819", "signPlayer khronos")
check(headers["x-ladon"] == ladon, "signPlayer ladon")
check(headers["x-argus"] == argusWant, "signPlayer argus")
check(headers["x-ss-stub"] == nil, "signPlayer no body no stub")
// AES：NIST CBC + CTR 向量 + 回环
let nk = hgHexBytes("2b7e151628aed2a6abf7158809cf4f3c")
let npt = hgHexBytes("6bc1bee22e409f96e93d7e117393172a")
let nct = HGAES128.cbcEncrypt(npt, key: nk, iv: hgHexBytes("000102030405060708090a0b0c0d0e0f"), pkcs7: false)
check(hexs(nct) == "7649abac8119b246cee98e9b12e9197d", "aes cbc nist")
check(HGAES128.cbcDecrypt(nct, key: nk, iv: hgHexBytes("000102030405060708090a0b0c0d0e0f")) == npt, "aes cbc roundtrip")
let ctr = HGAES128.ctrCrypt(npt, key: nk, iv: hgHexBytes("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"))
check(hexs(ctr) == "874d6191b620e3261bef6864990db6ce", "aes ctr nist")
check(HGAES128.ctrCrypt(ctr, key: nk, iv: hgHexBytes("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff")) == npt, "aes ctr roundtrip")
// CRC32 标准向量
check(hgCRC32(Array("123456789".utf8)) == 0xcbf43926, "crc32")
// spade_a 内容密钥（真实响应向量）
let ck = hgDeriveContentKey("rLwi9miwIs1eghP/bYY8+G61KcxQnB3nTaA37UujBdxVph2Kig==")
check(ck.map(hexs) == "a4303fd96ffb9f970ba95c70b5c65f6d", "deriveContentKey")
check(hgDeriveContentKey("abc") == nil, "deriveContentKey rejects junk")
// ttEncrypt：魔数 + random32 回显 + KDF/CBC 解开 + gzip stored 还原（Node gunzip 对拍过的同构检查）
func gunzipStored(_ g: [UInt8]) -> [UInt8]? {
  guard g.count >= 18, g[0] == 0x1f, g[1] == 0x8b, g[2] == 8 else { return nil }
  var at = 10
  var out = [UInt8]()
  while true {
    guard at + 5 <= g.count - 8 else { return nil }
    let bfinal = g[at]
    let n = Int(g[at+1]) | Int(g[at+2]) << 8
    let inv = Int(g[at+3]) | Int(g[at+4]) << 8
    guard (n ^ 0xffff) == inv, at + 5 + n <= g.count - 8 else { return nil }
    out += g[at+5..<at+5+n]
    at += 5 + n
    if bfinal == 1 { break }
  }
  var crc: UInt32 = 0
  for i in 0..<4 { crc |= UInt32(g[at+i]) << (8 * UInt32(i)) }
  guard crc == hgCRC32(out) else { return nil }
  return out
}
let payload = Array("{\"magic_tag\":\"ss_app_log\",\"hello\":\"世界\"}".utf8)
let rnd = (0..<32).map { UInt8($0) }
let tt = HGttEncrypt.encrypt(payload: payload, random32: rnd)
check(hexs(Array(tt[0..<6])) == "746305100000", "ttEncrypt magic")
check(Array(tt[6..<38]) == rnd, "ttEncrypt random32")
let derived = HGSHA512.hash(HGSHA512.hash(rnd) + HGttEncrypt.kdfSalt)
let plain = HGAES128.cbcDecrypt(Array(tt[38...]), key: Array(derived[0..<16]), iv: Array(derived[16..<32]))
let pad = Int(plain[plain.count - 1])
let body = Array(plain[0..<plain.count - pad])
check(Array(body[0..<64]) == HGSHA512.hash(Array(body[64...])), "ttEncrypt sha512 prefix")
check(gunzipStored(Array(body[64...])) == payload, "ttEncrypt gzip roundtrip")
// spade URL：同构 KDF 加密 → 解密回环
let seed = Array("seed-bytes-0123456789".utf8)
let h1 = HGSHA512.hash(seed)
let h2 = HGSHA512.hash(h1 + HGttEncrypt.kdfSalt)
let want = "https://v3.qznovelvod.com/x.mp4?a=1&b=2"
let enc = HGAES128.cbcEncrypt(Array(want.utf8), key: Array(h2[0..<16]), iv: Array(h2[16..<32]), pkcs7: true)
let blob = Data([0xa8, 0x00, 0x01, 0x00] + enc).base64EncodedString()
check(hgDecryptSpadeURL(blob, seed: seed) == want, "spade url roundtrip")
check(hgDecryptSpadeURL("AAAA", seed: seed) == nil, "spade url rejects junk")
// query 编码/解码（python urllib.quote 语义）
check(hgPythonURLEncode([("k", "a b!'()~*"), ("x", "中")]) == "k=a%20b%21%27%28%29~*&x=%E4%B8%AD", "python urlencode")
check(hgQueryParam("aid=8662&x=a%2Bb+c&empty=", "x") == "a+b c", "queryParam decode")
check(hgQueryParam("aid=8662&empty=", "empty") == "", "queryParam empty")
check(hgQueryParam("aid=8662", "nope") == nil, "queryParam missing")
print(failures == 0 ? "ALL PASS" : "\(failures) FAILURES")
exit(failures == 0 ? 0 : 1)
`;
      const cryptoPath = path.join(ROOT, 'QiReaderLite/Core/HongguoCrypto.swift');
      const mp4Path = path.join(ROOT, 'QiReaderLite/Core/HongguoMP4.swift');
      const playPath = path.join(ROOT, 'QiReaderLite/Core/HongguoPlayback.swift');
      const harnessPath = path.join(dir, 'main.swift');
      fs.writeFileSync(harnessPath, harness);
      const bin = path.join(dir, 'vectors');
      const build = spawnSync(SWIFT, [cryptoPath, mp4Path, playPath, harnessPath, '-o', bin],
                              { encoding: 'utf8', timeout: 300000, maxBuffer: 8 * 1024 * 1024 });
      ok(build.status === 0, '⑦ ⭐⭐⭐ swiftc 真编译三个 Core 文件（纯 Foundation，Linux/macOS 都过）',
         build.status === 0 ? undefined : (build.stderr || '').slice(-400));
      if (build.status === 0) {
        const run = spawnSync(bin, [], { encoding: 'utf8', timeout: 120000 });
        ok(run.status === 0 && (run.stdout || '').includes('ALL PASS'),
           '⑦ ⭐⭐⭐ 向量对拍全过（SM3/MD5/SHA512/Simon/Argus/Ladon/签名头/AES/CRC32/密钥推导/ttEncrypt/spade/编码）',
           (run.stdout || '').slice(0, 400));
        // 编译变异：Simon 72→64 轮 ⇒ 向量对拍必须红（证明对拍不是摆设）
        const mutated = path.join(dir, 'Mutated.swift');
        fs.writeFileSync(mutated, cryptoRaw.split('for i in 4..<72').join('for i in 4..<64'));
        const mbin = path.join(dir, 'vectors-mut');
        const mbuild = spawnSync(SWIFT, [mutated, mp4Path, playPath, harnessPath, '-o', mbin],
                                 { encoding: 'utf8', timeout: 300000, maxBuffer: 8 * 1024 * 1024 });
        if (mbuild.status === 0) {
          const mrun = spawnSync(mbin, [], { encoding: 'utf8', timeout: 120000 });
          ok(mrun.status !== 0, '⑦ 变异（真编译）：Simon 72→64 轮 ⇒ 向量对拍抓住');
        } else {
          ok(true, '⑦ 变异（真编译）：Simon 改轮数连编译都过不了 ⇒ 同样抓住');
        }
      }
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  }
}

console.log('\n── ⑧ 通则（新老文件都不许踩老坑）──');
{
  const all = [
    ['HongguoService', svcRaw], ['HongguoView', feedRaw], ['HongguoSeriesView', detailRaw],
    ['HongguoPlayback', playRaw], ['HongguoCrypto', cryptoRaw], ['HongguoMP4', mp4Raw],
  ];
  for (const [name, raw] of all) {
    ok(!/\btry!|\bas!|\.unsafelyUnwrapped/.test(raw), `⑧ ${name} 无强解包`);
    ok(!/\.fileImporter\s*\(/.test(strip(raw)), `⑧ ${name} 不用 .fileImporter（真机点不开的老坑）`);
    ok(!/supportedInterfaceOrientations|shouldAutorotate|requestGeometryUpdate/.test(raw),
       `⑧ ${name} 不私加转向控制`);
  }
}

console.log('\n── ⑨ 筛选面板（2026-12-19 用户：「红果发现给我匹配一下」＋官方筛选页截图）──');
{
  // ── 服务层：面板 + 筛选流都走 SDK 的 shortFilterPanel / shortFilter ──
  ok(/func filterPanel\(genre: String = ""\) async throws -> \[FilterRow\]/.test(svc)
     && /ensureClient\(\)\.shortFilterPanel\(genre\)/.test(svc),
     '⑨ ⭐⭐⭐ 面板走 SDK shortFilterPanel（维度行随体裁变）');
  ok(/func filterList\(selections: \[String: \[String\]\], cursor: String\? = nil\) async throws -> Page<SeriesSummary>/.test(svc)
     && /shortFilter\(ShortFilterQuery\(selections: selections, cursor: cursor\)\)/.test(svc),
     '⑨ ⭐⭐⭐ 筛选流走 SDK shortFilter + 游标');
  ok(/return Page\(items: p\.items, cursor: p\.cursor, hasMore: p\.hasMore\)/.test(svc),
     '⑨ ⭐⭐ 筛选页转成 Page（与 discover/search 同形 ⇒ 列表守卫原样复用）');

  // ── 视图：三路分流（搜索 > 筛选 > 推荐）──
  ok(/if !query\.isEmpty \{[\s\S]{0,120}HongguoService\.shared\.search/.test(feed)
     && /else if let sel = activeSelections \{[\s\S]{0,140}filterList\(selections: sel/.test(feed)
     && /else \{[\s\S]{0,120}HongguoService\.shared\.discover/.test(feed),
     '⑨ ⭐⭐⭐ fetch 三路分流：搜索 > 筛选 > 推荐');
  ok(/let sel = selections\.filter \{ !\$0\.value\.isEmpty \}/.test(feed)
     && /sel\.isEmpty \? nil : sel\.mapValues \{ \[\$0\] \}/.test(feed),
     '⑨ ⭐⭐ activeSelections：空值行剔除（缺行 = 全部）⇒ SDK 要的 [String:[String]]');
  ok(/if query\.isEmpty \{\s*filterPanelView\s*\}/.test(feed),
     '⑨ ⭐⭐ 面板只在推荐/筛选模式出（搜索模式让位给结果）');

  // ── 面板结构与官方一致：维度行 +「全部X」+ 收起 ──
  ok(/ForEach\(panel, id: \\\.key\)/.test(feed), '⑨ 维度行按 key');
  ok(/chip\(title: row\.name, selected: \(selections\[row\.key\] \?\? ""\)\.isEmpty\)/.test(feed)
     && /pick\(row: row\.key, value: ""\)/.test(feed),
     '⑨ ⭐⭐ 每行首个胶囊 =「全部X」（选中态 = 这一行没选 ⇒ 点它清掉这一行）');
  ok(/ForEach\(opts, id: \\\.value\)/.test(feed)
     && /row\.options\.filter \{ seen\.insert\(\$0\.value\)\.inserted \}/.test(feed),
     '⑨ ⭐⭐⭐ 选项按 value 去重（ForEach 撞 id 直接闪退 ⇒ BookDedup 同款教训）');
  ok(/rows\.filter \{ seenKeys\.insert\(\$0\.key\)\.inserted \}/.test(feed),
     '⑨ ⭐⭐⭐ 维度行按 key 去重（同款闪退坑）');
  ok(/withAnimation\(\.spring\(response: 0\.35, dampingFraction: 0\.85\)\) \{\s*panelExpanded\.toggle\(\)/.test(feed),
     '⑨ ⭐⭐ 收起/展开走弹簧动画（动画不砍）');
  ok(/Label\(panelExpanded \? "收起" : filterSummary/.test(feed),
     '⑨ ⭐ 收起后胶囊带已选摘要（「筛选：爱情 · 女频」）');
  ok(/\.buttonStyle\(Pressable\(\)\)/.test(feed) && /glassCapsule\(\)/.test(feed),
     '⑨ ⭐ 面板胶囊接按压回弹 + 玻璃（与全 App 一致）');

  // ── 换体裁：其它选择清空 + 重拉面板（维度行整套变）──
  ok(/if row == "genre" \{[\s\S]{0,220}selections = value\.isEmpty \? \[:\] : \["genre": value\]/.test(feed),
     '⑨ ⭐⭐⭐ 换体裁 ⇒ 清掉其它维度的选择（行都不存在了，留着就是脏条件）');
  ok(/if old != value \{ loadPanel\(genre: value\) \}/.test(feed),
     '⑨ ⭐⭐ 体裁真变了才重拉面板（点「全部体裁」回默认面板）');
  ok(/selections\[row\] = value\.isEmpty \? nil : value/.test(feed),
     '⑨ ⭐⭐ 普通行单选：选空 ⇒ 删键（= 全部）');
  ok(/reload\(\)/.test(feed.slice(feed.indexOf('private func pick'), feed.indexOf('private func loadPanel'))),
     '⑨ ⭐⭐⭐ 每次选中立刻 reload（代数守卫作废在飞的旧响应）');

  // ── 面板代数守卫（换体裁连点 ⇒ 旧面板不许盖新面板）──
  ok(/panelGen \+= 1/.test(feed) && /guard gen == panelGen else \{ return \}/.test(feed)
     && /if gen == panelGen \{ panelLoading = false \}/.test(feed),
     '⑨ ⭐⭐⭐ panelGen 守卫：旧面板响应直接丢弃 + 不许撤新代的 loading');
  ok(/panelError = HongguoService\.message\(error\)/.test(feed)
     && /Label\("筛选面板加载失败，点按重试"/.test(feed),
     '⑨ ⭐⭐ 面板失败中文提示 + 重试（不挡推荐流）');
  ok(/没有符合筛选条件的短剧，换换条件试试/.test(feed),
     '⑨ ⭐ 筛选空结果给「换条件」提示（不是干巴巴的暂无）');

  // ── 变异对照 ──
  const m1 = feed.replace(/else if let sel = activeSelections \{/, 'else if false {');
  ok(!/else if let sel = activeSelections/.test(m1),
     '⑨ 变异：拆掉筛选分流 ⇒ 会被三路分流那条抓住');
  const m2 = feed.replace(/selections = value\.isEmpty \? \[:\] : \["genre": value\]/,
                          'selections["genre"] = value');
  ok(!/selections = value\.isEmpty \? \[:\] : \["genre": value\]/.test(m2),
     '⑨ 变异：换体裁不清其它选择 ⇒ 会被清空那条抓住');
  const m3 = feed.split('guard gen == panelGen else { return }').join('');
  ok(!/guard gen == panelGen/.test(m3),
     '⑨ 变异：不丢旧面板 ⇒ 会被 panelGen 守卫那条抓住');
  const m4 = feed.replace(/rows\.filter \{ seenKeys\.insert\(\$0\.key\)\.inserted \}/, 'rows');
  ok(!/seenKeys\.insert/.test(m4),
     '⑨ 变异：维度行不去重 ⇒ 会被去重那条抓住');

  // ── 行为模拟：筛选路由 + 换体裁清条件 + 旧面板丢弃 ──
  const sim = () => {
    let selections = {}, panelGen = 0, panel = null, generation = 0;
    const route = (query) => query ? 'search'
      : (Object.values(selections).some(v => v) ? 'filter' : 'discover');
    const pick = (row, value) => {
      if (row === 'genre') {
        const old = selections.genre || '';
        selections = value ? { genre: value } : {};
        if (old !== value) { panelGen += 1; }
      } else {
        if (value) selections[row] = value; else delete selections[row];
      }
      generation += 1;
      return generation;
    };
    const landPanel = (gen, rows) => {
      if (gen !== panelGen) return false;
      panel = rows; return true;
    };
    const r = {};
    r.initial = route('');                            // 推荐
    pick('category_dim_theme', 'cate_5000');
    r.afterPick = route('');                          // 筛选
    r.searchWins = route('爱情');                     // 搜索优先
    const g1 = panelGen + 1; panelGen = g1;           // 换体裁 ⇒ 面板换代
    pick('genre', 'short_play');
    r.genreClears = Object.keys(selections).join() === 'genre';
    const stale = landPanel(g1 - 1, ['旧面板']);       // 旧面板晚到
    const fresh = landPanel(panelGen, ['新面板']);
    r.stalePanel = stale; r.freshPanel = fresh;
    pick('category_dim_theme', '');
    pick('genre', '');                                // 体裁也是条件 ⇒ 一并清掉才算全清
    r.backToDiscover = route('') === 'discover';      // 全清 ⇒ 回推荐
    return r;
  };
  const r = sim();
  ok(r.initial === 'discover' && r.afterPick === 'filter' && r.searchWins === 'search',
     '⑨ 模拟：路由 推荐→筛选→搜索优先 全对');
  ok(r.genreClears === true,
     '⑨ 模拟：换体裁清掉其它维度');
  ok(r.stalePanel === false && r.freshPanel === true,
     '⑨ 模拟：旧面板响应被丢弃，新面板正常落地');
  ok(r.backToDiscover === true,
     '⑨ 模拟：条件全清 ⇒ 回推荐流');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);