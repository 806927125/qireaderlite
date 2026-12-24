import Foundation
import ChaiyueModels

/// 规则执行所需的书源信息（书源与朗读源共用）
struct SourceDescriptor: Sendable {
    let key: String
    let name: String
    let header: String?
    let loginUrl: String?
    let loginUi: String?
    let loginCheckJs: String?
    let jsLib: String?
    let concurrentRate: String?
    let enabledCookieJar: Bool
    let bookSource: BookSource?

    init(_ source: BookSource) {
        key = source.bookSourceUrl
        name = source.bookSourceName
        header = source.header
        loginUrl = source.loginUrl
        loginUi = source.loginUi
        loginCheckJs = source.loginCheckJs
        jsLib = source.jsLib
        concurrentRate = source.concurrentRate
        enabledCookieJar = source.enabledCookieJar
        bookSource = source
    }

    init(_ tts: HttpTTS) {
        key = String(tts.id)
        name = tts.name
        header = tts.header
        loginUrl = tts.loginUrl
        loginUi = tts.loginUi
        loginCheckJs = tts.loginCheckJs
        jsLib = tts.jsLib
        concurrentRate = tts.concurrentRate
        enabledCookieJar = tts.enabledCookieJar
        bookSource = nil
    }

    /// 去掉 `@js:`/`<js>` 包装后的登录脚本
    var loginJs: String? {
        guard let js = loginUrl else { return nil }
        if js.startsWith("@js:", ignoreCase: true) { return String(js.dropFirst(4)) }
        if js.startsWith("<js>", ignoreCase: true) {
            let body = js.dropFirst(4)
            if let end = body.range(of: "<", options: .backwards) { return String(body[..<end.lowerBound]) }
            return String(body)
        }
        return js
    }

    /// 整段为 `<js>…</js>` 或 `@js:…` 时取出脚本（Legado `BaseSource.extractInlineJs`）
    static func inlineJs(_ rule: String?) -> String? {
        guard let text = rule?.trimmedWhitespace, !text.isEmpty else { return nil }
        if text.startsWith("@js:", ignoreCase: true) { return String(text.dropFirst(4)).trimmedWhitespace }
        if text.startsWith("<js>", ignoreCase: true), text.lowercased().hasSuffix("</js>") {
            return String(text.dropFirst(4).dropLast(5)).trimmedWhitespace
        }
        return nil
    }
}

/// 书源的持久状态，存储键与 Legado 一致，便于书源脚本直接读写
final class SourceState {
    let key: String
    // ⭐⭐⭐ **移植补丁（2026-11-21）**：`private` → internal ⇒ 让 `Compat/LegadoPublicAPI.swift`
    //   的扩展能导出全部书源变量（`source.getAllVars()` 的等价物）⭐⭐⭐
    let cache: CacheStore
    private let cryptoKey: Data
    /// 本次会话改动过登录信息或登录头
    var loginChanged = false

    init(key: String, env: SourceEnvironment) {
        self.key = key
        cache = env.cache
        cryptoKey = Data(env.androidID.utf8.prefix(16))
    }

    var variable: String? {
        get { cache.get("sourceVariable_\(key)") }
        set {
            if let newValue { cache.put("sourceVariable_\(key)", newValue) } else { cache.delete("sourceVariable_\(key)") }
        }
    }

    var loginHeader: String? {
        get { cache.get("loginHeader_\(key)") }
        set {
            if newValue != loginHeader { loginChanged = true }
            if let newValue { cache.put("loginHeader_\(key)", newValue) } else { cache.delete("loginHeader_\(key)") }
        }
    }

    /// 登录表单数据（JSON），以 AES/ECB/PKCS5 + Base64 加密存储
    var loginInfo: String? {
        get {
            guard let stored = cache.get("userInfo_\(key)"), !stored.isEmpty else { return nil }
            let crypto = JSSymmetricCrypto(transformation: "AES", key: cryptoKey, iv: nil)
            return try? crypto.decryptString(stored)
        }
        set {
            if newValue != loginInfo { loginChanged = true }
            guard let newValue else {
                cache.delete("userInfo_\(key)")
                return
            }
            let crypto = JSSymmetricCrypto(transformation: "AES", key: cryptoKey, iv: nil)
            if let encrypted = try? crypto.encryptData(Data(newValue.utf8)) {
                cache.put("userInfo_\(key)", Base64Codec.encode(encrypted))
            }
        }
    }

    func put(_ k: String, _ value: String) { cache.put("v_\(key)_\(k)", value) }
    func get(_ k: String) -> String { cache.get("v_\(key)_\(k)") ?? "" }
}

/// 取消标记，在异步任务取消时由外部设置
final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() { lock.withLock { cancelled = true } }
}

/// 一次书源操作（搜索、详情、目录、正文、登录）的执行上下文。只在单个工作线程上使用。
final class RuleSession {
    /// ⭐⭐⭐⭐⭐ **温会话复用**（2026-12-14 · 优化清单第 15 条）⭐⭐⭐⭐⭐
    ///   ⇒ 同一个源的下一个 op 要把 `source` 换成**最新解析出来的描述**（用户可能改过书源规则）
    ///   ⇒ 但 JSContext 里加载过的 jsLib **不能**直接换 ⇒ `updateSource` 会按 jsLib 变化丢弃运行时
    var source: SourceDescriptor
    let env: SourceEnvironment
    let state: SourceState
    /// 当前 op 的取消标记（复用时每个 op 换一个）
    private var cancelFlag: CancellationFlag?
    private var runtime: JSRuntime?
    private var evaluatingHeader = false
    // ⭐⭐⭐ **碰撞告警只说一次**（2026-12-11）⇒ 一个 op 可能发多个请求 ⇒ 别刷屏⭐⭐⭐
    private var didLogSlotCollision = false
    private var derivingLoginInfo = false
    /// 最近一次 `java.webSocket` 得到的音频与错误。JS 异常只保留文字，朗读流程据此还原原始结果
    var webSocketAudio: TTSAudio?
    var webSocketError: Error?

    init(source: SourceDescriptor, env: SourceEnvironment, cancel: CancellationFlag? = nil) {
        self.source = source
        self.env = env
        state = SourceState(key: source.key, env: env)
        cancelFlag = cancel
    }

    /// 在独立线程上创建会话并同步执行，任务取消时设置取消标记。
    /// 执行中改了登录信息、登录头（`watchCookies` 时还包括任意 Cookie）就通知登录状态变化，结束前发出，调用方返回时各入口已可读到
    static func run<T: Sendable>(_ descriptor: SourceDescriptor, env: SourceEnvironment, watchCookies: Bool = false,
                                 _ body: @escaping @Sendable (RuleSession) throws -> T) async throws -> T {
        let flag = CancellationFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
                let thread = Thread {
                    let session = RuleSession(source: descriptor, env: env, cancel: flag)
                    let cookies = watchCookies ? env.cookies.digest() : nil
                    let result = Result { try body(session) }
                    if session.state.loginChanged || (cookies != nil && cookies != env.cookies.digest()) {
                        env.sourceLoginDidChange(descriptor.key)
                    }
                    continuation.resume(with: result)
                }
                // JS 与深层规则递归需要更大的栈
                thread.stackSize = 8 << 20
                thread.qualityOfService = .userInitiated
                thread.start()
            }
        } onCancel: {
            flag.cancel()
        }
    }

    var isCancelled: Bool { cancelFlag?.isCancelled ?? false }

    // MARK: - 温会话复用（2026-12-14 · 优化清单第 15 条）

    /// 同一个会话上的**下一个 op**：换掉取消标记，清掉「只属于上一个 op」的状态
    ///
    /// ⚠️ 必须清的东西（否则会串状态）：
    ///   · `state.loginChanged` ⇒ 上个 op 改过登录不代表这个 op 改过（否则重复发登录变化通知）
    ///   · `evaluatingHeader` / `derivingLoginInfo` ⇒ 递归保护标记，异常路径可能没复位
    ///   · `didLogSlotCollision` ⇒ 「每次 op 只说一次」的碰撞告警
    ///   · `webSocketAudio/Error` ⇒ 朗读流程的上一轮结果
    ///   · `JSRuntime` 的 `hostStack` / `lastException` / 登录扩展注册态
    func prepareForOp(cancel: CancellationFlag?) {
        cancelFlag = cancel
        state.loginChanged = false
        evaluatingHeader = false
        derivingLoginInfo = false
        didLogSlotCollision = false
        webSocketAudio = nil
        webSocketError = nil
        runtime?.resetForReuse()
    }

    /// 会话复用前把书源描述换成**最新一份**（用户可能改过规则）；jsLib 变了 ⇒ 旧 JSContext 已不可用
    func updateSource(_ descriptor: SourceDescriptor) {
        if let runtime {
            let compat = env.compatScripts(forURL: descriptor.key, name: descriptor.name)
            if !runtime.matchesJSLib(descriptor.jsLib) || !runtime.matchesCompat(compat) { self.runtime = nil }
        }
        source = descriptor
    }

    func checkCancelled() throws {
        if isCancelled { throw RuleError.cancelled }
    }

    var js: JSRuntime {
        if let runtime { return runtime }
        let created = JSRuntime(session: self)
        runtime = created
        return created
    }

    // MARK: - JS

    func evalJS(_ script: String, bindings: JSBindings) throws -> Any? {
        try checkCancelled()
        return try js.eval(script, bindings: bindings)
    }

    /// 以书源为上下文执行（Legado `BaseSource.evalJS`）：baseUrl 为书源 key
    func evalSourceJS(_ script: String, extra: [String: Any] = [:], result: Any? = nil) throws -> Any? {
        var bindings = JSBindings(host: nil)
        bindings.baseUrl = source.key
        bindings.result = result
        bindings.extra = extra
        return try evalJS(script, bindings: bindings)
    }

    func sourcePut(_ key: String, _ value: String) { state.put(key, value) }
    func sourceGet(_ key: String) -> String { state.get(key) }

    // MARK: - 请求头

    /// 书源请求头：支持 JS 生成，缺省补充 UA，按需合并登录头
    ///
    /// ⭐⭐⭐⭐⭐ **合并优先级（2026-12-11 真机「登录还是有 bug」根因）** ⭐⭐⭐⭐⭐
    ///   **URL 后缀（`AnalyzeUrl` 后合，最明确）＞ 源级 header（源方自己算的，权威）＞ 登录头槽（宿主兜底）＞ UA 缺省**
    ///   ⇒ 以前登录头槽【**最后**合】⇒ 槽里的**旧值**盖掉源方刚取到的**新 token**
    ///     ⇒ 请求带着旧 token ⇒ 站方回 **403**
    ///     ⇒ 而源方自己的面板仍显示「**Token:已就绪**」⇒ 看着像登录成功却读不到数据 ⭐⭐⭐
    ///   ⇒ 与 build435 已确立的规则一致：「URL 后缀明确给了鉴权头 ⇒ 凭据不许覆盖」⭐⭐⭐
    ///   ⇒ ⚠️ **登录头槽不再是「什么都吃」**：裸凭据形态**不注入**（没有头名 ⇒ 乱猜会把凭据发到错域名）
    ///     ⇒ 站方自己的 header JS 用 `source.getLoginHeader()` 取（那是唯一知道站方要什么头的地方）⭐⭐⭐
    func headerMap(hasLoginHeader: Bool) throws -> [String: String] {
        var map: [String: String] = [:]
        // ① 登录头槽【**先**】合 ⇒ 宿主的兜底底座（JSON 头表 / 头部行才变成请求头；裸凭据不注入）
        var slotNames: [String] = []
        if hasLoginHeader, let login = state.loginHeader {
            for (k, v) in LoginHeaderShape.headerMap(login) { map.setHeader(k, v); slotNames.append(k) }
        }
        // ② 源级 header【**后**】合 ⇒ 源方自己算出来的值【优先】（同名头以源方为准，大小写不敏感）
        var sourceNames: [String] = []
        if let header = source.header, !header.isBlank, !evaluatingHeader {
            var text = header
            if header.startsWith("@js:", ignoreCase: true) || header.startsWith("<js>", ignoreCase: true) {
                var script = String(header.dropFirst(4))
                if header.startsWith("<js>", ignoreCase: true), let end = script.range(of: "<", options: .backwards) {
                    script = String(script[..<end.lowerBound])
                }
                evaluatingHeader = true
                defer { evaluatingHeader = false }
                text = AnalyzeUrl.stringify(try evalSourceJS(script))
            }
            for (k, v) in LenientJSON.stringMap(text) ?? [:] { map.setHeader(k, v); sourceNames.append(k) }
        }
        // ③ UA 缺省（源方没给、槽也没给 ⇒ 用宿主的默认 UA）
        if !map.keys.contains(where: { $0.caseInsensitiveCompare("User-Agent") == .orderedSame }) {
            map["User-Agent"] = env.userAgent
        }
        // ⭐⭐⭐ **碰撞告警**：槽里的同名头被源方盖掉了 ⇒ 若站方回 403 ⇒ 先怀疑「槽里是旧值」⭐⭐⭐
        if !slotNames.isEmpty, !sourceNames.isEmpty, !didLogSlotCollision {
            if let hit = slotNames.first(where: { s in
                sourceNames.contains { $0.caseInsensitiveCompare(s) == .orderedSame }
            }) {
                didLogSlotCollision = true   // ⭐⭐⭐ **每次 op 只说一次**（一个 op 可能发多个请求 ⇒ 别刷屏）⭐⭐⭐
                env.log(source.key,
                        "⚠️ [登录头] 登录头槽里的「\(hit)」被源级 header 盖掉了（源方的值优先）"
                        + "⇒ 若站方回 403 ⇒ 多半是槽里存着**旧值** ⇒ 重新登录 / 换 token 后再看")
            }
        }
        return map
    }

    // MARK: - 登录

    func runLogin() throws {
        guard let loginJs = source.loginJs, !loginJs.isBlank else { return }
        let js = loginJs + "\nif(typeof login=='function'){login.apply(this);}else{throw('Function login not implements!!!')}"
        _ = try withLoginExtensions { try evalSourceJS(js) }
    }

    /// ⭐⭐⭐⭐⭐ **宽松版登录脚本**（给「没有登录界面（loginUi 为空）」的源用 · 2026-12-04 用户实证）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 与 `runLogin()` 的唯一差别：**没有 `login` 函数时也不抛**
    ///   · `runLogin()` 会 `throw('Function login not implements!!!')`
    ///   · 而「登录 = 打开网页」的源，`loginUrl` 里往往只有一行 `java.startBrowser(...)`
    ///     ⇒ 会被那个 throw 误伤 ⇒ **什么都弹不出来** ⭐⭐⭐
    ///   · 这里：脚本照跑（`java.startBrowser` 就会弹内置浏览器），`login()` 有就调、没有就算
    /// ⚠️ **纯 URL 的 loginUrl 不要走这里**（当 JS 跑会语法错）⇒ 宿主直接开浏览器
    func runLoginScript() throws {
        guard let loginJs = source.loginJs, !loginJs.isBlank else { return }
        let js = loginJs + "\nif(typeof login=='function'){login.apply(this);}"
        _ = try withLoginExtensions { try evalSourceJS(js) }
    }

    /// `source.getLoginInfoMap()`：未保存时取登录界面非按钮控件的默认值并保存（Legado `BaseSource.getLoginInfoMap`），
    /// 生成默认值的脚本里再次读取时返回空表
    func loginInfoMap() -> [String: Any] {
        if let info = state.loginInfo { return LenientJSON.object(info) ?? [:] }
        guard let ui = source.loginUi, !ui.isBlank, !derivingLoginInfo else { return [:] }
        derivingLoginInfo = true
        defer { derivingLoginInfo = false }
        var text = ui
        if let js = SourceDescriptor.inlineJs(ui) {
            var bindings = JSBindings(host: nil)
            bindings.baseUrl = source.key
            bindings.result = JavaMap([:])
            do {
                text = AnalyzeUrl.stringify(try evalJS((source.loginJs ?? "") + "\n" + js, bindings: bindings))
            } catch {
                env.log(source.key, "loginUi 脚本出错：\(error)")
                return [:]
            }
        }
        var map: [String: String] = [:]
        for row in WebBook.parseLoginRows(text) where row.type != .button {
            map[row.name] = row.defaultValue ?? ""
        }
        if !map.isEmpty { state.loginInfo = LenientJSON.serialize(map) }
        return map
    }

    /// 登录界面按钮：执行 `loginJs + action`，表单数据绑定为 `result`
    func runLoginAction(_ action: String, formData: [String: String]) throws {
        let loginJs = source.loginJs ?? ""
        _ = try withLoginExtensions { try evalSourceJS(loginJs + "\n" + action, result: JavaMap(formData)) }
    }

    // MARK: - 网络（供 java.* 使用）

    /// ⭐⭐⭐⭐⭐ **\`java.ajax\`（站方 exploreUrl / 登录脚本里最常用的取数口）**（2026-12-04 真机实证）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **原来这里有两处「静默」**（真机「切到漫画/听书/视频只剩 1 个分类」的根因链）：
    ///   ① **非 2xx 不记日志**：站方 503 / 401 时响应体被原样返回 ⇒ 站方 \`JSON.parse\` 炸
    ///      ⇒ 站方自己的 \`catch\` 吞掉 ⇒ \`style_list\` 空 ⇒ 只剩「个人中心」
    ///      ⇒ 用户只看到「只解析出 1 个分类」，**分不清站方没开发 / 站方挂了 / 我们坏了** ⭐⭐⭐
    ///   ② **站方抽风不自愈**：503 / 网络抖动直接交白卷（App 自己的注释就记过 503 实证）
    ///
    /// ⇒ 现在：**非 2xx 记一条日志**（状态码 + 响应体开头；**不记请求头** ⇒ 不落凭据）
    ///   + **只对 GET 的失败再试一次**（4xx 不重试；POST 不重试 ⇒ 不重复副作用）⭐⭐⭐
    /// ⚠️ **返回值语义不变**：失败仍返回字符串（与柴阅一致 ⇒ 站方脚本行为不变）
    func ajax(_ url: String, host: JSAnalyzerHost?) -> String {
        let maxAttempts = 2
        var lastMessage = ""
        for attempt in 1...maxAttempts {
            var isGET = false
            do {
                let analyzeUrl = try AnalyzeUrl(url, session: self, ruleData: host?.hostRuleData)
                isGET = analyzeUrl.isGET
                let res = try analyzeUrl.getStrResponse()
                if res.status >= 400 {
                    let head = res.body().prefix(160).replacingOccurrences(of: "\n", with: " ")
                    env.log(source.key, "ajax(\(url)) HTTP \(res.status)（第\(attempt)次）：\(head)")
                    if res.status >= 500, isGET, attempt < maxAttempts, !isCancelled {
                        Thread.sleep(forTimeInterval: 0.5)
                        continue
                    }
                }
                return res.body()
            } catch {
                lastMessage = "\(error)"
                env.log(source.key, "ajax(\(url)) error（第\(attempt)次）：\(error)")
                // 【build933】超时不重试：同一条死线再等一轮只会翻倍等待（8s→16.5s），
                // 换线由站方脚本自己的探针循环负责（NovelHub /discovestyle 8 线兜底）。
                if case RuleError.timeout = error { return lastMessage }
                if isGET, attempt < maxAttempts, !isCancelled {
                    Thread.sleep(forTimeInterval: 0.5)
                    continue
                }
            }
        }
        return lastMessage
    }

    func connect(_ url: String, header: String?, host: JSAnalyzerHost?) -> JSResponse {
        let headers = header.flatMap { LenientJSON.stringMap($0) }
        do {
            let analyzeUrl = try AnalyzeUrl(url, session: self, ruleData: host?.hostRuleData, headerMapF: headers)
            return try analyzeUrl.getStrResponse()
        } catch {
            env.log(source.key, "connect(\(url)) error: \(error)")
            return JSResponse(url: url, body: "\(error)", status: 500)
        }
    }

    /// `java.get/post/head`：不带书源请求头、不跟随重定向，4xx/5xx 抛出异常（与 Jsoup 一致）
    func rawRequest(method: String, url: String, body: String?, headers: [String: String], timeout: Int?) throws -> JSResponse {
        try checkCancelled()
        var request = HTTPRequest(url: url, method: method, headers: headers, body: body.map { Data($0.utf8) },
                                  timeout: timeout.map { Double($0) / 1000 } ?? env.requestTimeout, followRedirects: false)
        if !headers.keys.contains(where: { $0.caseInsensitiveCompare("User-Agent") == .orderedSame }) {
            request.headers["User-Agent"] = env.userAgent
        }
        if method == "POST", !headers.keys.contains(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
            request.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        }
        try RateLimiter.shared.acquire(key: source.key, rate: source.concurrentRate, isCancelled: { self.isCancelled })
        defer { RateLimiter.shared.release(key: source.key, rate: source.concurrentRate) }
        let res = try env.http.send(request)
        // ⭐⭐⭐⭐⭐ 同上：去掉 enabledCookieJar 这道门（2026-12-04）⭐⭐⭐⭐⭐
        if !res.setCookies.isEmpty {
            env.cookies.replaceCookie(url: url, cookie: res.setCookies.joined(separator: "; "))
        }
        if res.statusCode >= 400 {
            throw RuleError.network("HTTP error fetching URL. Status=\(res.statusCode), URL=[\(url)]")
        }
        let text = Charsets.decode(res.body, contentType: res.header("Content-Type"))
        return JSResponse(url: res.url, body: text, status: res.statusCode, headers: res.headers)
    }

    func fetchText(url: String) throws -> String {
        try AnalyzeUrl(url, session: self).getStrResponse().body()
    }

    /// 下载并缓存文本（`java.cacheFile`/`java.importScript`）
    func cacheFile(url: String, saveTime: Int) throws -> String {
        let key = "cacheFile_" + String(Hex.encode(Digests.digest("MD5", Data(url.utf8)) ?? Data()).dropFirst(8).prefix(16))
        if let cached = env.cache.get(key), !cached.isEmpty { return cached }
        let text = try fetchText(url: url)
        if !text.isEmpty { env.cache.put(key, text, saveTime: saveTime) }
        return text
    }
}

/// 以 Java Map 形式传入 JS 的字典（支持 `get`/`put` 等方法与下标访问）
struct JavaMap {
    let dict: [String: Any]
    init(_ dict: [String: Any]) { self.dict = dict }
}
