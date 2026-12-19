import Foundation

/// 段评标记：书源在段落末尾放的 `<comment count="12" onPress="java.showReadingBrowser('地址','番茄段评')">`。
/// 不属于正文文字，处理正文时从段落里拿掉，单独记录，排版时在段末画成评论气泡
public struct ParagraphComment: Hashable, Sendable {
    /// 评论数原文
    public var count: String
    /// 点按时在书源环境里执行的脚本
    public var action: String?

    public init(count: String, action: String?) {
        self.count = count
        self.action = action
    }

    /// 气泡上的文字：超过 99 显示 99+
    public var label: String {
        if let number = Int(count), number > 99 { return "99+" }
        return count
    }

    private static let tagPattern = try! NSRegularExpression(pattern: #"<comment\b([^>]*)>|</comment\s*>"#, options: .caseInsensitive)
    private static let attributePattern = try! NSRegularExpression(
        pattern: #"([A-Za-z_][\w-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')"#)

    /// 拿掉一行里的段评标记，返回去掉标记后的文字和最后一个有效标记；没有标记时原样返回
    public static func extract(from line: String) -> (text: String, comment: ParagraphComment?) {
        guard line.range(of: "<comment", options: .caseInsensitive) != nil
            || line.range(of: "</comment", options: .caseInsensitive) != nil else { return (line, nil) }
        let ns = line as NSString
        var comment: ParagraphComment?
        var text = ""
        var start = 0
        for match in tagPattern.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            text += ns.substring(with: NSRange(location: start, length: match.range.location - start))
            start = NSMaxRange(match.range)
            let attributes = match.range(at: 1)
            if attributes.location != NSNotFound, let parsed = parse(ns.substring(with: attributes)) {
                comment = parsed
            }
        }
        text += ns.substring(from: start)
        return (text, comment)
    }

    /// ⭐⭐⭐ 【build930】段评总开关：判断一张正文图片是不是「段评图片」（神评卡/本章说卡/番茄评论气泡图）。
    ///   这类卡片是 <img>（不是 <comment> 标记）⇒ 旧版总开关只关气泡不关卡片 ⇒ 用户被迫去书源登录里关。
    ///   判定依据（真实语料：大灰狼/dahlang/番茄四合一/qimo/NovelHub）：
    ///   ① 地址选项 type 为 fqpl/qtbzs（番茄评论气泡/本章说）；
    ///   ② 点按脚本是段评专用入口 showCmt/showFanqieComment/nhShowReviewComment/createSvg；
    ///   ③ 通用浏览器入口（showReadingBrowser/startBrowser…）但脚本带段评语义（标题/地址关键词）；
    ///   ④ 无点按选项的纯展示神评卡（地址带 god_card 等特征）。普通插图/漫画不命中 ⭐⭐⭐
    public static func isCommentImage(_ source: String) -> Bool {
        if source.range(of: #"['"]?type['"]?\s*:\s*['"](fqpl|qtbzs)['"]"#,
                        options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let info = InlineImageSource(source)
        if let action = info.action {
            let a = action.lowercased()
            for name in ["showcmt(", "showfanqiecomment(", "nhshowreviewcomment(", "createsvg"] where a.contains(name) {
                return true
            }
            if action.contains("段评") || action.contains("本章说") || action.contains("神评")
                || action.contains("想法") || action.contains("评论")
                || a.contains("comment") || a.contains("/reviews") { return true }
        }
        let u = info.url.lowercased()
        return u.contains("god_card") || u.contains("godnote") || u.contains("comment_card") || u.contains("review_card")
    }

    static func parse(_ attributes: String) -> ParagraphComment? {
        var values: [String: String] = [:]
        let ns = attributes as NSString
        for match in attributePattern.matches(in: attributes, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: match.range(at: 1)).lowercased()
            let value = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
            // ⭐⭐⭐ **【改造·完整移植 Leaflow 段评系统 · 1/3】属性值解码 HTML 实体**（2026-12-17「段评完整移植」）⭐⭐⭐
            //   书源把段评地址里的 `&` 写成 `&amp;`（paraForiOS：encodedUrl=url.replace(/&/g,'&amp;')）⇒
            //   旧版原样取出 ⇒ onPress 脚本里地址带 `&amp;` ⇒ 浏览器打开后评论页读不到 item_id ⇒「加载不了」。
            //   Leaflow 对每个属性做 decodeHtmlEntities ⇒ 这里照搬（count/onpress/onclick/ident 都解码）⭐⭐⭐
            values[name] = LegadoImgTagParser.decodeHtmlEntities(ns.substring(with: value))
        }
        let count = (values["count"] ?? "").trimmingCharacters(in: .whitespaces)
        guard !count.isEmpty, count != "0" else { return nil }
        // ⭐⭐⭐ **【改造】认 onClick**（2026-12-17 用户：「段评有些书源点了没反应」）⭐⭐⭐
        //   源阅读系书源写 onPress，但起点系（qimo 等）写的是 onClick ⇒
        //   旧版只认 onPress/ident ⇒ 气泡画得出来、点按脚本却是 nil ⇒ 点了没反应 ⭐⭐⭐
        var action = (values["onpress"] ?? values["onclick"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        if action?.isEmpty != false, let url = values["ident"], !url.isEmpty {
            // 没经过 paraForiOS 转换的原始标记只有评论页地址
            let escaped = url.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            action = "java.showReadingBrowser('\(escaped)','段评')"
        }
        // ⭐⭐⭐ 【build927】onPress/onClick 的首参为空但 ident 有地址 ⇒ 用 ident 补回空首参 ⭐⭐⭐
        //   真机诊断实锤：点按脚本竟是 java.showReadingBrowser('','番茄段评')（首参空）⇒ URL nil ⇒ 历代静默白屏。
        //   若原始标记还带 ident（评论页地址），用它补回空首参 ⇒ 气泡能真正打开评论页 ⭐⭐⭐
        if let a = action, let ident = values["ident"], !ident.isEmpty,
           let r = a.range(of: #"showReadingBrowser\(\s*''\s*,"#, options: .regularExpression) {
            let escaped = ident.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            action = a.replacingCharacters(in: r, with: "showReadingBrowser('\(escaped)',")
        }
        return ParagraphComment(count: count, action: action?.isEmpty == true ? nil : action)
    }
}

/// ⭐⭐⭐ 【build927 诊断】最近一次解析出段评标记的【原始正文行】⇒ 浮层地址无效时渲染进诊断页，
///   真机截图即可区分「站方 onPress 本就空」还是「我们解析/排版弄空」⭐⭐⭐
public enum ParagraphCommentRawDebug {
    nonisolated(unsafe) public static var lastLine: String = ""
    /// ⭐⭐⭐ 【build928 诊断】三点定位空串来源：
    ///   jsOutputTag = 书源 JS 刚输出（formatKeepImg 之前）的第一个 comment 标记；
    ///   formattedTag = formatKeepImg+实体反转义之后（ContentProcessor 之前）的第一个 comment 标记；
    ///   lastLine = ContentProcessor 简繁转换+替换净化之后的原始正文行。
    ///   三者对比即可锁定地址在哪一步变空（站方 JS / 排版 / 净化）⭐⭐⭐
    nonisolated(unsafe) public static var jsOutputTag: String = ""
    nonisolated(unsafe) public static var formattedTag: String = ""

    /// 抽出第一个 `<comment …>` 标记（含 onPress，地址里无 `>`，`[^>]*` 到闭合 `>` 为止）
    public static func firstCommentTag(_ text: String) -> String {
        guard let r = text.range(of: #"<comment\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) else { return "" }
        return String(text[r])
    }
}

/// 段落附带的、不属于正文文字的内容
public struct ParagraphExtras: Hashable, Sendable {
    /// 行内小图：段内 UTF-16 偏移（该处为 `InlineImage.inlineMark`）→ 图片地址
    public var inlineImages: [Int: String]
    public var comment: ParagraphComment?

    public init(inlineImages: [Int: String] = [:], comment: ParagraphComment? = nil) {
        self.inlineImages = inlineImages
        self.comment = comment
    }

    public var isEmpty: Bool { inlineImages.isEmpty && comment == nil }
}
