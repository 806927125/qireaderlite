import Foundation
import ChaiyueModels
import ZIPFoundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **【改造】本地书仓：从桩升级为真实现**（2026-12-16 用户拍板：「本地导入 TXT/EPUB」）⭐⭐⭐⭐⭐
//
// ⚠️ 以前这里是桩（handles 恒 false、全部 throw localBooksUnavailable）
//   ⇒ 本地书功能完全不可用（柴阅原版 14 个解析器没搬）⭐⭐⭐
// ⇒ 现在按轻阅的实际需要实现 **TXT + EPUB** 两种（其余格式仍明确报错，不假装支持）：
//   · TXT：编码探测（UTF-8 → GB18030 → UTF-16 BOM）+ Legado 内置分章正则（TxtTocRule.defaults）
//     ⇒ 章节用 **UTF-8 字节偏移**（BookChapter.start/end）定位，正文按偏移切片 ⭐⭐⭐
//   · EPUB：ZIPFoundation 解包 → container.xml 找 OPF → manifest+spine 列章节
//     ⇒ 标题取 NCX/nav；正文抽 <body> 去标签、插图转成 loc_book:// 资源地址 ⭐⭐⭐
//
// ⚠️ 纯 Foundation（无 UIKit）⇒ Linux 门禁能真编；GB18030 用 rawValue 0x80000632
//   （CFStringConvertEncodingToNSStringEncoding 在 Linux 上没有 ⇒ 不许用）⭐⭐⭐
// ⚠️ 解析结果按书缓存（内存），NSRecursiveLock 保护 ⇒ Sendable（@unchecked）⭐⭐⭐
// =============================================================================

/// 本地书仓：TXT / EPUB 的目录与正文（网络书路径完全不受影响）
public final class LocalBookStore: @unchecked Sendable {
    /// 本地书根目录（宿主把导入的文件拷到这里）
    public let root: URL
    private let lock = NSRecursiveLock()
    /// TXT 解码后的全文（按 bookUrl 缓存；只留最近几本，防大书撑爆内存）
    private var textCache: [String: String] = [:]
    /// 分章结果（TXT/EPUB 通用）
    private var chapterCache: [String: [BookChapter]] = [:]
    /// EPUB 结构（spine 文件列表）
    private var epubCache: [String: EpubStructure] = [:]

    public init(root: URL) {
        self.root = root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// loc_book:// 前缀 = 本地书资源地址（EPUB 插图）：bookUrl#包内路径
    public static func handles(_ url: String) -> Bool { url.hasPrefix("loc_book://") }

    /// ⭐⭐⭐⭐⭐ **把存储的书籍路径解析成【当前沙盒】里真实存在的文件 URL**（2026-12-16 真机「本地书正文出不来」）⭐⭐⭐⭐⭐
    ///   根因：导入时 bookUrl 记的是**绝对沙盒路径**（/var/mobile/Containers/Data/Application/<UUID>/…）
    ///   ⇒ iOS **每次升级/重装 App，容器 UUID 会变** ⇒ 旧绝对路径失效 ⇒ 读文件抛错 ⇒ 目录/正文都出不来 ⭐⭐⭐
    ///   ⇒ 文件其实一直在 root 里（按文件名拷进去的）⇒ 原路径不在就**按文件名回 root 兜底找回** ⭐⭐⭐
    ///   ⚠️ 纯 Foundation ⇒ Linux 门禁能真编；不改 bookUrl 本身（它仍是缓存/身份键）⭐⭐⭐
    func resolvedURL(_ bookPath: String) -> URL {
        let direct = URL(fileURLWithPath: bookPath)
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        let name = (bookPath as NSString).lastPathComponent
        let fallback = root.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: fallback.path) { return fallback }
        // ⭐⭐⭐⭐⭐ **百分号编码的路径：解码后再找一遍**（2026-12-16 真机「未能打开文件 “%E5%A4%9C…”」）⭐⭐⭐⭐⭐
        //   宿主的 cleanBookUrl 曾把中文文件名编码成 %E5%A4%9C… ⇒ 旧缓存/旧 loc_book:// 资源地址
        //   里可能还存着编码串 ⇒ 解码后按「原路径 + root 文件名」再兜一次 ⭐⭐⭐
        if let decoded = bookPath.removingPercentEncoding, decoded != bookPath {
            let decodedDirect = URL(fileURLWithPath: decoded)
            if FileManager.default.fileExists(atPath: decodedDirect.path) { return decodedDirect }
            let decodedFallback = root.appendingPathComponent((decoded as NSString).lastPathComponent)
            if FileManager.default.fileExists(atPath: decodedFallback.path) { return decodedFallback }
        }
        return direct  // 都不在 ⇒ 维持原路径（让上层抛出可读错误，不静默吞）
    }

    public func isEpub(_ book: Book) -> Bool { book.bookUrl.lowercased().hasSuffix(".epub") }
    public func isTextBook(_ book: Book) -> Bool { book.isLocal && !isEpub(book) }

    // MARK: - 目录

    public func chapters(for book: Book) throws -> [BookChapter] {
        lock.lock(); defer { lock.unlock() }
        if let cached = chapterCache[book.bookUrl] { return cached }
        let chapters = try isEpub(book) ? epubStructure(book).chapters : txtChapters(book)
        guard !chapters.isEmpty else { throw BookServiceError.emptyToc }
        if chapterCache.count > 4 { chapterCache.removeAll() }
        chapterCache[book.bookUrl] = chapters
        return chapters
    }

    // MARK: - 正文

    public func content(for book: Book, chapter: BookChapter) throws -> String {
        lock.lock(); defer { lock.unlock() }
        if isEpub(book) {
            let epub = try epubStructure(book)
            guard epub.files.indices.contains(chapter.index) else { throw BookServiceError.localBooksUnavailable }
            let html = try archiveText(bookPath: book.bookUrl, entry: epub.files[chapter.index])
            return Self.epubText(html, bookPath: book.bookUrl, baseDir: epub.dirs[chapter.index])
        }
        // TXT：优先用章节自带的字节偏移；缓存里来的章（没有偏移）按 index 回查
        let resolved: BookChapter
        if chapter.start != nil, chapter.end != nil {
            resolved = chapter
        } else {
            let all = try chapters(for: book)
            guard all.indices.contains(chapter.index) else { throw BookServiceError.localBooksUnavailable }
            resolved = all[chapter.index]
        }
        let data = Data(try decodedText(book).utf8)
        let start = Int(resolved.start ?? 0)
        let end = Int(resolved.end ?? Int64(data.count))
        guard start >= 0, start < end, end <= data.count else { throw BookServiceError.localBooksUnavailable }
        return String(data: data.subdata(in: start..<end), encoding: .utf8) ?? ""
    }

    /// EPUB 插图：loc_book://<书文件路径>#<包内路径>
    public func resourceData(_ url: String) throws -> Data {
        guard Self.handles(url) else { throw BookServiceError.localBooksUnavailable }
        let body = String(url.dropFirst("loc_book://".count))
        guard let sep = body.firstIndex(of: "#") else { throw BookServiceError.localBooksUnavailable }
        let bookPath = String(body[..<sep])
        let entry = String(body[body.index(after: sep)...]).removingPercentEncoding ?? String(body[body.index(after: sep)...])
        return try archiveData(bookPath: bookPath, entry: entry)
    }

    // MARK: - 本地媒体（听书 / 短剧 / 漫画）：轻阅不支持 ⇒ 仍明确失败 ⭐⭐⭐

    public func mediaPlayback(for book: Book, chapter: BookChapter) throws -> MediaPlayback {
        throw BookServiceError.localBooksUnavailable
    }

    public func mediaImages(for book: Book, chapter: BookChapter) throws -> [String] {
        throw BookServiceError.localBooksUnavailable
    }

    // MARK: - TXT

    /// 编码探测：UTF-8 严格解码 → GB18030（rawValue 直写，Linux 能编）→ UTF-16 BOM
    private func decodedText(_ book: Book) throws -> String {
        if let cached = textCache[book.bookUrl] { return cached }
        let data = try Data(contentsOf: resolvedURL(book.bookUrl))
        var text = String(data: data, encoding: .utf8)
        if text == nil {
            // GB18030（kCFStringEncodingGB_18030_2000 = 0x0632 ⇒ NSStringEncoding 0x80000632）
            text = String(data: data, encoding: String.Encoding(rawValue: 0x80000632))
        }
        if text == nil, data.count >= 2 {
            if data[data.startIndex] == 0xFF, data[data.index(data.startIndex, offsetBy: 1)] == 0xFE {
                text = String(data: data, encoding: .utf16LittleEndian)
            } else if data[data.startIndex] == 0xFE, data[data.index(data.startIndex, offsetBy: 1)] == 0xFF {
                text = String(data: data, encoding: .utf16BigEndian)
            }
        }
        guard var t = text else { throw BookServiceError.localBooksUnavailable }
        t = t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        if textCache.count > 3 { textCache.removeAll() }
        textCache[book.bookUrl] = t
        return t
    }

    /// Legado 内置分章正则：启用的规则各跑一遍，取命中最多的那条；不足 2 章按字数兜底分段
    private func txtChapters(_ book: Book) throws -> [BookChapter] {
        let text = try decodedText(book)
        let ns = text as NSString
        var best: [NSRange] = []
        for rule in TxtTocRule.defaults where rule.enable {
            guard let re = try? NSRegularExpression(pattern: rule.rule, options: [.anchorsMatchLines]) else { continue }
            let matches = re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
            if matches.count > best.count { best = matches.map(\.range) }
        }
        var starts: [Int] = best.map(\.location)
        var titles: [String] = best.map {
            String(ns.substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
        }
        if starts.count < 2 {
            // 兜底：每 5000 个 UTF-16 单元切一段，尽量切在换行处
            starts = []; titles = []
            var pos = 0
            while pos < ns.length {
                let next = min(ns.length, pos + 5000)
                starts.append(pos)
                titles.append("第 \(starts.count) 段")
                if next >= ns.length { break }
                let window = NSRange(location: next - 200, length: 400)
                let piece = ns.substring(with: window)
                if let br = piece.lastIndex(of: "\n") {
                    pos = next - 200 + piece.distance(from: piece.startIndex, to: br) + 1
                } else {
                    pos = next
                }
            }
        }
        // UTF-16 位置 → UTF-8 字节偏移：按匹配顺序累加区间字节数（一遍扫完，O(n)）
        var bytes: [Int64] = []
        var cursor16 = 0
        var cursor8: Int64 = 0
        for s in starts {
            cursor8 += Int64(ns.substring(with: NSRange(location: cursor16, length: s - cursor16)).utf8.count)
            bytes.append(cursor8)
            cursor16 = s
        }
        let total8 = cursor8 + Int64(ns.substring(with: NSRange(location: cursor16, length: ns.length - cursor16)).utf8.count)
        var chapters: [BookChapter] = []
        // 第一个标题之前有实义内容 ⇒ 收作「前言」章（不丢开头）
        if let first = bytes.first, first > 0 {
            let head = ns.substring(with: NSRange(location: 0, length: starts[0]))
            if !head.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var pre = BookChapter(url: "0", title: "前言", bookUrl: book.bookUrl, index: 0)
                pre.start = 0; pre.end = first
                chapters.append(pre)
            }
        }
        for i in starts.indices {
            let title = titles[i].isEmpty ? "第 \(i + 1) 章" : titles[i]
            var c = BookChapter(url: "\(chapters.count)", title: title, bookUrl: book.bookUrl, index: chapters.count)
            c.start = bytes[i]
            c.end = i + 1 < bytes.count ? bytes[i + 1] : total8
            chapters.append(c)
        }
        return chapters
    }

    // MARK: - EPUB

    private struct EpubStructure {
        let chapters: [BookChapter]
        /// 每章对应的包内 XHTML 路径
        let files: [String]
        /// 每章 XHTML 所在目录（解析相对插图用）
        let dirs: [String]
    }

    private func epubStructure(_ book: Book) throws -> EpubStructure {
        if let cached = epubCache[book.bookUrl] { return cached }
        let container = try archiveText(bookPath: book.bookUrl, entry: "META-INF/container.xml")
        guard let opfPath = Self.firstMatch(#"full-path\s*=\s*"([^"]+)""#, in: container) else {
            throw BookServiceError.localBooksUnavailable
        }
        let opfDir = (opfPath as NSString).deletingLastPathComponent
        let opf = try archiveText(bookPath: book.bookUrl, entry: opfPath)
        // manifest：id → (href, mediaType, properties)
        var hrefs: [String: String] = [:]
        var types: [String: String] = [:]
        var props: [String: String] = [:]
        for tag in Self.matches(#"<item\b[^>]*>"#, in: opf) {
            guard let id = Self.firstMatch(#"id\s*=\s*"([^"]+)""#, in: tag),
                  let href = Self.firstMatch(#"href\s*=\s*"([^"]+)""#, in: tag) else { continue }
            hrefs[id] = href
            types[id] = Self.firstMatch(#"media-type\s*=\s*"([^"]+)""#, in: tag) ?? ""
            props[id] = Self.firstMatch(#"properties\s*=\s*"([^"]+)""#, in: tag) ?? ""
        }
        // spine：阅读顺序
        let spine = Self.matches(#"<itemref\b[^>]*idref\s*=\s*"([^"]+)"[^>]*>"#, in: opf)
        // 章节标题：NCX（spine toc=）或 nav 文档
        var titles: [String: String] = [:]
        let tocId = Self.firstMatch(#"<spine\b[^>]*\btoc\s*=\s*"([^"]+)""#, in: opf)
        if let tocId, let href = hrefs[tocId] {
            let ncxPath = Self.resolve(base: opfDir, relative: href)
            if let ncx = try? archiveText(bookPath: book.bookUrl, entry: ncxPath) {
                let dir = (ncxPath as NSString).deletingLastPathComponent
                for point in Self.matches(#"(?s)<navPoint\b.*?</navPoint>"#, in: ncx) {
                    if let title = Self.firstMatch(#"(?s)<text>(.*?)</text>"#, in: point),
                       let src = Self.firstMatch(#"<content\b[^>]*src\s*=\s*"([^"]+)""#, in: point) {
                        let path = Self.resolve(base: dir, relative: src.components(separatedBy: "#")[0])
                        if titles[path] == nil {
                            titles[path] = Self.stripTags(title).trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                }
            }
        }
        if titles.isEmpty, let navId = props.first(where: { $0.value.contains("nav") })?.key, let href = hrefs[navId] {
            let navPath = Self.resolve(base: opfDir, relative: href)
            if let nav = try? archiveText(bookPath: book.bookUrl, entry: navPath) {
                let dir = (navPath as NSString).deletingLastPathComponent
                for a in Self.matches(#"(?s)<a\b[^>]*href\s*=\s*"([^"]+)"[^>]*>(.*?)</a>"#, in: nav) {
                    if let href = Self.firstMatch(#"href\s*=\s*"([^"]+)""#, in: a) {
                        let path = Self.resolve(base: dir, relative: href.components(separatedBy: "#")[0])
                        if titles[path] == nil {
                            titles[path] = Self.stripTags(a).trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                }
            }
        }
        var chapters: [BookChapter] = []
        var files: [String] = []
        var dirs: [String] = []
        for idref in spine {
            guard let id = Self.firstMatch(#"idref\s*=\s*"([^"]+)""#, in: idref),
                  let href = hrefs[id], (types[id] ?? "").contains("html") else { continue }
            let path = Self.resolve(base: opfDir, relative: href)
            let title = titles[path] ?? "第 \(chapters.count + 1) 节"
            var c = BookChapter(url: "\(chapters.count)", title: String(title.prefix(50)),
                                bookUrl: book.bookUrl, index: chapters.count)
            c.startFragmentId = path
            chapters.append(c)
            files.append(path)
            dirs.append((path as NSString).deletingLastPathComponent)
        }
        guard !chapters.isEmpty else { throw BookServiceError.emptyToc }
        let made = EpubStructure(chapters: chapters, files: files, dirs: dirs)
        if epubCache.count > 4 { epubCache.removeAll() }
        epubCache[book.bookUrl] = made
        return made
    }

    /// EPUB XHTML → 阅读正文：抽 body、插图转 loc_book:// 地址、块级标签转换行、去标签、解码实体
    static func epubText(_ html: String, bookPath: String, baseDir: String) -> String {
        var body = html
        if let r = html.range(of: #"(?s)<body\b[^>]*>(.*)</body>"#, options: .regularExpression) {
            body = String(html[r])
            body = body.replacingOccurrences(of: #"(?s)^<body\b[^>]*>"#, with: "", options: .regularExpression)
            body = body.replacingOccurrences(of: #"(?s)</body>$"#, with: "", options: .regularExpression)
        }
        // 插图：src 相对本 XHTML 目录补全 ⇒ loc_book://书路径#包内路径
        body = replaceMatches(#"<img\b[^>]*>"#, in: body) { tag in
            guard let src = firstMatch(#"src\s*=\s*"([^"]+)""#, in: tag) else { return "" }
            let path = resolve(base: baseDir, relative: src.removingPercentEncoding ?? src)
            let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
            return "\n<img src=\"loc_book://\(bookPath)#\(encoded)\">\n"
        }
        // 块级收尾 / 换行标签 ⇒ 换行
        body = body.replacingOccurrences(of: #"</p>|</div>|</h[1-6]>|<br\b[^>]*/?>|</li>"#,
                                         with: "\n", options: .regularExpression)
        body = stripTags(body)
        body = body
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
        let lines = body.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: - ZIP 读取

    private func archiveData(bookPath: String, entry: String) throws -> Data {
        let archive = try Archive(url: resolvedURL(bookPath), accessMode: .read)
        guard let entry = archive[entry] else { throw BookServiceError.localBooksUnavailable }
        var data = Data()
        _ = try archive.extract(entry) { data.append($0) }
        return data
    }

    private func archiveText(bookPath: String, entry: String) throws -> String {
        let data = try archiveData(bookPath: bookPath, entry: entry)
        guard let text = String(data: data, encoding: .utf8) else { throw BookServiceError.localBooksUnavailable }
        return text
    }

    // MARK: - 正则小工具（EPUB 解析用；避免 XMLParser ⇒ Linux 要 FoundationXML）

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    static func replaceMatches(_ pattern: String, in text: String, with transform: (String) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            result += transform(ns.substring(with: m.range))
            cursor = m.range.location + m.range.length
        }
        result += ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        return result
    }

    static func stripTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    /// 包内相对路径补全（消掉 ./ 与 ../）
    static func resolve(base: String, relative: String) -> String {
        let decoded = relative.removingPercentEncoding ?? relative
        if decoded.hasPrefix("/") { return String(decoded.dropFirst()) }
        var parts = base.isEmpty ? [] : base.components(separatedBy: "/")
        for piece in decoded.components(separatedBy: "/") {
            if piece == ".." { if !parts.isEmpty { parts.removeLast() } }
            else if piece != ".", !piece.isEmpty { parts.append(piece) }
        }
        return parts.joined(separator: "/")
    }
}