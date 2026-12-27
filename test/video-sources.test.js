#!/usr/bin/env node
/**
 * 门禁：影视来源（build 1027 · 合入 skydeadpeng/hongguo-android-cast）
 *
 * 盯五件事：
 *   ① 资源包：25 个模块全在（含黄果 3 个 —— 用户「黄果还是要的」）；id 不重；代码里真有 module.exports
 *   ② 宿主覆盖：模块用到的每一个 host.xxx，VideoJSRuntime.swift 里都**真定义了**
 *        （少一个 ⇒ 那个源一到那一步就红 ⇒ 这条门禁就是防这个）
 *   ③ 宿主契约：同步网络（URLSession + 信号量）、Uint8Array 往返（prelude 两个小函数）、parseHtml 树
 *   ④ UI 接线：短剧页右上角「影视」→ VideoHomeView → VideoDetailView → DirectVideoPlayerView
 *   ⑤ 平台切换按钮：发现页左上角（topBarLeading）有按钮，走同一套 applyFilter，筛选胶囊行没动
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

let pass = 0, fail = 0;
const ok = (c, m) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m); }
};

console.log('── ① 模块资源（Resources/VideoModules.json）──');
const pack = JSON.parse(read('QiReaderLite/Resources/VideoModules.json'));
ok(pack.format === 1 && Array.isArray(pack.modules), '包格式 = format 1 + modules 数组');
ok(pack.modules.length === 25, '25 个模块全在（不筛红果/黄果）→ ' + pack.modules.length);
const ids = pack.modules.map((m) => m.id);
ok(new Set(ids).size === ids.length, 'id 不重复');
for (const id of ['huangguo-video', 'huangguo-old', 'huangguoai']) {
  ok(ids.includes(id), '黄果模块在：' + id + '（用户 2026-12-26「黄果还是要的」）');
}
for (const id of ['lzzy', 'bfzy', 'ffzy', 'jszy', 'hnzy', 'modu', 'zy360']) {
  ok(ids.includes(id), '苹果CMS 源在：' + id);
}
ok(pack.modules.every((m) => typeof m.code === 'string' && m.code.includes('module.exports')), '每个模块的 code 都有 module.exports');
ok(pack.modules.every((m) => typeof m.name === 'string' && m.name.length > 0), '每个模块都有中文名');
ok(pack.modules.filter((m) => m.adult === true).length >= 12, 'adult 标记跟着 manifest 走');

console.log('── ② 宿主覆盖：模块用到的 host.xxx 都实现了 ──');
const runtime = read('QiReaderLite/Core/VideoJSRuntime.swift');
const used = new Set();
for (const m of pack.modules) {
  for (const hit of m.code.matchAll(/host\.([A-Za-z_][A-Za-z0-9_]*)/g)) used.add(hit[1]);
}
const defined = new Set();
for (const hit of runtime.matchAll(/define\("([A-Za-z_][A-Za-z0-9_]*)"/g)) defined.add(hit[1]);
if (/setObject\(sourceId, forKeyedSubscript: "source"/.test(runtime)) defined.add('source');
// ⚠️ CI 实测（build1027 第一发）：JSValue 的 forKeyedSubscript 要 NSCopying ⇒ 键必须 `as NSString`
const badKeys = runtime.split('\n').filter((line) => /forKeyedSubscript:/.test(line) && !/as NSString/.test(line) && !/setObject\(block, forKeyedSubscript: name/.test(line));
ok(badKeys.length === 0, 'JSValue 的 forKeyedSubscript 键都是 NSString（否则 CI 编译错误 NSCopying）→ 违规 ' + badKeys.length + ' 行');
const missing = [...used].filter((name) => !defined.has(name));
ok(missing.length === 0, '模块用到的 host 方法都有实现（缺：' + (missing.join(',') || '无') + '）');
ok(used.size >= 35, '测到的 host 方法数量合理（' + used.size + '）');
ok(defined.has('fetchText') && defined.has('fetch') && defined.has('parseHtml') && defined.has('finishMedia'), '关键宿主：fetchText/fetch/parseHtml/finishMedia');
ok(defined.has('utf8Encode') && defined.has('hexDecode') && defined.has('base64Decode') && defined.has('aesCbcDecrypt'), '字节与加密宿主：utf8/hex/base64/aesCbc');

console.log('── ③ 宿主契约（同步网络 / Uint8Array / HTML 树）──');
ok(/^#if canImport\(JavaScriptCore\) && !os\(Linux\)/m.test(runtime), 'JSC 代码有平台护栏（Linux 编译门禁照过）');
ok(/func invoke\(sourceId: String, method: String/.test(runtime), 'invoke(sourceId, method, args) 入口在');
ok(/evaluateScript\(entry\.code/.test(runtime), '每个来源真跑它自己的 main.js');
ok(/urlSession\.dataTask/.test(runtime) && /DispatchSemaphore/.test(runtime), '同步网络 = URLSession + 信号量');
ok(/enum VideoSourceError: LocalizedError/.test(runtime) && /errorDescription/.test(runtime), '错误都有中文说法（LocalizedError）');
// ⭐ build 1040 黑桃实测：站方播放页变成「会员专享」门页 ⇒ 模块报「未返回配置」⇒ 宿主翻成人话
ok(/text\.contains\("未返回配置"\)/.test(runtime) && /播放页没给出播放配置/.test(runtime), '「未返回配置」翻成：播放页没给出播放配置（可能要会员/登录，或站点改版）');
ok(/text\.contains\("会员专享"\)/.test(runtime), '「会员专享 / 请登录」也翻成人话');
ok(/__vBytesToHex/.test(runtime) && /__vHexToBytes/.test(runtime) && /new Uint8Array/.test(runtime), 'Uint8Array 往返（prelude 里两个小函数）');
ok(/evaluateScript\("__vJsonParse"/.test(runtime) && /define\("parseHtml"\)/.test(runtime), 'parseHtml 走 JSON 树 + JSON.parse');
ok(/VideoMediaPayload\.normalize/.test(runtime), 'finishMedia/prepareWebMedia 走 VideoMediaPayload.normalize');
ok(/VideoHTMLTree\.json/.test(runtime) && /VideoHostText\.preserveIntegers/.test(runtime), '宿主复用了纯 Foundation 那两个工具');
const service = read('QiReaderLite/Core/VideoSourceService.swift');
ok(/func categories\(sourceId: String\) async/.test(service) && /func catalog\(/.test(service) && /func search\(/.test(service), '服务层：categories / catalog / search');
// ⚠️ build 1042：media 多了 chapterExtras 参数（hanime1 要 chapter.videoUrl）⇒ 签名别钉死
ok(/func detail\(sourceId: String, rawId: String\) async/.test(service) && /func media\(sourceId: String, dramaId: String, chapterId: String[^)]*\) async/.test(service), '服务层：detail / media');
ok(/method: "catalogPage"/.test(service) && /method: "resolveMedia"/.test(service) && /method: "categories"/.test(service), '调用的是模块契约里的方法名');
// ⭐ build 1042（hanime1 实测）：resolveMedia 的 chapter 要带上 detail 给的 videoUrl/pageUrl/referer
const modulesCore = read('QiReaderLite/Core/VideoModules.swift');
ok(/let extras: \[String: String\]/.test(modulesCore) && /value is \[String: Any\] \|\| value is \[Any\] \|\| value is NSNull/.test(modulesCore), 'VideoChapter 存 extras（嵌套/空值不进）');
ok(/chapterExtras: \[String: String\] = \[:\]/.test(service), 'media() 收 chapterExtras');
ok(/for \(key, value\) in chapterExtras \{ chapter\[key\] = value \}/.test(service) && /chapter\["id"\] = chapterId/.test(service), 'extras 先铺、id/source 最后盖（不被改掉）');
const detailView = read('QiReaderLite/Features/Video/VideoDetailView.swift');
ok(/chapterExtras: chapter\.extras/.test(detailView), '详情页把 chapter.extras 传进 media');
ok(/queue\.async/.test(service) && /withCheckedThrowingContinuation/.test(service), '所有调用丢到串行队列（不堵主线程）');

console.log('── ④ UI 接线（影视入口 → 首页 → 详情 → 播放）──');
const hongguo = read('QiReaderLite/Features/Hongguo/HongguoView.swift');
ok(/NavigationLink\s*\{\s*\n\s*VideoHomeView\(\)/.test(hongguo), '短剧页有 NavigationLink → VideoHomeView');
ok(/Text\("影视"\)/.test(hongguo) && /\.toolbar\s*\{/.test(hongguo), '入口叫「影视」且挂在 toolbar 上');
const home = read('QiReaderLite/Features/Video/VideoHomeView.swift');
ok(/VideoSourceService\.shared\.modules/.test(home), '首页读来源清单');
ok(/NavigationLink\s*\{\s*\n\s*VideoHomeView\(\)/.test(hongguo), '入口仍是短剧页的 NavigationLink（栈根，可用 value/closure 式）');
ok(/\.searchable\(/.test(home) && /query = q/.test(home), '搜索：提交才换结果');
ok(/generation \+= 1/.test(home) && /guard gen == generation/.test(home), '代数守卫：旧响应不落进新列表');
ok(/seen\.insert\(\$0\.id\)\.inserted/.test(home), '跨页 id 去重（防 ForEach 撞 id 闪退）');
ok(/hasMore = result\.hasMore && !result\.items\.isEmpty/.test(home), '空页当到底（防无限翻页）');
// ⭐⭐⭐ build 1031 真机「点封面没反应」：本页是 push 进来的二级页 ⇒ 不能用 NavigationLink(value:)
//   ⇒ 跟发现页/搜索页同一套：Button { picked = drama } + navigationDestination(item:)
ok(/@State private var picked: VideoDrama\?/.test(home), '点卡片的状态：@State picked: VideoDrama?');
ok(/Button \{ picked = drama \} label: \{ card\(drama\) \}/.test(home), '点卡片 = Button 写 picked（不是 NavigationLink）');
ok(/\.navigationDestination\(item: \$picked\)/.test(home), '详情用 navigationDestination(item:) 推');
ok(!/NavigationLink\(value: drama\)/.test(home) && !/navigationDestination\(for: VideoDrama\.self\)/.test(home),
   '⭐ 二级页里不许再出现 NavigationLink(value:) + navigationDestination(for:)（真机静默不动）');
const detail = read('QiReaderLite/Features/Video/VideoDetailView.swift');
ok(/DirectVideoPlayerView\(url: item\.url, headers: item\.headers/.test(detail), '播放走 App 内 DirectVideoPlayerView（带 Referer）');
ok(/media\.variants\.count > 1/.test(detail) && /variantSheet/.test(detail), '多线路 ⇒ 让用户选线路');
ok(/fullScreenCover\(item: \$playing\)/.test(detail), '播放页全屏弹出');
ok(/\.sheet\(item: \$choices, onDismiss:/.test(detail) && /pendingStart = makePlayItem\(/.test(detail), '选线路：等 sheet 关掉（onDismiss）再弹播放器（同一帧弹会被吞）');
ok(/headers\["Referer"\]/.test(detail), '播放请求头带 Referer');
const root = read('QiReaderLite/App/RootView.swift');
ok((root.match(/\.tabItem/g) || []).length === 5, 'RootView 还是 5 个 tab（没新开 tab）');

console.log('── ⑤ 平台切换按钮（发现页左上角）──');
const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');
ok(/private var platformFilter: SourceService\.FilterDTO\?/.test(explore) && /\$0\.title\.contains\("平台"\)/.test(explore), '平台筛选项取的是站方 filters 里的「平台」');
ok(/ToolbarItem\(placement: \.topBarLeading\)/.test(explore), '左上角 toolbar 项（topBarLeading）');
ok(/platformButton\(f\)/.test(explore) && /private func platformButton\(_ f: SourceService\.FilterDTO\)/.test(explore), '按钮 = platformButton(平台筛选项)');
ok(/applyFilter\(f, c\)/.test(explore), '选中后走同一套 applyFilter（站方 action 优先）');
ok(/private func filterChip\(_ f: SourceService\.FilterDTO\)/.test(explore) && /filterBar/.test(explore), '筛选胶囊行原样保留（用户「筛选我要原来的那样」）');
ok(/if let f = platformFilter \{/.test(explore), '没有「平台」筛选项的源 ⇒ 不出按钮');

console.log('── ⑥ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/VideoModules\.swift/.test(lcg), 'Linux 编译门禁包含 VideoModules.swift');
ok(/QiReaderLite\/Core\/VideoHostTools\.swift/.test(lcg) && /QiReaderLite\/Core\/VideoHTMLTree\.swift/.test(lcg), 'Linux 编译门禁包含 VideoHostTools / VideoHTMLTree');
const rst = read('test/run-swift-tests.sh');
ok(/test\/video-modules-test\.swift/.test(rst), 'swift 原生层门禁注册 video-modules-test');
const rag = read('test/run-all-gates.sh');
ok(/mutation-video-sources\.sh/.test(rag), '全量门禁变异循环登记 mutation-video-sources.sh');

console.log('── ⑦ 用户可见文案不出现引擎名 ──');
const visible = [home, detail, read('QiReaderLite/Core/VideoModules.swift'), read('QiReaderLite/Core/VideoSourceService.swift')].join('\n');
const quoted = [...visible.matchAll(/Text\("([^"]+)"\)/g)].map((m) => m[1]);
ok(quoted.every((t) => !/Legado|legado/i.test(t)), '界面文字里没有 Legado（' + quoted.length + ' 条检查）');
ok(/影视/.test(home) || /影视/.test(detail), '文案里有「影视」');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
