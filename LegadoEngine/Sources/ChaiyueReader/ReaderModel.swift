#if os(iOS)
// ⭐⭐⭐⭐⭐ **平台条件编译补丁**（2026-11-25 · 柴阅阅读器整包 vendor · 子任务 A「编译闭环」）
//
// ⚠️ **为什么需要**：阅读器界面用满 UIKit（`UIScreen` / `UIApplication` / `UIImpactFeedbackGenerator` …）
//   ⇒ **iOS-only** ⇒ Linux 沙盒编不到 SwiftUI/UIKit ⇒ 若不隔离，**整个包的 Linux 编译门禁全废** ⭐⭐⭐
//   ⇒ 用 `#if canImport(UIKit)` 包裹：**Apple 平台功能完全不变**，Linux 上跳过这段界面代码 ⭐⭐⭐
//   ⇒ 与上游的 diff（**2026-12-13 更新**：不止那两行了 ⇒ 去掉下面这些才能回到柴阅原样）⭐⭐⭐
//   ① **`restoredPointer` 闩锁**（用户「重进书本回到退出时的页」）⭐⭐⭐
//      ⇒ `pendingOffset` 被消费掉之后就没有保护了 ⇒ 同章**迟到的第 0 页回报**会把刚恢复的页码打回 0
//      ⇒ 现在：恢复过的那一章，迟到的第 0 页回报一律忽略 ⭐⭐⭐
//   ② **手写批注（2026-12-27 · build 1034）**：`pageStableStart(chapter:page:)` —— 这一页的章内稳定起点偏移
//      （宿主的手写批注按「书|章|本页起点」当键）⭐
//   ③ **网页主题页码锚（build 1061 · 2026-12-29 用户：「退出记住第几章第几页」）**：`webPage`（左下角页码）
//      + noteWeb / commitVisiblePosition / savePosition 都把 page 写进 `ReadingPosition.page` ⭐⭐⭐
//   ④ **页码锚不许被原生分页路径冲掉（build 1063）**：`webAnchorPage` —— resolvePending / savePosition 的
//      `session.updatePosition` 也带 page（它们不带 ⇒ 会把刚恢复的页码清成 nil ⇒ 重进又退回「按偏移反推」⇒ 差一页）⭐⭐⭐
import Observation
import ChaiyueReaderKit
import ChaiyueModels
import ChaiyueReaderServices
import SwiftUI
import UIKit

/// ⭐⭐⭐ 【build926 诊断】最近一次点按脚本（段评气泡/图片）⇒ 浮层地址无效时把脚本渲染进页面，
///   真机截图即可看到站方 onPress 原文与地址在哪一步变空 ⭐⭐⭐
enum ParagraphCommentDebug {
    nonisolated(unsafe) static var lastAction: String = ""
}

/// 页的位置。`page == -1` 表示该章最后一页（章节尚未排版时使用，排版后换算）
struct PagePointer: Hashable {
    var chapter: Int
    var page: Int
}

enum PageContent {
    case text(ChapterLayout, page: Int)
    case loading(title: String)
    case failed(title: String, message: String)
    case blank
}

/// 页面几何：整页大小与正文区域
struct PageMetrics: Equatable {
    var size: CGSize
    var textFrame: CGRect
    var headerY: CGFloat
    var footerY: CGFloat
    /// ⭐⭐⭐ 【改造·新增】横屏双页（2026-12-16 用户拍板）：>0 = 双栏模式，
    ///   textFrame 是【左栏】的框，右栏 = 左栏右移 (width + columnGap)；0 = 单页（原样）⭐⭐⭐
    var columnGap: CGFloat = 0
}

enum ReaderPanel: String, Identifiable {
    case toc, style, notes, purify
    var id: String { rawValue }
}

@Observable
final class ReaderModel {
    let session: ReaderSession
    let settings: ReaderSettings
    private(set) var pointer: PagePointer
    var menuVisible = false
    var panel: ReaderPanel?
    /// 排版或主题变化后递增，翻页视图据此重建当前页
    private(set) var version = 0
    private(set) var theme: ReaderThemeSpec
    /// 目录滑块拖动中的预览章节
    var scrubbing: Int?
    /// ⭐⭐⭐⭐⭐ **【改造·新增】自动翻页间隔（秒/页）**（2026-12-16 用户拍板：「自动翻页」）⭐⭐⭐⭐⭐
    ///   nil = 关；有值 = 每隔这么多秒自动翻一页（ReaderStage 的 .task(id:) 驱动）
    ///   ⇒ 走 `onTurnRequest`（翻页/滚动/网页三种模式都接了这个钩子）⇒ 不另造翻页路径 ⭐⭐⭐
    var autoTurnSeconds: Double? = nil

    @ObservationIgnored private var layouts: [Int: ChapterLayout] = [:]
    @ObservationIgnored private(set) var metrics: PageMetrics?
    @ObservationIgnored private var signature = ""
    /// 当前章等待排版后要定位的稳定偏移
    @ObservationIgnored private var pendingOffset: Int?
    /// 刚恢复出来的页位置：翻页视图还没真正摆到这一页之前，挡住「占位第 0 页」的迟到回报，
    /// 免得它把恢复好的页码打回 0（2026-12-13 「重进回到第一页」）
    @ObservationIgnored private var restoredPointer: PagePointer?
    /// 合书后封口：退出动画期间网页/翻页视图还会重排并回报「章首」，不能再让它盖掉刚存好的进度
    /// （2026-12-13 引擎日志实证：⑩ 存 1888/679 都对，0.8s 后回写却是 0 —— 退出途中被静默报成 0）
    @ObservationIgnored private var positionSealed = false
    @ObservationIgnored var onTurnRequest: ((Bool) -> Void)?
    @ObservationIgnored var onTextAction: ((TextAction, TextPick) -> Void)?
    /// 需要提示用户的消息（点按脚本出错等）
    @ObservationIgnored var onNotice: ((String) -> Void)?
    /// 退出阅读前由滚动视图交回当前看到的位置
    @ObservationIgnored var commitVisible: (() -> Void)?
    @ObservationIgnored private var pendingRelayout: Set<Int> = []
    /// 朗读句子变化时刷新可见页的高亮
    @ObservationIgnored var onSpokenChange: (() -> Void)?
    /// 正在朗读的句子（稳定偏移）
    @ObservationIgnored private(set) var spoken: (chapter: Int, range: NSRange)?
    /// 网页模式：屏幕上看到的稳定偏移范围（由网页回报）
    @ObservationIgnored private(set) var webRange: (chapter: Int, range: Range<Int>)?
    /// ⭐ build 1061：网页主题「左下角页码」（1 起，章内）—— noteWeb 记下；退出记进进度、重进当定位锚
    @ObservationIgnored private(set) var webPage: (chapter: Int, page: Int)?
    /// 目录、书签、滑块跳转时递增，网页模式据此重新定位（同一章内跳转也要生效）
    @ObservationIgnored private(set) var jumpToken = 0
    /// 网页模式下朗读需要翻到某个位置
    @ObservationIgnored var onWebFollow: ((Int, Int) -> Void)?

    init(session: ReaderSession, settings: ReaderSettings, theme: ReaderThemeSpec) {
        self.session = session
        self.settings = settings
        self.theme = theme
        pointer = PagePointer(chapter: session.position.chapterIndex, page: 0)
        pendingOffset = session.position.offset
    }

    var book: Book { session.book }
    var chapterCount: Int { session.chapters.count }

    /// ⭐⭐⭐ 【改造·新增】横屏双页生效中（2026-12-16）：metrics 带栏间距 = 双栏 ⭐⭐⭐
    ///   翻页步长 2、页码对齐到偶数（一个跨页 = 偶数页 + 下一页）；滚动/网页/竖排不参与 ⭐⭐⭐
    var dualActive: Bool { (metrics?.columnGap ?? 0) > 0 }

    /// 双栏模式把页码对齐到跨页起点（偶数页）；单页模式原样返回
    private func aligned(_ page: Int) -> Int {
        dualActive && page > 0 ? page - page % 2 : page
    }

    /// 目录加载完成：会话可能按章节名校正了当前章，按校正后的位置重新定位
    func sessionOpened() {
        let position = session.position
        pointer = PagePointer(chapter: position.chapterIndex, page: 0)
        pendingOffset = position.offset
        resolvePending()
        version += 1
    }

    // MARK: - 排版

    func update(metrics newMetrics: PageMetrics) {
        guard newMetrics != metrics else { return }
        let anchor = currentAnchor()
        metrics = newMetrics
        invalidate(anchor: anchor)
    }

    func update(theme newTheme: ReaderThemeSpec) {
        guard newTheme != theme else { return }
        let anchor = currentAnchor()
        ChaiyueLogBridge.log("⑧ 换主题 \(theme.customID ?? theme.id) → \(newTheme.customID ?? newTheme.id) · 锚点=\(anchor.map(String.init) ?? "nil") · 指针章=\(pointer.chapter) 页=\(pointer.page) · 会话偏移=\(session.position.offset)")
        theme = newTheme
        // ⭐ build 1063：从网页主题换成普通主题 ⇒ 页码锚作废（普通主题的进度只认 offset，别把旧页号带下去）
        if !newTheme.web, session.position.page != nil {
            webPage = nil
            session.updatePosition(ReadingPosition(chapterIndex: pointer.chapter, offset: session.position.offset))
        }
        invalidate(anchor: anchor)
    }

    /// 字号、字体、行距或字体下载状态变化
    func typographyChanged() {
        let key = typographySignature()
        guard key != signature else { return }
        let anchor = currentAnchor()
        signature = key
        invalidate(anchor: anchor)
    }

    /// 章节正文加载完成或失败
    func chaptersChanged() {
        // ⭐ build 1054：合书已封口 ⇒ 不再重排/推进版本（否则 session.close() 清章会触发网页重排：文字/页码实时变）
        guard !positionSealed else { return }
        for index in Array(layouts.keys) where session.text(of: index) != sources[index] {
            layouts[index] = nil
            texts[index] = nil
            sources[index] = nil
        }
        resolvePending()
        version += 1
    }

    private func typographySignature() -> String {
        let t = settings.typography(for: theme)
        let fonts = FontLibrary.shared
        return "\(t.fontSize)|\(t.fontName ?? "-")|\(t.lineSpacing)|\(t.lineHeight ?? 0)|\(t.paragraphSpacing)|\(t.indent)"
            + "|\(t.letterSpacing)|\(t.justified)|\(t.titleScale)|\(fonts.songtiReady)|\(fonts.kaitiReady)|\(settings.paragraphComments)"
            + "|\(settings.pageStyle == .vertical)|\(FontStore.shared.version)"
    }

    /// SVG 插图画好后重排该章（占位图与成图大小相同，分页不变）；同一轮里多张图只重排一次
    private func imageRendered(_ chapter: Int) {
        guard pendingRelayout.insert(chapter).inserted else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let chapters = pendingRelayout
            pendingRelayout = []
            guard chapters.contains(where: { layouts[$0] != nil }) else { return }
            let anchor = currentAnchor()
            for index in chapters {
                layouts[index] = nil
                texts[index] = nil
                sources[index] = nil
                bottoms[index] = nil
            }
            if chapters.contains(pointer.chapter), pointer.page != -1 {
                pendingOffset = anchor ?? 0
                pointer.page = 0
            }
            resolvePending()
            version += 1
        }
    }

    // MARK: - 点按动作

    /// 执行段评气泡或图片的点按脚本（书源环境，带本书与该章）
    func perform(_ target: ReaderTapTarget, chapter: Int) {
        let script: String
        let failure: String
        // ⭐⭐⭐ **【改造·完整移植 Leaflow 段评系统 · 2/3】图片点按绑定 result=图片原始地址**（2026-12-17「段评完整移植」）⭐⭐⭐
        //   Leaflow executeParagraphImageAction：result: comment.imageSource（含 ,{选项}）⇒
        //   点按脚本里引用 result 的书源能拿到地址。段评气泡（.comment）result 为 nil ⭐⭐⭐
        let result: String?
        switch target {
        case .comment(let comment):
            guard let action = comment.action else { return }
            script = action
            failure = "无法打开段评"
            result = nil
        case .image(let source, let action):
            script = action
            failure = "图片动作执行失败"
            result = source
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        ParagraphCommentDebug.lastAction = script
        let session = session
        Task { [weak self] in
            do {
                try await session.runContentAction(script, chapter: chapter, result: result)
            } catch {
                self?.onNotice?("\(failure)：\(error.localizedDescription)")
            }
        }
    }

    private func currentAnchor() -> Int? {
        if theme.web, let webRange, webRange.chapter == pointer.chapter {
            return webOffset(chapter: pointer.chapter, range: webRange.range)
        }
        // ⭐⭐⭐ **pendingOffset 还没被 resolvePending 消费 ⇒ 它就是要去的位置**（2026-12-13 用户：「保存进度错误是阅读页主题的原因」）：
        //   自定义主题异步加载完成 / 深浅色切换会在开书途中触发 update(theme:)，此刻当前页还是占位第 0 页，
        //   若按「当前页页首」取锚点就会把恢复偏移盖成章首 ⇒ 重进回到第一页 ⭐⭐⭐
        if let pending = pendingOffset { return pending }
        guard pointer.page >= 0, let layout = layouts[pointer.chapter] else { return nil }
        let range = layout.stableRange(ofPage: min(pointer.page, layout.pageCount - 1))
        // ⭐⭐⭐ **会话里的精确位置还落在这一页内 ⇒ 用它，别丢章内偏移**（2026-12-13 「翻到第9页存成第5页」）：
        //   开书时 metrics/字体/主题会经历几次**临时排版**（状态栏隐藏⇒安全区变⇒size 变、字体下载就绪⇒typography 变、
        //   主题异步就绪⇒update(theme:)），每次都触发 invalidate→重排。若锚点恒取「当前页页首」，而当前页码是在
        //   上一份临时排版里算出来的，页首偏移会比真实位置偏前 ⇒ 每经历一次临时排版就往前棘轮一点 ⇒ 几次下来 9→5 ⭐⭐⭐
        //   ⇒ 精确偏移还在本页范围内就保留它（正常翻页后 session 位置=页首，行为不变）⭐⭐⭐
        let pos = session.position.offset
        if session.position.chapterIndex == pointer.chapter, range.contains(pos) { return pos }
        return range.lowerBound
    }

    private func invalidate(anchor: Int?) {
        layouts = [:]
        texts = [:]
        sources = [:]
        replicas = [:]
        bottoms = [:]
        signature = typographySignature()
        restoredPointer = nil
        if pointer.page != -1 {
            pendingOffset = anchor ?? 0
            pointer.page = 0
        }
        resolvePending()
        version += 1
    }

    /// ⭐ 轻阅加的（build 1034 · 手写批注）：这一页的章内稳定起点偏移（没排版 ⇒ 0）
    func pageStableStart(chapter: Int, page: Int) -> Int {
        guard let layout = layouts[chapter], layout.pageCount > 0 else { return 0 }
        return layout.stableRange(ofPage: min(max(0, page), layout.pageCount - 1)).lowerBound
    }

    func layout(_ chapter: Int) -> ChapterLayout? {
        if let layout = layouts[chapter] { return layout }
        guard let metrics, let text = session.text(of: chapter) else { return nil }
        let typography = settings.typography(for: theme)
        let skin = theme.skin
        let width = metrics.textFrame.width
        let theme = self.theme
        let badge: ((ParagraphComment) -> UIImage?)? = settings.paragraphComments ? { comment in
            CommentBadge.image(for: comment, fontSize: CGFloat(typography.fontSize), color: theme.uiSecondary, isDark: theme.isDark)
        } : nil
        var classes: [Int: String] = [:]
        if let style = theme.style, !style.classes.isEmpty, let script = themeScript, script.hasParagraphClass {
            classes = script.paragraphClasses(text.paragraphs)
        }
        let content = Self.compose(title: text.title, paragraphs: text.paragraphs, extras: text.extras, typography: typography,
                                   theme: theme, maxImageSize: metrics.textFrame.size, classes: classes,
                                   image: { [session, weak self] src in
                                       guard let data = session.imageData(for: src) else { return nil }
                                       return ContentImages.shared.image(src: src, data: data, maxWidth: width) { self?.imageRendered(chapter) }
                                   },
                                   badge: badge, showComments: settings.paragraphComments)
        let layout = ChapterPaginator.layout(chapterIndex: chapter, title: text.title, content: content,
                                             pageSize: metrics.textFrame.size,
                                             titleInset: skin?.titleInset(fontSize: typography.fontSize) ?? 0,
                                             justify: settings.pageStyle != .vertical)
        layouts[chapter] = layout
        texts[chapter] = layout.text
        sources[chapter] = text
        bottoms[chapter] = nil
        if layouts.count > 6 {
            for key in Array(layouts.keys) where abs(key - pointer.chapter) > 2 {
                layouts[key] = nil
                texts[key] = nil
                sources[key] = nil
            }
        }
        return layout
    }

    /// 长按选字：该章排版用的富文本与分页结果
    func selectionSource(chapter: Int) -> (text: NSAttributedString, layout: ChapterLayout)? {
        guard let layout = layout(chapter), let text = texts[chapter] else { return nil }
        return (text, layout)
    }

    @ObservationIgnored private var texts: [Int: NSAttributedString] = [:]
    @ObservationIgnored private var sources: [Int: ChapterText] = [:]
    @ObservationIgnored private var replicas: [Int: TextReplica] = [:]
    @ObservationIgnored private var bottoms: [Int: [Int: CGFloat]] = [:]

    /// 该章排版的 TextKit 副本，排版重建后随之重建
    private func replica(_ chapter: Int) -> TextReplica? {
        guard let layout = layouts[chapter], let text = texts[chapter] else { return nil }
        if let cached = replicas[chapter], cached.layout === layout { return cached }
        let made = TextReplica(text: text, layout: layout)
        replicas = replicas.filter { layouts[$0.key] != nil }
        replicas[chapter] = made
        return made
    }

    /// 连续排版时本页首行到下一页首行（末页为到全文末尾）的距离
    private func span(chapter: Int, page: Int) -> CGFloat? {
        if let cached = bottoms[chapter]?[page] { return cached }
        guard let layout = layouts[chapter], layout.pageRanges.indices.contains(page), let replica = replica(chapter) else { return nil }
        let next = page + 1 < layout.pageCount ? layout.pageRanges[page + 1].location : Int.max
        let value = ceil(replica.flowY(atCharacter: next) - replica.flowY(atCharacter: layout.pageRanges[page].location))
        bottoms[chapter, default: [:]][page] = value
        return value
    }

    /// 章末页正文实际占用的高度（滚动模式据此收紧章与章的间隔）
    func usedHeight(chapter: Int, page: Int) -> CGFloat? {
        span(chapter: chapter, page: page)
    }

    /// 滚动模式里本页条带的高度：让下一页首行落在连续排版时的位置，分页处不留空白
    func flowHeight(chapter: Int, page: Int) -> CGFloat? {
        guard let layout = layouts[chapter], let metrics, layout.pageRanges.indices.contains(page + 1),
              let value = span(chapter: chapter, page: page),
              value > 0, value <= metrics.textFrame.height + 1 else { return nil }
        return value
    }

    /// 当前自定义主题的脚本（内置主题或没写脚本时为 nil）
    var themeScript: ReaderThemeScript? {
        let store = ReaderThemeStore.shared
        return store.theme(theme.customID).flatMap { store.script(for: $0) }
    }

    /// 一章的排版文本：章头、正文与段落类样式。主题编辑器的预览也用它，保证预览与阅读页一致。
    /// `showComments` 为段评总开关：关闭时气泡与段评图片卡片（神评/本章说/番茄气泡图）都不渲染
    static func compose(title: String, paragraphs: [String], extras: [Int: ParagraphExtras] = [:], typography: ReaderTypography,
                        theme: ReaderThemeSpec, maxImageSize: CGSize, classes: [Int: String] = [:],
                        image: ((String) -> UIImage?)? = nil,
                        badge: ((ParagraphComment) -> UIImage?)? = nil,
                        showComments: Bool = true) -> ChapterAttributedText {
        let skin = theme.skin
        let style = theme.style
        // 皮肤主题把「第 N 章」交给装饰去画，标题只留章名；默认版式拆成小字序号一行、大字章名一行
        let name = ChapterTitle.display(title) ?? title
        var number = name == title ? nil : ChapterTitle.number(title)
        if style?.chapterNumber.hidden == true { number = nil }
        var shownTitle = skin != nil ? name : number.map { "\($0)\n\(name)" } ?? title
        if style?.chapterTitle.hidden == true { shownTitle = number ?? "" }
        var looks: [Int: ParagraphLook] = [:]
        if let style {
            for (index, name) in classes {
                guard let item = style.classes[name] else { continue }
                looks[index] = look(item, typography: typography, base: theme.uiText)
            }
        }
        let content = ChapterPaginator.attributedText(
            title: shownTitle, paragraphs: paragraphs, typography: typography,
            textColor: theme.uiText, secondaryColor: theme.uiSecondary, maxImageSize: maxImageSize, extras: extras,
            image: image, commentBadge: showComments ? badge : nil,
            hiddenImage: showComments ? nil : { ParagraphComment.isCommentImage($0) }, looks: looks)
        let numberLength = skin == nil ? number.map { ($0 as NSString).length + 1 } ?? 0 : 0
        emboldenTitle(content, typography: typography, skin: skin, numberLength: numberLength, theme: theme)
        return content
    }

    private static func look(_ item: ReaderTextStyle, typography: ReaderTypography, base: UIColor) -> ParagraphLook {
        let size = CGFloat(typography.fontSize)
        var look = ParagraphLook()
        if item.fontFamily != nil || item.fontWeight != nil {
            look.font = ReaderThemeStore.font(item, fallbackName: typography.fontName, size: size, bold: item.isBold ?? false)
        }
        if item.color != nil || item.opacity != nil { look.color = color(item, base: base) }
        look.alignment = item.textAlign.map(alignment)
        look.indent = item.textIndent.map { CGFloat($0.points(fontSize: typography.fontSize)) }
        look.kern = item.letterSpacing.map { CGFloat($0.points(fontSize: typography.fontSize)) }
        look.italic = item.italic ?? false
        return look
    }

    static func color(_ item: ReaderTextStyle, base: UIColor) -> UIColor {
        let color = item.color?.platform ?? base
        guard let opacity = item.opacity else { return color }
        var alpha: CGFloat = 1
        color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
        return color.withAlphaComponent(alpha * opacity)
    }

    static func alignment(_ align: ReaderTextAlign) -> NSTextAlignment {
        switch align {
        case .left: .left
        case .right: .right
        case .center: .center
        case .justify: .justified
        }
    }

    /// 标题换成同字族粗体并加字距（ReaderKit 对自定义字体不区分粗细）
    /// 章头：原型 `.rp-chap-no`（0.68 字号、次要色；字距比原型的 0.4em 收小，否则多位数字会被拆开）+ `.rp-chap-title`（粗体、字距 1.5、下距约 1.8 字号）。
    /// 自定义主题的 `.chap-no` / `.chap-title` 逐项覆盖这些默认值（em 相对元素自身字号，字号的 em 相对正文）。
    /// `numberLength` 为标题开头序号行（含换行）的长度，0 表示只有一行章名
    private static func emboldenTitle(_ content: ChapterAttributedText, typography: ReaderTypography, skin: ReaderSkin?,
                                      numberLength: Int, theme: ReaderThemeSpec) {
        guard let text = content.text as? NSMutableAttributedString, content.offsets.titleLength > 0 else { return }
        let size = CGFloat(typography.fontSize * typography.titleScale)
        let titleStyle = theme.style?.chapterTitle ?? ReaderTextStyle()
        let font = ReaderThemeStore.font(titleStyle, fallbackName: typography.fontName, size: size, bold: titleStyle.isBold ?? true)
        let range = NSRange(location: 0, length: min(content.offsets.titleLength, text.length))
        guard let skin else {
            let body = CGFloat(typography.fontSize)
            let numbered = min(numberLength, range.length)
            let nameRange = NSRange(location: numbered, length: range.length - numbered)
            let nameStyle = NSMutableParagraphStyle()
            nameStyle.lineSpacing = 0
            nameStyle.paragraphSpacing = titleStyle.marginBottom.map { CGFloat($0.points(fontSize: Double(size))) } ?? round(body * 1.8)
            nameStyle.paragraphSpacingBefore = titleStyle.marginTop.map { CGFloat($0.points(fontSize: Double(size))) } ?? 0
            nameStyle.alignment = titleStyle.textAlign.map(alignment) ?? .natural
            nameStyle.lineBreakStrategy = .standard
            var nameAttributes: [NSAttributedString.Key: Any] = [
                .font: font, .kern: titleStyle.letterSpacing.map { CGFloat($0.points(fontSize: Double(size))) } ?? 1.5,
                .paragraphStyle: nameStyle,
            ]
            if titleStyle.color != nil || titleStyle.opacity != nil { nameAttributes[.foregroundColor] = color(titleStyle, base: theme.uiText) }
            text.addAttributes(nameAttributes, range: nameRange)
            guard numbered > 0 else { return }
            let numberStyle = theme.style?.chapterNumber ?? ReaderTextStyle()
            let small = numberStyle.fontSize.map { CGFloat($0.points(fontSize: typography.fontSize)) } ?? round(body * 0.68)
            let numberFont = ReaderThemeStore.font(numberStyle, fallbackName: typography.fontName, size: small,
                                                   bold: numberStyle.isBold ?? false)
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacingBefore = numberStyle.marginTop.map { CGFloat($0.points(fontSize: Double(small))) } ?? round(body * 0.6)
            paragraph.paragraphSpacing = numberStyle.marginBottom.map { CGFloat($0.points(fontSize: Double(small))) } ?? round(body * 0.5)
            paragraph.alignment = numberStyle.textAlign.map(alignment) ?? .natural
            text.addAttributes([
                .font: numberFont,
                .kern: numberStyle.letterSpacing.map { CGFloat($0.points(fontSize: Double(small))) } ?? small * 0.15,
                .foregroundColor: color(numberStyle, base: numberStyle.color == nil ? theme.uiSecondary : theme.uiText),
                .paragraphStyle: paragraph,
            ], range: NSRange(location: 0, length: numbered))
            return
        }
        let style = (text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle
            ?? NSMutableParagraphStyle()
        style.alignment = skin.titleAlignment
        style.tailIndent = -skin.titleTrailing
        text.addAttributes([.font: font, .kern: size * skin.titleKern, .paragraphStyle: style], range: range)
    }

    /// ⭐ build 1063：网页主题「左下角页码」锚 —— JS noteWeb 记下的那份优先；还没回报时用会话里恢复的 `position.page`
    /// ★ 为什么必须过这一层：原生分页路径（resolvePending / savePosition）也会 `session.updatePosition(...)`，
    ///   它们不带 page ⇒ 会把刚恢复的页码清成 nil ⇒ 重进又退回「按偏移反推」⇒ 差一页 ⭐⭐⭐
    private var webAnchorPage: Int? {
        guard theme.web else { return nil }
        if let webPage, webPage.chapter == pointer.chapter { return webPage.page }
        if session.position.chapterIndex == pointer.chapter { return session.position.page }
        return nil
    }

    private func resolvePending() {
        guard let layout = layout(pointer.chapter) else { return }
        if pointer.page == -1 {
            // 【改造】双栏：章末定位对齐到最后一个跨页起点
            pointer.page = aligned(max(0, layout.pageCount - 1))
            pendingOffset = nil
            savePosition()
            return
        }
        if let offset = pendingOffset {
            // 【改造】双栏：恢复偏移所在页对齐到跨页起点（偶数页）
            let page = aligned(layout.pageIndex(forStableOffset: offset))
            pointer.page = page
            pendingOffset = nil
            // 恢复到了非首页 ⇒ 记下这一页，挡住视图摆好之前迟到的「第 0 页」回报
            restoredPointer = page > 0 ? PagePointer(chapter: pointer.chapter, page: page) : nil
            let range = layout.stableRange(ofPage: page)
            let kept = range.isEmpty ? offset : min(max(offset, range.lowerBound), max(range.lowerBound, range.upperBound - 1))
            ChaiyueLogBridge.log("⑨ 定位 主题=\(theme.customID ?? theme.id) · 章=\(pointer.chapter) · 偏移\(offset)→第\(page)页(共\(layout.pageCount)) · 保留=\(kept) · 页码锚=\(webAnchorPage ?? 0)")
            // ⭐ build 1063：网页主题把页码锚一起带上（不带 ⇒ 刚恢复的页码被清成 nil ⇒ 重进差一页）
            if !positionSealed { session.updatePosition(ReadingPosition(chapterIndex: pointer.chapter, offset: kept, page: webAnchorPage)) }
            return
        }
        pointer.page = min(pointer.page, max(0, layout.pageCount - 1))
        savePosition()
    }

    /// 滚动模式恢复时，页码加上这一页里已经读下去的距离
    func verticalPlacement() -> (PagePointer, CGFloat) {
        let page = PagePointer(chapter: pointer.chapter, page: max(0, pointer.page))
        guard let layout = layout(page.chapter), let metrics else { return (page, 0) }
        let index = min(page.page, max(0, layout.pageCount - 1))
        let placed = PagePointer(chapter: page.chapter, page: index)
        let range = layout.stableRange(ofPage: index)
        let span = range.upperBound - range.lowerBound
        let pos = session.position.offset
        guard span > 0, pos > range.lowerBound else { return (placed, 0) }
        let fraction = min(1, CGFloat(pos - range.lowerBound) / CGFloat(span))
        let height = flowHeight(chapter: placed.chapter, page: index) ?? metrics.textFrame.height
        return (placed, fraction * max(0, height - 1))
    }

    /// 滚动停住或退出时，把这一页里看到的位置换算成正文字符偏移
    func noteVisible(chapter: Int, page: Int, y: CGFloat, height: CGFloat) {
        guard !positionSealed else { return }
        guard pendingOffset == nil || pendingOffset == 0 else { return }
        guard session.chapters.indices.contains(chapter), let layout = layout(chapter), height > 1 else { return }
        let index = page < 0 ? max(0, layout.pageCount - 1) : min(page, max(0, layout.pageCount - 1))
        let range = layout.stableRange(ofPage: index)
        let fraction = min(max(y / height, 0), 0.98)
        let offset = range.lowerBound + Int((Double(range.upperBound - range.lowerBound) * Double(fraction)).rounded(.down))
        let kept = max(range.lowerBound, offset)
        let next = PagePointer(chapter: chapter, page: index)
        guard next != pointer || session.position.offset != kept else { return }
        pointer = next
        pendingOffset = nil
        session.updatePosition(ReadingPosition(chapterIndex: chapter, offset: kept))
    }

    /// 离开阅读器前把屏幕上正在看的位置写进进度
    func commitVisiblePosition() {
        // ⭐ build 1054：网页主题的 commitVisible 是空闭包 ⇒ 合书前必须把最新可见范围落盘
        //   （原来走空闭包 = 什么都没存；最后一条 JS 回报若还没到就会存成上一页）⭐
        if theme.web {
            // ⭐ build 1061/1063：连同「左下角页码」一起写进会话（重进直接翻到那一页，不再靠偏移反推）
            let page = webAnchorPage
            if let webRange, webRange.chapter == pointer.chapter {
                let offset = webOffset(chapter: webRange.chapter, range: webRange.range)
                session.updatePosition(ReadingPosition(chapterIndex: webRange.chapter, offset: offset, page: page))
            } else if let pending = pendingOffset {
                session.updatePosition(ReadingPosition(chapterIndex: pointer.chapter, offset: pending, page: page))
            }
            return
        }
        if let commitVisible {
            commitVisible()
            return
        }
        guard pendingOffset == nil else { return }
        savePosition()
    }

    /// 最后一次交回位置后封口：合书动画期间的一切位置回报作废（网页拆毁/重排会报「章首 0」）
    func sealPosition() { positionSealed = true }

    /// ⭐ build 1054：合书已封口（网页主题据此停止 sync/pushWindow —— 退场动画里不再重排正文）
    var isSealed: Bool { positionSealed }

    // MARK: - 翻页

    func content(_ p: PagePointer) -> PageContent {
        guard session.chapters.indices.contains(p.chapter) else { return .blank }
        if let layout = layout(p.chapter) {
            let page = p.page < 0 ? layout.pageCount - 1 : min(p.page, layout.pageCount - 1)
            return .text(layout, page: page)
        }
        let title = session.chapters[p.chapter].title
        if case .failed(let message) = session.chapterStates[p.chapter] {
            return .failed(title: title, message: message)
        }
        session.ensureLoaded(p.chapter)
        return .loading(title: title)
    }

    func next(after p: PagePointer) -> PagePointer? {
        // ⭐⭐⭐ 【改造】横屏双页：一次翻一个跨页（步长 2）；只剩 1 页时翻到那页（右栏留白）⭐⭐⭐
        let step = dualActive ? 2 : 1
        if let layout = layout(p.chapter), p.page >= 0, p.page + 1 < layout.pageCount {
            return PagePointer(chapter: p.chapter, page: min(p.page + step, layout.pageCount - 1))
        }
        guard session.chapters.indices.contains(p.chapter + 1) else { return nil }
        session.ensureLoaded(p.chapter + 1)
        return PagePointer(chapter: p.chapter + 1, page: 0)
    }

    func previous(before p: PagePointer) -> PagePointer? {
        // ⭐⭐⭐ 【改造】横屏双页：回退一个跨页并对齐到偶数页；跨章回退落在上一章最后一个跨页 ⭐⭐⭐
        let step = dualActive ? 2 : 1
        if layout(p.chapter) != nil, p.page > 0 {
            return PagePointer(chapter: p.chapter, page: aligned(max(0, p.page - step)))
        }
        guard p.chapter > 0, session.chapters.indices.contains(p.chapter - 1) else { return nil }
        session.ensureLoaded(p.chapter - 1)
        if let layout = layout(p.chapter - 1) {
            return PagePointer(chapter: p.chapter - 1, page: aligned(layout.pageCount - 1))
        }
        return PagePointer(chapter: p.chapter - 1, page: -1)
    }

    /// 翻页完成后由翻页视图调用。正文还没排好时，不用占位的第 0 页盖掉正在恢复的进度
    func didShow(_ p: PagePointer) {
        guard !positionSealed, session.chapters.indices.contains(p.chapter) else { return }
        if let pending = pendingOffset, pending > 0, p.chapter == pointer.chapter, p.page == 0 { return }
        // ⭐⭐⭐ **恢复进度的那一页还没被视图真正摆好之前，挡住迟到的「占位第 0 页」**：
        //   pendingOffset 被 resolvePending 消费后，上面那道保护就失效了 ⇒ 仿真翻页的
        //   初始伪回调 / 旧占位页的迟到回报仍可能带着 page 0 进来 ⇒ 把恢复好的页码打回 0 ⭐⭐⭐
        //   ⇒ 视图摆到恢复页（p == restored）或用户翻去别处 ⇒ 解除；只有「同章第 0 页」的
        //     迟到回报才忽略（真正的回翻第 0 页发生在视图摆好之后，那时 restored 已解除）⭐⭐⭐
        if let restored = restoredPointer {
            if p == restored {
                restoredPointer = nil
            } else if p.chapter == restored.chapter, p.page == 0 {
                return
            } else {
                restoredPointer = nil
            }
        }
        guard let layout = layout(p.chapter) else {
            guard p != pointer else { return }
            let previous = pointer.chapter
            pointer = p
            if p.chapter != previous { pendingOffset = nil }
            return
        }
        var resolved = p
        // 【改造】双栏：翻页回报的页码对齐到跨页起点（右半页的回报也归到本跨页）
        resolved.page = aligned(p.page < 0 ? layout.pageCount - 1 : min(p.page, layout.pageCount - 1))
        pendingOffset = nil
        guard resolved != pointer else { return }
        pointer = resolved
        savePosition()
        prewarm(around: resolved, pageCount: layout.pageCount)
    }

    /// 快到章首章尾时趁空闲先排好相邻章，翻过去的那一下不用现场排版；上一章只排已下载的，不为它额外请求正文
    private func prewarm(around p: PagePointer, pageCount: Int) {
        var chapters: [Int] = []
        if p.page >= pageCount - 3, session.chapters.indices.contains(p.chapter + 1) {
            session.ensureLoaded(p.chapter + 1)
            chapters.append(p.chapter + 1)
        }
        if p.page <= 2, p.chapter > 0 { chapters.append(p.chapter - 1) }
        for chapter in chapters where layouts[chapter] == nil {
            DispatchQueue.main.async { [weak self] in
                guard let self, abs(pointer.chapter - chapter) == 1 else { return }
                _ = layout(chapter)
            }
        }
    }

    private func savePosition() {
        guard !positionSealed, session.chapters.indices.contains(pointer.chapter) else { return }
        let offset: Int
        // ⭐ build 1061/1063：网页主题的「左下角页码」→ webAnchorPage（含恢复出来还没被 JS 回报覆盖的那份）
        //   普通主题没有 ⇒ nil（updatePosition 收到 nil 会把会话页码清掉）
        let page: Int? = webAnchorPage
        if theme.web, let webRange, webRange.chapter == pointer.chapter {
            offset = webOffset(chapter: pointer.chapter, range: webRange.range)
        } else if let pending = pendingOffset, pending > 0, pointer.page <= 0 {
            offset = pending
        } else if let layout = layouts[pointer.chapter], pointer.page >= 0 {
            offset = layout.stableRange(ofPage: min(pointer.page, layout.pageCount - 1)).lowerBound
        } else if pointer.page == -1 {
            offset = Int.max
        } else {
            offset = pendingOffset ?? 0
        }
        ChaiyueLogBridge.log("⑩ 存位置 主题=\(theme.customID ?? theme.id) · 章=\(pointer.chapter) 页=\(pointer.page) · 偏移=\(offset) · 页码=\(page ?? 0)")
        session.updatePosition(ReadingPosition(chapterIndex: pointer.chapter, offset: offset, page: page))
    }

    /// 跳到某章的指定位置（目录、书签、滑块）
    func jump(chapter: Int, offset: Int = 0) {
        guard session.chapters.indices.contains(chapter) else { return }
        pointer = PagePointer(chapter: chapter, page: 0)
        pendingOffset = offset
        restoredPointer = nil
        webRange = nil
        webPage = nil
        jumpToken += 1
        session.updatePosition(ReadingPosition(chapterIndex: chapter, offset: offset))
        resolvePending()
        version += 1
    }

    // MARK: - 网页模式

    /// 网页回报的范围里还包含当前精确偏移 ⇒ 保留它，别无条件取可见区起点
    ///（2026-12-13 「滑到18页重进16页，再退出重进到12页」）：
    /// 开书 focus 把目标偏移滚进视口，但网页回报的可见范围起点比目标早 1-2 屏（网页分页/视口≠原生分页），
    /// 恒取 range.lowerBound 会把精确偏移盖成可见区起点 ⇒ 每次退出重进往前棘轮一段。
    /// 正常翻页/大幅滚动后旧偏移不在新范围里 ⇒ 照常更新，前进/回读不受影响。
    private func webOffset(chapter: Int, range: Range<Int>) -> Int {
        if chapter == pointer.chapter, let pending = pendingOffset, range.contains(pending) { return pending }
        let pos = session.position.offset
        if session.position.chapterIndex == chapter, range.contains(pos) { return pos }
        return range.lowerBound
    }

    /// 网页翻页或滚动停住后回报看到的范围。`page` = 左下角页码（1 起；nil / 0 = 不知道，例如滚动模式）
    func noteWeb(chapter: Int, range: Range<Int>, page: Int? = nil) {
        guard !positionSealed, session.chapters.indices.contains(chapter) else { return }
        let offset = webOffset(chapter: chapter, range: range)
        webRange = (chapter, range)
        // ⭐ build 1061：用户「参照物改成左下角的页码，退出记住第几章第几页」⇒ 页码也记下来（0 / nil = 清掉）
        webPage = (page ?? 0) > 0 ? (chapter, page ?? 0) : nil
        pendingOffset = nil
        // 只在换章时动 pointer：每页都改会让阅读页整体重新求值，拖慢网页的系统滚动
        if chapter != pointer.chapter { pointer = PagePointer(chapter: chapter, page: 0) }
        ChaiyueLogBridge.log("⑪ 网页回报 · 章=\(chapter) · 范围=\(range.lowerBound)..<\(range.upperBound) · 存=\(offset) · 页码=\(webPage?.page ?? 0)")
        session.updatePosition(ReadingPosition(chapterIndex: chapter, offset: offset, page: webPage?.page))
    }

    /// 网页翻过章首章尾：换到相邻章，`offset` 为 `Int.max` 时停在章末
    func webMove(to chapter: Int, offset: Int) {
        guard !positionSealed, session.chapters.indices.contains(chapter) else { return }
        webRange = nil
        webPage = nil
        pointer = PagePointer(chapter: chapter, page: 0)
        pendingOffset = offset
        session.updatePosition(ReadingPosition(chapterIndex: chapter, offset: offset))
        session.ensureLoaded(chapter)
        if chapter + 1 < chapterCount { session.ensureLoaded(chapter + 1) }
    }

    func retry(_ chapter: Int) {
        Task {
            await session.load(chapter, refresh: true)
            chaptersChanged()
        }
    }

    // MARK: - 显示信息

    func header(for p: PagePointer, page: Int) -> String {
        guard session.chapters.indices.contains(p.chapter) else { return book.name }
        return page == 0 ? book.name : (session.text(of: p.chapter)?.title ?? session.chapters[p.chapter].title)
    }

    /// 皮肤页眉页脚需要的信息
    func chrome(for pointer: PagePointer, layout: ChapterLayout, page: Int) -> ReaderSkin.Chrome {
        let count = max(1, chapterCount)
        let fraction = (Double(layout.chapterIndex) + Double(page + 1) / Double(max(1, layout.pageCount))) / Double(count)
        return ReaderSkin.Chrome(header: header(for: pointer, page: page), page: page, pageCount: layout.pageCount,
                                 progress: min(1, fraction), percent: footer(for: layout, page: page).1)
    }

    /// 章节序号：优先取章节名里的「第 N 章」，没有时用目录位置
    func chapterNumber(_ chapter: Int) -> Int {
        let title = session.text(of: chapter)?.title ?? (session.chapters.indices.contains(chapter) ? session.chapters[chapter].title : nil)
        return ChapterTitle.value(title) ?? chapter + 1
    }

    func footer(for layout: ChapterLayout, page: Int) -> (String, String) {
        let count = max(1, chapterCount)
        let fraction = (Double(layout.chapterIndex) + Double(page + 1) / Double(max(1, layout.pageCount))) / Double(count)
        return ("\(page + 1) / \(layout.pageCount)", String(format: "%.1f%%", min(100, fraction * 100)))
    }

    /// 页眉：主题脚本的 `header(ctx)`，没有时按用户槽位组合（默认左=书名·章名）
    func headerText(for p: PagePointer, layout: ChapterLayout, page: Int) -> ReaderChromeText {
        if let script = themeScript, script.hasHeader, let value = script.header(scriptContext(layout: layout, page: page)) {
            return value
        }
        // ⭐⭐⭐ 【改造】页眉页脚自定义（2026-12-17）：槽位由设置选（书名/章名/页码/进度/时间/电量）⭐⭐⭐
        let ctx = scriptContext(layout: layout, page: page)
        return ReaderChromeText(left: chromeSlotText(settings.headerLeft, ctx: ctx, pointer: p, page: page),
                                right: chromeSlotText(settings.headerRight, ctx: ctx, pointer: p, page: page))
    }

    /// 页脚：主题脚本的 `footer(ctx)`，没有时按用户槽位组合（默认左=页码、右=全书进度）
    func footerText(for layout: ChapterLayout, page: Int) -> ReaderChromeText {
        if let script = themeScript, script.hasFooter, let value = script.footer(scriptContext(layout: layout, page: page)) {
            return value
        }
        // ⭐⭐⭐ 【改造】页眉页脚自定义（2026-12-17）：与页眉同一套槽位 ⭐⭐⭐
        let ctx = scriptContext(layout: layout, page: page)
        return ReaderChromeText(left: chromeSlotText(settings.footerLeft, ctx: ctx, pointer: pointer, page: page),
                                right: chromeSlotText(settings.footerRight, ctx: ctx, pointer: pointer, page: page))
    }

    /// ⭐⭐⭐ 【改造·新增】槽位 → 显示文本（2026-12-17 页眉页脚自定义）⭐⭐⭐
    ///   `.title` = 原版口径（本章第一页书名、其余章名）；电量未知（-1）不显示 ⭐⭐⭐
    func chromeSlotText(_ slot: ReaderChromeSlot, ctx: ReaderScriptContext, pointer p: PagePointer, page: Int) -> String {
        switch slot {
        case .none: return ""
        case .title: return header(for: p, page: page)
        case .bookName: return book.name
        case .chapterTitle: return ctx.chapter
        case .pageProgress: return "\(ctx.page) / \(ctx.pages)"
        case .bookPercent: return String(format: "%.1f%%", ctx.percent)
        case .time: return ctx.time
        case .battery: return ctx.battery < 0 ? "" : "\(ctx.battery)%"
        }
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private func scriptContext(layout: ChapterLayout, page: Int) -> ReaderScriptContext {
        let count = max(1, chapterCount)
        let fraction = (Double(layout.chapterIndex) + Double(page + 1) / Double(max(1, layout.pageCount))) / Double(count)
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        let level = device.batteryLevel
        let chapter = session.text(of: layout.chapterIndex)?.title
            ?? (session.chapters.indices.contains(layout.chapterIndex) ? session.chapters[layout.chapterIndex].title : "")
        return ReaderScriptContext(book: book.name, author: book.author, chapter: chapter, chapterIndex: layout.chapterIndex,
                                   chapterCount: count, page: page + 1, pages: layout.pageCount,
                                   percent: min(100, fraction * 100), time: Self.clock.string(from: Date()),
                                   battery: level < 0 ? -1 : Int((level * 100).rounded()))
    }

    var currentTitle: String {
        guard session.chapters.indices.contains(pointer.chapter) else { return book.name }
        return session.chapters[pointer.chapter].title
    }

    /// 当前页的稳定偏移范围（朗读起点、书签）
    var currentRange: Range<Int>? {
        if theme.web, let webRange, webRange.chapter == pointer.chapter { return webRange.range }
        guard pointer.page >= 0, let layout = layouts[pointer.chapter] else { return nil }
        let range = layout.stableRange(ofPage: pointer.page)
        // 【改造】双栏：跨页右半也在屏幕上 ⇒ 范围扩到右页末尾（书签/朗读判定覆盖整跨页）
        if dualActive, pointer.page + 1 < layout.pageCount {
            return range.lowerBound..<layout.stableRange(ofPage: pointer.page + 1).upperBound
        }
        return range
    }

    /// 朗读进行到某个偏移时，若已超出当前页则翻到所在页（下一页用翻页动画）
    func follow(spoken offset: Int, chapter: Int) {
        if theme.web, let onWebFollow {
            onWebFollow(chapter, offset)
            return
        }
        guard let layout = layouts[chapter] else { return }
        let page = layout.pageIndex(forStableOffset: offset)
        // 【改造】双栏：同一跨页（左页或右页）不翻；下一跨页用翻页动画
        if chapter == pointer.chapter, page == pointer.page || (dualActive && page == pointer.page + 1) { return }
        if chapter == pointer.chapter, page == pointer.page + (dualActive ? 2 : 1), let onTurnRequest {
            onTurnRequest(true)
            return
        }
        pointer = PagePointer(chapter: chapter, page: aligned(page))
        savePosition()
        version += 1
    }

    func setSpoken(_ range: NSRange?, chapter: Int) {
        if let range, let spoken, spoken.chapter == chapter, spoken.range == range { return }
        if range == nil, spoken == nil { return }
        spoken = range.map { (chapter, $0) }
        onSpokenChange?()
    }

    /// 朗读句子落在该页的部分，每行一个矩形（正文区域坐标，高度取字面）
    /// ⭐⭐⭐ 【改造】2026-12-16 划线批注：把本书本章的批注矩形并进同一条绘制通道
    ///   ⇒ 翻页/滚动两种原生模式的绘制/刷新代码一行不用改 ⭐⭐⭐
    func spokenRects(chapter: Int, page: Int) -> [CGRect] {
        var rects: [CGRect] = []
        if let spoken, spoken.chapter == chapter {
            rects = lineRects(range: spoken.range, chapter: chapter, page: page)
        }
        for mark in AnnotationStore.shared.marks(for: book.bookUrl, chapter: chapter) {
            rects += lineRects(range: NSRange(location: mark.offset, length: mark.length), chapter: chapter, page: page)
        }
        return rects
    }

    /// 某个稳定偏移范围落在该页的行矩形（朗读高亮与批注高亮共用）
    private func lineRects(range: NSRange, chapter: Int, page: Int) -> [CGRect] {
        guard let layout = layouts[chapter], let text = texts[chapter],
              layout.pageRanges.indices.contains(page) else { return [] }
        let string = text.string as NSString
        let start = layout.offsets.layoutOffset(forStable: range.location)
        var end = min(layout.offsets.layoutOffset(forStable: NSMaxRange(range)), string.length)
        while end > start, let scalar = UnicodeScalar(string.character(at: end - 1)),
              CharacterSet.whitespacesAndNewlines.contains(scalar) {
            end -= 1
        }
        guard end > start else { return [] }
        let clipped = NSIntersectionRange(NSRange(location: start, length: end - start), layout.pageRanges[page])
        guard clipped.length > 0 else { return [] }
        return replica(chapter)?.lineRects(for: clipped, page: page) ?? []
    }

    func isBookmarked(in marks: [Bookmark]) -> Bool {
        guard let range = currentRange else { return false }
        return marks.contains { $0.chapterIndex == pointer.chapter && (range.contains($0.chapterPos) || range.lowerBound == $0.chapterPos) }
    }
}
#endif  // #if os(iOS)
