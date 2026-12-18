import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **宿主侧的漫画阅读页**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么需要它** ⭐⭐⭐：
//   柴阅的漫画阅读器（`ComicReaderScreen`）是**包内 internal 类型** ⇒ 宿主要开它
//   ⇒ 但它需要 `@Environment(AppModel.self)` ⇒ 宿主得先造一个 `AppModel` ⭐⭐⭐
//   ⇒ 所以宿主这层做三件事：
//     ① 造 `ChaiyueReaderHost(mode: .comic)`（**与文字阅读器共用同一套镜像/目录预写逻辑**
//        ⇒ 目录已在详情页取过 ⇒ 这里命中章节缓存 ⇒ **不重复请求站方**）⭐⭐⭐
//     ② 把柴阅的 `MediaLaunch`（`app.media`）交给 `ComicReaderScreen` ⭐⭐⭐
//     ③ 漫画页收起（`app.closeMedia()` ⇒ `app.media` 变 nil）⇒ 回写进度 + 退出 ⭐⭐⭐
//
// ⚠️ **漫画的图从哪来**：站方把**章节正文返回成一堆 `<img>`** ⇒ 柴阅的
//   `MediaSession.images(at:)` 从正文里抽图片地址（`ChapterText.imageSources`）
//   ⇒ **数据链已经在包里**（`MediaSession` + `ChapterText` 都在 `ChaiyueReaderServices`）⭐⭐⭐
//   ⇒ 这正是轻阅老 WebView 阅读器时代能看漫画的那条路 ⇒ 现在用柴阅原版的翻页体验 ⭐⭐⭐
struct ChaiyueComicScreen: View {
    /// 轻阅侧的书
    let book: QiBook
    /// 轻阅侧的目录（详情页已经取好 ⇒ 预写进柴阅的章节缓存 ⇒ 漫画页命中缓存）⭐⭐⭐
    let chapters: [QiChapter]
    /// 从哪一章开始（nil = 接着上次看的）
    let start: QiChapter?
    /// ⭐⭐⭐ **详情页封面在窗口里的位置**（2026-12-06 用户：「详情页进阅读界面加个转场动画」）⭐⭐⭐
    ///   ⇒ 柴阅的 MediaLaunch.origin = 播放页从这里展开 ⭐⭐⭐
    /// ⚠️⚠️⚠️ **必须是 var，不能写 let**（let + 默认值不进 memberwise init ⇒ 传参会编译错）⭐⭐⭐
    var origin: CGRect? = nil

    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    /// ⭐⭐⭐ **漫画层的外观档**（2026-12-15 用户：「左滑返回白屏闪一下」）⭐⭐⭐
    ///   漫画包在 fullScreenCover 里；若不指定 colorScheme，呈现容器会按系统默认（浅色=白底）⇒
    ///   左缘拖动内容右移时露出**白色容器底** ⇒ 白屏闪一下 ⭐⭐⭐
    ///   ⇒ 与文字阅读器同款：按 appearance 施加 ⇒ 深色档容器为深色 ⇒ 拖边露出的不再是白底 ⭐⭐⭐
    @AppStorage("appearance") private var appearance: String = "system"

    /// 宿主对象（造柴阅的 `AppModel` + 镜像书架/书源/目录）
    @State private var host: ChaiyueReaderHost?
    /// 起不来时的兜底提示
    @State private var errorText: String?
    /// ⭐⭐⭐⭐⭐ **取图自检的结果**（2026-11-26 · 真机「图片出不来」）⭐⭐⭐⭐⭐
    ///   柴阅的 `ComicImageStore` 是 `catch {}` ⇒ **取图失败连原因都被吞掉** ⇒ 用户只能看转圈 ⭐⭐⭐
    ///   ⇒ 这里用 `ChaiyueComicProbe`（**与漫画页同一条链**）自检一次 ⇒ 把原因说成人话 ⭐⭐⭐
    @State private var imageDiagnostic: String?
    /// ⭐⭐⭐⭐⭐ **退出时问一句「是否加入书架」**（2026-12-10 用户：「退出阅读要弹出是否加入书架」）⭐⭐⭐⭐⭐
    ///   ⇒ 已经在书架上的不打扰；没在架上的才问 ⇒ 选「加入」后继续退出并写回进度 ⭐⭐⭐
    @State private var pendingAddToShelf = false
    /// ⭐⭐⭐ 【改造·进出动画掉帧】漫画页在场期间冻结宿主背景（同文字阅读器，2026-12-18）：
    ///   开/合转场不被底下书架/详情页光球抢帧；只冻宿主背景，漫画自身动画不动 ⭐⭐⭐
    @State private var bgGate = false

    var body: some View {
        ZStack {
            if let host, let launch = host.app.media {
                comicReader(host: host, launch: launch)
            } else if let errorText {
                failure(errorText)
            } else {
                preparing
            }
        }
        .task { prepare() }
        // ⭐⭐⭐⭐⭐ **浏览器浮在【漫画页】之上**（2026-11-27）⭐⭐⭐⭐⭐
        //   与文字阅读器同一条规则：阅读器在场时浏览器由阅读器那层承载（不被盖住）⭐⭐⭐
        .sheet(item: Binding(
            get: { BrowserPresenter.shared.item?.onReader == true ? BrowserPresenter.shared.item : nil },
            set: { BrowserPresenter.shared.item = $0 }
        )) { item in
            BrowserSheet(url: item.url, title: item.title, onFinish: item.onFinish,
                                      onCookieObserved: item.onCookieObserved, headers: item.headers)
        }
        .onAppear {
            BrowserPresenter.shared.readerPresented = true
            // ⭐ 【改造·进出动画掉帧】漫画页在场也冻宿主背景（同文字阅读器，2026-12-18）⭐
            if !bgGate { bgGate = true; ScrollGate.shared.depth += 1 }
        }
        .onDisappear {
            BrowserPresenter.shared.readerPresented = false
            BrowserPresenter.shared.dismissIfReading()
            if bgGate { bgGate = false; ScrollGate.shared.depth -= 1 }
        }
        // ⭐⭐⭐ 柴阅的漫画页收起时会 `app.closeMedia()` ⇒ `app.media` 置 nil ⇒ 这里跟着收摊 ⭐⭐⭐
        .onChange(of: host?.app.media) { _, newValue in
            if newValue == nil, host != nil { close() }
        }
        // ⭐⭐⭐ **漫画层外观**（2026-12-15）：深色档 ⇒ fullScreenCover 容器为深色 ⇒ 左缘拖边不露白底 ⭐⭐⭐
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
        // ⭐⭐⭐⭐⭐ **取图自检的提示条**（一句话说清「为什么图出不来」）⭐⭐⭐⭐⭐
        .overlay(alignment: .top) {
            if let imageDiagnostic {
                Text(imageDiagnostic)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.top, 54)
            }
        }
    }

    // MARK: - 阅读界面本体

    /// ⭐⭐⭐⭐⭐ **柴阅的漫画阅读界面本体** ⭐⭐⭐⭐⭐
    ///   · `ComicReaderScreen` = 柴阅 `App/Sources/Media/Comic/ComicReaderScreen.swift` 原版 ⭐⭐⭐
    ///   · `.environment(host.app)` = 柴阅的 `@Environment(AppModel.self)` ⭐⭐⭐
    /// ⚠️ 单独拆出来：body 里再串这条 modifier 链会让 Swift 类型检查超时（build875 CI 实锤）⭐⭐⭐
    @ViewBuilder
    private func comicReader(host: ChaiyueReaderHost, launch: MediaLaunch) -> some View {
        // ⭐⭐⭐ **漫画左缘右滑返回 = 宿主接管**（2026-12-15 用户：「漫画左滑返回白屏闪一下，返回不了」）⭐⭐⭐
        //   录屏逐帧取证：包内 edge 装在跟着跟手位移的内容视图上 ⇒ 内容一右移触点就离开
        //   它自己的左缘判定区 ⇒ 每次都在 ~35pt 处被取消 ⇒ 到不了阈值 ⇒ 退不出去 ⭐⭐⭐
        //   ⇒ 包内 edge 关掉（hostEdgeBack），改由下面这个装在**不动的祖先视图**上的边缘手势接管 ⭐⭐⭐
        ComicReaderScreen(launch: launch)
            // ⭐⭐⭐ hostEdgeBack() 是 ComicReaderScreen 自己的 modifier ⇒ 必须在 .environment 之前串
            //   （.environment 之后类型已是 some View ⇒ 没有 hostEdgeBack 成员，build876 CI 实锤）⭐⭐⭐
            .hostEdgeBack()
            .environment(host.app)
            // ⭐⭐⭐ 菜单开着也认左缘返回（包内原版左缘返回就不看菜单；用户录屏里菜单正是开着的）⭐⭐⭐
            //   浏览器 sheet / 加书架 alert 盖在上面时由探针的 presentedViewController 判定让路 ⭐⭐⭐
            .comicEdgeSwipeBack { host.app.closeMedia() }
    }

    /// ⭐⭐⭐ **准备阶段：透明底 + 封面摆在原位**（详情页留在下面）⭐⭐⭐
    private var preparing: some View {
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

    // MARK: - 准备

    @MainActor
    private func prepare() {
        guard host == nil, errorText == nil else { return }
        // ⭐⭐⭐⭐⭐ **准备阶段日志**（2026-11-28 · 真机「点开始阅读闪退」取证）⭐⭐⭐⭐⭐
        engineLog("[流光阅读器] 漫画 prepare 开始 · 书=\(book.name) · 目录=\(chapters.count) 章")
        let source = sources.source(id: book.origin)
        let progress = library.item(for: book.id)?.lastChapterIndex ?? 0
        engineLog("[流光阅读器] 取到源=\(source?.bookSourceName ?? "(无)") · 轻阅进度章=\(progress)")
        let h = ChaiyueReaderHost(book: book,
                                  chapters: chapters,
                                  start: start,
                                  source: source,
                                  libraryItems: library.items,
                                  progressIndex: progress,
                                  origin: origin,
                                  mode: .comic)
        // ⚠️ **先校验再挂上去**（挂上去就进 `if let host` 分支 ⇒ 兜底界面永远看不见）⭐⭐⭐
        if h.chaiyueBook.name.isEmpty {
            errorText = "这本书的信息不完整（书名是空的）"
            return
        }
        host = h
        Task { await probeImages() }
    }

    // MARK: - 取图自检

    /// ⭐⭐⭐⭐⭐ **跑一次取图自检，把失败原因说成人话**（2026-11-26）⭐⭐⭐⭐⭐
    /// ⚠️ 探针走的是**与漫画页完全同一条链**（同一个 `MediaSession`、同一个 `service.imageData`）
    ///   ⇒ 探针失败 = 漫画页会失败 ⇒ 结论可信 ⭐⭐⭐
    /// ⚠️ 不额外浪费请求：复用了会话里的目录缓存，取到的图也落进同一个磁盘缓存 ⇒ 漫画页随后直接命中 ⭐⭐⭐
    @MainActor
    private func probeImages() async {
        guard let h = host else { return }
        let result = await ChaiyueComicProbe.probe(library: h.library, book: h.chaiyueBook)
        guard let failure = result.failure else { return }
        imageDiagnostic = failure
        Toast.show("漫画取图：\(failure)")
    }

    // MARK: - 关闭

    @MainActor
    private func close() {
        // ⭐⭐⭐⭐⭐ **退出时问一句「是否加入书架」**（2026-12-10 用户要求）⭐⭐⭐⭐⭐
        if !library.contains(book) {
            pendingAddToShelf = true
            return
        }
        finishClose()
    }

    /// ⭐⭐⭐ 真正退出（进度回写 + 收起）
    @MainActor
    private func finishClose() {
        // ⭐⭐⭐ 进度回写：柴阅的 `MediaSession` 已经把进度写进柴阅的书架仓
        //   ⇒ 这里把它搬回轻阅的书库（轻阅的书库才是主数据）⭐⭐⭐
        host?.writeBackProgress(to: library)
        // ⭐⭐⭐⭐⭐ **收摊不要再滑下去**（2026-12-15 用户：「漫画左滑返回白屏闪一下，返回不了」）⭐⭐⭐⭐⭐
        //   漫画的左缘返回走包内 `ComicReaderScreen.close()` ⇒ 已经播完「页面缩回封面 + 封面飞回原位」
        //   ⇒ 这时再让 fullScreenCover 往下滑，刚飞回原位的封面会跟着滑走，
        //     透明模态（presentationBackground(.clear)）下滑时露出系统底色 ⇒ **白屏闪一下** ⭐⭐⭐
        //   ⇒ 关掉这次 dismiss 的动画 ⇒ 画面停在「封面回到详情页原位」⇒ 干净退出（与文字阅读器同款）⭐⭐⭐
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

// MARK: - ⭐⭐⭐⭐⭐ **漫画「左缘右滑返回」**（2026-12-15 用户：「漫画左滑返回白屏闪一下，返回不了」）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么不用包内那个 edge**：包内 `ComicStageController.edge` 装在阅读内容视图上，
//   而跟手时整块内容被 `.offset(x: drag)` 往右挪 ⇒ 触点相对手势视图往左出界 ⇒
//   UIScreenEdgePan 在 ~35pt 处就被取消（录屏逐帧实测：位移到 35pt 即弹回、永远到不了阈值）⭐⭐⭐
//
// ⭐⭐⭐ **正解**：手势装到**窗口之下最顶层的祖先视图**（不跟手移动）⇒ 位移不再取消手势；
//   跟手只做 35% 阻尼平移 + 「松手返回」提示，**不做 scale/clip/底衬变换**（录屏里压暗/白闪的来源）⭐⭐⭐
//   松手双重判定：右滑超过 96pt **或** 快甩（>700pt/s）⇒ 走宿主已验证的 closeMedia 收摊路径 ⭐⭐⭐
struct ComicEdgeSwipeBackModifier: ViewModifier {
    var onBack: () -> Void

    @State private var dragX: CGFloat = 0
    @State private var active = false

    func body(content: Content) -> some View {
        content
            .offset(x: active ? dragX * 0.35 : 0)
            .overlay(alignment: .leading) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                    Text("松手返回")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.55), in: Capsule())
                .padding(.leading, 16)
                .opacity(active ? min(1, max(0.2, dragX / 50)) : 0)
                .allowsHitTesting(false)
            }
            .background(
                ComicEdgeBackProbe { x in
                    if !active { active = true }
                    dragX = x
                } onEnd: { dx, velocity in
                    if dx > 96 || velocity > 700 {
                        withAnimation(.snappy) {
                            active = false
                            dragX = 0
                        }
                        onBack()
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            active = false
                            dragX = 0
                        }
                    }
                }
            )
    }
}

/// ⭐⭐⭐ 边缘手势探针：不吃任何点按（hitTest 返回 nil），只借它的窗口把
///   `UIScreenEdgePanGestureRecognizer` 装到窗口之下最顶层的祖先视图上 ⭐⭐⭐
private struct ComicEdgeBackProbe: UIViewRepresentable {
    var onDrag: (CGFloat) -> Void
    var onEnd: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.coordinator = context.coordinator
        context.coordinator.probe = view
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        context.coordinator.onDrag = onDrag
        context.coordinator.onEnd = onEnd
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onDrag: (CGFloat) -> Void = { _ in }
        var onEnd: (CGFloat, CGFloat) -> Void = { _, _ in }
        weak var probe: ProbeView?
        private let edge = UIScreenEdgePanGestureRecognizer()
        private var installed = false

        fileprivate func installIfNeeded() {
            guard !installed, let probe, let window = probe.window else { return }
            var host: UIView = probe
            while let next = host.superview, next !== window { host = next }
            edge.edges = .left
            edge.delegate = self
            edge.addTarget(self, action: #selector(handleEdge(_:)))
            host.addGestureRecognizer(edge)
            installed = true
        }

        /// ⭐ 离开窗口就摘掉（漫画收摊后不留悬空手势在共享祖先视图上）
        fileprivate func uninstall() {
            guard installed else { return }
            edge.view?.removeGestureRecognizer(edge)
            installed = false
        }

        @objc private func handleEdge(_ recognizer: UIScreenEdgePanGestureRecognizer) {
            let dx = max(0, recognizer.translation(in: nil).x)
            switch recognizer.state {
            case .began, .changed:
                onDrag(dx)
            case .ended:
                onEnd(dx, recognizer.velocity(in: nil).x)
            case .cancelled, .failed:
                onEnd(dx, -1)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            // ⭐ 从探针沿 responder 链找宿主 VC：上面盖着浏览器 sheet / 加书架 alert ⇒ 不抢边缘 ⭐⭐⭐
            var responder: UIResponder? = probe
            while let r = responder {
                if let vc = r as? UIViewController {
                    return vc.presentedViewController == nil
                }
                responder = r.next
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // 只在屏幕左缘「返回」优先：页内 pan（条漫滚动/翻页拖动）等边缘判定；
            // 手指在页中间起手 ⇒ 边缘手势立刻失败 ⇒ 滚动/翻页不受影响 ⭐⭐⭐
            otherGestureRecognizer is UIPanGestureRecognizer
        }
    }

    final class ProbeView: UIView {
        fileprivate weak var coordinator: Coordinator?
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                coordinator?.uninstall()
            } else {
                coordinator?.installIfNeeded()
            }
        }
    }
}

extension View {
    /// ⭐⭐⭐ 漫画「左缘右滑返回」（从屏幕左缘往右滑 ⇒ 走宿主收摊路径退出）
    func comicEdgeSwipeBack(onBack: @escaping () -> Void) -> some View {
        modifier(ComicEdgeSwipeBackModifier(onBack: onBack))
    }
}
