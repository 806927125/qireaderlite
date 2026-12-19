import Foundation

typealias StrResponse = JSResponse

/// 解析书源中的 URL 规则（JS、`{{}}`、`<页码>`、`,{选项}`）并发起请求
final class AnalyzeUrl {
    let mUrl: String
    let key: String?
    let page: Int?
    let speakText: String?
    let speakSpeed: Int?
    private(set) var baseUrl: String
    unowned let session: RuleSession
    let ruleData: VariableHolder?
    let chapter: ChapterRef?

    private(set) var ruleUrl = ""
    private(set) var url = ""
    private(set) var type: String?
    var headerMap: [String: String] = [:]
    private var body: String?
    private var urlNoQuery = ""
    private var encodedForm: String?
    private var encodedQuery: String?
    private var charset: String?
    private var method = "GET"
    /// ⭐⭐⭐ **是不是 GET**（`RuleSession.ajax` 只对 GET 的失败重试 ⇒ POST 不重复副作用）⭐⭐⭐
    var isGET: Bool { method.caseInsensitiveCompare("GET") == .orderedSame }
    private var retry = 0
    /// ⭐⭐⭐ 【build931】URL 选项 `requestTimeout`（秒）：单请求限时，未指定时用全局 env.requestTimeout。
    ///   NovelHub UAA 自动续期是失败驱动：搜索口挂慢线时 nhUaaSign 追加 "requestTimeout":6 ⇒
    ///   快速失败才有预算跑「重领令牌 + 重试原请求」；不认这个键 ⇒ 慢线挂满 30s ⇒ 整条搜索被掐 ⇒ 续期永远跑不到 ⭐⭐⭐
    private var requestTimeout: TimeInterval?
    /// ⭐⭐⭐ 【build932】源级 header 里的 `timeout`（**毫秒**）：站方写在 header JSON 里的全局限时。
    ///   NovelHub 全量源 header 带 "timeout":8000（=8s）/ 91Hub "timeout":20000（=20s）⇒
    ///   不认它 ⇒ 每个请求都挂满全局 30s ⇒ 发现页/详情「很慢很慢进不去」。
    ///   提取后从请求头里摘掉（它不是真 HTTP 头），换算成秒做兜底限时。
    ///   优先级：URL 选项 requestTimeout/timeout（秒）> header timeout（毫秒）> 全局 env.requestTimeout。
    private var headerTimeout: TimeInterval?
    private(set) var useWebView = false
    private var webJs: String?
    private var webViewDelayTime = 0
    private(set) var serverID: Int64?
    private(set) var domain = ""

    static let pagePattern = "<(.*?)>"
    static let dataURIPattern = #"^data:.*?;base64,(.*)"#
    private static let xmlContentType = #"(?i)(application|text)/\w*\+?xml.*"#

    init(_ mUrl: String, key: String? = nil, page: Int? = nil, speakText: String? = nil, speakSpeed: Int? = nil,
         baseUrl: String = "", session: RuleSession, ruleData: VariableHolder? = nil, chapter: ChapterRef? = nil,
         headerMapF: [String: String]? = nil, hasLoginHeader: Bool = true) throws {
        self.mUrl = mUrl
        self.key = key
        self.page = page
        self.speakText = speakText
        self.speakSpeed = speakSpeed
        self.baseUrl = URLUtils.stripOptions(baseUrl)
        self.session = session
        self.ruleData = ruleData
        self.chapter = chapter
        var headers = try headerMapF ?? session.headerMap(hasLoginHeader: hasLoginHeader)
        headers.removeHeader("proxy")
        headerMap = headers
        try initUrl()
        // ⭐⭐⭐⭐⭐ **Cookie 按【本次请求的域名】取，不再按源站域名**（2026-12-10 真机「漫客栈图片出不来」真凶）⭐⭐⭐⭐⭐
        //   原来用 `session.source.key` ⇒ 无论请求的是谁，都把**站方的 Cookie** 塞进去
        //   ⇒ 取图请求打的是【第三方图床】（oss.mkzcdn.com）⇒ 站方 Cookie 跨站串过去
        //   ⇒ 图床返回 449 字节的云存储报错（不是图）⇒ 漫画页一直转圈/白页
        //   ⇒ 站方自己的注释也写着「cookie 绝不跨站串」⇒ 这里按 RFC 6265 修：谁家的 cookie 只发给谁
        domain = URLUtils.subDomain(url)
        // 【build932】源级 header 的 `timeout`（毫秒）⇒ 换算成秒做兜底限时，并从请求头摘掉（非真 HTTP 头）。
        //   放在 initUrl 之后：此时源级 header 与 URL 选项 headers 都已并进 headerMap。
        if let raw = headerMap.first(where: { $0.key.caseInsensitiveCompare("timeout") == .orderedSame })?.value,
           let ms = Double(raw.trimmedWhitespace), ms > 0 {
            headerTimeout = ms / 1000.0
        }
        headerMap.removeHeader("timeout")
    }

    private func initUrl() throws {
        ruleUrl = mUrl
        try analyzeJs()
        try replaceKeyPageJs()
        try analyzeUrl()
    }

    // MARK: - 规则处理

    /// `<js></js>` 与 `@js:`，前文中的 `@result` 替换为上一步结果
    private func analyzeJs() throws {
        let re = try RegexCache.shared.regex(SourceRule.jsPattern)
        let ns = ruleUrl as NSString
        var start = 0
        var result = ruleUrl
        for m in re.matches(in: ruleUrl, range: ruleUrl.fullRange) {
            if m.range.location > start {
                let text = ns.substring(with: NSRange(location: start, length: m.range.location - start)).trimmedControl
                if !text.isEmpty { result = text.replacingOccurrences(of: "@result", with: result) }
            }
            let js = ruleUrl.group(m, 2) ?? ruleUrl.group(m, 1) ?? ""
            result = Self.stringify(try evalJS(js, result: result))
            start = m.range.location + m.range.length
        }
        if ns.length > start {
            let text = ns.substring(from: start).trimmedControl
            if !text.isEmpty { result = text.replacingOccurrences(of: "@result", with: result) }
        }
        ruleUrl = result
    }

    /// 先替换 `{{js}}`，再替换页码 `<1,2,3>`
    private func replaceKeyPageJs() throws {
        if ruleUrl.contains("{{"), ruleUrl.contains("}}") {
            var failure: Error?
            let replaced = RuleSplitter.innerRule(ruleUrl, startStr: "{{", endStr: "}}") { js in
                guard failure == nil else { return "" }
                do {
                    return Self.stringify(try self.evalJS(js, result: nil))
                } catch {
                    failure = error
                    return ""
                }
            }
            if let failure { throw failure }
            if !replaced.isEmpty { ruleUrl = replaced }
        }
        if let page {
            let re = try RegexCache.shared.regex(Self.pagePattern)
            let snapshot = ruleUrl
            for m in re.matches(in: snapshot, range: snapshot.fullRange) {
                let whole = snapshot.substring(with: m.range)
                let pages = (snapshot.group(m, 1) ?? "").components(separatedBy: ",")
                let chosen = page < pages.count ? pages[max(page - 1, 0)] : pages[pages.count - 1]
                ruleUrl = ruleUrl.replacingOccurrences(of: whole, with: chosen.trimmedControl)
            }
        }
    }

    private func analyzeUrl() throws {
        let optionRe = try RegexCache.shared.regex(URLUtils.paramPattern)
        let ns = ruleUrl as NSString
        let match = optionRe.firstMatch(in: ruleUrl, range: ruleUrl.fullRange)
        let urlNoOption = match.map { ns.substring(to: $0.range.location) } ?? ruleUrl
        url = URLUtils.absoluteURL(base: baseUrl, relative: urlNoOption)
        if let b = URLUtils.baseUrl(url) { baseUrl = b }
        if let match {
            let optionText = ns.substring(from: match.range.location + match.range.length)
            if let option = LenientJSON.object(optionText) {
                try applyOption(option)
            }
        }
        urlNoQuery = url
        if method == "GET" {
            if let q = url.firstIndex(of: "?") {
                encodedQuery = encodeParams(String(url[url.index(after: q)...]), isQuery: true)
                urlNoQuery = String(url[..<q])
            }
        } else if let body, !body.isJson, !Self.isXml(body), header("Content-Type").isNilOrEmpty {
            encodedForm = encodeParams(body, isQuery: false)
        }
    }

    private func applyOption(_ option: [String: Any]) throws {
        if let m = option["method"] as? String, m.caseInsensitiveCompare("POST") == .orderedSame { method = "POST" }
        switch option["headers"] {
        case let dict as [String: Any]:
            for (k, v) in dict {
                headerMap.setHeader(k, RuleValue.jsString(v) ?? "")
            }
        case let text as String:
            for (k, v) in LenientJSON.stringMap(text) ?? [:] {
                headerMap.setHeader(k, v)
            }
        default:
            break
        }
        switch option["body"] {
        case nil, is NSNull: break
        case let s as String: body = s
        case let other?: body = LenientJSON.serialize(other) ?? RuleValue.jsString(other)
        }
        type = (option["type"] as? String).nilIfEmpty
        charset = (option["charset"] as? String).nilIfEmpty
        retry = (option["retry"] as? NSNumber)?.intValue ?? Int(option["retry"] as? String ?? "") ?? 0
        // 【build931】requestTimeout：数字或数字字符串（秒），>0 才生效（0/负数/乱填 ⇒ 保持全局限时）
        let timeoutSeconds = (option["requestTimeout"] as? NSNumber)?.doubleValue
            ?? Double(option["requestTimeout"] as? String ?? "")
        if let timeoutSeconds, timeoutSeconds > 0 { requestTimeout = timeoutSeconds }
        // 【build932】URL 选项 `timeout`（秒）：与 requestTimeout 同义别名（NovelHub 全量源 nhAswUrl/nhAswJson/
        //   nhAls2Req 等都写 "timeout":N 秒）。显式 requestTimeout 优先；没给 requestTimeout 时才认 timeout。
        if requestTimeout == nil {
            let optTimeout = (option["timeout"] as? NSNumber)?.doubleValue
                ?? Double(option["timeout"] as? String ?? "")
            if let optTimeout, optTimeout > 0 { requestTimeout = optTimeout }
        }
        if let webView = option["webView"] {
            switch webView {
            case let b as Bool: useWebView = b
            case let s as String: useWebView = !s.isEmpty && s != "false"
            case is NSNull: useWebView = false
            default: useWebView = true
            }
        }
        webJs = (option["webJs"] as? String).nilIfEmpty
        if let js = (option["js"] as? String).nilIfEmpty, let v = try evalJS(js, result: url) {
            url = Self.stringify(v)
        }
        serverID = (option["serverID"] as? NSNumber)?.int64Value
        webViewDelayTime = max(0, (option["webViewDelayTime"] as? NSNumber)?.intValue ?? 0)
    }

    /// 未指定编码时已编码的片段保持原样；指定编码时总是按该编码编码
    private func encodeParams(_ params: String, isQuery: Bool) -> String {
        let checkEncoded = charset.isNilOrEmpty
        func encode(_ s: String) -> String {
            if checkEncoded, Charsets.isEncodedQuery(s) { return s }
            return Charsets.urlEncode(s, charset: charset)
        }
        return params.components(separatedBy: "&").map { pair in
            guard let eq = pair.firstIndex(of: "=") else { return encode(pair) }
            return encode(String(pair[..<eq])) + "=" + encode(String(pair[pair.index(after: eq)...]))
        }.joined(separator: "&")
    }

    private static func isXml(_ s: String) -> Bool {
        let t = s.trimmedWhitespace
        return t.hasPrefix("<") && t.hasSuffix(">")
    }

    private func header(_ name: String) -> String? {
        headerMap.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    static func stringify(_ value: Any?) -> String {
        switch value {
        case nil: return ""
        case let s as String: return s
        case let n as NSNumber: return LenientJSON.numberString(n)
        default: return RuleValue.jsString(value) ?? ""
        }
    }

    // MARK: - JS

    func evalJS(_ js: String, result: Any?) throws -> Any? {
        var bindings = JSBindings(host: self)
        bindings.result = result
        bindings.baseUrl = baseUrl
        bindings.page = page
        bindings.key = key
        bindings.speakText = speakText
        bindings.speakSpeed = speakSpeed
        bindings.book = ruleData as? BookRef
        bindings.chapter = chapter
        return try session.evalJS(js, bindings: bindings)
    }

    // MARK: - 请求

    var requestURL: String {
        guard let encodedQuery else { return urlNoQuery }
        return urlNoQuery + "?" + encodedQuery
    }

    private var dataURLBytes: Data? {
        guard let m = urlNoQuery.firstMatch(Self.dataURIPattern), let payload = urlNoQuery.group(m, 1) else { return nil }
        return Base64Codec.decode(payload)
    }

    /// 文本响应。设置了 `type` 时返回响应字节的十六进制串。
    func getStrResponse(jsStr: String? = nil, sourceRegex: String? = nil, useWebView allowWebView: Bool = true) throws -> StrResponse {
        if type != nil {
            return StrResponse(url: url, body: Hex.encode(try getByteArray()))
        }
        if let data = dataURLBytes {
            return StrResponse(url: url, body: Charsets.decode(data, charset: charset))
        }
        return try withRateLimit {
            applyCookies()
            if useWebView, allowWebView {
                var html: String?
                var pageURL = url
                if method == "POST" {
                    let res = try perform()
                    html = Charsets.decode(res.body, charset: charset, contentType: res.header("Content-Type"))
                    pageURL = res.url
                }
                let body = try session.env.ui.renderWebView(WebViewRequest(
                    html: html, url: pageURL, js: webJs ?? jsStr, sourceKey: session.source.key,
                    headers: headerMap, sourceRegex: sourceRegex, delay: webViewDelayTime
                ))
                return StrResponse(url: pageURL, body: body)
            }
            let res = try perform()
            saveCookies(res)
            var text = Charsets.decode(res.body, charset: charset, contentType: res.header("Content-Type"))
            if let ct = res.header("Content-Type"), ct.matches(Self.xmlContentType),
               !text.trimmedWhitespace.lowercased().hasPrefix("<?xml") {
                text = "<?xml version=\"1.0\"?>" + text
            }
            return StrResponse(url: res.url, body: text, status: res.statusCode, headers: res.headers)
        }
    }

    func getByteArray() throws -> Data {
        if let data = dataURLBytes { return data }
        return try withRateLimit {
            applyCookies()
            let res = try perform()
            saveCookies(res)
            return res.body
        }
    }

    func getResponse() throws -> HTTPResponse {
        if let data = dataURLBytes { return HTTPResponse(url: url, body: data) }
        return try withRateLimit {
            applyCookies()
            let res = try perform()
            saveCookies(res)
            return res
        }
    }

    private func withRateLimit<T>(_ body: () throws -> T) throws -> T {
        let source = session.source
        try RateLimiter.shared.acquire(key: source.key, rate: source.concurrentRate, isCancelled: { self.session.isCancelled })
        defer { RateLimiter.shared.release(key: source.key, rate: source.concurrentRate) }
        return try body()
    }

    /// 交给系统播放器的地址与请求头（含书源 Cookie），不发请求
    func playbackRequest() -> (url: String, headers: [String: String]) {
        applyCookies()
        return (requestURL, headerMap)
    }

    private func buildRequest() -> HTTPRequest {
        var request = HTTPRequest(url: requestURL, method: method, headers: headerMap,
                                  timeout: requestTimeout ?? headerTimeout ?? session.env.requestTimeout)
        if method == "POST" {
            request.url = urlNoQuery
            let contentType = header("Content-Type")
            if encodedForm != nil || body.isNilOrBlank {
                request.body = Data((encodedForm ?? "").utf8)
                if contentType.isNilOrEmpty {
                    request.headers["Content-Type"] = "application/x-www-form-urlencoded"
                }
            } else if let contentType, !contentType.isBlank {
                let enc = Charsets.encoding(named: charset) ?? .utf8
                request.body = body?.data(using: enc, allowLossyConversion: true)
            } else {
                request.body = Data((body ?? "").utf8)
                request.headers["Content-Type"] = "application/json; charset=UTF-8"
            }
        }
        return request
    }

    private func perform() throws -> HTTPResponse {
        if session.isCancelled { throw RuleError.cancelled }
        let request = buildRequest()
        logOutgoingHeaders(request)
        var attempt = 0
        while true {
            do {
                let res = try session.env.http.send(request)
                // ===== 响应诊断（2026-12-10 · 真机「漫客栈图片出不来」）=====
                //   之前只有「→ 请求」没有「← 响应」⇒ 卡住与失败分不开
                //   有了状态码 + 字节数 ⇒ 一眼分清「请求挂住」还是「拿到了但解不开」
                session.env.log(session.source.key, "← " + String(res.statusCode) + " " + String(res.url.prefix(120)) + " 字节=" + String(res.body.count))
                return res
            } catch {
                attempt += 1
                if attempt > retry || session.isCancelled { throw error }
            }
        }
    }

    /// ⭐⭐⭐⭐⭐ **移植补丁（2026-11-24）**：**打印真实发出的请求头** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么必须有它**（真机「Token 格式错误」实证）：
    ///   站方靠 `x-novel-token` 认人 ⇒ **它带引号 / 不是 base64 ⇒ 站方直接拒** ⭐⭐⭐
    ///   ⇒ 但宿主/引擎两侧**都看不到真正发出去的头** ⇒ 只能猜 ⇒ 反复改错地方 ⭐⭐⭐
    ///   ⇒ 这里打「头名 + 值长度 + 是否带引号」⇒ **一眼看出是不是 token 被 JSON 编码了** ⭐⭐⭐
    ///
    /// ⚠️ **不打印头的值**（凭据会落盘 ⇒ 绝不能写进去）⇒ 只打长度与形态 ⭐⭐⭐
    private func logOutgoingHeaders(_ request: HTTPRequest) {
        let parts = request.headers.keys.sorted().map { name -> String in
            let v = request.headers[name] ?? ""
            let quoted = v.hasPrefix("\"") && v.hasSuffix("\"")
            return quoted ? "\(name)(len=\(v.count),⚠️带引号)" : "\(name)(len=\(v.count))"
        }
        // ⚠️ `HTTPRequest.url` 是 **String**（不是 URL）⇒ 别写 `.absoluteString`（Linux 编得过、macOS 编不过）⭐⭐⭐
        session.env.log(session.source.key,
                        "→ \(request.method) \(request.url)  头[\(parts.joined(separator: ","))]")
    }

    // MARK: - Cookie

    /// 存储的 Cookie 与请求头中的自定义 Cookie 合并（后者优先）
    private func applyCookies() {
        let stored = session.env.cookies.getCookie(url: domain)
        guard !stored.isEmpty else { return }
        let headerKey = headerMap.keys.first { $0.caseInsensitiveCompare("Cookie") == .orderedSame } ?? "Cookie"
        let merged = CookieStore.merge(CookieStore.cookieToMap(stored), CookieStore.cookieToMap(headerMap[headerKey] ?? ""))
        headerMap[headerKey] = CookieStore.mapToCookie(merged)
    }

    private func saveCookies(_ response: HTTPResponse) {
        // ⭐⭐⭐⭐⭐ **去掉 enabledCookieJar 这道门**（2026-12-04 · 真机实证）⭐⭐⭐⭐⭐
        //   真凶：站方源 enabledCookieJar=false ⇒ **站方种的 cookie 全被丢掉** ⇒ 重启必掉登录 ⭐⭐⭐
        //   （柴阅官方没事 ⇒ 它那边这个字段是开着的）⇒ 这里不再看它，一律写回 ⭐⭐⭐
        guard !response.setCookies.isEmpty else { return }
        session.env.cookies.replaceCookie(url: domain, cookie: response.setCookies.joined(separator: "; "))
    }
}

extension AnalyzeUrl: JSAnalyzerHost {
    var hostRuleData: VariableHolder? { ruleData }
    var hostChapter: ChapterRef? { chapter }

    func jsGetString(_ rule: String, content: Any?, isUrl: Bool) throws -> String {
        throw RuleError.message("URL 规则中不支持 java.getString")
    }

    func jsGetStringList(_ rule: String, content: Any?, isUrl: Bool) throws -> [String] {
        throw RuleError.message("URL 规则中不支持 java.getStringList")
    }

    func jsGetElements(_ rule: String) throws -> [Any] {
        throw RuleError.message("URL 规则中不支持 java.getElements")
    }

    func jsGetElement(_ rule: String) throws -> Any? {
        throw RuleError.message("URL 规则中不支持 java.getElement")
    }

    func jsSetContent(_ content: Any?, baseUrl: String?) throws {
        throw RuleError.message("URL 规则中不支持 java.setContent")
    }

    func jsPut(_ key: String, _ value: String) -> String {
        if let chapter {
            chapter.putVariable(key, value)
        } else if let ruleData {
            ruleData.putVariable(key, value)
        } else {
            session.sourcePut(key, value)
        }
        return value
    }

    func jsGet(_ key: String) -> String {
        switch key {
        case "bookName": if let book = ruleData as? BookRef { return book.book.name }
        case "title": if let chapter { return chapter.chapter.title }
        default: break
        }
        if let v = chapter?.getVariable(key), !v.isEmpty { return v }
        if let v = ruleData?.getVariable(key), !v.isEmpty { return v }
        return session.sourceGet(key)
    }
}

extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool { self?.isEmpty ?? true }
    var isNilOrBlank: Bool { self?.isBlank ?? true }
}
