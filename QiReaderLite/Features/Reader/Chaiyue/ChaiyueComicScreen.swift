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

    var body: some View {
        ZStack {
            if let host, let launch = host.app.media {
                // ⭐⭐⭐⭐⭐ **柴阅的漫画阅读界面本体** ⭐⭐⭐⭐⭐
                //   · `ComicReaderScreen` = 柴阅 `App/Sources/Media/Comic/ComicReaderScreen.swift` 原版 ⭐⭐⭐
                //   · `.environment(host.app)` = 柴阅的 `@Environment(AppModel.self)` ⭐⭐⭐
                ComicReaderScreen(launch: launch)
                    .environment(host.app)
                    // ⭐⭐⭐ **漫画不挂宿主返回手势**（2026-12-15 用户：「改回原版的左滑返回」）：
                    //   包内 ComicStageController 本来就有原版左缘右滑返回（UIScreenEdgePanGestureRecognizer）
                    //   ⇒ 再挂一个宿主手势会变成两套边缘手势打架 ⇒ 只留包内原版 ⭐⭐⭐
            } else if let errorText {
                failure(errorText)
            } else {
                // ⭐⭐⭐ **准备阶段：透明底 + 封面摆在原位**（详情页留在下面）⭐⭐⭐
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
        // ⭐⭐⭐⭐⭐ **浏览器浮在【漫画页】之上**（2026-11-27）⭐⭐⭐⭐⭐
        //   与文字阅读器同一条规则：阅读器在场时浏览器由阅读器那层承载（不被盖住）⭐⭐⭐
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
            BrowserPresenter.shared.dismissIfReading()
        }
        // ⭐⭐⭐ 柴阅的漫画页收起时会 `app.closeMedia()` ⇒ `app.media` 置 nil ⇒ 这里跟着收摊 ⭐⭐⭐
        .onChange(of: host?.app.media) { _, newValue in
            if newValue == nil, host != nil { close() }
        }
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
