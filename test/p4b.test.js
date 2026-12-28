#!/usr/bin/env node
/**
 * 门禁：P4 补余项（build 1047）
 *
 *   ① RSS 订阅（Core/RSSFeed + RSSScreen + 书源页入口）
 *   ② 书源市场（Core/SourceMarket + SourceMarketSheet + 书源页入口）
 *   ③ 深链路由（Core/DeepLinkRoute + AppRouter + RootView/SearchView/BookshelfView/App）
 *   ④ 快捷指令（AppIntents）
 *   ⑤ Spotlight（SpotlightIndexer + App 钩子）
 *   ⑥ Handoff（BookDetailView 挂活动 + App 接回来 + Info.plist）
 *   ⑦ 隐私模式（PrivacyBlurView + App 遮罩 + 设置开关）
 *   ⑧ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① RSS 订阅 ──');
const rss = read('QiReaderLite/Core/RSSFeed.swift');
ok(/struct RSSItem: Hashable, Identifiable/.test(rss) && /struct RSSFeed: Hashable/.test(rss), 'RSS 模型');
ok(/static func parse\(_ raw: String\) -> RSSFeed\?/.test(rss) && /blocks\("item", in: text\) \+ blocks\("entry", in: text\)/.test(rss), 'parse：RSS item + Atom entry 都认');
ok(/static func unwrapCDATA\(_ s: String\) -> String/.test(rss) && /static func decodeEntities\(_ s: String\) -> String/.test(rss), 'CDATA 脱壳 + 实体解码');
ok(/static func stripHTML\(_ s: String\) -> String/.test(rss) && /NSRegularExpression\(pattern: "<\[\^>\]\+>"/.test(rss), '去 HTML 标签');
ok(/enum RSSStore/.test(rss) && /static let key = "rss\.subscriptions"/.test(rss) && /var out = list\(defaults: defaults\)\.filter \{ \$0\.url != u \}/.test(rss), '订阅仓：同地址只留一条');
const rssv = read('QiReaderLite/Features/Settings/RSSScreen.swift');
ok(/struct RSSScreen: View/.test(rssv) && /RSSFeedParser\.parse\(text\)/.test(rssv), 'RSS 页解析走 Core');
ok(/URLSession\.shared\.data\(from: u\)/.test(rssv) && /RSSStore\.add\(url: u\)/.test(rssv) && /RSSStore\.remove\(url: s\.url\)/.test(rssv), '拉取 + 订阅增删');
ok(/struct RSSItemSheet: View/.test(rssv) && /UIPasteboard\.general\.string = item\.link/.test(rssv), '条目阅读面板 + 复制原文链接');

console.log('── ② 书源市场 ──');
const mk = read('QiReaderLite/Core/SourceMarket.swift');
ok(/struct MarketEntry: Identifiable/.test(mk) && /enum SourceMarket/.test(mk), '市场模型 + 解析');
ok(/if let rows = dict\["markets"\] as\? \[\[String: Any\]\]/.test(mk) && /let sources = \(g\["sources"\] as\? \[\[String: Any\]\]\)/.test(mk), '形状 A：markets 分组');
ok(/if arr\.contains\(where: \{ \$0\["bookSourceUrl"\] != nil \}\)/.test(mk), '形状 C：纯书源数组也能当市场');
ok(/guard !filtered\.isEmpty else \{ continue \}/.test(mk), '没书源的分组丢掉');
ok(/static func isMarketURL\(_ s: String\) -> Bool/.test(mk) && /static let urlKey = "market\.url"/.test(mk), '市场地址校验 + 存在 market.url');
const mkv = read('QiReaderLite/Features/Sources/SourceMarketSheet.swift');
ok(/struct SourceMarketSheet: View/.test(mkv) && /SourceMarket\.parse\(data\)/.test(mkv), '市场页解析走 Core');
// ⭐⭐⭐ 2026-12-28（build 1059）：市场导入解析不碰存档 + 元组解包
ok(/store\.importSources\(parsed\.list, raws: parsed\.raws\)/.test(mkv)
   && /BookSourceParser\.parse\(data, archive: false\)/.test(mkv)
   && /Toast\.show\(note\)/.test(mkv), '导入走同一套新增/更新口径');

console.log('── ③ 深链路由 ──');
const dl = read('QiReaderLite/Core/DeepLinkRoute.swift');
ok(/enum DeepLinkRoute: Equatable/.test(dl) && /case search\(String\)/.test(dl) && /case book\(String\)/.test(dl) && /case home/.test(dl), '三种路由');
ok(/static let scheme = "qireaderlite"/.test(dl) && /static func route\(for urlString: String\) -> DeepLinkRoute\?/.test(dl), 'scheme + 解析');
ok(/let kw = q\("q"\)\.isEmpty \? q\("keyword"\) : q\("q"\)/.test(dl), 'q= 优先，兼容 keyword=');
const router = read('QiReaderLite/Features/Shortcuts/AppRouter.swift');
ok(/@MainActor\s+final class AppRouter: ObservableObject/.test(router) && /static let shared = AppRouter\(\)/.test(router), 'AppRouter 单例');
ok(/@Published var tab: Int = 0/.test(router) && /@Published var pendingSearch: String\?/.test(router) && /@Published var pendingBookId: String\?/.test(router), '三个状态：tab / 搜索 / 开书');
ok(/guard let route = DeepLink\.route\(for: url\) else \{ return false \}/.test(router) && /func apply\(_ route: DeepLinkRoute\)/.test(router), 'handle → apply');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
ok(/if AppRouter\.shared\.handle\(url\) \{ return \}/.test(app), 'onOpenURL 先走深链路由（再走文件分流）');
const root = read('QiReaderLite/App/RootView.swift');
ok(/@ObservedObject private var router = AppRouter\.shared/.test(root) && /\.onChange\(of: router\.tab\) \{ _, v in if v != tab \{ tab = v \} \}/.test(root), 'RootView 跟 router.tab 同步');
const search = read('QiReaderLite/Features/Search/SearchView.swift');
ok(/@ObservedObject private var router = AppRouter\.shared/.test(search) && /consum(ePendingSearch)/.test(search), 'SearchView 看 router');
ok(/router\.pendingSearch = nil\s*keyword = kw\s*Task \{ await run\(\) \}/.test(search), '拿到关键词 ⇒ 填框 + 开搜 + 清掉');
ok(/\.onChange\(of: router\.pendingSearch\) \{ _, v in consumePendingSearch\(v\) \}/.test(search), 'onChange 也在（页面已在时也能接）');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
ok(/@ObservedObject private var router = AppRouter\.shared/.test(shelf) && /private func openPendingBook\(\)/.test(shelf), 'BookshelfView 认 pendingBookId');
ok(/launcher\.open\(item\.book, key: "lib-" \+ item\.id, sources: sources, library: library\)/.test(shelf), '找到书就直接开（复用直开器）');
ok(/\.onChange\(of: router\.pendingBookId\) \{ _, _ in openPendingBook\(\) \}/.test(shelf), 'onChange 接开书');

console.log('── ④ 快捷指令 ──');
const ai = read('QiReaderLite/Features/Shortcuts/AppIntents.swift');
ok(/import AppIntents/.test(ai) && /struct SearchBooksIntent: AppIntent/.test(ai) && /struct ContinueReadingIntent: AppIntent/.test(ai), '两个 AppIntent');
ok((ai.match(/static var openAppWhenRun: Bool = true/g) || []).length === 2, '两个都 openAppWhenRun（点开就开 App）');
ok(/await MainActor\.run \{ AppRouter\.shared\.apply\(\.search\(kw\)\) \}/.test(ai), '搜书：关键词→路由');
ok(/await MainActor\.run \{ AppRouter\.shared\.goHome\(\) \}/.test(ai), '继续阅读：回书架');
ok(/@Parameter\(title: "关键词"\)/.test(ai), '带关键词参数');

console.log('── ⑤ Spotlight ──');
const si = read('QiReaderLite/Features/Shortcuts/SpotlightIndexer.swift');
ok(/import CoreSpotlight/.test(si) && /enum SpotlightIndexer/.test(si) && /static let domain = "com\.qireaderlite\.bookshelf"/.test(si), 'SpotlightIndexer');
ok(/items\.filter \{ !\$0\.inPrivateShelf \}/.test(si), '私密书架的书不索引');
ok(/CSSearchableItemAttributeSet\(contentType: UTType\.text\)/.test(si) && /CSSearchableItem\(uniqueIdentifier: item\.book\.id/.test(si), '真的组 CSSearchableItem');
ok(/CSSearchableIndex\.default\(\)\.indexSearchableItems\(searchable\)/.test(si), '交给系统索引');
ok(/import CoreSpotlight/.test(app) && /onContinueUserActivity\(CSSearchableItemActionType\)/.test(app), 'App 接 Spotlight 回跳');
ok(/CSSearchableItemActivityIdentifier/.test(app) && /AppRouter\.shared\.openBook\(id\)/.test(app), '回跳的 bookId → 开书');
ok(/\.onChange\(of: library\.items\.count\) \{ _, _ in\s*SpotlightIndexer\.reindex\(library\.items\)/.test(app), '书架变了就重索引');

console.log('── ⑥ Handoff ──');
const bdv = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
ok(/@State private var handoff: NSUserActivity\?/.test(bdv), '详情页存活动对象');
ok(/NSUserActivity\(activityType: "com\.qireaderlite\.book"\)/.test(bdv) && /a\.isEligibleForHandoff = true/.test(bdv) && /a\.userInfo = \["bookId": book\.id\]/.test(bdv), '挂收/发书的 bookId');
ok(/a\.becomeCurrent\(\)/.test(bdv) && /\.onAppear \{ startBookHandoff\(\) \}/.test(bdv), '进详情页就挂上');
ok(/onContinueUserActivity\("com\.qireaderlite\.book"\)/.test(app) && /activity\.userInfo\?\["bookId"\]/.test(app), 'App 接 Handoff 回跳');
const plist = read('Config/Info.plist');
ok(/<key>NSUserActivityTypes<\/key>/.test(plist) && /<string>com\.qireaderlite\.book<\/string>/.test(plist), 'Info.plist 声明活动类型');

console.log('── ⑦ 隐私模式 ──');
const pv = read('QiReaderLite/Features/Settings/PrivacyBlurView.swift');
ok(/struct PrivacyBlurView: View/.test(pv) && /\.ultraThinMaterial/.test(pv), '隐私遮罩（模糊材质）');
ok(/@AppStorage\("privacy\.shield"\) private var privacyShield = false/.test(app) && /if privacyShield && scenePhase != \.active \{\s*PrivacyBlurView\(\)/.test(app), 'App：不在前台就盖模糊');
const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
ok(/@AppStorage\("privacy\.shield"\) private var privacyShield = false/.test(sv) && /title: "隐私模式"/.test(sv) && /isOn: \$privacyShield/.test(sv), '设置页有「隐私模式」开关');

console.log('── ⑧ 书源页入口 + 门禁登记 ──');
const srcv = read('QiReaderLite/Features/Sources/SourcesView.swift');
ok(/@State private var showRSS = false/.test(srcv) && /@State private var showMarket = false/.test(srcv), '书源页两个状态');
ok(/Label\("RSS 订阅", systemImage: "dot\.radiowaves\.left\.and\.right"\)/.test(srcv) && /Label\("书源市场", systemImage: "storefront"\)/.test(srcv), '菜单里两个入口');
ok(/\.sheet\(isPresented: \$showRSS\) \{\s*RSSScreen\(\)/.test(srcv) && /\.sheet\(isPresented: \$showMarket\) \{\s*SourceMarketSheet\(\)\.environmentObject\(store\)/.test(srcv), '两个 sheet 都挂上');
const lcg = read('test/linux-compile-gate.sh');
const cores = ['RSSFeed', 'SourceMarket', 'DeepLinkRoute'];
ok(cores.every((n) => new RegExp('QiReaderLite/Core/' + n + '\\.swift').test(lcg)), 'Linux 编译门禁清单含 3 个新 Core');
const rst = read('test/run-swift-tests.sh');
ok(/test\/p4b-test\.swift/.test(rst) && cores.every((n) => rst.includes('Core/' + n + '.swift')), 'swift 原生层门禁注册 p4b-test + 3 个 Core');
const rag = read('test/run-all-gates.sh');
ok(/p4b:test\/p4b\.test\.js/.test(rag), '全量门禁 node 列表登记 p4b');
ok(/mutation-p4b\.sh/.test(rag), '全量门禁变异循环登记 mutation-p4b.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
