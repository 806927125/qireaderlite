#if os(iOS)
import Foundation
import SwiftUI
import UIKit
import ChaiyueReaderKit
import ZIPFoundation

/// ⭐⭐⭐⭐⭐ **宿主可用的【主题编辑 / 管理】出口**（2026-12-05 用户：「把柴阅的主题功能挪过来」）⭐⭐⭐⭐⭐
///
/// ⚠️ **为什么需要它**：柴阅的 `ReaderThemeStore` / `CustomReaderTheme` 里宿主要用到的部分**全是 internal**：
///   · `CustomReaderTheme.css / js / html / updated`（宿主读不到 ⇒ 没法编辑）
///   · `store.create / save / duplicate / remove / exportData / importFile / addImage / removeImage`
///   · `ReaderStyleSheet.diagnostics` / `ReaderThemeScript.error`（校验）
///   · `ReaderStage.metrics` / `ReaderModel.compose` / `ChapterPaginator.layout` / `PagePainter.draw`（预览渲染）
///   ⇒ 这里开一层 **public 出口**（不动柴阅一行逻辑）⇒ 宿主只调这里的函数 ⭐⭐⭐
///
/// ⚠️ 整体标 `@MainActor`：`ReaderThemeStore` / `ReaderSettings` 都是 MainActor 隔离的
///   ⇒ 宿主在 View body 里用（本来就是 @MainActor）⇒ 没问题 ⭐⭐⭐
@MainActor
public enum ChaiyueThemeEditor {

    /// 主题快照：宿主要读写的字段都在这
    public struct Snapshot: Identifiable, Hashable {
        public var id: String
        public var name: String
        public var mode: ReaderThemeMode
        public var css: String
        public var js: String
        public var html: String
        public var updated: Date

        public init(id: String, name: String, mode: ReaderThemeMode, css: String, js: String, html: String, updated: Date) {
            self.id = id; self.name = name; self.mode = mode
            self.css = css; self.js = js; self.html = html; self.updated = updated
        }
    }

    private static var store: ReaderThemeStore { .shared }
    /// 预览用的排版设置（`ReaderSettings()` 读的是同一份 UserDefaults ⇒ 与用户真实设置一致）⭐⭐⭐
    private static let previewSettings = ReaderSettings()

    // MARK: - 读写

    public static func all() -> [Snapshot] { store.themes.map(snapshot) }

    public static func snapshot(_ id: String) -> Snapshot? { store.theme(id).map(snapshot) }

    /// 新建（空样式表；网页模式可以再点「套用模板」）
    @discardableResult
    public static func create(name: String = "我的主题") -> Snapshot {
        snapshot(store.create(name: name, css: "", js: "", mode: .native, html: ""))
    }

    @discardableResult
    public static func save(_ s: Snapshot) -> Snapshot? {
        guard var t = store.theme(s.id) else { return nil }
        let trimmed = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { t.name = trimmed }
        t.css = s.css
        t.js = s.js
        t.html = s.html
        t.mode = s.mode
        store.save(t)
        return store.theme(s.id).map(snapshot)
    }

    @discardableResult
    public static func duplicate(_ id: String) -> Snapshot? {
        store.theme(id).map { snapshot(store.duplicate($0)) }
    }

    public static func remove(_ id: String) {
        store.theme(id).map { store.remove($0) }
    }

    // MARK: - 导入导出（.chaiyuetheme = zip：theme.json + style.css + script.js + page.html + assets/）

    public static func exportData(_ id: String) throws -> Data {
        guard let t = store.theme(id) else { throw CocoaError(.fileNoSuchFile) }
        return try store.exportData(t)
    }

    /// 导入主题包（zip / 旧版 JSON / .css / .html）
    ///
    /// ⭐⭐⭐⭐⭐ **2026-12-06 用户：「文件管理的文件导不进去」** ⭐⭐⭐⭐⭐
    ///   柴阅自己的 `importFile` 对**社区包**比较严，常见卡点：
    ///   · 样式表不是 UTF-8（中文社区包常见 GBK）⇒ 解析成 nil ⇒ 整包拒收
    ///   · 单个素材 > 40MB ⇒ 被跳过
    ///   · 目录套了两层 / 关键文件不在根
    ///   ⇒ 这里先走柴阅那条（标准包行为不变），**失败再用【宽松解析】兜底**（四个关键文件任意深度找、
    ///     非 UTF-8 就当空、其余全当素材）⇒ 社区包也能导进来 ⭐⭐⭐
    @discardableResult
    public static func importData(_ data: Data, fileName: String) throws -> Snapshot {
        let url = FileManager.default.temporaryDirectory.appending(path: fileName)
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        if let theme = try? store.importFile(url) { return snapshot(theme) }
        if let theme = try? lenientImport(data: data, fallbackName: url.deletingPathExtension().lastPathComponent) {
            return snapshot(theme)
        }
        // 两条都失败 ⇒ 把柴阅原本的错抛出去（调用方要能看到原因）
        return snapshot(try store.importFile(url))
    }

    /// ⭐⭐⭐ **宽松解析**（社区包兜底）—— 尽力导进来，绝不因为「格式不标准」整包拒收
    private static func lenientImport(data: Data, fallbackName: String) throws -> CustomReaderTheme {
        let archive = try Archive(data: data, accessMode: .read)
        var files: [String: Data] = [:]
        for entry in archive where entry.type == .file {
            let path = entry.path
            if path.hasPrefix("__MACOSX/") { continue }
            if (path as NSString).lastPathComponent.hasPrefix(".") { continue }
            var bytes = Data()
            _ = try archive.extract(entry, skipCRC32: false) { bytes.append($0) }
            files[path] = bytes
        }
        guard !files.isEmpty else { throw CocoaError(.fileReadCorruptFile) }

        /// 找某个文件名（**任意深度**；同名取路径最短的 = 最外层那份）
        func find(_ name: String) -> Data? {
            files.filter { ($0.key as NSString).lastPathComponent == name }
                .min(by: { $0.key.count < $1.key.count })?.value
        }
        func text(_ data: Data?) -> String { data.flatMap { String(data: $0, encoding: .utf8) } ?? "" }

        let css = text(find("style.css") ?? find("theme.css"))
        let js = text(find("script.js"))
        let html = text(find("page.html"))
        var name = fallbackName
        if let manifest = find("theme.json"),
           let obj = try? JSONSerialization.jsonObject(with: manifest) as? [String: Any],
           let n = obj["name"] as? String, !n.isEmpty {
            name = n
        }
        let theme = store.create(name: name, css: css, js: js,
                                 mode: html.isEmpty ? .native : .web, html: html)

        // 其余全当素材（四个关键文件除外）
        let known: Set<String> = ["theme.json", "style.css", "theme.css", "script.js", "page.html"]
        for (path, bytes) in files where !known.contains((path as NSString).lastPathComponent) {
            let fileName = (path as NSString).lastPathComponent
            let tmp = FileManager.default.temporaryDirectory.appending(path: fileName)
            guard (try? bytes.write(to: tmp, options: .atomic)) != nil else { continue }
            _ = try? store.addImage(tmp, to: theme.id)
            try? FileManager.default.removeItem(at: tmp)
        }
        return theme
    }

    // MARK: - 素材（样式表里 `url(文件名)` 引用的那些）

    public static func assetNames(_ id: String) -> [String] { store.imageNames(id) }

    @discardableResult
    public static func addAsset(_ url: URL, to id: String) throws -> String { try store.addImage(url, to: id) }

    public static func removeAsset(_ name: String, from id: String) { store.removeImage(name, from: id) }

    public static func assetURL(_ id: String, named name: String) -> URL { store.fileURL(id, named: name) }

    public static func assetImage(_ id: String, named name: String) -> UIImage? { store.image(id, named: name) }

    // MARK: - 模板（新建网页主题时套用）

    public static var templateCSS: String { ReaderThemeStore.webTemplateCSS }
    public static var templateJS: String { ReaderThemeStore.webTemplateJS }
    public static var templateHTML: String { ReaderThemeStore.webTemplateHTML }

    // MARK: - 校验（不渲染）

    /// 样式表 / 脚本的问题（样式表第几行、脚本错在哪）
    public static func issues(css: String, js: String) -> [String] {
        var out: [String] = []
        let sheet = ReaderStyleSheet(css: css)
        out += sheet.diagnostics.map { "第 \($0.line) 行：\($0.message)" }
        let script = ReaderThemeScript(source: js)
        if let e = script.error { out.insert("脚本：\(e)", at: 0) }
        out += script.log.map { "脚本：\($0)" }
        return out
    }

    /// 纸色 / 字色（给「配色预览」用；没写就回落柴阅默认）
    public static func colors(css: String, dark: Bool) -> (paper: UInt32, ink: UInt32) {
        let style = ReaderStyleSheet(css: css).resolve(dark: dark)
        return (style.page.background?.rgb ?? 0xF3ECDF, style.body.color?.rgb ?? 0x2B2620)
    }

    // MARK: - 原生预览（与阅读页同一套排版绘制）

    /// 渲染一页预览图（原生模式）
    /// - Returns: (预览图, 样式表/脚本的问题)
    public static func renderPreview(id: String, name: String, css: String, js: String,
                                     dark: Bool, page: Int, size: CGSize, insets: UIEdgeInsets)
        -> (image: UIImage?, issues: [String]) {
        let sheet = ReaderStyleSheet(css: css)
        let style = sheet.resolve(dark: dark)
        var spec = ReaderThemeStore.spec(id: id, name: name, style: style, dark: dark)
        spec.web = false
        let metrics = ReaderStage.metrics(size: size,
                                          insets: EdgeInsets(top: insets.top, leading: 0,
                                                             bottom: insets.bottom, trailing: 0),
                                          fontSize: previewSettings.fontSize, page: style.page)
        let script = ReaderThemeScript(source: js)
        let problems = issues(css: css, js: js)
        let typography = previewSettings.typography(for: spec)
        let content = ReaderModel.compose(title: sampleTitle, paragraphs: sample, typography: typography,
                                          theme: spec, maxImageSize: metrics.textFrame.size,
                                          classes: script.hasParagraphClass && !style.classes.isEmpty
                                          ? script.paragraphClasses(sample) : [:])
        let layout = ChapterPaginator.layout(chapterIndex: 11, title: sampleTitle, content: content,
                                             pageSize: metrics.textFrame.size, justify: true)
        let index = max(0, min(page, layout.pageCount - 1))
        let ctx = ReaderScriptContext(book: "雨夜来客", author: "柴阅", chapter: sampleTitle,
                                      chapterIndex: 11, chapterCount: 120,
                                      page: index + 1, pages: layout.pageCount, percent: 9.6,
                                      time: Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)),
                                      battery: 80)
        let header = script.header(ctx) ?? ReaderChromeText(left: index == 0 ? "雨夜来客" : sampleTitle)
        let footer = script.footer(ctx) ?? ReaderChromeText(left: "\(index + 1) / \(layout.pageCount)", right: "9.6%")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            PagePainter.draw(in: context.cgContext, bounds: CGRect(origin: .zero, size: size), theme: spec,
                             metrics: metrics, header: header, footer: footer, page: (layout, index))
        }
        return (image, problems)
    }

    private static func snapshot(_ t: CustomReaderTheme) -> Snapshot {
        Snapshot(id: t.id, name: t.name, mode: t.mode, css: t.css, js: t.js, html: t.html, updated: t.updated)
    }

    // MARK: - 预览用的样章

    static let sampleTitle = "第十二章 雨夜来客"
    static let sample = [
        "雨是后半夜停的。巷子里的青石板还湿着，路灯把影子拉得很长，他把伞收拢，站在屋檐下听了很久。",
        "“你来晚了。”门里的人没有回头，声音低得像是从很远的地方传过来。",
        "他没有答话，只是把信从怀里取出来，放在桌角。灯芯跳了一下，墙上的影子跟着晃了晃。",
        "“信我看过了。”那人终于转过身，“可你要的东西，不在这里。”",
        "窗外又起了风，檐角的铜铃一声接一声地响。他忽然想起很多年前的那个夜晚，也是这样的风，也是这样的铃声，只是那时候屋里点着两盏灯。",
        "他在桌边坐下，替自己倒了一杯冷茶。茶早就凉透了，入口带着一点涩，像是放了一整个下午。",
        "“那就告诉我，它在哪里。”",
        "那人沉默了很久，久到他以为不会再有回答。直到灯花爆开，屋里亮了一瞬，才听见一句极轻的话。",
        "“城南，旧书铺。”",
        "他点了点头，把杯子放回原处，起身推门出去。雨后的空气很凉，巷子尽头有人挑着担子走过，扁担吱呀吱呀地响，一直响到听不见为止。",
        "旧书铺的门板只卸了一半，掌柜坐在柜台后面打盹，听见脚步声才抬起眼皮。架上的书堆得很高，有的已经发黄卷边，空气里有一股淡淡的霉味和墨香。",
        "“找什么？”掌柜问。",
        "“一本没有名字的书。”他说。",
    ]
}
#endif  // #if os(iOS)
