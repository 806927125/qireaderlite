import SwiftUI
import ImageIO
import CoreSpotlight

@main
struct QiReaderLiteApp: App {
    @StateObject private var sources = SourceStore()
    /// ⭐⭐⭐ 浏览器入口（引擎 → 主线程 → SwiftUI 的桥梁）⭐⭐⭐
    @StateObject private var browserPresenter = BrowserPresenter.shared
    @StateObject private var library = LibraryStore()
    /// ⭐⭐⭐ **开屏动画**（2026-12-06 · 每次冷启动都播）⭐⭐⭐
    @StateObject private var splash = SplashPresenter.shared
    /// 液态玻璃浓度（用户可调）—— 0 最透，1 最实
    @AppStorage(GlassTintStore.key) private var glassTintPercent: Double = 45
    /// ⭐ P4（build 1047）：隐私模式（切后台 / 多任务时盖模糊，不锁 App）
    @AppStorage("privacy.shield") private var privacyShield = false
    /// ⭐⭐⭐ **应用锁**（2026-12-16 用户：「app 锁，这个要联通 faceid」）⭐⭐⭐
    @StateObject private var appLock = AppLockController.shared
    /// ⭐⭐⭐ 前后台切换（上锁 / 预约追更后台刷新都要看它）⭐⭐⭐
    @Environment(\.scenePhase) private var scenePhase
    /// ⭐ P4（build 1046）：剪贴板里看出来的书源 / 分享码 / 进度码 ⇒ 顶部小条问要不要导入
    @State private var clipPrompt: ClipboardPrompt?
    @State private var lastClipText = ""
    /// ⭐ 分享扩展（build 1050）：转交过来的文字 / 链接
    @ObservedObject private var router = AppRouter.shared
    /// ⭐ build 1083：首次启动新手引导（3 步）
    @State private var showOnboarding = false
    /// ⭐ build 1083：升级后弹一次「新版本有什么」（空 = 不弹）
    @State private var whatsNewEntries: [WhatsNewEntry] = []

    init() {
        // ⭐⭐⭐ **build252：老 JS 引擎（WKWebView）退役**（用户明确要求：「老引擎给我去掉先」）
        //   · 现在**只有一个引擎**（新 Swift 引擎 `legado-engine`）⇒ 没有开关、没有回退
        //   · 旧的一次性迁移键（曾把主链路强制切回老引擎）⇒ **彻底清掉**（否则会一直把开关写回 false）⭐⭐⭐
        // ⭐⭐⭐ 引擎日志出口挂上面板（诊断要用户「复制日志」就能看到 ⇒ 不用去 Xcode 看控制台）
        EngineLogBootstrap.install()
        // ⭐⭐⭐⭐⭐ **回灌宿主 cookie 罐**（2026-12-17 修「网页登录重启掉登录」）⭐⭐⭐⭐⭐
        //   ⇒ 会话 cookie（起点 ywkey/ywguid）只存内存 ⇒ 重启即失 ⇒ 这里启动时从落盘文件回灌 ⭐⭐⭐
        //   ⇒ 必须在任何引擎 op（读 CookieJar.snapshot）之前 ⇒ App.init 最早期 ⭐⭐⭐
        CookieJar.restore()
        // ⭐⭐⭐ **URL 缓存扩容**（2026-12-13 性能优化）：系统默认 4MB 内存 / 20MB 磁盘
        //   ⇒ 封面动辄几百 KB，几十本就把默认缓存挤爆 ⇒ 滚动书架反复重新下载。
        //   扩到 16MB / 128MB ⇒ 封面磁盘命中率大幅提高（内存里另有 CoverLoader 的缩样缓存）
        URLCache.shared = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
        // ⭐⭐⭐⭐⭐ **装上柴阅的界面委托**（2026-11-21 移植柴阅的登录配套设施）⭐⭐⭐
        //   ⇒ 柴阅的引擎把「浏览器 / 验证码 / 后台渲染 / toast」交给宿主 ⭐⭐⭐
        //   ⇒ 不装 ⇒ 站方登录要开浏览器/要验证码 ⇒ **静默失败**（此前就是这样）⭐⭐⭐
        //   ⇒ 聚合源的「🍅番茄登录 / 🔐注册书源 / 🏝用户后台」全是浏览器流程 ⭐⭐⭐
        // ⚠️⚠️ **`init()` 不是 MainActor 隔离的** ⇒ 用 Task 切主线程 ⭐⭐⭐
        Task { @MainActor in ChaiyueRuntime.installUI() }
        // ⭐⭐⭐⭐⭐ **内存告警 ⇒ 立刻瘦身**（2026-12-20 build942：NovelHub 大源场景防 jetsam）⭐⭐⭐
        //   系统发内存告警 = 离被 jetsam 杀不远了 ⇒ 把能重建的缓存全放掉：
        //   ① 引擎温会话（JSContext + 1.3MB jsLib × 最多 4 个）⇒ 优雅退役（在跑的 op 照常回传）
        //   ② 源字典缓存 + 形态扫描缓存（下次 op 后台重建 ⇒ 不落主线程）⭐
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil, queue: .main
        ) { _ in
            LegadoEngineBackend.shared.dropAllSessions()
            SourceDictCache.invalidate()
        }
        // ⭐⭐⭐⭐⭐ **书架追更的后台任务注册**（2026-12-16 用户拍板：「书架追更通知」）⭐⭐⭐
        //   ⚠️ BGTaskScheduler 硬性要求：注册必须在启动早期（App.init）⇒ 晚了直接抛异常 ⭐⭐⭐
        //   ⇒ Info.plist 已声明 BGTaskSchedulerPermittedIdentifiers + UIBackgroundModes ⭐⭐⭐
        ShelfUpdateCenter.registerBackgroundTask()
        // ⭐⭐⭐⭐⭐ **每次启动都报一次 build 号**（2026-10-28 教训）
        //   ⇒ 用户反馈「还是一样」时，**第一件事就是确认他装的到底是哪一版**
        //   ⇒ 之前就是因为跑的是 build271（没有探针的版本）⇒ 白猜了好几轮 ⇒
        //   ⇒ 现在日志第一行就有版本号 ⇒ 不用再靠猜
        let bv = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        engineLog("[轻阅] 本机版本 = build \(bv)（\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")）")
        // ⭐⭐⭐ **动效开关一眼可查**（2026-12-06 用户：「书源进去，书本出来的动画呢」）⭐⭐⭐
        //   ⇒ 系统「设置 → 辅助功能 → 动态效果 → 减弱动态效果」开着的话，**全 App 动效都会关掉**
        //   ⇒ 所以启动时把状态写进引擎日志 ⇒ 用户报「没动画」时不用猜，一行日志见分晓 ⭐⭐⭐
        engineLog("[轻阅] 动效：减弱动态效果 = \(Motion.reduceMotion ? "开（动效全部关闭）" : "关（动效正常）")")
        // ⭐⭐⭐ **MotionEngine 掉帧探针**（2026-12-20 build944 动画引擎 1A）：
        //   App 级 CADisplayLink（common modes）⇒ 每帧一次相减 + 定长写入，零分配零日志
        //   ⇒ 动画降档只在**实测掉帧**时发生（默认 full，动画一张卡都不砍）⭐⭐⭐
        FrameMonitor.shared.start()
        // ⭐⭐⭐ **观测引擎接线**（2026-12-22 · ③）：条漫在 vendor 包里 ⇒ 走单向钩子 ⭐⭐⭐
        ObsBootstrap.start()
        UserDefaults.standard.removeObject(forKey: "qr.useNewEngine")
        UserDefaults.standard.removeObject(forKey: "qr.fallbackLegacy")
        UserDefaults.standard.removeObject(forKey: "qr.engine.legacy240")
        // ⭐⭐⭐⭐⭐ **玻璃白纱：把「旧默认 45」一次性对齐到新皮肤（2026-11-24 星澜终端）** ⭐⭐⭐⭐⭐
        //   ⇒ 旧默认 45 = 浅色底上的「乳白玻璃」⇒ 换深色底后 38% 白纱会把玻璃糊成一片白 ⭐⭐⭐
        //   ⇒ **只改「等于旧默认」的那一档**（用户自己调过的不动）⇒ 零打扰 ⭐⭐⭐
        if GlassTintStore.percent == 45 { GlassTintStore.percent = 8 }
        // ⭐⭐⭐⭐⭐ **阅读排版的默认值归柴阅管**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
        //   · 以前这里手写「字号 18→20 / 行距 8→11 / 段距 10→14 / 对齐 左→两端」
        //     —— 那是**我们自己重写版阅读器**的排版参数 ⭐⭐⭐
        //   · 现在正文界面**整体换成柴阅的** ⇒ 柴阅的 `ReaderSettings`
        //     直接读写 `UserDefaults.standard`（键 `reader.fontSize` / `reader.spacing` / `reader.pageStyle` …）
        //     ⇒ **轻阅不再自己造默认值** ⇒ 两边不会漂 ⭐⭐⭐
        //   ⇒ 旧键（`reader.lineSpacing` / `reader.paraSpacing` / `reader.paraAlign`）**不再有任何消费者**
        //     ⇒ 顺手清掉，别让它们冒充「还有效的设置」⭐⭐⭐
        for dead in ["reader.lineSpacing", "reader.paraSpacing", "reader.paraAlign",
                     "reader.theme", "reader.fontKey", "reader.showBaseline", "reader.baselineScope",
                     "reader.baselineColor", "reader.verticalJustify", "reader.tapAnywhere",
                     "reader.swipeUpExit", "reader.twoPageSpread", "reader.contentInHeaderFooter",
                     "reader.pageTurn", "reader.followSystem"] {
            UserDefaults.standard.removeObject(forKey: dead)
        }
        // ⭐⭐⭐ **日志出口挂上**（诊断要能进「引擎日志」面板 ⇒ 用户直接看到）⭐⭐⭐
        //   ⚠️⚠️ 之前这里又赋了一次 sink ⇒ **覆盖掉** `EngineLogBootstrap.install()` 里
        //   那个 `Task { @MainActor in … }` 的版本 ⇒ 后台线程直接改 @Published 状态
        //   ⇒ UI 在后台线程更新 ⇒ 闪退风险 ⭐⭐⭐
        //   ⇒ 现在**只由 EngineLogBootstrap 挂一次**（它负责切主线程）⭐⭐⭐
        // ⭐⭐⭐ 2026-11-19：老引擎（WebView JS + 自研 Swift）**全部退役**
        //   ⇒ 引擎 = **柴阅/Chaiyue**（vendor 进本仓库；语义 = Legado 3.0；模块名保留 LegadoEngine）
        //   ⇒ **没有 JS 后端要装、也没有引擎沙盒要起** ⭐⭐⭐
    }

    /// ⭐ 分享扩展（build 1050）：书源 JSON / 分享码 / 进度码 ⇒ 直接导入；其余文字 / 链接 ⇒ 带回搜索框
    @MainActor
    private func handleShared(_ text: String?) {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return }
        AppRouter.shared.pendingShare = nil
        let kind = ClipboardDetect.detect(t)
        if ClipboardDetect.isHandled(kind) {
            Toast.show(ClipboardImport.handle(t, kind: kind, store: sources, library: library))
        } else {
            Toast.show("已把分享内容带到搜索")
            AppRouter.shared.search(String(t.prefix(60)))
        }
    }

    /// ⭐ P4（build 1046）：回前台看一眼剪贴板（只认书源 JSON / 分享码 / 进度码）
    @MainActor
    private func checkClipboard() {
        guard let text = ClipboardImport.readText() else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != lastClipText else { return }
        let kind = ClipboardDetect.detect(t)
        guard let msg = ClipboardDetect.prompt(kind) else { return }
        lastClipText = t
        clipPrompt = ClipboardPrompt(text: t, kind: kind, message: msg)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // ⭐⭐⭐⭐⭐ **外壳外观由「外观」设置决定**（2026-12-04 用户：「太黑了，日间模式重新设计」）⭐⭐⭐⭐⭐
                //   ⇒ 2026-11-24 曾在这里**写死 `.dark`**：那时系统玻璃（`.glassEffect`）跟系统走浅色，
                //     在深空底上变成一排乳白板 ⇒ 只能强制深色 ⭐⭐⭐
                //   ⇒ 现在配色是**深浅两套动态色**（`Terminal.xxx` 走 `UIColor { traits in }`）
                //     ⇒ 浅色外观下系统玻璃本来就该是浅色 ⇒ **不用再写死** ⇒ 交给 `RootView` 按设置施加 ⭐⭐⭐
                //   ⇒ ⚠️ **阅读正文不受影响**：阅读器那层自己 `.preferredColorScheme`，纸色主题是写死的颜色 ⭐⭐⭐
                .environmentObject(sources)
                .environmentObject(library)
                // ⭐⭐⭐⭐⭐ **把 window 底色钉成页面顶色**（2026-12-06 用户：「返回的时候周围有白框」）⭐⭐⭐⭐⭐
                //   iOS 26/27 的 push/pop 转场会把页面渲染成「带圆角的内缩卡片」，页与页之间、
                //   屏幕四周露出来的是 **window 的底色** ⇒ 浅色模式下系统默认是**白** ⇒ 真机一圈白框
                //   ⇒ 这里把 window 底色设成 Terminal.pageTop（页面渐变的顶色）⇒ 露出来的是主题色 ⭐⭐⭐
                .task { WindowBackdrop.apply() }
                // ⭐ P4（build 1046）：剪贴板提示条（顶部）
                .overlay(alignment: .top) {
                    if let p = clipPrompt {
                        ClipboardBanner(prompt: p, onImport: {
                            let msg = ClipboardImport.handle(p.text, kind: p.kind, store: sources, library: library)
                            Toast.show(msg)
                            clipPrompt = nil
                        }, onDismiss: { clipPrompt = nil })
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    }
                }
                // ⭐⭐⭐ **追更中心挂上两个仓 + 订阅自动同步 + 冷启动解锁**（2026-12-16）⭐⭐⭐
                .task {
                    ShelfUpdateCenter.shared.attach(library: library, sources: sources)
                    appLock.unlock()
                    // 订阅自动刷新：只刷超过 24 小时没刷的（不挡启动）
                    await SourceSubscriptionStore.shared.refreshDue(into: sources)
                    // ⭐ 兼容规则库热更新（2026-12-25）：24h 一次，拉远端 JS 预置层（补引擎没模拟的 API）
                    SourceCompatCenter.shared.applyToEngine()
                    await SourceCompatCenter.shared.refreshIfDue()
                    // ⭐ 适配补丁热更新（2026-12-25）：24h 一次，拉远端补丁改本机书源规则（不用发新包）
                    await SourcePatchCenter.shared.refreshIfDue(store: sources)
                    // ⭐ P4（build 1047）：启动后索引进 Spotlight
                    SpotlightIndexer.reindex(library.items)
                    // ⭐ build 1083：首次启动 ⇒ 新手引导；已看过引导 ⇒ 升级后弹「新版本有什么」
                    if OnboardingStore.isDone() {
                        checkWhatsNew()
                    } else {
                        showOnboarding = true
                    }
                }
                // ⭐⭐⭐ **前后台切换**：退后台上锁（快照拍到的是锁屏）+ 预约追更后台刷新 ⭐⭐⭐
                .onChange(of: scenePhase) { _, phase in
                    appLock.scenePhaseChanged(phase)
                    if phase == .active { checkClipboard() }
                    if phase == .background {
                        ShelfUpdateCenter.shared.scheduleBackgroundRefresh()
                        // ⭐⭐⭐⭐⭐ **退后台回收引擎温会话**（2026-12-20 build942「切去别的 App
                        //   再回来，轻阅被杀冷启动」根因）⭐⭐⭐
                        //   每个温会话攥着一个 JSContext + 整段 jsLib（NovelHub 1.3MB）
                        //   ⇒ 最多 4 个 ⇒ 挂起时内存占用大 ⇒ 用户切去照片等吃内存的 App
                        //   ⇒ iOS jetsam 优先杀「挂起且占内存大」的进程 ⇒ 回来就是冷启动 ⭐⭐⭐
                        //   ⇒ dropAll 的语义是**优雅退役**：正在跑的 op 照常完成并回传结果，
                        //   排队中的立刻报错（不悬挂），线程退出、JSContext 释放 ⇒ 挂起前瘦身 ⭐⭐⭐
                        //   ⇒ 回前台下一个 op 重建温会话（只付一次冷启动，比被杀强）⭐
                        LegadoEngineBackend.shared.dropAllSessions()
                    }
                }
                // ⭐⭐⭐⭐⭐ **开屏动画盖在最上面**（2026-12-06）⭐⭐⭐⭐⭐
                //   ⇒ 播完 / 点一下跳过 / 减弱动态效果开着 ⇒ 撤掉这一层露出首页
                //   ⇒ 配色读设置（默认青瓷）；设置页里改了 + 点「重播开屏」立刻能看
                .overlay {
                    if splash.showing {
                        SplashScreen(palette: SplashSettings.palette) {
                            splash.dismiss()
                        }
                        .transition(.opacity)
                    }
                }
                // ⭐⭐⭐⭐⭐ **应用锁盖在一切之上**（2026-12-16）：开屏动画也在它下面 ⇒
                //   锁着的时候连开屏都看不见内容；验证过了才露出来 ⭐⭐⭐
                // ⭐⭐⭐ covered = .inactive 的隐私遮罩（控制中心/切换器预览）⇒
                //   快照不露内容，但回前台不用扫脸（2026-12-17 修「控制中心就要扫脸」）⭐⭐⭐
                .overlay {
                    if appLock.locked || appLock.covered {
                        AppLockScreen(lock: appLock)
                            .transition(.opacity)
                    }
                }
                // ⭐ P4（build 1047）：隐私模式 —— 切后台 / 多任务时盖模糊（不锁 App）
                .overlay {
                    if privacyShield && scenePhase != .active {
                        PrivacyBlurView()
                            .transition(.opacity)
                    }
                }
                // ⭐⭐⭐ **文件 / 分享进来的书源**（2026-10-26）
                //   ⇒ 以前**没有这个入口** ⇒ 文件送进来了没人接 ⇒ 静默无反应（「选中打不开」）⭐⭐⭐
                // ⭐⭐⭐ **按类型分流**（2026-12-06 用户：「文件管理的文件导不进去」）⭐⭐⭐
                //   ⇒ 以前**不管什么文件都当书源 JSON 解析** ⇒ 主题包 / 图片送进来只报「不是合法书源」
                //   ⇒ 现在：主题包 → 主题仓；图片 → 壁纸；其余 → 书源（见 Core/IncomingFileRouter.swift）⭐
                .onOpenURL { url in
                    Task { @MainActor in
                        // ⭐ P4（build 1047）：qireaderlite:// 深链先走路由（快捷指令 / 外部链接）
                        if AppRouter.shared.handle(url) { return }
                        IncomingFileRouter.handle(url, sources: sources, library: library)
                    }
                }
                // ⭐ P4（build 1047）：Spotlight / Handoff 点回来 ⇒ 打开那本书
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, !id.isEmpty {
                        AppRouter.shared.openBook(id)
                    }
                }
                .onContinueUserActivity("com.qireaderlite.book") { activity in
                    if let id = activity.userInfo?["bookId"] as? String, !id.isEmpty {
                        AppRouter.shared.openBook(id)
                    }
                }
                // ⭐ P4（build 1047）：书架变了就重新索引 Spotlight
                .onChange(of: library.items.count) { _, _ in
                    SpotlightIndexer.reindex(library.items)
                }
                // ⭐ 分享扩展（build 1050）：别的 App 分享过来的文字 / 链接
                .onChange(of: router.pendingShare) { _, v in handleShared(v) }
                // 玻璃浓度注入 environment → 全站 25 处玻璃调用点自动跟随
                // （0 = 纯玻璃，0.85 = 乳白玻璃 ≈ 栖阅的 rgba(255,255,255,.82)）
                .environment(\.glassTint, glassTintPercent / 100 * GlassTintStore.maxVeil)
                // ⭐⭐⭐⭐⭐ **浏览器入口**（2026-11-21 移植柴阅的登录配套设施）⭐⭐⭐
                //   ⇒ 柴阅的引擎（站方 `java.startBrowser` / `startBrowserAwait`）要开浏览器 ⭐⭐⭐
                //   ⇒ 它把请求交给 `ChaiyueInteractionPresenter` ⇒ 那里弹这个 sheet ⭐⭐⭐
                //   ⇒ **轻阅的 `BrowserSheet` 早就写好了**（注释里就写着给这个用）⇒ 现在接上 ⭐⭐⭐
                // ⚠️⚠️⚠️ **【改造】根 View 只承载「没有阅读器在场」的浏览器**（2026-11-27）⭐⭐⭐
                //   阅读器是 `fullScreenCover` ⇒ **它的层级高于根上的 sheet** ⇒
                //   ⇒ 浏览器若挂在根上 ⇒ **被阅读器盖住** ⇒ 用户看到「点段评，浏览器不见了」⭐⭐⭐
                //   ⇒ 阅读器在场时改由**阅读器那层**的 `.sheet` 承载（浮在阅读器之上，柴阅原版行为）⭐⭐⭐
                .sheet(item: Binding(
                    get: { browserPresenter.item?.onReader == false ? browserPresenter.item : nil },
                    set: { browserPresenter.item = $0 }
                )) { item in
                    BrowserSheet(url: item.url, title: item.title, onFinish: item.onFinish,
                                      onCookieObserved: item.onCookieObserved, headers: item.headers)
                }
                // ⭐ build 1083：首次启动新手引导（3 步：导入书源 → 发现页 → 开始阅读）
                .fullScreenCover(isPresented: $showOnboarding) {
                    OnboardingView {
                        showOnboarding = false
                        checkWhatsNew()
                    }
                }
                // ⭐ build 1083：升级后弹一次「新版本有什么」（设置 → 更新日志可看全部历史）
                .sheet(isPresented: Binding(
                    get: { !whatsNewEntries.isEmpty },
                    set: { if !$0 { whatsNewEntries = [] } }
                )) {
                    WhatsNewSheet(entries: whatsNewEntries)
                        .presentationDetents([.medium, .large])
                }
        }
    }

    /// ⭐ build 1083：当前 build 有新东西就弹「新版本有什么」（每个 build 只弹一次）
    private func checkWhatsNew() {
        let cur = Int(AppBuildInfo.number) ?? 0
        guard cur > 0 else { return }
        let last = WhatsNewStore.lastSeen()
        if WhatsNewStore.shouldPrompt(current: cur, lastSeen: last) {
            let list = WhatsNewStore.entriesToShow(current: cur, lastSeen: last)
            if !list.isEmpty { whatsNewEntries = list }
        }
        // 不管有没有弹，都把「看过的 build」记成当前 ⇒ 同一版不重复弹
        if last != cur { WhatsNewStore.markSeen(cur) }
    }
}

/// ⭐⭐⭐⭐⭐ **window 底色**（2026-12-06 用户：「返回的时候周围有白框」）⭐⭐⭐⭐⭐
///
/// ⚠️ 为什么需要：iOS 26/27 的 push/pop 转场把页面渲染成「带圆角的内缩卡片」，
///   页与页之间、屏幕四周露出来的是 **UIWindow 的 backgroundColor**
///   ⇒ 浅色模式下系统默认是**白** ⇒ 真机上就是一圈白框 ⭐⭐⭐
///   ⇒ 设成 `Terminal.pageTop`（页面渐变的顶色；它是动态色 ⇒ 深浅外观切换时自动跟着变）
///
/// ⚠️ 不影响正常显示：每个页面自己的 `PageBackdrop` 会把整个屏幕铺满，
///   window 底色只在「转场露出的缝」里才看得见 ⭐
enum WindowBackdrop {
    @MainActor
    static func apply() {
        let color = UIColor(Terminal.pageTop)
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows { w.backgroundColor = color }
        }
    }
}

// MARK: - 外壳外观

/// ⭐⭐⭐ **外壳（书架/发现/搜索/设置/详情/弹窗）的深浅色** —— 阅读器有自己那一套，不受它影响 ⭐⭐⭐
enum ShellAppearance {
    static let key = "shell.appearance"
    static let auto = "system"
    static let light = "light"
    static let dark = "dark"

    /// `nil` = 跟随系统（`.preferredColorScheme(nil)`）
    static func scheme(_ raw: String) -> ColorScheme? {
        switch raw {
        case light: return .light
        case dark: return .dark
        default: return nil
        }
    }

    static func title(_ raw: String) -> String {
        switch raw {
        case light: return "浅色"
        case dark: return "深色"
        default: return "跟随系统"
        }
    }
}

// MARK: - 主题

// ⭐⭐⭐⭐⭐ **「星澜终端」配色**（2026-11-24 按 HTML 原型换肤）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么改这里就等于「全 App 换肤」** ⭐⭐⭐
//   所有页面的配色都走 `Theme.xxx` ⇒ ⇒ **只改这一处常量** ⇒ 全 App 一次变深空玻璃 ⭐⭐⭐
//   ⇒ **不要去各个页面里手改颜色**（会漂、且下次换肤又要改一遍）⭐⭐⭐
enum Theme {
    /// 页面底色（深空 #070912）
    static let bg = Terminal.bg
    /// 卡片底（玻璃）
    static let card = Terminal.glass
    /// 主文字（#eef2ff）
    static let ink = Terminal.ink
    /// 次级文字
    static let sub = Terminal.dim
    /// ⭐⭐⭐ **主强调色**（默认青 #7dd3fc；用户在「设置 → 全局主题」里改过就用那套）⭐⭐⭐
    ///   ⚠️ 改成【静态读 UserDefaults】⇒ SwiftUI 不会自己刷新 ⇒ 靠 RootView 的 `.id(appTheme.revision)` 重画 ⭐⭐⭐
    static var accent: Color {
        let raw = UserDefaults.standard.integer(forKey: AppThemeKeys.accent)
        return raw == 0 ? Terminal.cyan : Color(uiColor: UIColor(appHex: UInt32(truncatingIfNeeded: raw)))
    }
    /// 分隔线（白描边）
    static let line = Terminal.edge
}

extension View {
    /// 统一的卡片外观，全局收口一处
    func cardStyle(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            // ⭐⭐⭐ **深色底上卡片要有一圈描边**，否则玻璃的边界看不出来（浅色底上靠阴影就够）⭐⭐⭐
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 4)
    }
}

/// 远程封面：内存缓存 + 同址合流 + 后台缩样
/// ⚠️ 以前每次视图出现都重新下载并全尺寸解码（766KB 的 webp 解成几千像素宽的位图，
///   只为显示 64×88 的缩略图）⇒ 书架/搜索滚动时主线程解码 + 重复网络 = 掉帧。
///   现在：命中缓存直接出图（无转圈闪烁）；同一 URL 并发只下载一次；
///   解码用 ImageIO 按显示尺寸缩样，且在后台线程做。
struct CoverImage: View {
    let url: String
    var width: CGFloat = 64
    var height: CGFloat = 88

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.sub.opacity(0.12))
            if let img = image {
                // ⭐ build 1052（2026-12-27「动画质量要增加」）：封面到位**淡入 + 微放大**，
                //   不再「啪」一下硬切进来（占位块 → 封面的过渡有质感）⭐⭐⭐
                Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if failed {
                Image(systemName: "book.closed")
                    .font(.system(size: width * 0.34))
                    .foregroundStyle(Theme.sub.opacity(0.5))
            } else {
                ProgressView().scaleEffect(0.6)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        // ⚠️ 只在「有没有图」这件事翻转时才动（不是每帧）；减弱动态效果 ⇒ 不动 ⭐⭐⭐
        .animation(Motion.reduceMotion ? nil : Motion.spring(0.36, 0.86), value: image == nil)
        .task(id: url) { await load() }
    }

    private func load() async {
        let pixel = Int((max(width, height) * UIScreen.main.scale).rounded(.up))
        // 缓存命中：同步出图，不闪占位、不发请求、不打日志
        if let hit = CoverLoader.shared.cached(url: url, pixel: pixel) {
            image = hit; failed = false
            return
        }
        // ⭐⭐⭐⭐⭐ **站方的封面 URL 带 `,{…}` 后缀（请求头）⇒ 必须拆开 + 带头请求**
        //   ⇒ 不拆 ⇒ 后缀被百分号编码（`%7B`）⇒ 拆不出来 ⇒ 404 / CDN 403 ⇒ **占位图** ⭐⭐⭐
        guard let req = AnalyzeUrl.request(url) else {
            engineLog("[封面] URL 解析失败：\(String(url.prefix(120)))")
            failed = true; return
        }
        let result = await CoverLoader.shared.load(url: url, request: req, pixel: pixel)
        if let img = result.image {
            image = img; failed = false
        } else {
            failed = true
        }
    }
}

/// 封面加载器：内存缓存（按 URL+像素尺寸）+ 同址合流 + 后台缩样解码
@MainActor
final class CoverLoader {
    static let shared = CoverLoader()

    struct Result: @unchecked Sendable { let image: UIImage?; let status: Int; let bytes: Int; var note: String = "" }

    /// ⭐⭐⭐⭐⭐ **实现已收进【图片引擎】**（2026-12-21 · Core/ImageEngine.swift）⭐⭐⭐⭐⭐
    ///   · 两级缓存（内存按**字节预算** + 磁盘 LRU）⇒ 封面不再「退出 App 就白下」⭐⭐⭐
    ///   · 缩样解码统一在引擎里（这里原来自己抄了一份 ImageIO 逻辑）⭐⭐⭐
    ///   · 预取窗口统一由引擎管（可见窗口外 N 张，去重）⭐⭐⭐
    /// ⇒ **这里只留门面** ⇒ 调用点零改动 ⭐⭐⭐
    private let engine = ImageEngine.shared

    func cached(url: String, pixel: Int) -> UIImage? {
        // ⚠️ 引擎里存的是 CGImage（后台路径不碰 UIKit）⇒ 这里（@MainActor 门面）才造 UIImage ⭐⭐⭐
        guard let cg = engine.cached(url: url, pixelWidth: pixel) else { return nil }
        return UIImage(cgImage: cg)
    }

    func load(url: String, request: URLRequest, pixel: Int) async -> Result {
        let r = await engine.load(url: url, request: request, pixelWidth: pixel)
        // 日志留在主线程打（诊断体系不变）；缓存命中不打 ⇒ 滚动不再刷屏
        // ⭐ 「取消」不是「失败」：自检面板按关键词判红 ⇒ 取消单独归类，不污染错误计数
        if r.status == -999 {
            engineLog("[封面] 请求已取消（视图已离开，正常）")
        } else if r.status == -1 {
            engineLog("[封面] 请求失败：\(String(r.note.prefix(80)))")
        } else {
            engineLog("[封面] \(request.url?.absoluteString ?? "") 状态=\(r.status) 字节=\(r.bytes)")
        }
        // ⚠️ 引擎给的是 CGImage ⇒ UIImage 在**这里**（@MainActor 门面）造 ⭐⭐⭐
        let ui = r.image.map { UIImage(cgImage: $0) }
        return Result(image: ui, status: r.status, bytes: r.bytes, note: r.note)
    }
}

// MARK: - 通用状态视图

struct EmptyHint: View {
    let icon: String
    let title: String
    var subtitle: String = ""

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Theme.sub.opacity(0.6))
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.sub)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ErrorHint: View {
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 34)).foregroundStyle(.orange)
            Text(message).font(.subheadline).foregroundStyle(Theme.sub)
                .multilineTextAlignment(.center).padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
