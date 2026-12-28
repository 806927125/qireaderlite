#if os(iOS)
// ⭐⭐⭐⭐⭐ **平台条件编译补丁**（2026-11-25 · 柴阅阅读器整包 vendor · 子任务 A「编译闭环」）
//
// ⚠️ **为什么需要**：阅读器界面用满 UIKit（`UIScreen` / `UIApplication` / `UIImpactFeedbackGenerator` …）
//   ⇒ **iOS-only** ⇒ Linux 沙盒编不到 SwiftUI/UIKit ⇒ 若不隔离，**整个包的 Linux 编译门禁全废** ⭐⭐⭐
//   ⇒ 用 `#if canImport(UIKit)` 包裹：**Apple 平台功能完全不变**，Linux 上跳过这段界面代码 ⭐⭐⭐
//   ⇒ 与上游的 diff（**2026-12-24 更新**：不止那两行 ⇒ 去掉下面这些才能回到柴阅原样）⭐⭐⭐
//   ① `#if os(iOS)` 条件编译包裹（Linux 编译门禁能过）
//   ② **划线批注**（2026-12-16 用户拍板）：菜单「划线」+ `TextAction.annotate` + `ReaderAnnotation`
//   ③ **AI 解释**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）：菜单「AI 解释」+ `TextAction.aiExplain`
//      + 公开的 `ReaderAIAction.onExplain` 钩子（宿主注册 ⇒ 弹自家 AI 面板；未注册 ⇒ island 提示）⭐⭐⭐
//   ④ **AI 本章小结**（2026-12-24 用户：「等的时间把后续的功能也做了」）：公开的 `ReaderAIAction.onSummarize` 钩子
//      （阅读器「更多」菜单点 ⇒ 宿主取当前章正文 ⇒ 弹 AISummarySheet）⭐⭐⭐
//   ⑤ **书摘分享卡片**（2026-12-26「全做」P2）：菜单「书摘卡片」+ `TextAction.shareCard`
//      + 公开的 `ReaderAIAction.onShareCard` 钩子（参数：摘录 / 书名 / 章节名 ⇒ 宿主弹 QuoteCardSheet）⭐⭐⭐
//   ⑥ **加入生词本**（2026-12-26「全做」P2）：菜单「加入生词本」+ `TextAction.addVocab`
//      + 公开的 `ReaderAIAction.onAddVocab` 钩子（参数：词条 / 书名 / 章节名 ⇒ 宿主存 VocabStore）⭐⭐⭐
//   ⑦ **手写批注**（2026-12-27 · build 1034）：公开的 `ReaderAIAction.onInk` 钩子（更多菜单点 ⇒ 宿主开画板）⭐⭐⭐
//   ⑧ **阅读器内换源**（2026-12-27 · build 1036）：公开的 `ReaderAIAction.changeSource` 钩子
//   ⑨ **网页主题划词 = 普通主题同款选中**（2026-12-28 · build 1054）：菜单的单一真相 `TextSelectionMenu`
//      （普通主题 `TextSelection` 与网页主题 `WebSelectionMenu` 共用同一个 UIMenu：同样的项目/顺序/图标）
//      + `WebSelectionMenu`：网页主题用 UIEditMenuInteraction 弹**系统同款菜单**（原来是页内自绘 #pickmenu）⭐⭐⭐
//      （更多菜单「换源」⇒ 面板由宿主给 ⇒ 宿主弹自己的 SourceSwitchSheet；没注册 ⇒ 面板给引导）⭐⭐⭐
import SwiftUI
import ChaiyueReaderKit
import ChaiyueModels
import ChaiyueReaderServices
import UIKit

enum TextAction {
    case copy, bookmark, speak, lookUp, share, annotate, aiExplain, shareCard, addVocab
}

/// 【改造·新增】AI 解释钩子（2026-12-24）：宿主要用就在启动时注册（非主隔离：菜单回调本来就在主线程）
public enum ReaderAIAction {
    /// 划词菜单点「AI 解释」时调；参数 = 选中的文字
    nonisolated(unsafe) public static var onExplain: ((String) -> Void)?
    /// 阅读器「更多 → AI 本章小结」时调（无参数：宿主自己去取当前章正文）⭐⭐⭐
    nonisolated(unsafe) public static var onSummarize: (() -> Void)?
    /// 划词菜单点「书摘卡片」时调；参数 =（摘录文字, 书名, 章节名）⭐⭐⭐
    nonisolated(unsafe) public static var onShareCard: ((String, String, String) -> Void)?
    /// 划词菜单点「加入生词本」时调；参数 =（词条, 书名, 章节名）⭐⭐⭐
    nonisolated(unsafe) public static var onAddVocab: ((String, String, String) -> Void)?
    /// ⭐⭐⭐ 【轻阅加的 · 手写批注（build 1034）】阅读器「更多 → 手写批注」时调（无参数：宿主自己去开画板）⭐⭐⭐
    nonisolated(unsafe) public static var onInk: (() -> Void)?
    /// ⭐⭐⭐ 【轻阅加的 · 阅读器内换源（build 1036）】宿主提供「换源」面板：
    ///   参数 =（当前书, 换完回调）⇒ 返回面板视图；宿主没注册 ⇒ 面板显示引导文字 ⭐⭐⭐
    nonisolated(unsafe) public static var changeSource: ((Book, @escaping (Book) -> Void) -> AnyView)?
}

/// 选中的文字及其在章内的位置（稳定偏移，朗读与书签使用）
struct TextPick {
    let text: String
    let chapter: Int
    let offset: Int
    /// 【改造·新增】选区长度（稳定字符数；划线批注用）⭐⭐⭐
    var length: Int = 0
}

/// ⭐⭐⭐ 【轻阅加的 · build 1054】划词菜单的**单一真相**：普通主题（`TextSelection`）与网页主题（`WebSelectionMenu`）
///   共用同一个 UIMenu（同样的项目 / 顺序 / 图标 / 动作）⇒ 两边的「选中模式」完全一致 ⭐⭐⭐
enum TextSelectionMenu {
    static func make(_ perform: @escaping (TextAction) -> Void) -> UIMenu {
        func item(_ title: String, _ symbol: String, _ action: TextAction) -> UIAction {
            UIAction(title: title, image: UIImage.icon(symbol)) { _ in perform(action) }
        }
        return UIMenu(children: [
            item("复制", "doc.on.doc", .copy),
            // 【改造·新增】划线批注（2026-12-16 用户拍板）⭐⭐⭐
            item("划线", "highlighter", .annotate),
            // 【改造·新增】AI 解释（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐
            item("AI 解释", "sparkles", .aiExplain),
            // 【改造·新增】书摘分享卡片（2026-12-26「全做」P2）⭐⭐⭐
            item("书摘卡片", "text.quote", .shareCard),
            // 【改造·新增】加入生词本（2026-12-26「全做」P2）⭐⭐⭐
            item("加入生词本", "text.badge.plus", .addVocab),
            item("书签", "bookmark", .bookmark),
            item("朗读", "headphones", .speak),
            item("查词", "character.book.closed", .lookUp),
            item("分享", "square.and.arrow.up", .share),
        ])
    }
}

/// ⭐⭐⭐ 【轻阅加的 · build 1054】网页主题划词的原生菜单（与普通主题同一套选中）：
///   WKWebView 里没法给系统选区菜单加项目 ⇒ 由网页自绘高亮/手柄，菜单交给 UIKit 的 `UIEditMenuInteraction`：
///   弹出来就是**系统玻璃样式 + TextSelectionMenu**（复制 / 划线 / AI 解释 / 书摘卡片 / 加入生词本 / …）⇒ 跟普通主题一模一样 ⭐⭐⭐
final class WebSelectionMenu: NSObject, UIEditMenuInteractionDelegate {
    /// 透明锚点：在响应者链里（能 becomeFirstResponder），但**不拦触摸**（hitTest 返回 nil）
    private final class Anchor: UIView {
        override var canBecomeFirstResponder: Bool { true }
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    }
    private let anchor = Anchor()
    private var interaction: UIEditMenuInteraction?
    /// 当前选区矩形（锚点坐标）——⚠️ 必须交给 UIEditMenuInteractionDelegate.targetRectFor：
    ///   返回 .zero 时系统会把菜单摆到屏幕顶部（build 1054 真机「弹出的框位置不对」）⚠️⚠️
    private var anchorRect: CGRect = .zero
    /// 菜单点了哪一项（动作值 = 与普通主题同一个 TextAction）
    var onAction: ((TextAction) -> Void)?

    func attach(to host: UIView) {
        anchor.frame = host.bounds
        anchor.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        anchor.backgroundColor = .clear
        host.addSubview(anchor)
        let menu = UIEditMenuInteraction(delegate: self)
        anchor.addInteraction(menu)
        interaction = menu
    }

    func detach() {
        interaction?.dismissMenu()
        anchor.removeFromSuperview()
        interaction = nil
    }

    /// 在锚点坐标（= 宿主视图坐标）的选区矩形 `rect` 处弹系统同款菜单
    /// ⚠️ 矩形必须记住并交给 targetRectFor（只给 sourcePoint 不够：targetRect 是 .zero 时菜单跑到屏幕顶）
    func present(at rect: CGRect) {
        guard anchor.window != nil else { return }
        anchorRect = rect
        anchor.becomeFirstResponder()
        interaction?.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil,
                                                                    sourcePoint: CGPoint(x: rect.midX, y: rect.minY)))
    }

    func dismiss() { interaction?.dismissMenu() }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        TextSelectionMenu.make { [weak self] action in self?.onAction?(action) }
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        anchorRect
    }
}

/// ⭐⭐⭐ 【轻阅加的 · build 1055】阅读器「上滑返回」期间把网页正文冻住（2026-12-28 用户：「上滑正文还是会变，你直接把正文固定住不动啊」）：
///   宿主 `ReaderSwipeUpBackModifier` 上滑跟手开始就 `set(true)`、松手没退出 `set(false)`；
///   合书 `ReaderContainer.close()` 一开始也 `set(true)` ⇒ 网页主题在退场途中**不再因字体/图片异步到位重排**（文字/页码不动）⭐⭐⭐
public enum WebReaderFreeze {
    /// 当前网页阅读页的冻结开关（WebReaderView.Coordinator 注册；detach 时清掉，只清自己那份）
    nonisolated(unsafe) public static var sink: ((Bool) -> Void)?
    /// 谁注册的 sink（防止旧页面 detach 把新页面的 sink 清掉）
    nonisolated(unsafe) public static weak var owner: AnyObject?
    /// 冻结态（全局：即使 sink 还没接上，attach/ready 后也会回放这个状态）
    nonisolated(unsafe) private static var frozen = false
    public static var isFrozen: Bool { frozen }
    public static func set(_ on: Bool) {
        frozen = on
        sink?(on)
    }
    /// 网页阅读页拆毁时调：恢复未冻结（下本书不要一开局就冻着）
    public static func clear() {
        frozen = false
        sink = nil
        owner = nil
    }
}

/// 长按选字：在正文上盖一层与分页排版完全一致的透明 UITextView，选择手柄与编辑菜单都用系统的。
/// 文字用同一份富文本、同样大小的容器从章首逐页排到当前页，所以字的位置与绘制出来的页面重合
final class TextSelection: NSObject, UITextViewDelegate, UIEditMenuInteractionDelegate {
    private let model: ReaderModel
    private(set) var textView: UITextView?
    private var storage: NSTextStorage?
    private var layout: ChapterLayout?
    private var chapter = 0
    private var menu: UIEditMenuInteraction?
    /// 开始或结束选字时调用（翻页视图据此暂停翻页手势）
    var onActiveChange: ((Bool) -> Void)?

    init(model: ReaderModel) {
        self.model = model
    }

    var isActive: Bool { textView != nil }

    /// `frame` 为正文区域在 `host` 中的位置，`point` 为长按位置（`host` 坐标）
    @discardableResult
    func begin(in host: UIView, frame: CGRect, pointer: PagePointer, at point: CGPoint) -> Bool {
        end()
        guard frame.contains(point), let source = model.selectionSource(chapter: pointer.chapter) else { return false }
        let layout = source.layout
        let page = pointer.page < 0 ? layout.pageCount - 1 : min(pointer.page, layout.pageCount - 1)
        guard page >= 0 else { return false }

        let text = NSMutableAttributedString(attributedString: source.text)
        text.addAttribute(.foregroundColor, value: UIColor.clear, range: NSRange(location: 0, length: text.length))
        let storage = NSTextStorage(attributedString: text)
        let manager = NSLayoutManager()
        layout.prepare(manager)
        storage.addLayoutManager(manager)
        var container = layout.makeContainer(forPage: 0)
        for index in 0...page {
            if index > 0 { container = layout.makeContainer(forPage: index) }
            manager.addTextContainer(container)
            _ = manager.glyphRange(for: container)
        }

        let view = SelectionTextView(frame: frame, textContainer: container)
        view.textContainerInset = .zero
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.tintColor = UIColor(hex: 0xE0A100)
        view.delegate = self
        let menu = UIEditMenuInteraction(delegate: self)
        view.addInteraction(menu)

        let local = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        let visible = manager.characterRange(forGlyphRange: manager.glyphRange(for: container), actualGlyphRange: nil)
        let index = manager.characterIndex(for: local, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
        guard visible.length > 0, NSLocationInRange(index, visible) else { return false }

        host.addSubview(view)
        textView = view
        self.storage = storage
        self.layout = layout
        self.menu = menu
        chapter = pointer.chapter
        view.selectedRange = Self.wordRange(at: index, in: storage.string as NSString, within: visible)
        view.becomeFirstResponder()
        onActiveChange?(true)
        DispatchQueue.main.async { [weak self] in self?.showMenu() }
        return true
    }

    func end() {
        guard let view = textView else { return }
        textView = nil
        menu?.dismissMenu()
        view.resignFirstResponder()
        view.removeFromSuperview()
        storage = nil
        layout = nil
        menu = nil
        onActiveChange?(false)
    }

    /// 长按处的词；落在标点或行尾空白上时取前面最近的词
    private static func wordRange(at index: Int, in string: NSString, within limit: NSRange) -> NSRange {
        var target = min(index, NSMaxRange(limit) - 1)
        let skipped = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)
        while target > limit.location, let scalar = UnicodeScalar(string.character(at: target)), skipped.contains(scalar) {
            target -= 1
        }
        var found = string.rangeOfComposedCharacterSequence(at: target)
        let window = NSIntersectionRange(limit, NSRange(location: max(limit.location, target - 24), length: 48))
        string.enumerateSubstrings(in: window, options: [.byWords, .substringNotRequired]) { _, range, _, stop in
            if NSLocationInRange(target, range) {
                found = range
                stop.pointee = true
            }
        }
        return found
    }

    private var selectionRect: CGRect {
        guard let view = textView, view.selectedRange.length > 0 else { return .zero }
        let manager = view.layoutManager
        let glyphs = manager.glyphRange(forCharacterRange: view.selectedRange, actualCharacterRange: nil)
        return manager.boundingRect(forGlyphRange: glyphs, in: view.textContainer)
    }

    private func showMenu() {
        guard let menu, isActive else { return }
        let rect = selectionRect
        menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: rect.midX, y: rect.minY)))
    }

    private func makeMenu() -> UIMenu {
        TextSelectionMenu.make { [weak self] action in self?.perform(action) }
    }

    private func perform(_ action: TextAction) {
        guard let view = textView, let storage, let layout else { return }
        let range = view.selectedRange
        guard range.length > 0, NSMaxRange(range) <= storage.length else { return }
        // 图片、段评气泡是附件字符，不算选中的文字
        let text = (storage.string as NSString).substring(with: range).replacingOccurrences(of: InlineImage.inlineMark, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pick = TextPick(text: text, chapter: chapter, offset: layout.offsets.stableOffset(forLayout: range.location),
                            length: layout.offsets.stableOffset(forLayout: NSMaxRange(range)) - layout.offsets.stableOffset(forLayout: range.location))
        end()
        model.onTextAction?(action, pick)
    }

    // MARK: - UITextViewDelegate

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        makeMenu()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard textView.selectedRange.length == 0 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.textView === textView, textView.selectedRange.length == 0 else { return }
            end()
        }
    }

    // MARK: - UIEditMenuInteractionDelegate

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        makeMenu()
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        selectionRect
    }
}

/// 与 ChapterLayout 排版一致的 TextKit 副本（ReaderKit 不公开排版对象），用于取某段文字在页内的位置
final class TextReplica {
    let layout: ChapterLayout
    private let storage: NSTextStorage
    private let manager = NSLayoutManager()
    private let containers: [NSTextContainer]

    init(text: NSAttributedString, layout: ChapterLayout) {
        self.layout = layout
        storage = NSTextStorage(attributedString: text)
        layout.prepare(manager)
        storage.addLayoutManager(manager)
        containers = layout.pageRanges.indices.map { layout.makeContainer(forPage: $0) }
        // 与 ChapterPaginator 一样逐页加容器并立即排版；一次加齐再排，含图片的页断行会不同
        for container in containers {
            manager.addTextContainer(container)
            _ = manager.glyphRange(for: container)
        }
    }

    /// 整章不分页连续排版（滚动模式的页间距离以它为准；分页时页末一行的行距会被容器截掉）
    private lazy var flow: (manager: NSLayoutManager, container: NSTextContainer) = {
        let flowManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: layout.pageSize.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        flowManager.addTextContainer(container)
        storage.addLayoutManager(flowManager)
        return (flowManager, container)
    }()

    /// 连续排版时该排版偏移所在行的顶边；超出全文时为全文底边
    func flowY(atCharacter index: Int) -> CGFloat {
        let (flowManager, container) = flow
        guard index < storage.length else { return flowManager.usedRect(for: container).maxY }
        let glyph = flowManager.glyphIndexForCharacter(at: index)
        return flowManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
    }

    /// 排版字符范围在该页内每行一个矩形，高度取字体的上下沿，不含行距与段距
    func lineRects(for range: NSRange, page: Int) -> [CGRect] {
        guard containers.indices.contains(page), NSMaxRange(range) <= storage.length else { return [] }
        let container = containers[page]
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rects: [CGRect] = []
        manager.enumerateLineFragments(forGlyphRange: glyphs) { line, _, owner, lineGlyphs, _ in
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            guard owner === container, part.length > 0 else { return }
            var box = self.manager.boundingRect(forGlyphRange: part, in: container)
            let index = self.manager.characterIndexForGlyph(at: part.location)
            if let font = self.storage.attribute(.font, at: index, effectiveRange: nil) as? UIFont {
                let baseline = line.minY + self.manager.location(forGlyphAt: part.location).y
                box.origin.y = baseline - font.ascender
                box.size.height = font.ascender - font.descender
            }
            rects.append(box)
        }
        return rects
    }
}

/// 系统按行片段高度画选区，段末一行会把段间距也涂上；收到字形实际占用的高度
private final class SelectionTextView: UITextView {
    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
        super.selectionRects(for: range).map { item in
            let rect = item.rect
            guard rect.height > 0, !rect.isInfinite else { return item }
            let glyph = layoutManager.glyphIndex(for: CGPoint(x: rect.midX, y: rect.midY), in: textContainer)
            let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let top = max(rect.minY, used.minY), bottom = min(rect.maxY, used.maxY)
            guard bottom - top > 1, bottom - top < rect.height - 0.5 else { return item }
            return TrimmedSelectionRect(base: item, rect: CGRect(x: rect.minX, y: top, width: rect.width, height: bottom - top))
        }
    }
}

private final class TrimmedSelectionRect: UITextSelectionRect {
    private let base: UITextSelectionRect
    private let trimmed: CGRect

    init(base: UITextSelectionRect, rect: CGRect) {
        self.base = base
        trimmed = rect
    }

    override var rect: CGRect { trimmed }
    override var writingDirection: NSWritingDirection { base.writingDirection }
    override var containsStart: Bool { base.containsStart }
    override var containsEnd: Bool { base.containsEnd }
    override var isVertical: Bool { base.isVertical }
}

enum ReaderTextActions {
    static func perform(_ action: TextAction, _ pick: TextPick, app: AppModel, model: ReaderModel) {
        switch action {
        case .copy:
            UIPasteboard.general.string = pick.text
            app.island.show("doc.on.doc", "已复制")
        case .bookmark:
            model.session.addBookmark(at: ReadingPosition(chapterIndex: pick.chapter, offset: pick.offset))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            app.island.show("bookmark.fill", "已添加书签")
        case .speak:
            guard let text = model.session.text(of: pick.chapter) else { return }
            ReaderSpeech.speak(app: app, model: model, text: text, from: pick.offset)
        case .lookUp:
            guard let top = SourcePresenter.topController() else { return }
            top.present(UIReferenceLibraryViewController(term: pick.text), animated: true)
        case .share:
            Share.present([pick.text])
        case .annotate:
            // 【改造·新增】划线批注（2026-12-16 用户拍板）：存稳定偏移 ⇒ 换字号/重排版位置不漂 ⭐⭐⭐
            let mark = ReaderAnnotation(chapter: pick.chapter, offset: pick.offset,
                                        length: max(1, pick.length), text: pick.text)
            AnnotationStore.shared.add(mark, for: model.book.bookUrl)
            // 借朗读高亮的刷新通道让当前页立刻画出这条线（原生翻页/滚动模式）⭐⭐⭐
            model.onSpokenChange?()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            app.island.show("highlighter", "已划线（菜单 · 批注里查看）")
        case .aiExplain:
            // 【改造·新增】AI 解释（2026-12-24）：宿主注册的钩子弹自家 AI 面板（没注册 ⇒ 给引导）⭐⭐⭐
            if let hook = ReaderAIAction.onExplain {
                hook(pick.text)
            } else {
                app.island.show("sparkles", "AI 还没接：到 设置 → AI 里配置")
            }
        case .shareCard:
            // 【改造·新增】书摘分享卡片（2026-12-26「全做」P2）：宿主注册的钩子弹自家卡片面板
            if let hook = ReaderAIAction.onShareCard {
                let idx = pick.chapter
                let chapterTitle = model.session.chapters.indices.contains(idx) ? model.session.chapters[idx].title : ""
                hook(pick.text, model.book.name, chapterTitle)
            } else {
                app.island.show("text.quote", "书摘卡片还没接")
            }
        case .addVocab:
            // 【改造·新增】加入生词本（2026-12-26「全做」P2）：宿主注册的钩子存词条
            if let hook = ReaderAIAction.onAddVocab {
                let idx = pick.chapter
                let chapterTitle = model.session.chapters.indices.contains(idx) ? model.session.chapters[idx].title : ""
                hook(pick.text, model.book.name, chapterTitle)
            } else {
                app.island.show("text.badge.plus", "生词本还没接")
            }
        }
    }
}
#endif  // #if os(iOS)
