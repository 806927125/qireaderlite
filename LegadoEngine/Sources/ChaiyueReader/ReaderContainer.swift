#if os(iOS)
// ⭐⭐⭐⭐⭐ **平台条件编译补丁**（2026-11-25 · 柴阅阅读器整包 vendor · 子任务 A「编译闭环」）
//
// ⚠️ **为什么需要**：阅读器界面用满 UIKit（`UIScreen` / `UIApplication` / `UIImpactFeedbackGenerator` …）
//   ⇒ **iOS-only** ⇒ Linux 沙盒编不到 SwiftUI/UIKit ⇒ 若不隔离，**整个包的 Linux 编译门禁全废** ⭐⭐⭐
//   ⇒ 用 `#if canImport(UIKit)` 包裹：**Apple 平台功能完全不变**，Linux 上跳过这段界面代码 ⭐⭐⭐
//   ⇒ 与上游的 diff（**2026-12-13 更新**：不止那两行了 ⇒ 去掉下面这些才能回到柴阅原样）⭐⭐⭐
//   ① **`model.sealPosition()`**（合书封口）⭐⭐⭐
//      ⇒ 合书动画期间，网页/翻页视图的**重排回报一律作废**
//      ⇒ 否则「章首 0」会把刚存好的进度打回开头 ⭐⭐⭐
//   ② **手写批注（2026-12-27 · build 1034）**：`publishReaderPage()` 把「当前页」写进 `app.readerPage`
//      （pointer / version 变了就同步；宿主 App 的手写批注按「书|章|本页起点」当键）⭐⭐⭐
import ChaiyueReaderKit
import ChaiyueModels
import ChaiyueReaderServices
import SwiftUI

/// 阅读器：开书动画 → 翻页区 + 菜单 → 合书动画
/// ⭐⭐⭐⭐⭐ **【改造】升 public**（2026-11-26 · CI28 实证）⭐⭐⭐⭐⭐
///   宿主要 `ReaderContainer(launch:)` ⇒ **跨模块 ⇒ 必须 public** ⭐⭐⭐
///   ⇒ 其余成员（`@State model` / 私有几何等）**仍 internal** ⇒ 不扩大暴露面 ⭐⭐⭐
public struct ReaderContainer: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    public let launch: ReaderLaunch

    @State private var model: ReaderModel?
    @State private var progress: CGFloat = 0
    @State private var flight: CGRect?
    @State private var closing = false
    @State private var savedBrightness: CGFloat?
    /// ⭐⭐⭐ 【改造·新增】音量键翻页监听器（2026-12-16 用户拍板）⭐⭐⭐
    @State private var volumeMonitor = VolumeTurnMonitor()

    /// ⭐⭐⭐ **宿主要能 new 它** ⇒ 显式 public init
    /// （`public struct` 的默认 memberwise init 是 internal，宿主编不过）⭐⭐⭐
    public init(launch: ReaderLaunch) {
        self.launch = launch
    }

    /// 窗口安全区（容器忽略了安全区，GeometryReader 读不到）
    private var insets: EdgeInsets {
        let raw = AppearanceStore.keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
        return EdgeInsets(top: raw.top, leading: raw.left, bottom: raw.bottom, trailing: raw.right)
    }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.42 * progress)
                    .allowsHitTesting(false)
                if let model {
                    ReaderStage(model: model, size: size, insets: insets, close: close)
                        .modifier(PageFlight(progress: progress, origin: flight, size: size))
                        .allowsHitTesting(progress >= 1 && !closing)
                }
                if let flight, let model, progress < 1 {
                    CoverFlight(book: launch.book, back: model.theme.bg, progress: progress, origin: flight)
                        .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: start)
        .onChange(of: scheme) { _, new in model?.update(theme: app.settings.theme(for: new)) }
        // ⭐⭐⭐ **把「窗口（菜单）是否显示」透给宿主**（2026-12-06 用户：上滑返回手势只能在窗口隐藏时生效）⭐⭐⭐
        //   ⇒ 宿主侧的 `readerSwipeUpBack` 读 `app.readerMenuVisible` ⇒ 窗口显示时不挂热区，
        //     免得把菜单底栏那排按钮的点按吃掉 ⭐⭐⭐
        .onChange(of: model?.menuVisible) { _, on in app.readerMenuVisible = on ?? false }
        // ⭐⭐⭐⭐⭐ 【轻阅加的 · 手写批注（build 1034）】把「当前在第几章第几页 + 本页稳定起点」透给宿主 ⭐⭐⭐⭐⭐
        //   ⇒ 宿主的手写批注按「书|章|本页起点」当键（字号变了起点变了 ⇒ 笔迹按页对不上就不显示，不丢数据）
        .onChange(of: model?.pointer) { _, _ in publishReaderPage() }
        .onChange(of: model?.version) { _, _ in publishReaderPage() }
        // ⭐⭐⭐⭐⭐ **【改造点】宿主请求合书**（2026-12-06 用户：「上滑返回退出动画也要有」·「缩小飞回封面」）⭐⭐⭐⭐⭐
        //   ⇒ 走自己的 close()：页面缩回封面位置 + 封面翻回去 + 播完才 app.closeReader()
        //   ⚠️ 以前宿主直接把 app.reader 置 nil ⇒ 硬撤 ⇒ 没有合书动画 ⭐⭐⭐
        .onChange(of: app.readerCloseRequest) { _, _ in close() }
        .onChange(of: app.settings.lightTheme) { model?.update(theme: app.settings.theme(for: scheme)) }
        .onChange(of: app.settings.darkTheme) { model?.update(theme: app.settings.theme(for: scheme)) }
        .onChange(of: app.settings.customTheme) { model?.update(theme: app.settings.theme(for: scheme)) }
        .onChange(of: ReaderThemeStore.shared.revision) { model?.update(theme: app.settings.theme(for: scheme)) }
        .onChange(of: app.settings.brightness) { _, value in applyBrightness(value) }
        // ⭐⭐⭐ 【改造·新增】音量键翻页开关即时生效（2026-12-16 用户拍板）⭐⭐⭐
        .onChange(of: app.settings.volumeTurn) { _, on in
            if on { startVolumeTurn() } else { volumeMonitor.stop() }
        }
        // ⭐⭐⭐ 【改造·新增】横屏双页 = 开关直转（2026-12-16 用户：「开启直接进横屏双页，关掉回到竖屏」）⭐⭐⭐
        //   开 ⇒ 直接请求横屏（不受系统竖排锁定限制）；关 ⇒ 请求竖屏回去
        //   转屏后 GeometryReader 的 size 变 ⇒ onChange(of: size) 重算 metrics ⇒ 双栏自动开/关 ⭐⭐⭐
        .onChange(of: app.settings.dualPage) { _, on in ReaderOrientation.apply(dualPage: on) }
        .onChange(of: app.contentSignal) { _, signal in
            guard let model, !closing, let signal, signal.sourceKey == model.book.origin else { return }
            model.retry(model.pointer.chapter)
        }
    }

    private var currentChapter: BookChapter? {
        guard let model else { return nil }
        let chapters = model.session.chapters
        return chapters.indices.contains(model.pointer.chapter) ? chapters[model.pointer.chapter] : nil
    }

    private func validFrame(_ rect: CGRect?) -> CGRect? {
        guard let rect, rect.width > 20, rect.height > 20 else { return nil }
        let screen = UIScreen.main.bounds
        return screen.intersects(rect) ? rect : nil
    }

    /// ⭐ 轻阅加的（build 1034 · 手写批注）：把当前页透给宿主（章 / 页 / 本页稳定起点）
    ///   ⚠️ 只在真有排版结果时才算起点（没排版 ⇒ 用上一份，别把键刷成 0）
    private func publishReaderPage() {
        guard let model else { return }
        let chapter = model.pointer.chapter
        let page = max(0, model.pointer.page)
        let info = ReaderPageInfo(chapter: chapter, page: page,
                                  startOffset: model.pageStableStart(chapter: chapter, page: page))
        if app.readerPage != info { app.readerPage = info }
    }

    private func start() {
        guard model == nil else { return }
        // ⭐⭐⭐⭐⭐ **启动分段日志**（2026-11-28 · 真机「点开始阅读闪退」取证）⭐⭐⭐⭐⭐
        //   ⇒ 崩在哪一步，日志的最后一条就是答案（宿主把它写进「引擎日志」面板 ⇒ App 内可见）⭐⭐⭐
        ChaiyueLogBridge.log("① 阅读器开始启动 · 书=\(launch.book.name) · 进度章=\(launch.book.durChapterIndex)")
        let session = app.library.readerSession(for: launch.book)
        ChaiyueLogBridge.log("② 会话已拿到 · 目录章数=\(session.chapters.count) · 位置章=\(session.position.chapterIndex)")
        session.preloadCount = app.settings.preloadCount
        let model = ReaderModel(session: session, settings: app.settings, theme: app.settings.theme(for: scheme))
        ChaiyueLogBridge.log("③ ReaderModel 已建 · 指针章=\(model.pointer.chapter)")
        self.model = model
        flight = validFrame(launch.origin)
        Task {
            await session.open()
            ChaiyueLogBridge.log("④ 目录加载完成 · 章数=\(session.chapters.count) · 位置章=\(session.position.chapterIndex)")
            if app.mediaKind(of: session.book) != .text {
                app.openReader(session.book)
                app.closeReader()
                return
            }
            model.sessionOpened()
            ChaiyueLogBridge.log("⑤ 定位完成 · 指针章=\(model.pointer.chapter) · 状态=\(session.tocState)")
            app.library.callBack(.startRead, book: session.book, chapter: currentChapter)
            #if DEBUG
            if let chapter = DebugLaunch.flag("chapter").flatMap(Int.init) { model.jump(chapter: chapter) }
            #endif
        }
        withAnimation(.timingCurve(0.62, 0, 0.22, 1, duration: flight == nil ? 0.38 : 0.86)) {
            progress = 1
        }
        app.stats.begin()
        UIApplication.shared.isIdleTimerDisabled = app.settings.keepScreenOn
        applyBrightness(app.settings.brightness)
        // ⭐⭐⭐ 【改造·新增】开着音量键翻页就随开书启动（2026-12-16 用户拍板）⭐⭐⭐
        if app.settings.volumeTurn { startVolumeTurn() }
        // ⭐⭐⭐ 【改造·新增】开关还开着 ⇒ 开书直接进横屏双页（2026-12-16 用户拍板）⭐⭐⭐
        if app.settings.dualPage { ReaderOrientation.apply(dualPage: true) }
        #if DEBUG
        Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if DebugLaunch.flag("readerMenu") != nil { withAnimation(.snappy) { model.menuVisible = true } }
            if let panel = DebugLaunch.flag("readerPanel").flatMap(ReaderPanel.init(rawValue:)) { model.panel = panel }
            if let turns = DebugLaunch.flag("autoTurn").flatMap(Int.init) {
                for _ in 0..<abs(turns) {
                    try? await Task.sleep(for: .milliseconds(1500))
                    model.onTurnRequest?(turns > 0)
                }
            }
            if DebugLaunch.flag("speak") != nil {
                for _ in 0..<60 where model.session.text(of: model.pointer.chapter) == nil {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                try? await Task.sleep(for: .seconds(1))
                if let text = model.session.text(of: model.pointer.chapter) {
                    ReaderSpeech.speak(app: app, model: model, text: text, from: 0)
                }
            }
        }
        #endif
    }

    private func applyBrightness(_ value: Double?) {
        let screen = UIScreen.main
        if let value {
            if savedBrightness == nil { savedBrightness = screen.brightness }
            screen.brightness = CGFloat(value)
        } else if let savedBrightness {
            screen.brightness = savedBrightness
            self.savedBrightness = nil
        }
    }

    /// ⭐⭐⭐ 【改造·新增】音量键翻页：走 onTurnRequest（与自动翻页同一条翻页通道）⭐⭐⭐
    ///   朗读中 / 菜单开着 / 正在拖滑块时放行音量本职（不抢页、不抢音量）⭐⭐⭐
    private func startVolumeTurn() {
        volumeMonitor.onTurn = { [weak model] forward in
            model?.onTurnRequest?(forward)
        }
        volumeMonitor.shouldIntercept = { [weak app, weak model] in
            guard let app, let model else { return false }
            if model.menuVisible || model.scrubbing != nil { return false }
            if app.speech.state != .idle, app.speechBook?.bookUrl == model.book.bookUrl { return false }
            return true
        }
        volumeMonitor.start()
    }

    private func close() {
        guard let model, !closing else { return }
        closing = true
        // ⭐ build 1055：合书一开始就把网页正文冻住（退场动画里不再因字体/图片异步到位重排）
        WebReaderFreeze.set(true)
        // 【改造·新增】合书先停自动翻页（task 随 id 变化立刻取消）⭐⭐⭐
        model.autoTurnSeconds = nil
        // 【改造·新增】合书停掉音量键监听（隐藏 MPVolumeView 一并撤走）⭐⭐⭐
        volumeMonitor.stop()
        // 【改造·新增】合书回竖屏（书架/详情页不跟着横）；开关状态保留 ⇒ 下次开书直接又进横屏双页 ⭐⭐⭐
        if app.settings.dualPage { ReaderOrientation.apply(dualPage: false) }
        app.library.callBack(.endRead, book: model.session.book, chapter: currentChapter)
        model.panel = nil
        withAnimation(.snappy) { model.menuVisible = false }
        let key = launch.coverKey
        flight = validFrame(key.flatMap { app.coverFrames[$0] } ?? launch.origin)
        app.stats.end()
        UIApplication.shared.isIdleTimerDisabled = false
        if let savedBrightness { UIScreen.main.brightness = savedBrightness }
        let speaking = app.speech.state != .idle && app.speechBook?.bookUrl == model.book.bookUrl
        if !speaking {
            app.speechChapterFinished = nil
            model.commitVisiblePosition()
            // 封口：合书动画期间网页/翻页视图的重排回报一律作废，别让「章首 0」盖掉刚存好的进度
            model.sealPosition()
            model.session.close()
        }
        withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: flight == nil ? 0.28 : 0.72)) {
            progress = 0
        } completion: {
            app.closeReader()
        }
    }
}

// MARK: - 开书动画

/// 正文页从封面位置放大到全屏（原型 `.ofx-page`）
private struct PageFlight: ViewModifier, Animatable {
    var progress: CGFloat
    let origin: CGRect?
    let size: CGSize

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        let scale: CGFloat
        let offset: CGSize
        let opacity: Double
        if let origin, size.height > 0 {
            let start = origin.height / size.height
            scale = start + (1 - start) * p
            offset = CGSize(width: origin.minX * (1 - p), height: origin.minY * (1 - p))
            opacity = 1
        } else {
            scale = 1.04 - 0.04 * p
            offset = .zero
            opacity = p
        }
        return content
            .overlay {
                LinearGradient(colors: [.black.opacity(0.38), .black.opacity(0.08), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .opacity(origin == nil ? 0 : Double(1 - p))
                    .allowsHitTesting(false)
            }
            // ⭐⭐⭐⭐⭐ **半径为 0 时不加遮罩**（2026-12-08）⇒ 少一次全屏离屏渲染 ⇒ 滑动不卡 ⭐⭐⭐
            //   ⇒ 动画播完（p = 1）或没有起点时，本来就是 0 圆角 ⇒ 观感不变 ⭐⭐⭐
            .modifier(ClipRadius(radius: origin == nil ? 0 : 40 * (1 - p) / max(scale, 0.01)))
            .scaleEffect(scale, anchor: origin == nil ? .center : .topLeading)
            .offset(offset)
            .opacity(opacity)
    }
}

/// 封面绕左边缘翻开（原型 `.ofx-cover`），过半后显示封面内侧
private struct CoverFlight: View, Animatable {
    let book: Book
    let back: Color
    var progress: CGFloat
    let origin: CGRect

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        let screen = UIScreen.main.bounds.size
        let end = screen.height / origin.height
        let scale = 1 + (end - 1) * p
        let angle = -165 * Double(p)
        let opacity = p < 0.6 ? 1 : max(0, Double(1 - p) / 0.4)
        let perspective = max(origin.width, origin.height) * scale / 1800
        ZStack {
            if angle > -90 {
                BookCover(book: book, maxPixel: 600)
            } else {
                LinearGradient(colors: [back.blend(with: .black, by: 0.22), back.blend(with: .black, by: 0.08)],
                               startPoint: .leading, endPoint: .trailing)
                    .clipShape(RoundedRectangle(cornerRadius: Metrics.coverRadius))
            }
        }
        .frame(width: origin.width, height: origin.height)
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), anchor: .leading, perspective: perspective)
        .scaleEffect(scale, anchor: .topLeading)
        .offset(x: origin.minX * (1 - p), y: origin.minY * (1 - p))
        .opacity(opacity)
    }
}

// MARK: - 阅读区

struct ReaderStage: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: ReaderModel
    let size: CGSize
    let insets: EdgeInsets
    let close: () -> Void

    var body: some View {
        let theme = model.theme
        ZStack {
            theme.bg
            stage
            ReaderChrome(model: model, insets: insets, close: close)
            if model.panel == .style {
                // 排版面板不压暗正文以便实时预览，点面板外空白处收起
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.panel = nil }
            }
        }
        .frame(width: size.width, height: size.height)
        .statusBarHidden(!model.menuVisible)
        .persistentSystemOverlays(model.menuVisible ? .automatic : .hidden)
        .onAppear {
            model.update(metrics: currentMetrics(size))
            model.onTextAction = { [weak app, weak model] action, pick in
                guard let app, let model else { return }
                ReaderTextActions.perform(action, pick, app: app, model: model)
            }
            model.onNotice = { [weak app] message in app?.island.show("exclamationmark.bubble", message, danger: true) }
        }
        .onChange(of: size) { _, new in model.update(metrics: currentMetrics(new)) }
        .onChange(of: model.session.chapterStates) { model.chaptersChanged() }
        .onChange(of: model.theme.style?.page) { model.update(metrics: currentMetrics(size)) }
        .onChange(of: typographyKey) {
            model.update(metrics: currentMetrics(size))
            model.typographyChanged()
        }
        // ⭐⭐⭐⭐⭐ **【改造·新增】自动翻页驱动器**（2026-12-16 用户拍板：「自动翻页」）⭐⭐⭐⭐⭐
        //   · `.task(id: autoTurnSeconds)`：开/关/调速都自动重启循环；视图离场自动取消 ⭐⭐⭐
        //   · 走 `onTurnRequest`（仿真/滚动/网页三种模式都接了）⇒ 不另造翻页路径 ⭐⭐⭐
        //   · 菜单/滑块/朗读在场时**跳过这一拍**（不跟用户抢页）⭐⭐⭐
        .task(id: model.autoTurnSeconds) { await runAutoTurn() }
        .sheet(item: $model.panel) { panel in
            switch panel {
            case .toc:
                ReaderTocPanel(model: model)
            case .style:
                StylePanel(model: model)
            case .notes:
                // 【改造·新增】划线批注列表（2026-12-16 用户拍板）⭐⭐⭐
                ReaderAnnotationsPanel(model: model)
            case .purify:
                // 【改造·新增】正文净化规则面板（2026-12-16 用户拍板）⭐⭐⭐
                PurifyPanel(model: model)
            }
        }
    }

    /// ⭐⭐⭐ **【改造·新增】自动翻页循环**：每 interval 秒请求翻下一页 ⭐⭐⭐
    private func runAutoTurn() async {
        guard let interval = model.autoTurnSeconds, interval > 0 else { return }
        ChaiyueLogBridge.log("[自动翻页] 循环启动 · 间隔=\(interval)秒 · 模式=\(app.settings.pageStyle.label) · 网页主题=\(model.theme.web)")
        // 自动翻页期间不让屏幕睡着；结束后还原成用户的「保持常亮」设置
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = app.settings.keepScreenOn }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(interval)) } catch { return }
            guard !Task.isCancelled, model.autoTurnSeconds != nil else { return }
            // 菜单开着 / 正在拖滑块 / 正在朗读 ⇒ 这一拍不翻（不跟用户抢页）
            if model.menuVisible || model.scrubbing != nil { continue }
            if app.speech.state != .idle, app.speechBook?.bookUrl == model.book.bookUrl { continue }
            // 【改造·诊断】钩子为空就明确报出来（自动/音量共用 onTurnRequest，空 = 翻不动）
            if model.onTurnRequest == nil {
                ChaiyueLogBridge.log("[自动翻页] 警告：翻页钩子为空（onTurnRequest=nil）⇒ 这一拍翻不动")
            }
            model.onTurnRequest?(true)
        }
    }

    private var typographyKey: String {
        let s = app.settings
        let fonts = FontLibrary.shared
        return "\(s.fontSize)|\(s.font.rawValue)|\(s.importedFont?.id ?? "-")|\(s.spacing)|\(fonts.songtiReady)|\(fonts.kaitiReady)"
            + "|\(s.paragraphComments)|\(s.pageStyle == .vertical)|\(s.dualPage)"
    }

    private func currentMetrics(_ size: CGSize) -> PageMetrics {
        var m = Self.metrics(size: size, insets: insets, fontSize: app.settings.fontSize, page: model.theme.style?.page)
        // ⭐⭐⭐ 【改造·新增】横屏双页（2026-12-16 用户拍板）：横屏 + 开关开 + 翻页类版式 ⇒ 正文框减半成左栏 ⭐⭐⭐
        //   右栏由 PageView 按 columnGap 平移绘制；竖屏 / 滚动 / 竖排 / 网页主题一律单页（columnGap = 0）⭐⭐⭐
        if app.settings.dualPage, size.width > size.height, !model.theme.web,
           app.settings.pageStyle != .vertical, m.textFrame.width > 320 {
            let gap: CGFloat = 36
            m.textFrame.size.width = (m.textFrame.width - gap) / 2
            m.columnGap = gap
        }
        // 【改造·诊断】开关开着时把判定依据写进日志（横屏翻页没用 ⇒ 一眼看出是没横屏还是被某条件挡掉）
        if app.settings.dualPage {
            ChaiyueLogBridge.log("[横屏双页] 尺寸=\(Int(size.width))x\(Int(size.height)) · 横屏=\(size.width > size.height) · 网页主题=\(model.theme.web) · 滚动=\(app.settings.pageStyle == .vertical) · 正文宽=\(Int(m.textFrame.width)) · 双栏=\(m.columnGap > 0)")
        }
        return m
    }

    /// 原型版式：页眉在安全区顶，正文距页眉 30，页脚贴着 Home 条上方。
    /// 翻页模式每页末行贴齐文字区底边（竖向对齐），末行字形底边离区底约 0.24 字号，
    /// 据此让末行到页脚数字的空隙与页眉到首行的空隙一样（约 25pt）。
    /// 自定义主题的 `.page { padding }` 依次是页眉到正文、右边距、正文到页脚、左边距
    static func metrics(size: CGSize, insets: EdgeInsets, fontSize: Double, page: ReaderPageBox? = nil) -> PageMetrics {
        let top = max(insets.top, 24)
        let bottom = max(insets.bottom, 12)
        let left = CGFloat(min(max(page?.paddingLeft ?? 26, 0), size.width / 3))
        let right = CGFloat(min(max(page?.paddingRight ?? 26, 0), size.width / 3))
        let textTop = top + CGFloat(max(page?.paddingTop ?? 30, 0))
        let footerY = size.height - bottom - 14
        let gap = CGFloat(max(page?.paddingBottom ?? 25, 0))
        let textBottom = footerY + 2.3 - gap + 0.24 * CGFloat(fontSize)
        return PageMetrics(size: size,
                           textFrame: CGRect(x: left, y: textTop, width: size.width - left - right, height: max(100, textBottom - textTop)),
                           headerY: top,
                           footerY: footerY)
    }

    @ViewBuilder
    private var stage: some View {
        let session = model.session
        if session.chapters.isEmpty {
            TocPlaceholder(model: model, close: close)
        } else if model.theme.web {
            WebReaderView(model: model, version: model.version, size: size, insets: insets,
                          menuVisible: model.menuVisible, onCenterTap: toggleMenu)
                .id(model.theme.customID)
        } else if app.settings.pageStyle == .vertical {
            VerticalReaderView(model: model, version: model.version, onCenterTap: toggleMenu)
        } else {
            PagerView(model: model, style: app.settings.pageStyle, version: model.version, onCenterTap: toggleMenu)
        }
    }

    private func toggleMenu() {
        withAnimation(model.menuVisible ? .easeIn(duration: 0.2) : .snappy) {
            model.menuVisible.toggle()
        }
    }
}

/// 目录加载中或失败
private struct TocPlaceholder: View {
    @Environment(AppModel.self) private var app
    let model: ReaderModel
    let close: () -> Void

    var body: some View {
        let theme = model.theme
        VStack(spacing: 18) {
            Text(model.book.name.withoutEmoji)
                .font(.serif(24))
                .foregroundStyle(theme.fg)
            switch model.session.tocState {
            case .failed(let message):
                Text(message)
                    .font(.ui(14))
                    .foregroundStyle(theme.fg2)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(.horizontal, 40)
                HStack(spacing: 12) {
                    Button("返回", action: close)
                        .buttonStyle(PressStyle())
                        .font(.ui(15, .medium))
                        .foregroundStyle(theme.fg)
                        .frame(width: 96, height: 44)
                        .background(theme.fg.opacity(0.08), in: Capsule())
                    Button {
                        Task {
                            await model.session.refreshToc()
                            model.sessionOpened()
                        }
                    } label: {
                        Text("重试").font(.ui(15, .semibold)).foregroundStyle(Tok.onAccent)
                            .frame(width: 96, height: 44)
                            .background(Tok.accent, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            case .ready:
                Text("没有章节").font(.ui(14)).foregroundStyle(theme.fg2)
                Button("返回", action: close)
                    .font(.ui(15, .medium))
                    .foregroundStyle(theme.fg)
                    .frame(width: 96, height: 44)
                    .background(theme.fg.opacity(0.08), in: Capsule())
                    .buttonStyle(PressStyle())
            default:
                ProgressView().tint(theme.fg2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}
#endif  // #if os(iOS)
