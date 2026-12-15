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
    /// ⭐⭐⭐⭐⭐ **退出时问一句「是否加入书架」**（2026-12-10 用户：「退出阅读要弹出是否加入书架」）⭐⭐⭐⭐⭐
    ///   ⇒ 已经在书架上的不打扰；没在架上的才问
    ///   ⇒ 选「加入」后【继续退出】，进度一并写回轻阅的书库 ⭐⭐⭐
    @State private var pendingAddToShelf = false

    var body: some View {
        ZStack {
            if let host, let launch = host.launch {
                // ⭐⭐⭐⭐⭐ **柴阅的阅读界面本体** ⭐⭐⭐⭐⭐
                //   · `ReaderContainer` = 柴阅 `App/Sources/Reader/ReaderContainer.swift` 原版 ⭐⭐⭐
                //   · `.environment(host.app)` = 柴阅的 `@Environment(AppModel.self)` ⭐⭐⭐
                //     （AppModel 是**我们 App 侧**造的 ⇒ shim 在宿主，不在包里）⭐⭐⭐
                ReaderContainer(launch: launch)
                    .environment(host.app)
                    // ⭐⭐⭐⭐⭐ **左缘右滑返回**（2026-12-15 用户：「返回桌面的手势，改回原版的左滑返回」）⭐⭐⭐⭐⭐
                    //   ⇒ 从屏幕左缘往右滑 ⇒ 退出阅读器（走柴阅自己的关闭路径 ⇒ 进度照常回写）⭐⭐⭐
                    //   ⚠️ 用 UIScreenEdgePanGestureRecognizer（**系统屏幕边缘**识别）⇒ 只认贴着屏幕边起手，
                    //     页内的翻页拖动/点按不受影响（2026-12-05 第一版宽左缘热区抢翻页的坑由此避开）⭐⭐⭐
                    // ⭐⭐⭐⭐⭐ **返回走柴阅自己的合书路径**（2026-12-06 用户：「退出动画也要有」·「缩小飞回封面」）⭐⭐⭐⭐⭐
                    //   ⚠️ 以前是直接把 app.reader 置 nil ⇒ 阅读器被硬撤掉 ⇒ 没有任何退出动画
                    //   ⇒ 现在 readerCloseRequest += 1 ⇒ 柴阅的 close() 播「页面缩回封面 + 封面翻回去」⭐⭐⭐
                    .readerEdgeSwipeBack(isEnabled: !host.app.readerMenuVisible && !host.app.readerSpeechVisible) { host.app.readerCloseRequest += 1 }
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
        // ⭐⭐⭐⭐⭐ **浏览器浮在【阅读器】之上**（2026-11-27 真机「段评要先回详情页」）⭐⭐⭐⭐⭐
        //   根 View 的 sheet 被 `fullScreenCover`（阅读器）压住 ⇒ 浏览器看不见 ⇒
        //   ⇒ 阅读器在场时改由**这一层**承载浏览器 ⇒ 浮在阅读器之上 ⇒ 关掉浏览器就回到正文 ⭐⭐⭐
        .sheet(item: Binding(
            get: { BrowserPresenter.shared.item?.onReader == true ? BrowserPresenter.shared.item : nil },
            set: { BrowserPresenter.shared.item = $0 }
        )) { item in
            BrowserSheet(url: item.url, title: item.title, onFinish: item.onFinish,
                                      onCookieObserved: item.onCookieObserved)
        }
        .onAppear { BrowserPresenter.shared.readerPresented = true }
        .onDisappear {
            BrowserPresenter.shared.readerPresented = false
            // ⚠️ 用户直接关阅读器而浏览器还开着 ⇒ 收掉浏览器并**回调空结果**
            //   （不回调 ⇒ 站方等的 `startBrowserAwait` 结果永远不来 ⇒ 卡死）⭐⭐⭐
            BrowserPresenter.shared.dismissIfReading()
        }
        // ⭐⭐⭐ 柴阅的阅读器关闭时会 `app.closeReader()` ⇒ `app.reader` 置 nil ⇒ 这里跟着收摊 ⭐⭐⭐
        .onChange(of: host?.app.reader) { _, newValue in
            if newValue == nil, launch != nil { close() }
        }
        // ⭐⭐⭐⭐⭐ **阅读器这一层的外观**（叶子优先 ⇒ 盖过根部的强制深色）⭐⭐⭐⭐⭐
        //   · 「日间」⇒ 包内 AppearanceStore 写 `appearance=light` ⇒ 这里切成浅色 ⇒
        //     纸面换成 `lightTheme` 槽、玻璃面板变浅 ⭐⭐⭐
        //   · 「自动」档在轻阅里**按深色处理**（轻阅全局强制深色 ⇒ 跟随系统会打回原形）⭐⭐⭐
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

// MARK: - ⭐⭐⭐⭐⭐ **阅读器「左缘右滑返回」**（2026-12-15 用户：「改回原版的左滑返回」）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么需要**：阅读器是 `fullScreenCover` ⇒ **系统没有边缘返回手势**
//   ⇒ 想退出只能找顶栏那个返回按钮（还常被「沉浸模式」藏起来）⇒ 单手够不着 ⭐⭐⭐
//
// ⭐⭐⭐ **手势**：**从屏幕左缘往右滑**（柴阅漫画阅读器的原版同款）
//   · 用 `UIScreenEdgePanGestureRecognizer(edges: .left)` ⇒ **系统级屏幕边缘识别**，
//     只认贴着屏幕左边起手的拖动 ⇒ 页内的翻页拖动 / 点按**完全不受影响** ⭐⭐⭐
//     （2026-12-05 第一版做的是【宽左缘热区】⇒ 抢了「仿真 / 水波 / 错位」的左缘翻页
//      ⇒ 这次用系统边缘识别 + `shouldBeRequiredToFailBy` 只让页内 pan 等边缘判定，
//      边缘手势起手在屏幕外沿 ⇒ 页中间起手时它立刻失败 ⇒ 翻页不delay）⭐⭐⭐
//   · **整页跟手往右挪**（35% 阻尼）+ 左侧露出「松手返回」提示
//   · 松手**双重判定**：右滑超过 96pt **或** 快甩（速度超过 700pt/s）⇒ 退出
//   · 浏览器 sheet / 加书架 alert 盖在上面时（宿主 VC 有 presentedViewController）⇒ 不抢边缘 ⭐⭐⭐
struct ReaderEdgeSwipeBackModifier: ViewModifier {
    /// ⭐⭐⭐⭐⭐ **总开关：现在该不该认边缘手势**（由【调用方】合成后传进来）⭐⭐⭐⭐⭐
    ///   ⚠️⚠️⚠️ **这里绝不能再用环境读 AppModel**（@Environment 那个写法）：
    ///     修饰器挂在 .environment(host.app) 的**外层** ⇒ SwiftUI 的环境**只往下传、不往上传**
    ///     ⇒ 修饰器读不到 AppModel ⇒ 首次渲染直接 fatal error ⇒ **点「立即阅读」就闪退**（build423 实证）
    ///   ⇒ 值由调用方传（调用方在环境**里面**，读得到）⭐⭐⭐
    ///   ⭐ 两个条件都由调用方合成（2026-12-06 用户：「朗读窗口显示的话，返回手势也不要生效」）：
    ///     ① 菜单（窗口）显示 ⇒ 不认边缘
    ///     ② 朗读条在场 ⇒ 用户要求手势也不要生效
    var isEnabled: Bool
    /// 松手达到阈值 ⇒ 退出阅读器
    var onBack: () -> Void

    /// 往右滑了多少（pt）
    @State private var dragX: CGFloat = 0
    @State private var active = false

    func body(content: Content) -> some View {
        content
            // ⭐ 跟手：整页往右挪 35%（阻尼）⇒ 不会把整页拖飞
            .offset(x: active ? dragX * 0.35 : 0)
            .overlay(alignment: .leading) {
                // ⭐「松手返回」提示（跟手淡入）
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
                // ⭐⭐⭐ 探针：不吃任何点按（hitTest 返回 nil），只负责把边缘手势装到窗口层
                ReaderEdgeBackProbe(isEnabled: isEnabled) { x in
                    if !active { active = true }
                    dragX = x
                } onEnd: { dx, velocity in
                    // ⭐ 双重判定：滑得够远 **或** 快甩（UIKit 的 velocity(in:)，全版本可用）
                    if dx > 96 || velocity > 700 {
                        // ⭐⭐⭐⭐⭐ **要退出了：别把页面弹回去**（2026-12-06 用户：「退出动画也要有」·「缩小飞回封面」）⭐⭐⭐⭐⭐
                        //   跟手的那点位移**跟着合书动画一起收**（同一条曲线），
                        //   剩下的交给柴阅的 close()（页面缩回封面 + 封面翻回去）⭐⭐⭐
                        withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: 0.72)) {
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

/// ⭐⭐⭐ **边缘手势探针**：一个不吃点按的透明 UIView ⇒ 借它的窗口把
///   `UIScreenEdgePanGestureRecognizer` 装到**窗口之下最顶层的祖先视图**上
///   （装在探针自己身上会被 SwiftUI 的裁剪/变换影响判定区域）⭐⭐⭐
private struct ReaderEdgeBackProbe: UIViewRepresentable {
    var isEnabled: Bool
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
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onDrag = onDrag
        context.coordinator.onEnd = onEnd
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled = true
        var onDrag: (CGFloat) -> Void = { _ in }
        var onEnd: (CGFloat, CGFloat) -> Void = { _, _ in }
        weak var probe: ProbeView?
        private let edge = UIScreenEdgePanGestureRecognizer()
        private var installed = false

        fileprivate func installIfNeeded() {
            guard !installed, let probe, let window = probe.window else { return }
            // 窗口之下最顶层的祖先视图（手势判定区域 = 整个阅读器画面）
            var host: UIView = probe
            while let next = host.superview, next !== window { host = next }
            edge.edges = .left
            edge.delegate = self
            edge.addTarget(self, action: #selector(handleEdge(_:)))
            host.addGestureRecognizer(edge)
            installed = true
        }

        /// ⭐ 离开窗口就摘掉（阅读器收摊后不留一个悬空手势在共享祖先视图上）
        fileprivate func uninstall() {
            guard installed else { return }
            edge.view?.removeGestureRecognizer(edge)
            installed = false
        }

        @objc private func handleEdge(_ recognizer: UIScreenEdgePanGestureRecognizer) {
            // 位移按窗口坐标算才不会抖（与柴阅 ComicStageController.handleEdge 同款）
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
            guard isEnabled else { return false }
            // ⚠️ 从**探针视图**沿 responder 链找宿主 VC（不能从安装手势的顶层视图找：
            //   那条链会走到 presenting VC ⇒ 它恒有 presentedViewController（阅读器自己）⇒ 永远不生效）
            //   宿主 VC 上盖着浏览器 sheet / 加书架 alert ⇒ 不抢边缘 ⭐⭐⭐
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
            // 只在系统屏幕边缘处「返回」优先：页内 pan（翻页拖动）等边缘手势先失败；
            // 手指在页中间起手 ⇒ 边缘手势立刻失败 ⇒ 翻页不受影响 ⭐⭐⭐
            otherGestureRecognizer is UIPanGestureRecognizer
        }
    }

    final class ProbeView: UIView {
        fileprivate weak var coordinator: Coordinator?
        // ⭐⭐⭐ 不吃任何点按/拖动（手势装在祖先视图上，探针只是「借窗口」的挂钩）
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
    /// ⭐⭐⭐ 阅读器「左缘右滑返回」（从屏幕左缘往右滑 ⇒ 退出阅读器）
    func readerEdgeSwipeBack(isEnabled: Bool, onBack: @escaping () -> Void) -> some View {
        modifier(ReaderEdgeSwipeBackModifier(isEnabled: isEnabled, onBack: onBack))
    }
}
