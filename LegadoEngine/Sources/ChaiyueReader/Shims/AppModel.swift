#if os(iOS)
// ⭐⭐⭐⭐⭐ **【平台守卫】本文件的依赖只在 iOS 存在**（2026-11-26）⭐⭐⭐⭐⭐
//   ⚠️ **为什么**：`LegadoEngine`（宿主门面模块）现在依赖 `ChaiyueReader`
//     ⇒ ⇒ **macOS / Linux 上会编译 `ChaiyueReader` 模块**（以前只编 iOS ⇒ 没暴露）⭐⭐⭐
//   ⇒ 而本文件引用的类型（AppearanceStore 等）在那些平台**不存在** ⇒ 编译失败 ⭐⭐⭐
//   ⇒ 正解：**把本文件也圈进 iOS** ⇒ 各平台一致 ⭐⭐⭐
// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/App/AppModel.swift 搬运 + 【改造】**（2026-11-25 · 柴阅阅读器整包 vendor · 子任务 A「编译闭环」）
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码的改造版 ⭐⭐⭐
// 原文件：App/Sources/App/AppModel.swift
//
// ⭐⭐⭐⭐⭐ **改造点（与上游的 diff，请勿误删）**⭐⭐⭐⭐⭐
//   柴阅的 `AppModel` 是**整个 App 的根对象**（持有 `LibraryServices` / 书架 / 书源 / 灵动岛 / 音频播放器 /
//   导入 / 媒体播放 …）。我们只 vendor 了**阅读器**，不该把整个 App 层拖进来 ⭐⭐⭐
//   ⇒ 改造：`library` 换成**宿主注入的协议** `ChaiyueReaderLibrary` ⭐⭐⭐
//     · 宿主自己实现它（用宿主侧的书架/书源/阅读会话）⇒ **宿主造 `ReaderSession`**，包不持有 `LibraryServices` ⭐⭐⭐
//     · 柴阅阅读器源码里 `app.library.xxx` 的调用**一字未改** ⇒ 行为不变 ⭐⭐⭐
//   ⇒ 其余成员（`settings` / `speech` / `island` / `stats` / `voices` / `appearance` / `reader` / `coverFrames` …）保持原样 ⭐⭐⭐
import ChaiyueEngine
import ChaiyueModels
import ChaiyueReaderServices
import Foundation
import Observation

/// 宿主注入的「书源 + 书架 + 阅读会话」门面。
/// ⭐⭐ **宿主 App 侧实现它** ⇒ 轻阅自己的书架/书源/章节缓存直接接进柴阅阅读器 ⭐⭐
///
/// ⭐⭐⭐⭐⭐ **【改造】升 public**（2026-11-26 · CI28 实证）⭐⭐⭐⭐⭐
///   宿主 App 要实现这个协议 ⇒ **跨模块 ⇒ 必须 public**（之前是 internal ⇒ App 侧
///   `cannot find type 'ChaiyueReaderLibrary' in scope` ⇒ 整个宿主接线编不过）⭐⭐⭐
public protocol ChaiyueReaderLibrary {
    /// 书架（书签、章节进度）
    var shelf: BookshelfRepository { get }
    /// 书源仓
    var sources: SourceRepository { get }
    /// 在线朗读源
    var httpTTS: HttpTTSRepository { get }
    /// 朗读音频加载器（柴阅 `SpeechAudioLoader`，在 ReaderServices 里）⭐⭐⭐
    var speechLoader: SpeechAudioLoader { get }
    /// ⭐⭐⭐ **章节缓存仓**（目录 + 正文缓存）⭐⭐⭐
    /// 柴阅原版这里叫 `LibraryServices.chapterStore` ⇒ 阅读器的目录面板用它判断「这章缓存过」
    /// ⇒ **不是装饰性成员**：缺了 ⇒ 目录面板列不出缓存状态（CI27 报 `has no member 'chapterStore'`）⭐⭐⭐
    var chapterStore: ChapterStore { get }
    /// 为一本书造阅读会话（宿主自己拼 `BookContentService` + `ContentProcessor` + `BookshelfRepository`）
    func readerSession(for book: Book) -> ReaderSession
    /// ⭐⭐⭐⭐⭐ **为一本书造【漫画会话】**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
    ///   柴阅的 `ComicReaderScreen` 里是 `app.library.mediaSession(for: launch.book)` ⇒
    ///   **这个成员缺了 ⇒ 漫画阅读器连编都编不过**（`value of type 'any ChaiyueReaderLibrary' has no member 'mediaSession'`）⭐⭐⭐
    ///   ⇒ 宿主实现它（与 `readerSession(for:)` 同一套 service/processor，只是换成 `MediaSession`）⭐⭐⭐
    func mediaSession(for book: Book) -> MediaSession
    /// 书源事件回调（`java.*` 的回传给宿主）
    func callBack(_ event: SourceCallBackEvent, book: Book, chapter: BookChapter?)
    /// ⭐⭐⭐ **图片数据（封面 / 正文插图）**⭐⭐⭐
    /// 柴阅原版是 `LibraryServices.imageData(_:for:)`：走**书籍所属书源的请求头 + 解密脚本**
    /// ⇒ 阅读器的封面/插图加载器（`ImagePipeline`）直接调它 ⇒ 缺了 ⇒ **封面全空**
    ///   （CI27 报 `has no member 'imageData'`）⭐⭐⭐
    func imageData(_ url: String, for book: Book?) async throws -> Data
}

/// ⭐⭐⭐⭐⭐ **漫画阅读页的启动请求**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
///
/// ⚠️ **搬运自柴阅 `App/Sources/App/AppModel.swift`**（上游的 `MediaLaunch`）
///   ⇒ 上游用它管**听书 / 漫画 / 短剧**三种媒体页 ⇒ 轻阅只搬了**漫画**这一支 ⭐⭐⭐
public struct MediaLaunch: Identifiable, Equatable {
    public let id = UUID()
    public var book: Book
    public var kind: BookMediaKind
    /// 打开时封面在屏幕上的位置，播放页从这里展开
    public var origin: CGRect?

    public init(book: Book, kind: BookMediaKind, origin: CGRect? = nil) {
        self.book = book
        self.kind = kind
        self.origin = origin
    }
}

/// 朗读时打断宿主音频播放的最小接口（柴阅用的是 `AudioBookPlayer`，那是媒体层，不在阅读器范围）
protocol ReaderAudioPausing: AnyObject {
    func pause()
}
/// 默认实现：没有音频播放器时什么都不做
final class ReaderAudioPauser: ReaderAudioPausing {
    init() {}
    func pause() {}
}

/// 阅读器的根状态对象（宿主用 `.environment(app)` 注入）
///
/// ⭐⭐⭐⭐⭐ **【改造】升 public + 只开「宿主真正要用的」那几面**（2026-11-26 · CI28 实证）⭐⭐⭐⭐⭐
///   宿主 App 要 `.environment(app)` 注入它 ⇒ **跨模块 ⇒ 必须 public** ⭐⭐⭐
///   ⇒ 但它的存储属性（`settings` / `appearance` / `island` / `stats` …）**仍是 internal**
///   ⇒ **不用把整套 shim 都 public 化**（那会牵连 AppearanceStore / IslandCenter / LocalVoice
///     一大串类型 ⇒ 每一个的公开成员的类型又得再 public ⇒ 雪崩）⭐⭐⭐
///   ⇒ 只开三个面：`init(library:)` / `reader` / `openReader(_:)` ⭐⭐⭐
/// ⭐⭐⭐ 【轻阅加的 · 手写批注（build 1034）】当前页信息：章 / 页 / 本页稳定起点
///   ⇒ 宿主 App 拿它当手写批注的键（书|章|本页起点）
public struct ReaderPageInfo: Equatable {
    public var chapter: Int
    public var page: Int
    /// 本页正文的章内稳定起点偏移（跟进度/书签同一套偏移）
    public var startOffset: Int

    public init(chapter: Int = 0, page: Int = 0, startOffset: Int = 0) {
        self.chapter = chapter
        self.page = page
        self.startOffset = startOffset
    }
}

@Observable
public final class AppModel {
    // MARK: - 依赖

    let library: ChaiyueReaderLibrary
    let settings: ReaderSettings
    let speech: SpeechController
    let appearance: AppearanceStore
    let island: IslandCenter
    let stats: ReadingStats
    let voices: VoiceCatalog
    /// ⭐⭐⭐⭐⭐ **语音包下载器：懒加载**（2026-11-30 · 真机「点开始阅读闪退」的结构性修法）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **为什么必须懒加载**（这是 build335 闪退的**共因层**）⭐⭐⭐⭐⭐
    ///   build335 的真机 `.ips`：崩溃线程 = **后台 `NSOperationQueue`**，
    ///   栈 = `VoicePackTransfer.observe` 的重抽象 thunk ⇒ `assumeIsolated` 断言炸 ⇒ 闪退⭐⭐⭐
    ///   ⇒ **触发条件不是「用了语音包」，而是「构造了 `LocalVoiceStore`」**——
    ///     因为 `AppModel.init` 的**默认参数**会构造它 ⇒ **每次打开阅读器都会走到**⭐⭐⭐⭐⭐
    ///   ⇒ 也就是说：**语音包下载器与「读书」毫无关系，却挂在读书的启动链上** ⇒
    ///     它一旦出问题，**点「开始阅读」就崩** ⇒ 用户完全看不出跟语音包有关⭐⭐⭐⭐⭐
    ///
    /// ⭐⭐⭐ **正解：把它从启动链上摘掉** ⇒ 第一次真正要用它（打开「语音包」卡片）时才构造 ⭐⭐⭐⭐⭐
    ///   ⇒ 这样「点开始阅读」这条路径**根本不会碰语音包子系统** ⇒
    ///     那条崩溃链就算复发也**炸不到阅读器** ⇒ **根因层面的隔离**（不是打补丁）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么不用 `lazy var`**：`@Observable` 的宏**不支持 `lazy var`**
    ///   （实测：`init accessor cannot refer to property '_sub'` ⇒ 编译不过）⭐⭐⭐
    ///   ⇒ 用**显式后备存储**手写懒加载 ⭐⭐⭐
    @ObservationIgnored private var _voiceStore: LocalVoiceStore?
    var voiceStore: LocalVoiceStore {
        if let _voiceStore { return _voiceStore }
        let made = LocalVoiceStore()
        _voiceStore = made
        return made
    }
    let localVoice: LocalVoice
    let audio: ReaderAudioPausing

    // MARK: - 状态

    /// 打开阅读器的请求；宿主置位后呈现 `ReaderContainer`
    public var reader: ReaderLaunch?
    /// ⭐⭐⭐⭐⭐ **漫画阅读页的启动请求**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
    ///   柴阅的 `MediaLaunch`（上游在 `App/Sources/App/AppModel.swift`）—— 它管听书/漫画/短剧三种媒体页
    ///   ⇒ 轻阅只做**漫画** ⇒ 只搬这一个 kind ⇒ 听书/短剧没搬 ⇒ 那一支不存在 ⭐⭐⭐
    public var media: MediaLaunch?
    /// 正在朗读的书（阅读器关闭后仍可回到阅读器）
    var speechBook: Book?
    /// ⭐⭐⭐⭐⭐ **阅读器「窗口」（菜单）是否显示**（2026-12-06 用户：上滑返回手势只能在窗口隐藏时生效）⭐⭐⭐⭐⭐
    ///   ⇒ `ReaderContainer` 里同步 `model.menuVisible` ⇒ 宿主侧的 `readerSwipeUpBack` 读它
    ///   ⇒ 窗口显示时底栏有一排按钮（目录 / 书签 / 设置…）⇒ 热区会把它们的点按吃掉
    ///   ⇒ 所以**窗口显示时干脆不挂热区** ⭐⭐⭐
    /// ⚠️ **必须 public**（build422 CI 编译错的真凶）：手势修饰器在**宿主 App**（另一个模块）读它
    ///   ⇒ internal 会报 'readerMenuVisible' is inaccessible due to 'internal' protection level ⭐⭐⭐
    public var readerMenuVisible = false
    /// ⭐⭐⭐⭐⭐ **阅读器「朗读条」是否在场**（2026-12-06 用户：朗读窗口显示的话，上滑返回手势也不要生效）⭐⭐⭐⭐⭐
    ///   ⇒ 由**朗读条自己**在 onAppear / onDisappear 时透出来（ReaderChrome 里那个 SpeechBar）
    ///   ⇒ 不在别处再算一遍 speakingHere 条件 ⇒ 不会跟它漂移 ⭐⭐⭐
    /// ⚠️ **必须 public**：宿主侧的 readerSwipeUpBack 要读（跨模块）⭐⭐⭐
    public var readerSpeechVisible = false
    /// ⭐⭐⭐⭐⭐ **阅读器「自动翻页条」是否在场**（2026-12-16 用户：「自动翻页生效但是按钮点不了」）⭐⭐⭐⭐⭐
    ///   ⇒ 由**自动翻页条自己**在 onAppear / onDisappear 时透出来（ReaderChrome 里那个 AutoTurnBar）
    ///   ⇒ 跟朗读条同一条规矩：控制条在场 ⇒ 上滑返回热区不挂 ⇒ 调速/停止按钮才点得动 ⭐⭐⭐
    /// ⚠️ **必须 public**：宿主侧的 readerSwipeUpBack 要读（跨模块）⭐⭐⭐
    public var readerAutoTurnVisible = false
    /// ⭐⭐⭐⭐⭐ 【轻阅加的 · 手写批注（2026-12-27 build 1034）】当前页（章 / 页 / 本页稳定起点）
    ///   ⇒ `ReaderContainer` 里 `model.pointer` / `model.version` 一变就同步过来
    ///   ⇒ 宿主 App 的手写批注按它当键（书|章|本页起点）
    ///   ⚠️ **必须 public**：宿主在另一个模块读它 ⭐⭐⭐
    public var readerPage = ReaderPageInfo()
    /// ⭐⭐⭐⭐⭐ **宿主请求「合书」**（2026-12-06 用户：「阅读页上滑返回退出动画也要有」·「缩小飞回封面」）⭐⭐⭐⭐⭐
    ///   ⇒ 宿主把它 +1 ⇒ ReaderContainer 走**自己的** close()：页面缩回封面 + 封面翻回去
    ///   ⚠️ 以前宿主是直接把 app.reader 置 nil ⇒ 阅读器被硬撤掉 ⇒ **没有任何合书动画** ⭐⭐⭐
    /// ⚠️ **必须 public**：宿主侧要写（跨模块）⭐⭐⭐
    public var readerCloseRequest = 0
    /// 书源要求阅读器重新加载当前章节（`java.refreshContent`）
    var contentSignal: SourceSignal?
    /// 书源要求刷新登录界面（`java.reLoginView` / `java.upLoginData`）
    var loginSignal: SourceSignal?
    /// 可见封面在窗口中的位置（开书动画的起点），不参与界面刷新
    @ObservationIgnored var coverFrames: [String: CGRect] = [:]
    /// 阅读器在打开期间接管「朗读读完一章」的处理
    @ObservationIgnored var speechChapterFinished: (() -> Void)?

    init(library: ChaiyueReaderLibrary,
                settings: ReaderSettings = ReaderSettings(),
                speech: SpeechController = SpeechController(),
                appearance: AppearanceStore = AppearanceStore(),
                island: IslandCenter = IslandCenter(),
                stats: ReadingStats = ReadingStats(),
                voices: VoiceCatalog = VoiceCatalog(),
                localVoice: LocalVoice = LocalVoice(),
                audio: ReaderAudioPausing = ReaderAudioPauser()) {
        self.library = library
        self.settings = settings
        self.speech = speech
        self.appearance = appearance
        self.island = island
        self.stats = stats
        self.voices = voices
        self.localVoice = localVoice
        self.audio = audio
        speech.onChapterFinished = { [weak self] in self?.speechChapterFinished?() }
    }

    // MARK: - 导航

    /// ⭐⭐⭐ **宿主用的公开入口**：只暴露门面协议，其余依赖全用柴阅的默认值 ⭐⭐⭐
    ///
    /// ⚠️ **为什么不能直接 `init(library:)`**（Swift 的坑）：
    ///   宿主写 `AppModel(library: x)` 会**优先命中这个 convenience init** ⇒ 自我递归 ⚠️
    ///   ⇒ 所以这里**把 designated init 的参数写全** ⇒ 编译器明确知道调的是 designated init ⭐⭐⭐
    public convenience init(library: ChaiyueReaderLibrary) {
        self.init(library: library,
                  settings: ReaderSettings(),
                  speech: SpeechController(),
                  appearance: AppearanceStore(),
                  island: IslandCenter(),
                  stats: ReadingStats(),
                  voices: VoiceCatalog(),
                  localVoice: LocalVoice(),
                  audio: ReaderAudioPauser())
    }

    /// 打开阅读器（文字书）。
    /// ⚠️ **不做媒体分流**：包里没有媒体播放页（听书/漫画/短剧不在阅读器范围）⇒ 永远置位 `reader` ⭐⭐
    public func openReader(_ book: Book, coverKey: String? = nil) {
        let current = library.shelf.book(book.bookUrl) ?? book
        reader = ReaderLaunch(book: current, origin: coverKey.flatMap { coverFrames[$0] }, coverKey: coverKey)
    }

    /// 关闭阅读器（由 `ReaderContainer` 在合书动画结束时调用）
    func closeReader() {
        reader = nil
    }

    /// ⭐⭐⭐⭐⭐ **关闭漫画阅读页**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
    ///   柴阅的 `ComicReaderScreen.close()` 调它 ⇒ 漫画页收起 ⇒ 宿主跟着收摊 ⭐⭐⭐
    public func closeMedia() {
        media = nil
    }

    /// 书籍的内容形态（文字书 / 听书 / 漫画 / 短剧）
    func mediaKind(of book: Book) -> BookMediaKind {
        book.mediaKind(sourceType: library.sources.source(for: book.origin)?.bookSourceType)
    }

    /// 打开书籍详情（宿主可覆盖成自己的详情页）
    func openDetail(_ book: Book) {
        island.show("info.circle", book.name)
    }

    // MARK: - 书架

    /// 书架上已有同名同作者的其它来源时先确认覆盖；`add` 收到被覆盖的书籍地址（没有冲突时为 nil）
    func confirmShelfAdd(_ book: Book, add commit: @escaping (_ replacing: String?) -> Void) {
        commit(nil)
    }

    /// 该书能不能重新分章（本地 TXT 才需要重新切分）
    func canResplit(_ book: Book) -> Bool {
        book.isLocal
    }

    /// 书籍所属书源开启了自定义按钮
    func customButtonSource(for book: Book) -> BookSource? {
        guard !book.isLocal, let source = library.sources.source(for: book.origin), source.customButton else { return nil }
        return source
    }

    // MARK: - 朗读

    /// 朗读设置里选中的在线朗读源，其次是本地语音；都没有时为 nil（用系统语音）
    var onlineSpeech: SpeechController.Online? {
        if let tts = selectedEngine {
            return .http(tts, speechRate: settings.speechRate, loader: library.speechLoader)
        }
        guard usesLocalVoice else { return nil }
        return .local(settings.localVoice, speechRate: settings.speechRate, voice: localVoice)
    }

    /// 朗读中换了声音：立即从当前句改用新声音
    func applyVoiceChange() {
        guard speech.isActive else { return }
        speech.switchVoice(voiceID: settings.speechVoice, online: onlineSpeech)
    }

    /// 当前声音的名称
    ///
    /// ⭐⭐⭐⭐⭐ **【改造】拆成显式 if**（2026-11-26 · CI 45838661911 实证）⭐⭐⭐⭐⭐
    ///   **症状**：`error: the compiler is unable to type-check this expression in reasonable time`
    ///   （同一行还级联报出「cannot find 'LocalVoice' in scope」⇒ 那是**编译器放弃类型检查后的假象**）⭐⭐⭐
    ///   **触发点**：给 `AppModel` 加了 `MediaLaunch?`（含 `Book`）⇒ `@Observable` 生成的代码变重
    ///   ⇒ 这条**链式可选表达式**的推断负担越过编译器阈值 ⇒ 整个文件编译失败 ⭐⭐⭐
    ///   ⇒ 修法：**拆成显式分支 + 显式类型** ⇒ 编译器不用推导 ⇒ 又快又稳 ⭐⭐⭐
    var voiceName: String {
        if let online = onlineSpeech, !online.name.isEmpty { return online.name }
        if let id = settings.speechVoice, let voice = voices.voices.first(where: { $0.id == id }) {
            return voice.name
        }
        return "系统语音"
    }

    /// 选中且启用的在线朗读源
    var selectedEngine: HttpTTS? {
        guard let id = settings.speechEngine, let tts = library.httpTTS.engine(id: id), tts.enabled else { return nil }
        return tts
    }

    var usesLocalVoice: Bool { selectedEngine == nil && settings.localVoice >= 0 && localVoiceReady }

    /// 读语音包状态以便下载完成后界面刷新。
    /// ⚠️ **降级说明**：本地语音已降级为系统 TTS（见 `LocalVoice.swift`）⇒ **不再需要语音包** ⇒ 恒为 true ⭐⭐
    var localVoiceReady: Bool { LocalVoice.isAvailable }
}
#endif  // #if os(iOS)
