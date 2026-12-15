#if os(iOS)
// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/Media/Comic/ComicReaderScreen.swift 搬运**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码 ⭐⭐⭐
// 原文件：App/Sources/Media/Comic/ComicReaderScreen.swift
//
// ⚠️⚠️ **与上游的 diff**（只有这些，其余一字未改）⭐⭐⭐：
//   ① `import ReaderModels` → `import ChaiyueModels`、`import ReaderServices` → `import ChaiyueReaderServices`
//      （模块改名，与本仓库其它 vendor 文件一致）⭐⭐⭐
//   ② 整文件包进 `#if os(iOS)`（漫画阅读器用满 UIKit ⇒ macOS/Linux 编不到 ⇒ 与本仓库其它 iOS 界面件一致）⭐⭐⭐
//   ③ `MediaKindStyle.swift` 里 `BookMediaKind` 的三个成员升 public（宿主要用「漫画」角标与「开始看漫画」文案）⭐⭐⭐
//   ④ ⭐⭐⭐ **2026-12-15 左缘返回交给宿主**（用户：「漫画左滑返回白屏闪一下，返回不了」）⭐⭐⭐
//      录屏逐帧取证：包内 edge 装在**跟着手指位移的内容视图**上 ⇒ 内容一右移，触点就离开它自己的
//      左缘判定区 ⇒ 手势每次都在 ~35pt 处被取消 ⇒ 永远到不了阈值 ⇒ 退不出去；
//      且录屏实测拖边时整页压暗、松手白闪 ⇒ 包内跟手的 scale/clip/底衬变换一并停用 ⭐⭐⭐
//      ⇒ 新增 `hostEdgeBack()`：置位后**禁用包内 edge**（左缘返回改由宿主装在不动的祖先视图上，
//        见 ChaiyueComicScreen.readerEdgeSwipeBack）⇒ 手势不再被位移取消、也不再播包内跟手变换 ⭐⭐⭐
import ChaiyueModels
import SwiftUI

/// 漫画阅读页（设计稿 design/media-players.html「漫画」）
///
/// ⭐⭐⭐⭐⭐ **【改造】升 public**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
///   宿主 App 要开它 ⇒ 跨模块 ⇒ 必须 public（`public struct` 的默认 memberwise init 也是 internal
///   ⇒ 还要显式写 `public init`）⭐⭐⭐
public struct ComicReaderScreen: View {
    @Environment(AppModel.self) private var app
    public let launch: MediaLaunch

    /// ⭐⭐⭐ **宿主要 new 它** ⇒ 显式 public init（memberwise init 是 internal ⇒ 宿主编不过）⭐⭐⭐
    public init(launch: MediaLaunch) {
        self.launch = launch
    }

    /// ⭐⭐⭐ **左缘返回交给宿主**（2026-12-15）：置位后禁用包内 edge 与包内跟手变换，
    ///   左缘右滑由宿主的 `readerEdgeSwipeBack` 接管（手势装在不动的祖先视图上 ⇒ 不被位移取消）⭐⭐⭐
    public var usesHostEdgeBack: Bool = false

    /// ⭐⭐⭐ 以 modifier 形式置位（保持 `public init(launch:)` 签名不变 ⇒ 门禁/宿主调用点不破）⭐⭐⭐
    public func hostEdgeBack(_ enabled: Bool = true) -> ComicReaderScreen {
        var copy = self
        copy.usesHostEdgeBack = enabled
        return copy
    }

    @State private var model: ComicModel?
    @State private var progress: CGFloat = 0
    @State private var flight: CGRect?
    @State private var drag: CGFloat = 0
    @State private var closing = false
    @State private var savedBrightness: CGFloat?

    private var insets: EdgeInsets {
        let raw = AppearanceStore.keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
        return EdgeInsets(top: raw.top, leading: raw.left, bottom: raw.bottom, trailing: raw.right)
    }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // ⭐⭐⭐ 宿主接管左缘返回时不播包内跟手变换（录屏实测它会压暗/白闪）⭐⭐⭐
            let pulled = usesHostEdgeBack ? 0 : min(1, drag / max(size.width, 1))
            ZStack {
                Color.black.opacity(0.42 * progress * (1 - pulled))
                    .allowsHitTesting(false)
                if let model {
                    ComicContent(model: model, insets: insets, close: close,
                                 edgeEnabled: !usesHostEdgeBack,
                                 onEdgeDrag: { drag = $0 },
                                 onEdgeEnd: { dx, velocity in edgeEnded(dx, velocity, width: size.width) },
                                 setBrightness: setBrightness)
                        .frame(width: size.width, height: size.height)
                        // ⭐⭐⭐⭐⭐ **半径为 0 时不加遮罩**（2026-12-08 用户：「漫画滑动掉帧」）
                        //   ⇒ 全屏遮罩 = 每帧一次全屏离屏渲染 ⇒ 滑动必掉帧
                        //   ⇒ 只在真的拖边（圆角出现）时才付这个成本 ⭐⭐⭐
                        .modifier(ClipRadius(radius: 44 * min(1, (usesHostEdgeBack ? 0 : drag) / 60)))
                        .scaleEffect(1 - 0.08 * pulled)
                        .offset(x: usesHostEdgeBack ? 0 : drag)
                        .modifier(ComicFlight(progress: progress, origin: flight, size: size, book: launch.book))
                        .allowsHitTesting(progress >= 1 && !closing)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: start)
        // ⭐⭐⭐⭐⭐ **【改造点】把「窗口（菜单）是否显示」透给宿主**（2026-12-07 用户：漫画阅读器里上滑返回手势也要改成在隐藏状态下生效，反之不生效）⭐⭐⭐⭐⭐
        //   ⇒ 宿主侧的 readerSwipeUpBack 读 app.readerMenuVisible ⇒ 菜单显示时不挂热区
        //   ⚠️⚠️⚠️ **文字阅读器在 ReaderContainer 里同步；漫画这条链以前没有同步**
        //     ⇒ app.readerMenuVisible 恒为 false ⇒ 漫画页的上滑返回**一直生效**（菜单开着也会滑走）⭐⭐⭐
        //   ⚠️ model 刚建出来时是 nil ⇒ 第一次 onChange 会把 nil → false 也同步一次（初值对齐）⭐⭐⭐
        .onChange(of: model?.menuVisible) { _, on in app.readerMenuVisible = on ?? false }
    }

    private func validFrame(_ rect: CGRect?) -> CGRect? {
        guard let rect, rect.width > 20, rect.height > 20 else { return nil }
        return UIScreen.main.bounds.intersects(rect) ? rect : nil
    }

    private func start() {
        guard model == nil else { return }
        // ⭐⭐⭐⭐⭐ **启动分段日志**（2026-11-28 · 真机「点开始阅读闪退」取证）⭐⭐⭐⭐⭐
        //   ⇒ 与文字阅读器同一套编号 ⇒ 日志最后一条 = 崩在哪一步（宿主写进「引擎日志」面板）⭐⭐⭐
        ChaiyueLogBridge.log("① 漫画页开始启动 · 书=\(launch.book.name) · 进度章=\(launch.book.durChapterIndex)")
        let model = ComicModel(session: app.library.mediaSession(for: launch.book))
        ChaiyueLogBridge.log("② 漫画会话已拿到 · 目录章数=\(model.session.chapters.count)")
        self.model = model
        flight = validFrame(launch.origin)
        Task {
            await model.start()
            ChaiyueLogBridge.log("③ 漫画首屏加载完成 · 目录章数=\(model.session.chapters.count) · 状态=\(model.session.tocState)")
        }
        withAnimation(.timingCurve(0.62, 0, 0.22, 1, duration: flight == nil ? 0.38 : 0.72)) {
            progress = 1
        }
        UIApplication.shared.isIdleTimerDisabled = app.settings.keepScreenOn
    }

    private func edgeEnded(_ dx: CGFloat, _ velocity: CGFloat, width: CGFloat) {
        if velocity >= 0, dx > width * 0.32 || velocity > 700 {
            close()
        } else {
            withAnimation(.snappy) { drag = 0 }
        }
    }

    private func setBrightness(_ value: Double) {
        if savedBrightness == nil { savedBrightness = UIScreen.main.brightness }
        UIScreen.main.brightness = CGFloat(value)
    }

    private func close() {
        guard let model, !closing else { return }
        closing = true
        withAnimation(.snappy) { model.menuVisible = false }
        model.close()
        UIApplication.shared.isIdleTimerDisabled = false
        if let savedBrightness { UIScreen.main.brightness = savedBrightness }
        withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: flight == nil ? 0.28 : 0.6)) {
            progress = 0
            drag = 0
        } completion: {
            app.closeMedia()
        }
    }
}

// MARK: - 打开动画

/// 从封面位置放大成全屏：裁切框从封面框长到全屏，内容等比铺满裁切框，封面在前半程淡出
private struct ComicFlight: ViewModifier, Animatable {
    var progress: CGFloat
    let origin: CGRect?
    let size: CGSize
    let book: Book

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        if let origin, size.width > 0, size.height > 0 {
            let rect = CGRect(x: origin.minX * (1 - p), y: origin.minY * (1 - p),
                              width: origin.width + (size.width - origin.width) * p,
                              height: origin.height + (size.height - origin.height) * p)
            let fill = max(origin.width / size.width, origin.height / size.height)
            let scale = fill + (1 - fill) * p
            let radius = p >= 1 ? 0 : Metrics.coverRadius + (44 - Metrics.coverRadius) * p
            content
                .scaleEffect(scale)
                .frame(width: rect.width, height: rect.height)
                .overlay {
                    if p < 0.5 {
                        BookCover(book: book, maxPixel: 600)
                            .frame(width: rect.width, height: rect.height)
                            .opacity(Double(1 - p / 0.5))
                            .allowsHitTesting(false)
                    }
                }
                // ⭐⭐⭐⭐⭐ 动画播完（p >= 1 ⇒ radius = 0）时**不加遮罩** ⇒ 少一次全屏离屏渲染 ⇒ 滑动不卡 ⭐⭐⭐
                .modifier(ClipRadius(radius: radius))
                .position(x: rect.midX, y: rect.midY)
        } else {
            content
                .scaleEffect(0.94 + 0.06 * p)
                .opacity(Double(p))
        }
    }
}

// MARK: - 阅读区

private struct ComicContent: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: ComicModel
    let insets: EdgeInsets
    let close: () -> Void
    /// ⭐⭐⭐ 包内左缘手势开关（宿主接管左缘返回时为 false ⇒ 两套边缘手势不打架）⭐⭐⭐
    let edgeEnabled: Bool
    let onEdgeDrag: (CGFloat) -> Void
    let onEdgeEnd: (CGFloat, CGFloat) -> Void
    let setBrightness: (Double) -> Void

    @State private var showingToc = false

    var body: some View {
        ZStack {
            Tok.bg
            if model.isReady {
                ComicStage(model: model, mode: model.mode, edgeEnabled: edgeEnabled,
                           onCenterTap: toggleMenu, onEdgeDrag: onEdgeDrag, onEdgeEnd: onEdgeEnd)
                    .id("\(model.mode.rawValue)-\(model.generation)")
                    .transition(.opacity)
            } else {
                ComicPlaceholder(model: model, close: close)
                    .onTapGesture(perform: toggleMenu)
                    .transition(.opacity)
            }
            ComicChrome(model: model, insets: insets, close: close, showingToc: $showingToc, setBrightness: setBrightness)
        }
        .animation(.easeInOut(duration: 0.24), value: model.isReady)
        .animation(.easeInOut(duration: 0.24), value: model.mode)
        .statusBarHidden(!model.menuVisible)
        .persistentSystemOverlays(model.menuVisible ? .automatic : .hidden)
        .sheet(isPresented: $showingToc) {
            let session = model.session
            TocSheet(chapters: session.chapters, current: model.current.chapter, bookUrl: model.book.bookUrl,
                     state: session.tocState,
                     onRetry: { Task { await model.retryToc() } },
                     onPick: { index in
                         showingToc = false
                         model.menuVisible = false
                         model.jump(chapter: index)
                     })
                .qSheet([.fraction(0.76), .large])
                .environment(app)
        }
    }

    private func toggleMenu() {
        withAnimation(model.menuVisible ? .easeIn(duration: 0.2) : .snappy) {
            model.menuVisible.toggle()
        }
    }
}

/// 目录或本章加载中、失败
private struct ComicPlaceholder: View {
    let model: ComicModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            if let message {
                Text(message)
                    .font(.ui(14))
                    .foregroundStyle(Tok.fg2)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(.horizontal, 40)
                HStack(spacing: 12) {
                    Button(action: close) {
                        Text("返回").font(.ui(15, .medium)).foregroundStyle(Tok.fg)
                            .frame(width: 96, height: 44)
                            .background(Tok.fill2, in: Capsule())
                    }
                    .buttonStyle(.press)
                    if canRetry {
                        Button(action: retry) {
                            Text("重试").font(.ui(15, .semibold)).foregroundStyle(Tok.onAccent)
                                .frame(width: 96, height: 44)
                                .background(Tok.accent, in: Capsule())
                        }
                        .buttonStyle(.press)
                    }
                }
            } else {
                ProgressView().tint(Tok.fg3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private var message: String? {
        let session = model.session
        switch session.tocState {
        case .failed(let text): return text
        case .ready where session.chapters.isEmpty: return "没有章节"
        case .ready:
            if case .failed(let text) = model.chapters[model.current.chapter] { return text }
            return nil
        default: return nil
        }
    }

    private var canRetry: Bool {
        if case .ready = model.session.tocState { return !model.session.chapters.isEmpty }
        return true
    }

    private func retry() {
        if case .failed = model.session.tocState {
            Task { await model.retryToc() }
        } else {
            model.jump(chapter: model.current.chapter, page: model.current.page)
        }
    }
}

#endif  // #if os(iOS)
