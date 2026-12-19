#if canImport(WebKit) && !os(Linux)
import Foundation
import ChaiyueEngine
import WebKit

/// 打开浏览器页面的参数
public struct BrowserRequest: Sendable, Equatable {
    public enum Style: Sendable, Equatable {
        /// 全屏页面（`java.startBrowser`/`startBrowserAwait`：登录、人机验证）
        case page
        /// 浮层（`java.showBrowser`/`showReadingBrowser`：段评等），附带书源传入的配置 JSON
        case sheet(optionsJSON: String?)
    }

    public var url: String
    public var title: String
    public var html: String?
    public var js: String?
    public var sourceKey: String
    public var style: Style
    /// 书源在等待页面关闭后的结果（startBrowserAwait），界面需要提供明确的完成操作
    public var waitsForResult: Bool
    public var userAgent: String
    /// ⭐⭐⭐ **【改造】书源请求头（含登录头）**（2026-12-17 段评「弹窗加载不了」）⭐⭐⭐
    ///   界面层把它放进首次加载的 URLRequest（评论页要 Authorization 这类书源头）⭐⭐⭐
    public var headers: [String: String] = [:]
    /// ⭐⭐⭐ 【build926 诊断】归一前的原始地址（loadableURL 之前）⇒ 白屏时能区分「站方/解析给的就是空」还是「归一弄空」⭐⭐⭐
    public var originalURL: String = ""
}

/// 需要用户参与的交互，由界面层实现。回调必须且只调用一次
///
/// ⭐⭐⭐⭐⭐ **【改造】回调显式标 `@Sendable`**（2026-11-26 · 柴阅阅读器整包 vendor）⭐⭐⭐⭐⭐
///   柴阅上游两个 target（`ReaderPlatform` 包 + `App` app target）**都是 Swift 6**
///   ⇒ `@MainActor (…) -> Void` 在两边**推断一致** ⇒ 直接照搬就能编过。
///   而我们这边：`ChaiyueEngine` 钉 **v5**（引擎侧按 Swift 5 写）、`ChaiyueReader` 是 **v6**
///   ⇒ 同一个 `@MainActor (…) -> Void` 在 v5 里**不是 Sendable**、在 v6 里**是 Sendable**
///   ⇒ 实现方与协议要求的「函数类型的 sendability」对不上 ⇒ 编译报
///   `sendability of function types … does not match requirement`（本地已复现并验证修法）⭐⭐⭐
///   ⇒ 修法：**两侧都显式写 `@Sendable`** ⇒ 两边的类型逐字相同 ⇒ 不再依赖语言模式的推断 ⭐⭐⭐
@MainActor
public protocol SourceInteractionPresenter: AnyObject {
    /// 打开浏览器页面；页面关闭时回调关闭时的地址与页面源码，取不到时传 nil
    func presentBrowser(_ request: BrowserRequest, completion: @escaping @MainActor @Sendable (BrowserResult?) -> Void)
    /// 显示验证码图片并等待输入，取消时传 nil
    func presentVerificationCode(imageURL: String, sourceKey: String, completion: @escaping @MainActor @Sendable (String?) -> Void)
    /// `java.copyText`
    func copyText(_ text: String)
    /// 非网页地址（如 `qdreader://`）交给系统打开，打不开时静默
    func openExternalURL(_ url: URL)
    /// 全屏播放视频，`url` 可带 `,{headers}` 选项
    func presentVideoPlayer(url: String, title: String?, sourceKey: String)
}

public extension SourceInteractionPresenter {
    func copyText(_ text: String) {}
    func openExternalURL(_ url: URL) {}
    func presentVideoPlayer(url: String, title: String?, sourceKey: String) {}
}

/// 规则引擎的界面能力实现。引擎在自己的工作线程上调用：
/// 渲染、等待浏览器关闭、验证码这三类在主线程执行并阻塞工作线程等待结果；打开浏览器、toast 不阻塞
public final class PlatformSourceUI: SourceUIDelegate, @unchecked Sendable {
    private let environment: SourceEnvironment
    private let lock = NSLock()
    private var toastHandler: (@Sendable (String, Bool) -> Void)?
    private var timeout: TimeInterval = 90

    @MainActor public weak var presenter: (any SourceInteractionPresenter)?
    /// WebView 数据存储，为空时使用 `WKWebsiteDataStore.default()`（与界面层的浏览器页共享登录态）
    @MainActor public var dataStore: WKWebsiteDataStore?

    public init(environment: SourceEnvironment) {
        self.environment = environment
    }

    public var onToast: (@Sendable (_ message: String, _ long: Bool) -> Void)? {
        get { lock.withLock { toastHandler } }
        set { lock.withLock { toastHandler = newValue } }
    }

    /// 后台渲染的最长等待时间（秒）
    public var renderTimeout: TimeInterval {
        get { lock.withLock { timeout } }
        set { lock.withLock { timeout = newValue } }
    }

    // MARK: - SourceUIDelegate

    public func toast(_ message: String, long: Bool) {
        onToast?(message, long)
    }

    public func renderWebView(_ request: WebViewRequest) throws -> String {
        let environment = environment
        let timeout = renderTimeout
        return try waitOnMain(timeout: timeout + 5) { [self] finish in
            WebViewRenderer.render(request, environment: environment, timeout: .seconds(timeout), dataStore: dataStore,
                                   completion: finish)
        }
    }

    public func startBrowser(url: String, title: String, html: String?, sourceKey: String) {
        startBrowser(url: url, title: title, html: html, sourceKey: sourceKey, headers: [:])
    }

    /// ⭐⭐⭐ **【改造】带书源请求头**（2026-12-17 段评「弹窗加载不了」）⭐⭐⭐
    public func startBrowser(url: String, title: String, html: String?, sourceKey: String, headers: [String: String]) {
        let request = makeRequest(url: url, title: title, html: html, js: nil, sourceKey: sourceKey, style: .page, waits: false,
                                  headers: headers)
        Task { @MainActor in present(request) { _ in } }
    }

    public func showBrowser(_ sheet: BrowserSheet) {
        let request = makeRequest(url: sheet.url, title: sheet.title ?? "", html: sheet.html, js: sheet.js,
                                  sourceKey: sheet.sourceKey, style: .sheet(optionsJSON: sheet.optionsJSON), waits: false,
                                  headers: sheet.headers)
        Task { @MainActor in present(request) { _ in } }
    }

    public func startBrowserAwait(url: String, title: String, html: String?, sourceKey: String) throws -> BrowserResult {
        let request = makeRequest(url: url, title: title, html: html, js: nil, sourceKey: sourceKey, style: .page, waits: true)
        return try waitOnMain(timeout: nil) { [self] finish in
            guard presenter != nil else {
                finish(.failure(RuleError.message("当前界面无法打开浏览器：\(url)")))
                return
            }
            present(request) { result in
                finish(.success(result ?? BrowserResult(url: url, body: "")))
            }
        }
    }

    public func copyText(_ text: String) {
        guard !text.isEmpty else { return }
        Task { @MainActor in presenter?.copyText(text) }
    }

    /// 网页用内置浏览器；mimeType 为音视频时用播放器；其它 scheme 交给系统
    public func openURL(_ url: String, mimeType: String?, sourceKey: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let mime = mimeType?.lowercased(), mime.hasPrefix("video/") || mime.hasPrefix("audio/") {
            openVideoPlayer(url: trimmed, title: nil, floating: false, sourceKey: sourceKey)
            return
        }
        guard let link = URL(string: trimmed), let scheme = link.scheme?.lowercased() else { return }
        if scheme == "http" || scheme == "https" {
            startBrowser(url: trimmed, title: "", html: nil, sourceKey: sourceKey)
        } else {
            Task { @MainActor in presenter?.openExternalURL(link) }
        }
    }

    public func openVideoPlayer(url: String, title: String?, floating: Bool, sourceKey: String) {
        guard !url.isEmpty else { return }
        Task { @MainActor in presenter?.presentVideoPlayer(url: url, title: title, sourceKey: sourceKey) }
    }

    public func verificationCode(imageURL: String, sourceKey: String) throws -> String {
        try waitOnMain(timeout: nil) { [self] finish in
            guard let presenter else {
                finish(.failure(RuleError.message("当前界面无法输入验证码")))
                return
            }
            presenter.presentVerificationCode(imageURL: imageURL, sourceKey: sourceKey) { code in
                if let code, !code.isEmpty {
                    finish(.success(code))
                } else {
                    finish(.failure(RuleError.message("已取消输入验证码")))
                }
            }
        }
    }

    // MARK: - 内部

    private func makeRequest(url: String, title: String, html: String?, js: String?, sourceKey: String,
                             style: BrowserRequest.Style, waits: Bool, headers: [String: String] = [:]) -> BrowserRequest {
        // ⭐⭐⭐ **【改造】地址先归一**（2026-12-17 段评「弹窗加载不了」）⭐⭐⭐
        //   ① 书源地址常带 Legado 的 `,{选项}` ⇒ WKWebView 会把选项当地址的一部分 ⇒ 404/打不开 ⭐⭐⭐
        //   ② 地址里有中文/空格等未转义字符 ⇒ URL(string:) 直接 nil ⇒ 弹窗白屏 ⭐⭐⭐
        //   ⇒ 先剥选项、再做百分号编码兜底 ⇒ cookie 同步（push/pull）也用这个干净地址 ⭐⭐⭐
        let address = Self.loadableURL(url)
        // ⭐⭐⭐ 【改造·移植 Leaflow】首次导航直接把引擎 Cookie 写进请求头（2026-12-17「nove 段评还是加载不出来」）⭐⭐⭐
        //   Leaflow 的 InteractiveBrowserWebView：「关键：直接在 URLRequest 上设置 Cookie 头，并在 cookieStore 写完后再 load」。
        //   旧版只靠 CookieSync.push 往 WK cookie 罐写——setCookie 是异步的，WKWebView 首帧请求可能赶在写入生效前发出
        //   ⇒ 评论页（fanqie_comment/get_para_review）拿不到站方会话 cookie ⇒ 页面骨架在、评论数据加载不出。
        //   这里把引擎 cookie jar 里该地址的 Cookie 直接合并进首次 URLRequest 头 ⇒ 首帧就带登录态，不依赖罐的时序 ⭐⭐⭐
        var navHeaders = Self.browserHeaders(headers)
        let engineCookie = environment.cookies.getCookie(url: address)
        if !engineCookie.isEmpty {
            navHeaders["Cookie"] = Self.mergeCookie(navHeaders["Cookie"], engineCookie)
        }
        var request = BrowserRequest(url: address, title: title, html: html, js: js, sourceKey: sourceKey, style: style,
                                     waitsForResult: waits, userAgent: environment.webViewUserAgent, headers: navHeaders)
        request.originalURL = url
        return request
    }

    /// 【改造·移植 Leaflow】合并两段 Cookie 头（同名以先出现的为准，去重；对应 CookiePersistenceService.mergeCookieStrings）
    static func mergeCookie(_ a: String?, _ b: String) -> String {
        var seen: Set<String> = []
        var pairs: [String] = []
        for chunk in [a ?? "", b] {
            for pair in chunk.split(separator: ";") {
                let trimmed = pair.trimmingCharacters(in: .whitespaces)
                guard let name = trimmed.split(separator: "=", maxSplits: 1).first.map(String.init), !name.isEmpty else { continue }
                if seen.insert(name).inserted { pairs.append(trimmed) }
            }
        }
        return pairs.joined(separator: "; ")
    }

    /// ⭐⭐⭐ **【改造】浏览器导航头净化**（2026-12-17 真机「nove 段评能点开但是加载不了」）⭐⭐⭐
    ///   908 把书源 headerMap 原样塞进 WKWebView 首次请求 ⇒ NovelHub 源级 header 无条件带
    ///   `X-Requested-With: XMLHttpRequest`（全本小说防盗链用）+ `timeout/version/X-device/X-User-Agent`
    ///   这些 ajax/控制键。站方实锤（源里 nhOpenLogin 注释）：**带 XHR 头返回 JSON 壳页而非 HTML**
    ///   ⇒ 评论页弹窗白屏/加载不了。浏览器导航要像真浏览器 ⇒ 剥掉 ajax 专用头与非 HTTP 控制键，
    ///   保留 Authorization / Cookie / Referer / User-Agent 这类真正有用的登录头 ⭐⭐⭐
    static func browserHeaders(_ headers: [String: String]) -> [String: String] {
        let drop: Set<String> = ["x-requested-with", "timeout", "version", "x-device", "x-user-agent"]
        return headers.filter { !drop.contains($0.key.lowercased()) }
    }

    /// 【改造】浏览器可加载的地址：剥 `,{选项}` + 百分号编码兜底（见 makeRequest 注释）
    static func loadableURL(_ url: String) -> String {
        var address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let option = address.range(of: #",\s*\{"#, options: .regularExpression) {
            let stripped = String(address[..<option.lowerBound])
            // ⭐⭐⭐ 【build926】剥选项不许剥成空串（空串 ⇒ URL(string:)=nil ⇒ 浮层静默白屏）⭐⭐⭐
            if !stripped.isEmpty { address = stripped }
        }
        // ⭐⭐⭐ 【改造·段评白屏根修】非 ASCII 字符【无条件】百分号编码（2026-12-18 大灰狼 svip_QQ阅读段评全白）⭐⭐⭐
        //   评论页地址带中文 query（`…&source=svip_QQ阅读`，站方 ident 原样下发）⇒ WKWebView 加载裸非 ASCII 地址会失败 ⇒ 浮层全白。
        //   旧版只在 `URL(string:) == nil` 时才编码；iOS17+ 新 Foundation URL 解析器更宽松，裸中文地址可能返回非 nil ⇒
        //   编码兜底【不触发】⇒ 裸中文一路塞进 URLRequest ⇒ WKWebView 加载失败 ⇒ 白屏（curl 同地址正常 ⇒ 纯客户端编码问题）⭐⭐⭐
        //   ⇒ 不再依赖 URL(string:) 的版本相关宽松度：逐字符把【URL 非法字符】（非 ASCII/空格/{}|^ 等）按 UTF-8 百分号编码，
        //     保留已有 %XX 转义与 URL 结构（reserved/unreserved/%/# 不动）⇒ 任何系统版本 WKWebView 都拿到干净 ASCII 地址 ⭐⭐⭐
        address = encodeInvalidURLCharacters(address)
        if URL(string: address) == nil {
            address = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? address
        }
        return address
    }

    /// 把 URL 里【非法字符】按 UTF-8 百分号编码；保留 reserved/unreserved 与已有 `%` 转义（不二次编码 %XX）。
    /// 纯函数、无系统版本依赖 ⇒ 门禁可直接对拍（中文 query / 已有 %XX / 空格 / fragment 都不许漂）。
    static func encodeInvalidURLCharacters(_ url: String) -> String {
        // RFC 3986 unreserved + reserved + `%`（保留既有转义）+ `#`（fragment 分隔）
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~:/?#[]@!$&'()*+,;=%")
        let chars = Array(url)
        var out = ""
        out.reserveCapacity(url.utf8.count)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "%" {
                // ⭐⭐⭐ 【build925】只保留合法 %XX 转义；裸 %（后不跟两位十六进制）编码成 %25 ⭐⭐⭐
                //   裸 % 会让 URL(string:) 返回 nil ⇒ 浮层 load 静默不加载 ⇒ 白屏（924 仍白屏的候选根因）⭐⭐⭐
                if i + 2 < chars.count, chars[i + 1].isHexDigit, chars[i + 2].isHexDigit {
                    out.append(ch); out.append(chars[i + 1]); out.append(chars[i + 2])
                    i += 3
                } else {
                    out += "%25"
                    i += 1
                }
                continue
            }
            if ch.isASCII, allowed.contains(ch) {
                out.append(ch)
            } else {
                for byte in String(ch).utf8 {
                    out += String(format: "%%%02X", byte)
                }
            }
            i += 1
        }
        return out
    }

    /// 打开前写入引擎 Cookie，关闭后把页面里的 Cookie（如登录态）合并回引擎
    @MainActor
    private func present(_ request: BrowserRequest, completion: @escaping @MainActor (BrowserResult?) -> Void) {
        guard let presenter else {
            completion(nil)
            return
        }
        let cookies = environment.cookies
        let sourceKey = request.sourceKey
        let notify = environment
        let store = (dataStore ?? .default()).httpCookieStore
        Task { @MainActor in
            await CookieSync.push(request.url, from: cookies, to: store)
            presenter.presentBrowser(request) { result in
                Task { @MainActor in
                    let before = cookies.digest()
                    await CookieSync.pull(result?.url ?? request.url, into: cookies, key: sourceKey, from: store)
                    await CookieSync.pullAll(into: cookies, from: store)
                    if cookies.digest() != before { notify.sourceLoginDidChange(sourceKey) }
                    completion(result)
                }
            }
        }
    }

    /// 在主线程启动界面流程，阻塞当前工作线程直到拿到结果
    private func waitOnMain<T: Sendable>(
        timeout: TimeInterval?,
        _ start: @escaping @MainActor (_ finish: @escaping @Sendable (Result<T, Error>) -> Void) -> Void
    ) throws -> T {
        if Thread.isMainThread {
            throw RuleError.message("界面交互不能在主线程同步等待")
        }
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox<T>()
        Task { @MainActor in
            start { result in
                if box.set(result) { semaphore.signal() }
            }
        }
        if let timeout {
            if semaphore.wait(timeout: .now() + timeout) == .timedOut {
                _ = box.set(.failure(RuleError.message("等待界面操作超时")))
            }
        } else {
            semaphore.wait()
        }
        guard let result = box.value else { throw RuleError.message("界面操作没有返回结果") }
        return try result.get()
    }
}

/// 只接受第一次写入的结果
final class ResultBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<T, Error>?

    var value: Result<T, Error>? { lock.withLock { stored } }

    func set(_ result: Result<T, Error>) -> Bool {
        lock.withLock {
            guard stored == nil else { return false }
            stored = result
            return true
        }
    }
}

#endif  // #if canImport(WebKit) && !os(Linux)
