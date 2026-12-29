// ⭐⭐⭐⭐⭐ **与上游的 diff**（build 1064 · 2026-12-30 · 搬 Leaflow 的诊断）⭐⭐⭐
//   ① `jsLogger` / `setJSLogger` / `jsLog`：JS 控制台（console.* / java.log）输出单独回调
//      ⇒ 宿主「JS 控制台」面板只收脚本输出（引擎内部日志仍走 `logger`）
import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// ⭐⭐⭐⭐⭐ 一条带安全网信息的兼容规则（宿主 → 引擎）
public struct SourceCompatRule: Sendable {
    /// 条目 id（单条禁用 / 灰度都靠它）
    public var id: String
    /// 精确匹配的书源地址（空 = 不按 url 匹配）
    public var url: String
    /// 书源名包含（空 = 不按名字匹配）
    public var nameContains: String
    /// 在书源 jsLib 之前执行的脚本
    public var pre: String
    /// 在书源 jsLib 之后执行的脚本
    public var post: String
    /// 远端总开关
    public var enabled: Bool
    /// 灰度比例（0-100）
    public var percent: Int

    public init(id: String = "", url: String, nameContains: String = "", pre: String, post: String,
                enabled: Bool = true, percent: Int = 100) {
        self.id = id
        self.url = url
        self.nameContains = nameContains
        self.pre = pre
        self.post = post
        self.enabled = enabled
        self.percent = percent
    }
}

/// 规则引擎运行所需的全局依赖，App 内共享一个实例
public final class SourceEnvironment: @unchecked Sendable {
    public let http: HTTPTransport
    /// `java.webSocket` 使用
    public let webSocket: WebSocketTransport
    public let store: KeyValueStore
    public let cookies: CookieStore
    public let cache: CacheStore
    /// 持久化的设备标识（书源通过 `java.deviceID()` 读取，部分书源据此限制设备数）
    public let deviceID: String
    /// 16 位十六进制，兼作登录信息的加密密钥（与 Legado 一致）
    public let androidID: String
    public var userAgent: String
    public var webViewUserAgent: String
    public var requestTimeout: TimeInterval = 30

    private let lock = NSLock()
    private weak var uiDelegate: SourceUIDelegate?
    private let headless = HeadlessSourceUI()
    private var logger: (@Sendable (String, String) -> Void)?
    /// ⭐ build 1064：JS 控制台（console.* / java.log）输出（与引擎内部日志分开送）
    private var jsLogger: (@Sendable (String, String) -> Void)?
    private var eventHandler: (@Sendable (SourceEvent) -> Void)?
    private var loginHandler: (@Sendable (String) -> Void)?

    public static let defaultUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    public convenience init(http: HTTPTransport = URLSessionTransport(), store: KeyValueStore,
                            deviceID: String? = nil, userAgent: String = SourceEnvironment.defaultUserAgent) {
        self.init(http: http, webSocket: URLSessionWebSocketTransport(), store: store, deviceID: deviceID, userAgent: userAgent)
    }

    /// ⭐⭐⭐⭐⭐ **androidID（登录信息加密密钥）可注入**（2026-11-21 移植补丁）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么加这个参数**：原实现用 `CryptoKit` 算 SHA256 ⇒ **Linux 沙盒编不到** ⭐⭐⭐
    ///   ⇒ 整个 `SourceEnvironment` 编不到 ⇒ **沙盒门禁全废**（当天没被验过都不知道）⭐⭐⭐
    ///   ⇒ 正解：**宿主（App 层，Apple 平台）自己算好传进来** ⇒ 引擎包不依赖 CryptoKit ⭐⭐⭐
    ///   ⇒ ⚠️ **必须与 Apple 端算法一致**（否则登录信息解不开）⇒ 由宿主保证 ⇒ 门禁另验 ⭐⭐⭐
    public init(http: HTTPTransport = URLSessionTransport(), webSocket: WebSocketTransport, store: KeyValueStore,
                deviceID: String? = nil, userAgent: String = SourceEnvironment.defaultUserAgent,
                androidID: String? = nil) {
        self.http = http
        self.webSocket = webSocket
        self.store = store
        cookies = CookieStore(store: store)
        cache = CacheStore(store: store)
        let id: String
        if let deviceID, !deviceID.isEmpty {
            id = deviceID
        } else if let saved = store.string(forKey: "__deviceID"), !saved.isEmpty {
            id = saved
        } else {
            id = UUID().uuidString
            store.set(id, forKey: "__deviceID")
        }
        self.deviceID = id
        #if canImport(CryptoKit)
        self.androidID = androidID ?? String(Hex.encode(Data(SHA256.hash(data: Data(id.utf8)))).prefix(16))
        #else
        // ⭐⭐⭐ **非 Apple 平台**：宿主若没注入就退化为 deviceID 本身 ⭐⭐⭐
        //   ⚠️ **仅供 Linux 沙盒编译/门禁**（真机永远是 Apple 端 ⇒ CryptoKit 路径）⭐⭐⭐
        self.androidID = androidID ?? String(id.prefix(16))
        #endif
        self.userAgent = userAgent
        webViewUserAgent = userAgent
    }

    // MARK: - 适配规则库（热更新）

    /// 引擎 JS 预置层：JSPrelude 之后、书源 jsLib 之前（pre）/ 之后（post）执行的脚本。
    /// 来源：App 启动时拉远端规则库（sources/qireaderlite-compat.json）⇒ 不用发新包就能补引擎没模拟的 JS API。
    struct SourceCompatScripts: Sendable {
        var pre: String?
        var post: String?
    }

    struct SourceCompatEntry: Sendable {
        var id: String
        var url: String
        var nameContains: String
        var pre: String
        var post: String
        /// 远端总开关（false ⇒ 这条一律不生效）
        var enabled: Bool
        /// 灰度比例（0-100）：命中分桶的源才生效
        var percent: Int
    }

    struct SourceCompatLibrary: Sendable {
        var globalPre: String = ""
        var globalPost: String = ""
        var entries: [SourceCompatEntry] = []
        /// 用户单条禁用的条目 id
        var disabledEntryIDs: Set<String> = []
        /// 用户整体关掉规则库的书源地址
        var disabledSourceURLs: Set<String> = []

        func scripts(forURL url: String, name: String) -> SourceCompatScripts {
            var preParts: [String] = []
            var postParts: [String] = []
            // ⭐⭐⭐⭐⭐ **按源开关**：用户把这个源的规则库整个关了 ⇒ 连通用脚本也不给
            if disabledSourceURLs.contains(url) {
                return SourceCompatScripts(pre: nil, post: nil)
            }
            if !globalPre.trimmedWhitespace.isEmpty { preParts.append(globalPre) }
            if !globalPost.trimmedWhitespace.isEmpty { postParts.append(globalPost) }
            for e in entries {
                let hit = (!e.url.isEmpty && e.url == url) || (!e.nameContains.isEmpty && name.contains(e.nameContains))
                guard hit else { continue }
                if !e.enabled { continue }                                            // 远端总开关
                if disabledEntryIDs.contains(e.id) { continue }                     // 单条禁用
                if !ChaiyueCompatGray.hit(id: e.id, url: url, percent: e.percent) { continue }  // 灰度
                if !e.pre.trimmedWhitespace.isEmpty { preParts.append(e.pre) }
                if !e.post.trimmedWhitespace.isEmpty { postParts.append(e.post) }
            }
            return SourceCompatScripts(pre: preParts.isEmpty ? nil : preParts.joined(separator: "\n;\n"),
                                       post: postParts.isEmpty ? nil : postParts.joined(separator: "\n;\n"))
        }
    }

    private var compatLibraryStorage = SourceCompatLibrary()

    var compatLibrary: SourceCompatLibrary {
        get { lock.withLock { compatLibraryStorage } }
        set { lock.withLock { compatLibraryStorage = newValue } }
    }

    /// 宿主设置「适配规则库」（热更新）：globalPre/globalPost 对所有源生效；rules 按 url 精确 / nameContains 匹配
    public func setCompatLibrary(globalPre: String = "", globalPost: String = "",
                                 rules: [(url: String, nameContains: String, pre: String, post: String)] = []) {
        let entries = rules.map {
            SourceCompatEntry(id: "", url: $0.url.trimmingCharacters(in: .whitespacesAndNewlines),
                              nameContains: $0.nameContains.trimmingCharacters(in: .whitespacesAndNewlines),
                              pre: $0.pre, post: $0.post, enabled: true, percent: 100)
        }
        compatLibrary = SourceCompatLibrary(globalPre: globalPre, globalPost: globalPost, entries: entries)
    }

    /// ⭐⭐⭐⭐⭐ **带安全网信息的规则库**（2026-12-25 用户：「热更新与规则的安全网 1-4」）
    ///   · `disabledEntryIDs` = 用户单条禁用；`disabledSourceURLs` = 用户按源整体关闭
    ///   · `percent` = 灰度比例（引擎侧按 (id+源地址) 分桶 ⇒ 同一源永远同一桶）
    public func setCompatLibrary(globalPre: String = "", globalPost: String = "",
                                 rules: [SourceCompatRule],
                                 disabledEntryIDs: Set<String> = [],
                                 disabledSourceURLs: Set<String> = []) {
        let entries = rules.map {
            SourceCompatEntry(id: $0.id, url: $0.url.trimmingCharacters(in: .whitespacesAndNewlines),
                              nameContains: $0.nameContains.trimmingCharacters(in: .whitespacesAndNewlines),
                              pre: $0.pre, post: $0.post,
                              enabled: $0.enabled, percent: $0.percent)
        }
        compatLibrary = SourceCompatLibrary(globalPre: globalPre, globalPost: globalPost, entries: entries,
                                           disabledEntryIDs: disabledEntryIDs,
                                           disabledSourceURLs: disabledSourceURLs)
    }

    func compatScripts(forURL url: String, name: String) -> SourceCompatScripts {
        compatLibrary.scripts(forURL: url, name: name)
    }

    public var ui: SourceUIDelegate {
        lock.withLock { uiDelegate } ?? headless
    }

    public func setUIDelegate(_ delegate: SourceUIDelegate?) {
        lock.withLock { uiDelegate = delegate }
    }

    /// 书源日志（`java.log`、解析错误）
    public func setLogger(_ logger: (@Sendable (_ sourceKey: String, _ message: String) -> Void)?) {
        lock.withLock { self.logger = logger }
    }

    public func setEventHandler(_ handler: (@Sendable (SourceEvent) -> Void)?) {
        lock.withLock { eventHandler = handler }
    }

    func log(_ sourceKey: String, _ message: String) {
        lock.withLock { logger }?(sourceKey, message)
    }

    /// ⭐ build 1064：JS 控制台输出回调（`console.*` / `java.log`）
    public func setJSLogger(_ logger: (@Sendable (_ sourceKey: String, _ message: String) -> Void)?) {
        lock.withLock { self.jsLogger = logger }
    }

    /// ⭐ build 1064：`console.log` / `java.log` 走这里 —— 既进 JS 控制台，也照旧进引擎日志
    func jsLog(_ sourceKey: String, _ message: String) {
        lock.withLock { jsLogger }?(sourceKey, message)
        log(sourceKey, message)
    }

    func notify(_ event: SourceEvent) {
        lock.withLock { eventHandler }?(event)
    }

    // MARK: - 登录状态

    /// 书源登录状态（登录信息、登录头、登录时写入的 Cookie）变化时回调，参数为书源 key
    public func setLoginChangeHandler(_ handler: (@Sendable (_ sourceKey: String) -> Void)?) {
        lock.withLock { loginHandler = handler }
    }

    /// 书源登录状态的版本标记，每次变化都会换新；依赖登录状态的缓存（如 JS 生成的发现页分类）据此判断是否过期
    public func loginStamp(_ sourceKey: String) -> String {
        store.string(forKey: "loginStamp_" + sourceKey) ?? ""
    }

    /// 标记书源登录状态已变化：换新版本标记并通知各入口刷新
    public func sourceLoginDidChange(_ sourceKey: String) {
        store.set(UUID().uuidString, forKey: "loginStamp_" + sourceKey)
        lock.withLock { loginHandler }?(sourceKey)
    }
}
