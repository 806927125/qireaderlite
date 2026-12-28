import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **柴阅阅读器的宿主视图**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **这里是「老阅读器 → 柴阅阅读器」的换乘点** ⭐⭐⭐：
//   以前这里开的是**我们自己手写**的那套阅读界面（WebView + 自研原生分页/滚动）⭐⭐⭐
//   ⇒ 现在换成**柴阅的 `ReaderContainer`**（`ChaiyueReader` 模块）
//     ⇒ 阅读正文界面 = **柴阅原版**（皮肤 / 页眉页脚 / 章节号装饰 / 段评气泡 / 朗读 / 目录 / 书签）⭐⭐⭐
//
// ⚠️ **命名纪律**：本文件 `import ChaiyueReader` ⇒ 柴阅的 `Book` / `BookSource` 也进了命名空间，
//   而宿主 App 侧同名 ⇒ 所以宿主类型一律写 `QiBook` / `QiChapter`（本地别名，唯一）⭐⭐⭐
struct ChaiyueReaderScreen: View {
    /// 轻阅侧的书
    let book: QiBook
    /// 轻阅侧的目录（详情页已经取好 ⇒ 直接喂给柴阅 ⇒ 不重复请求站方）⭐⭐⭐
    let chapters: [QiChapter]
    /// 从哪一章开始读（nil = 接着上次读的）
    let start: QiChapter?
    /// ⭐⭐⭐⭐⭐ **详情页封面在窗口里的位置**（2026-12-06 用户：「详情页进阅读界面加个转场动画」·「打开书本一样的动画」）⭐⭐⭐⭐⭐
    ///   ⇒ 柴阅的开书动画（封面绕左边缘翻开 + 正文页从封面位置放大到全屏）**本来就有**，
    ///     只是以前宿主没把位置传给它（origin 恒为 nil）⇒ 一直只播 0.38 秒淡入 ⭐⭐⭐
    ///   ⇒ 现在把位置传进去 ⇒ 真正「翻开书」⭐⭐⭐
    /// ⚠️⚠️⚠️ **必须是 var，不能写 let**（2026-12-06 沙盒 swiftc 实测）：
    ///   「let + 默认值」**不会**进 memberwise init ⇒ 详情页传 origin: 会报
    ///   「extra argument 'origin' in call」⇒ 只有 var + 默认值才能被传参 ⭐⭐⭐
    var origin: CGRect? = nil

    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    /// ⭐⭐⭐⭐⭐ **柴阅的外观档（system / light / dark）** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么宿主要读这个键**（2026-11-26 真机「日间夜间切换不了」）⭐⭐⭐：
    ///   柴阅的「日间 / 夜间」按钮调 `app.appearance.force(...)` ⇒ 包内 `AppearanceStore`
    ///   ⇒ 它**以前**改整个窗口的 `overrideUserInterfaceStyle`，
    ///   而轻阅**根部强制 `.preferredColorScheme(.dark)`** ⇒ 两边打架 ⇒ **切不动** ⭐⭐⭐
    ///   ⇒ 现在 `AppearanceStore.apply()` 只把状态写进 UserDefaults（键 `appearance`），
    ///     由**阅读器这一层**用 SwiftUI 的 `.preferredColorScheme` 施加 ⇒
    ///     **只有阅读器变浅色，轻阅其它界面永远深色**（玻璃按钮不乳白）⭐⭐⭐
    @AppStorage("appearance") private var appearance: String = "system"

    /// 宿主对象（造柴阅的 `AppModel` + 镜像书架/书源/目录）
    @State private var host: ChaiyueReaderHost?
    /// 柴阅的「打开阅读器」请求
    @State private var launch: ReaderLaunch?
    /// 起不来时的兜底提示（柴阅的阅读器是全屏的 ⇒ 我们自己给一个能退出来的界面）⭐⭐⭐
    @State private var errorText: String?
    /// ⭐⭐⭐ **划词「AI 解释」面板**（2026-12-24）：vendor 划词菜单的钩子 
    /// `ReaderAIAction.onExplain` 把选中的字丢给 `AIExplainCenter` ⇒ 这里 .sheet 弹出来
    @ObservedObject private var aiExplain = AIExplainCenter.shared
    /// ⭐⭐⭐ **AI 本章小结面板**（2026-12-24）：更多菜单钩子 `ReaderAIAction.onSummarize` ⇒ `AISummaryCenter` ⇒ 这里 .sheet
    @ObservedObject private var aiSummary = AISummaryCenter.shared
    /// ⭐⭐⭐ **书摘卡片面板**（2026-12-26「全做」P2）：划词菜单钩子 `ReaderAIAction.onShareCard` ⇒ `QuoteCardCenter` ⇒ 这里 .sheet
    @ObservedObject private var quoteCard = QuoteCardCenter.shared
    /// ⭐⭐⭐⭐⭐ **退出时问一句「是否加入书架」**（2026-12-10 用户：「退出阅读要弹出是否加入书架」）⭐⭐⭐⭐⭐
    ///   ⇒ 已经在书架上的不打扰；没在架上的才问
    ///   ⇒ 选「加入」后【继续退出】，进度一并写回轻阅的书库 ⭐⭐⭐
    @State private var pendingAddToShelf = false
    /// ⭐⭐⭐ 【改造·进出动画掉帧】阅读器在场期间冻结宿主背景（2026-12-18「进出阅读器的动画掉帧，不减动画」）：
    ///   开书/合书转场那零点几秒里，底下书架/详情页的 TerminalBackdrop 光球/星屑仍满帧率驱动
    ///   ⇒ 跟转场抢主线程/GPU ⇒ 掉帧。阅读器是 fullScreenCover，底下本来也看不见
    ///   ⇒ 在场期间把 ScrollGate 计数 +1 冻住宿主背景、离场 -1 无缝续播 ⇒ 帧预算全留给转场 ⭐⭐⭐
    ///   ⚠️ 只冻【宿主背景】，阅读器自己的开书/合书/翻页动画一字未动 ⭐⭐⭐
    @State private var bgGate = false
    /// ⭐⭐⭐ 用眼提醒（build 1037）：连续看满 N 分钟弹卡片（Core/EyeCare.swift 算，这里只管弹）⭐⭐⭐
    @State private var eyeCareShown = false
    @AppStorage("reader.eyeCare") private var eyeCareOn = true
    @AppStorage("reader.eyeCareMinutes") private var eyeCareMinutes = 20.0
    @Environment(\.scenePhase) private var scenePhase
    /// ⭐⭐⭐ 手写批注（build 1034）：vendor 钩子 ReaderAIAction.onInk 把 editing 置真 ⇒ 这层盖画板 ⭐⭐⭐
    @ObservedObject private var inkEdit = InkEditCenter.shared

    /// ⭐ 灵动岛（build 1048）：现在读到第几章 / 章名 / 总章数
    private var liveChapterIndex: Int { host?.app.readerPage.chapter ?? 0 }
    private var liveChapterTitle: String {
        let i = liveChapterIndex
        return (i >= 0 && i < chapters.count) ? chapters[i].title : ""
    }
    private func startLiveActivity() {
        ReaderLiveActivity.start(bookName: book.name, chapterTitle: liveChapterTitle,
                                 chapterIndex: liveChapterIndex, chapterCount: chapters.count)
    }

    var body: some View {
        ZStack {
            // ⚠️ build 1036 换源：用 @State launch（换源后 vendor 会 app.openReader(新书) ⇒ 这里跟着换）
            if let host, let launch = launch ?? host.launch {
                // ⭐⭐⭐⭐⭐ **柴阅的阅读界面本体** ⭐⭐⭐⭐⭐
                //   · `ReaderContainer` = 柴阅 `App/Sources/Reader/ReaderContainer.swift` 原版 ⭐⭐⭐
                //   · `.environment(host.app)` = 柴阅的 `@Environment(AppModel.self)` ⭐⭐⭐
                //     （AppModel 是**我们 App 侧**造的 ⇒ shim 在宿主，不在包里）⭐⭐⭐
                ZStack {
                    ReaderContainer(launch: launch)
                        // ⭐ 换源（build 1036）：换一本书 ⇒ 换 identity ⇒ @State model 重新建（不然还是旧书）
                        .id(launch.id)
                        .environment(host.app)
                        // ⭐⭐⭐⭐⭐ **上滑返回**（2026-12-05 用户：「我说的是上滑返回」）⭐⭐⭐⭐⭐
                        //   ⇒ 从屏幕底部往上滑 ⇒ 退出阅读器（走柴阅自己的关闭路径 ⇒ 进度照常回写）⭐⭐⭐
                        // ⭐⭐⭐⭐⭐ **上滑返回走柴阅自己的合书路径**（2026-12-06 用户：「上滑返回退出动画也要有」·「缩小飞回封面」）⭐⭐⭐⭐⭐
                        //   ⚠️ 以前是直接把 app.reader 置 nil ⇒ 阅读器被硬撤掉 ⇒ 没有任何退出动画
                        //   ⇒ 现在 readerCloseRequest += 1 ⇒ 柴阅的 close() 播「页面缩回封面 + 封面翻回去」⭐⭐⭐
                        // ⭐⭐⭐ 2026-12-16 用户：「自动翻页生效但是按钮点不了」⇒ 自动翻页条在场也不挂热区
                        //   （跟朗读条同一条规矩：控制条在场 ⇒ 手势让位，按钮才点得动）⭐⭐⭐
                        .readerSwipeUpBack(isEnabled: !host.app.readerMenuVisible && !host.app.readerSpeechVisible && !host.app.readerAutoTurnVisible && !inkEdit.editing) { host.app.readerCloseRequest += 1 }
                    // ⭐⭐⭐ 手写批注层（build 1034）：只读显示本页笔迹；编辑时盖整页画板 + 工具条 ⭐⭐⭐
                    InkLayer(key: inkKeyNow)
                }
            } else if let errorText {
                failure(errorText)
            } else {
                // ⭐⭐⭐ **准备阶段：透明底 + 封面摆在原位**（2026-12-06 用户：「进入效果应该是打开书本的动效」）
                //   ⚠️ 以前这里是 Color.black ⇒ 模态一出现就黑一下，详情页也没了
                //   ⇒ 现在透明（详情页留在下面）+ 封面在原位 ⇒ 跟开书动画的第一帧**对齐** ⭐⭐⭐
                Color.clear.ignoresSafeArea()
                    .overlay {
                        if let origin {
                            CoverImage(url: book.cleanCover, width: origin.width, height: origin.height)
                                .position(x: origin.midX, y: origin.midY)
                        } else {
                            ProgressView().tint(.white)
                        }
                    }
            }
        }
        .task { prepare() }
        // ⭐⭐⭐ 用眼提醒（build 1037）：每 20 秒看一次要不要弹（Core/EyeCare 判；弹完把锚点拨到 now）⭐⭐⭐
        .task {
            EyeCare.mark(Date().timeIntervalSince1970)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                let now = Date().timeIntervalSince1970
                let hit = EyeCare.due(now: now, anchor: EyeCare.anchor(),
                                      intervalMinutes: eyeCareMinutes, enabled: eyeCareOn)
                if hit && !eyeCareShown {
                    EyeCare.mark(now)
                    eyeCareShown = true
                }
            }
        }
        // ⭐ 切后台 / 回前台都重新起算（锁屏那一会儿不能算「看了 20 分钟」）
        .onChange(of: scenePhase) { _, _ in
            EyeCare.mark(Date().timeIntervalSince1970)
        }
        .overlay {
            if eyeCareShown { eyeCareCard }
        }
        // ⭐⭐⭐⭐⭐ **浏览器浮在【阅读器】之上**（2026-11-27 真机「段评要先回详情页」）⭐⭐⭐⭐⭐
        //   根 View 的 sheet 被 `fullScreenCover`（阅读器）压住 ⇒ 浏览器看不见 ⇒
        //   ⇒ 阅读器在场时改由**这一层**承载浏览器 ⇒ 浮在阅读器之上 ⇒ 关掉浏览器就回到正文 ⭐⭐⭐
        .sheet(item: Binding(
            get: { BrowserPresenter.shared.item?.onReader == true ? BrowserPresenter.shared.item : nil },
            set: { BrowserPresenter.shared.item = $0 }
        )) { item in
            BrowserSheet(url: item.url, title: item.title, onFinish: item.onFinish,
                                      onCookieObserved: item.onCookieObserved, headers: item.headers)
        }
        // ⭐⭐⭐ **划词「AI 解释」结果面板**（2026-12-24）：浮在阅读器之上（同浏览器那条路）⭐
        .sheet(item: $aiExplain.ask) { ask in
            AIExplainSheet(text: ask.text)
        }
        // ⭐⭐⭐ **AI 本章小结面板**（2026-12-24）：浮在阅读器之上（同 AI 解释那条路）⭐
        .sheet(item: $aiSummary.ask) { ask in
            AISummarySheet(ask: ask)
        }
        // ⭐⭐⭐ **书摘卡片面板**（2026-12-26「全做」P2）：划词菜单「书摘卡片」→ QuoteCardCenter ⇒ 这里 .sheet
        .sheet(item: $quoteCard.ask) { ask in
            QuoteCardSheet(ask: ask)
        }
        .onAppear {
            // ⭐ 把 vendor 划词菜单的「AI 解释」接到宿主（不接 ⇒ 菜单点了只 island 提示）
            ReaderAIAction.onExplain = { text in AIExplainCenter.shared.request(text) }
            // ⭐ 书摘卡片（2026-12-26「全做」P2）：划词菜单「书摘卡片」→ 宿主弹 QuoteCardSheet
            ReaderAIAction.onShareCard = { text, book, chapter in
                QuoteCardCenter.shared.request(text: text, book: book, chapter: chapter)
            }
            // ⭐ 加入生词本（2026-12-26「全做」P2）：划词菜单「加入生词本」→ VocabStore 落盘 + 轻提示
            ReaderAIAction.onAddVocab = { text, book, chapter in
                let ok = VocabStore.add(word: text, book: book, chapter: chapter)
                Toast.show(ok ? "已加入生词本（设置 → 生词本）" : "没存进生词本：词条是空的")
            }
            // ⭐⭐⭐ 手写批注（build 1034）：阅读器「更多 → 手写批注」⇒ 开画板 ⭐⭐⭐
            ReaderAIAction.onInk = { InkEditCenter.shared.editing = true }
            // ⭐⭐⭐ 阅读器内换源（build 1036）：vendor 更多菜单「换源」的面板换成宿主的 SourceSwitchSheet ⭐⭐⭐
            //   ⚠️ 环境对象（sources / library）往里显式塞：这个 sheet 是 vendor 那边弹的 ⇒ 不靠隐式继承
            ReaderAIAction.changeSource = { [weak host] chaiyueBook, onChanged in
                let chapter = host?.app.readerPage.chapter ?? 0
                let view = ReaderChangeSourceSheet(sourceBook: chaiyueBook, currentChapter: chapter) { newBook in
                    onChanged(newBook)
                }
                .environmentObject(sources)
                .environmentObject(library)
                return AnyView(view)
            }
            BrowserPresenter.shared.readerPresented = true
            // ⭐ 灵动岛（build 1048）：开书就把「书名 + 当前章 + 进度」挂上锁屏 / 灵动岛
            startLiveActivity()
            // ⭐ 进场即冻宿主背景（开书转场不被底下光球抢帧）；计数式，离场解除 ⭐
            if !bgGate { bgGate = true; ScrollGate.shared.depth += 1 }
        }
        .onDisappear {
            BrowserPresenter.shared.readerPresented = false
            // ⭐ 灵动岛（build 1048）：退出阅读器就把实时活动收掉
            ReaderLiveActivity.end()
            // ⚠️ 用户直接关阅读器而浏览器还开着 ⇒ 收掉浏览器并**回调空结果**
            //   （不回调 ⇒ 站方等的 `startBrowserAwait` 结果永远不来 ⇒ 卡死）⭐⭐⭐
            BrowserPresenter.shared.dismissIfReading()
            // ⭐ 离场摘掉「AI 本章小结」钩子（闭包弱引用 host ⇒ 不留环）
            ReaderAIAction.onSummarize = nil
            // ⭐ 离场摘掉「书摘卡片」钩子
            ReaderAIAction.onShareCard = nil
            // ⭐ 离场摘掉「加入生词本」钩子
            ReaderAIAction.onAddVocab = nil
            // ⭐ 离场摘掉「手写批注」钩子 + 关画板
            ReaderAIAction.onInk = nil
            InkEditCenter.shared.editing = false
            // ⭐ 离场摘掉「阅读器内换源」钩子
            ReaderAIAction.changeSource = nil
            // ⭐ 离场解除冻结 ⇒ 宿主背景无缝续播（合书转场期间仍冻着，转场完才恢复）⭐
            if bgGate { bgGate = false; ScrollGate.shared.depth -= 1 }
        }
        // ⭐⭐⭐ 柴阅的阅读器关闭时会 `app.closeReader()` ⇒ `app.reader` 置 nil ⇒ 这里跟着收摊 ⭐⭐⭐
        .onChange(of: host?.app.reader) { _, newValue in
            if newValue == nil, launch != nil {
                close()
            } else if let newValue, newValue.id != launch?.id {
                // ⭐⭐⭐ 阅读器内换源（build 1036）：vendor 的 onChanged 走 app.openReader(新书)
                //   ⇒ app.reader 换了个新 launch ⇒ 这边跟着换 ⇒ ReaderContainer 重建 ⇒ 新书开读
                launch = newValue
            }
        }
        // ⭐⭐⭐⭐⭐ **阅读器这一层的外观**（叶子优先 ⇒ 盖过根部的强制深色）⭐⭐⭐⭐⭐
        //   · 「日间」⇒ 包内 AppearanceStore 写 `appearance=light` ⇒ 这里切成浅色 ⇒
        //     纸面换成 `lightTheme` 槽、玻璃面板变浅 ⭐⭐⭐
        //   · 「自动」档在轻阅里**按深色处理**（轻阅全局强制深色 ⇒ 跟随系统会打回原形）⭐⭐⭐
        // ⭐ 灵动岛（build 1048）：翻章就更新实时活动（书名不动，章名/章号/进度跟着改）
        .onChange(of: host?.app.readerPage.chapter) { _, _ in
            ReaderLiveActivity.update(chapterTitle: liveChapterTitle, chapterIndex: liveChapterIndex,
                                      chapterCount: chapters.count)
        }
        .preferredColorScheme(appearance == "light" ? .light : .dark)
        // ⭐⭐⭐⭐⭐ **退出时问「是否加入书架」**（2026-12-10 用户要求）⭐⭐⭐⭐⭐
        .alert("加入书架", isPresented: $pendingAddToShelf) {
            Button("加入书架") {
                library.add(book)   // ⭐ 先入架 ⇒ 下面的进度回写才有地方落
                finishClose()
            }
            Button("暂不") { finishClose() }
        } message: {
            Text("《\(book.name)》还不在书架里，要加进去吗？（会一并记住你读到哪一页）")
        }
    }

    /// ⭐ 用眼提醒卡片（build 1037）：上面盖一层暗幕 + 一张玻璃卡；点「知道了」关掉并重新计时
    private var eyeCareCard: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "eye")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.accent)
                Text(EyeCare.title())
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text(EyeCare.detail(minutes: eyeCareMinutes))
                    .font(.footnote)
                    .foregroundStyle(Theme.sub)
                    .multilineTextAlignment(.center)
                Button {
                    eyeCareShown = false
                    EyeCare.mark(Date().timeIntervalSince1970)
                } label: {
                    Text("知道了")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 22)
                        .frame(height: 40)
                }
                .glassCapsule()
                .buttonStyle(.plain)
            }
            .padding(22)
            .frame(maxWidth: 300)
            .glassCard(cornerRadius: 20, strong: true)
        }
    }

    /// ⭐⭐⭐ 手写批注的键（build 1034）：书 | 章 | 本页稳定起点 —— 跟 vendor 透出来的 app.readerPage 一致 ⭐⭐⭐
    private var inkKeyNow: String {
        let page = host?.app.readerPage ?? ReaderPageInfo()
        return InkNoteCore.key(book: book.id, chapter: page.chapter, startOffset: page.startOffset)
    }

    // MARK: - 准备

    @MainActor
    private func prepare() {
        guard host == nil, errorText == nil else { return }
        // ⭐⭐⭐⭐⭐ **准备阶段日志**（2026-11-28 · 真机「点开始阅读闪退」取证）⭐⭐⭐⭐⭐
        //   ⇒ 日志最后一条 = 崩在哪一步 ⇒ 宿主写进「引擎日志」面板 ⇒ App 内可见 ⭐⭐⭐
        engineLog("[流光阅读器] prepare 开始 · 书=\(book.name) · 目录=\(chapters.count) 章")
        let source = sources.source(id: book.origin)
        let progress = library.item(for: book.id)?.lastChapterIndex ?? 0
        engineLog("[流光阅读器] 取到源=\(source?.bookSourceName ?? "(无)") · 轻阅进度章=\(progress)")
        let h = ChaiyueReaderHost(book: book,
                                  chapters: chapters,
                                  start: start,
                                  source: source,
                                  libraryItems: library.items,
                                  progressIndex: progress,
                                  origin: origin)
        // ⚠️ **先校验再挂上去**（挂上去就进 `if let host, let launch` 分支 ⇒ 兜底界面永远看不见）⭐⭐⭐
        // ⚠️ 用 `chaiyueBook`（两种模式都有）而不是 `launch`（漫画模式是 nil）⭐⭐⭐
        if h.chaiyueBook.name.isEmpty {
            errorText = "这本书的信息不完整（书名是空的）"
            return
        }
        host = h
        launch = h.launch
        // ⭐⭐⭐ 汉字注音（build 1033）：把宿主的读音表注进排图层（原生分页 + 网页主题两条路共用）⭐⭐⭐
        //   ⚠️ 开关是 UserDefaults 的 reader.pinyin（宿主设置页写），这里只给「文本 → 读音区间」的函数
        ReaderPinyin.install { PinyinRuby.ranges($0) }
        // ⭐ 把 vendor「更多 → AI 本章小结」接到宿主（弱引用 host：阅读器关了自动失效）
        ReaderAIAction.onSummarize = { [weak h] in h?.requestChapterSummary() }
        engineLog("[流光阅读器] prepare 完成 · launch=\(h.launch == nil ? "nil(漫画)" : "有")")
    }

    // MARK: - 关闭

    @MainActor
    private func close() {
        // ⭐⭐⭐⭐⭐ **退出时问一句「是否加入书架」**（2026-12-10 用户要求）⭐⭐⭐⭐⭐
        //   ⇒ 已经在书架上的不打扰（别每次退出都弹）
        //   ⇒ 选「加入」⇒ 加进书架 ⇒ 再走 finishClose()（进度照常写回）⭐⭐⭐
        if !library.contains(book) {
            pendingAddToShelf = true
            return
        }
        finishClose()
    }

    /// ⭐⭐⭐ 真正退出（进度回写 + 关掉这次 dismiss 的动画）
    @MainActor
    private func finishClose() {
        // ⭐⭐⭐ 进度回写：柴阅写的是它自己的书架仓 ⇒ 轻阅的书库要手动搬回来 ⭐⭐⭐
        host?.writeBackProgress(to: library)
        // ⭐⭐⭐⭐⭐ **收摊不要再滑下去**（2026-12-06 用户：「上滑返回退出动画也要有」·「缩小飞回封面」）⭐⭐⭐⭐⭐
        //   合书动画（页面缩回封面 + 封面翻回去）**已经播完**了 ⇒ 这时再让模态往下滑，
        //   刚飞回去的封面会跟着一起滑走 ⇒ 很难看
        //   ⇒ 关掉这次 dismiss 的动画 ⇒ 画面停在「封面回到详情页原位」⭐⭐⭐
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { dismiss() }
    }

    // MARK: - 兜底

    private func failure(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("返回") { dismiss() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.16), in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

// MARK: - ⭐⭐⭐⭐⭐ **阅读器「上滑返回」**（2026-12-05 用户：「我说的是上滑返回」）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么需要**：阅读器是 `fullScreenCover` ⇒ **系统没有边缘返回手势**
//   ⇒ 想退出只能找顶栏那个返回按钮（还常被「沉浸模式」藏起来）⇒ 单手够不着 ⭐⭐⭐
//
// ⭐⭐⭐ **手势**：**从屏幕底部往上滑**
//   · 底部热区（默认 36pt 高，通栏，可调）
//   · ⭐⭐⭐ **页面本体不动**（栖阅同款：2026-12-28 用户「上滑的时候下面的页面不要一起拖上来啊」）
//     ⇒ 只在屏幕下方浮出**砖红圆形 ✕**，松手才播「缩回封面」动画
//     ⇒ 底下的书架页不会被一路带着上来 ⭐⭐⭐
//   · 松手**双重判定**：上滑超过 96pt **或** 快甩（预测落点超过 180pt）⇒ 退出
//   · ⚠️ 热区**只在最底下 36pt** ⇒ 中间/上面的翻页、滚动、点按**完全不受影响** ⭐⭐⭐
//   · ⚠️⚠️⚠️ **不用左缘热区**：左缘是「仿真 / 水波 / 错位」翻页的起点
//     ⇒ 抢了它，上一页就翻不了（2026-12-05 第一版就踩了这个坑）⭐⭐⭐
struct ReaderSwipeUpBackModifier: ViewModifier {
    /// ⭐⭐⭐⭐⭐ **总开关：现在该不该挂热区**（由【调用方】合成后传进来）⭐⭐⭐⭐⭐
    ///   ⚠️⚠️⚠️ **这里绝不能再用环境读 AppModel**（@Environment 那个写法）：
    ///     修饰器挂在 .environment(host.app) 的**外层** ⇒ SwiftUI 的环境**只往下传、不往上传**
    ///     ⇒ 修饰器读不到 AppModel ⇒ 首次渲染直接 fatal error ⇒ **点「立即阅读」就闪退**（build423 实证）
    ///   ⇒ 值由调用方传（调用方在环境**里面**，读得到）⭐⭐⭐
    ///   ⭐ 两个条件都由调用方合成（2026-12-06 用户：「朗读窗口显示的话，上滑返回手势也不要生效」）：
    ///     ① 菜单（窗口）显示 ⇒ 底栏一排按钮会被热区吃掉点按
    ///     ② 朗读条在场 ⇒ 用户要求手势也不要生效
    var isEnabled: Bool
    /// 底部热区基础高度（pt）
    var height: CGFloat = 36
    /// ⭐⭐⭐ **热区向底边额外延伸的量**（2026-12-16 改：热区贴底 0~(height+bottomInset)）⭐⭐⭐
    ///   历史：2026-12-06 曾把它当「热区离屏底的距离」往上挪（怕盖住朗读条按钮）；
    ///   893 又缩成窄带 ⇒ 真机「上滑返回没有了」（底边起手够不着）⭐⭐⭐
    ///   ⇒ 现在：热区总高 = height + bottomInset = 132pt，**贴着屏幕底**（够得着底边起手）；
    ///     「不盖控制条」改由 isEnabled 保证（控制条在场整条不挂）⇒ 不再靠挪位置避让 ⭐⭐⭐
    var bottomInset: CGFloat = 96
    /// 松手达到阈值 ⇒ 退出阅读器
    var onBack: () -> Void

    /// 往上滑了多少（pt，往上为正）
    @State private var dragUp: CGFloat = 0
    @State private var active = false

    /// 退出阅读器：页面本体本来就不动（栖阅同款）⇒ 这里只把 ✕ 收掉 + 交给柴阅 close()（缩回封面）；
    /// 上滑够远 / 点圆圈的 ✕ 都走这一条路 ⭐⭐⭐
    private func finishExit() {
        guard active else { return }
        withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: 0.72)) {
            active = false
            dragUp = 0
        }
        onBack()
    }

    func body(content: Content) -> some View {
        content
            // ⭐⭐⭐ build 1058（2026-12-28 用户：「上滑的时候下面的页面不要一起拖上来啊」）：
            //   **页面本体完全不动**（栖阅参考视频同款：整段上滑期间页面零位移，
            //   底下那页不会被一路带着上来）⇒ 只有屏幕下方浮出砖红圆形 ✕ + 松手才播合书动画 ⭐⭐⭐
            .overlay {
                // ⭐⭐⭐ build 1056（2026-12-28 用户：「改成我发你视频的样式，上滑出现一个圆圈的叉叉」）：
                //   栖阅同款：上滑跟手时屏幕下方出现一个**砖红圆形 ✕ 按钮**（直径 56pt，中心在屏幕高度 77%）
                //   ⇒ 跟手全程都在；滑一半松手弹回 ⇒ 它跟着收回；点它直接退出阅读器 ⭐⭐⭐
                GeometryReader { geo in
                    if active {
                        Button {
                            finishExit()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 56, height: 56)
                                .background(Color(red: 0.631, green: 0.243, blue: 0.196), in: Circle())
                                .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
                        }
                        .buttonStyle(.plain)
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.77)
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                    }
                }
                .allowsHitTesting(active)
                .animation(.spring(response: 0.3, dampingFraction: 0.78), value: active)
            }
            .overlay(alignment: .bottom) {
                // ⭐⭐⭐ **总开关 isEnabled = 菜单隐藏 且 朗读条不在场**（2026-12-06 用户两条要求）⭐⭐⭐
                //   ① 窗口（菜单）显示 ⇒ 底栏一排按钮会被热区吃掉点按 ⇒ 不挂
                //   ② 朗读条在场 ⇒ 用户要求手势也不要生效 ⇒ 不挂
                //   ⇒ 两者都不在场才挂，且热区**挪到朗读条上方**（bottomInset）做双保险 ⭐⭐⭐
                if isEnabled {
                // ⭐ 底部热区（透明）
                // ⚠️⚠️⚠️ **热区必须贴屏幕底、够得着底边**（2026-12-16 真机「上滑返回没有了」）：
                //   893 为让自动翻页条按钮点得动，把热区缩成「底边上方 96~132pt 的窄带」
                //   ⇒ 但用户上滑是从**屏幕最底边**起手（0~36pt）⇒ 那块不在热区里 ⇒ 手势起不来 ⭐⭐⭐
                //   ⇒ 现在：热区 = 贴底 0~(height+bottomInset)=132pt（恢复底边起手）
                //   ⇒ 而「控制条在场时整条不挂」由 isEnabled 保证（菜单/朗读条/自动翻页条任一在场 ⇒ false）
                //     ⇒ 热区与控制条**永不共存** ⇒ 既够得着底边、又不会吃掉按钮 ⭐⭐⭐
                // ⚠️ contentShape 紧跟 frame（命中区 = 这条 132pt 矩形）；不许再垫 padding 把命中区扩飞 ⭐⭐⭐
                Color.clear
                    .frame(height: height + bottomInset)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { v in
                                // ⭐ 只认【往上】⇒ 往下拖不触发（也不会误弹提示）
                                let up = -v.translation.height
                                guard up > 0 else { return }
                                if !active {
                                    active = true
                                    // ⭐ build 1055（用户：「上滑正文还是会变，你直接把正文固定住不动啊」）：
                                    //   上滑跟手一开始就把网页正文冻住 ⇒ 退场途中不再重排（文字/页码不动）⭐⭐⭐
                                    WebReaderFreeze.set(true)
                                }
                                dragUp = up
                            }
                            .onEnded { v in
                                // ⭐ 双重判定：滑得够远 **或** 快甩（预测落点）
                                //   ⚠️ 用 `predictedEndTranslation`（iOS 13+）而不是 `velocity`（iOS 17+）
                                let up = -v.translation.height
                                let predictedUp = -v.predictedEndTranslation.height
                                if up > 96 || predictedUp > 180 {
                                    finishExit()
                                } else {
                                    // 没滑够（取消退出）⇒ 解冻，把冻结期间排队的重排补上
                                    WebReaderFreeze.set(false)
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                        active = false
                                        dragUp = 0
                                    }
                                }
                            }
                    )
                }
            }
    }
}

extension View {
    /// ⭐⭐⭐ 阅读器「上滑返回」（从底部往上滑 ⇒ 退出阅读器）
    func readerSwipeUpBack(isEnabled: Bool, height: CGFloat = 36, bottomInset: CGFloat = 96,
                           onBack: @escaping () -> Void) -> some View {
        modifier(ReaderSwipeUpBackModifier(isEnabled: isEnabled, height: height,
                                            bottomInset: bottomInset, onBack: onBack))
    }
}
