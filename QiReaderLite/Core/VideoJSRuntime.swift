#if canImport(JavaScriptCore) && !os(Linux)
import Foundation
import JavaScriptCore
import CryptoKit
import CommonCrypto
import Compression
import Security

// ⭐⭐⭐ 影视来源的 JS 宿主（build 1027 · 合入 hongguo-android-cast 的 source-modules 契约）⭐⭐⭐
//
// 设计：
//   · 每个来源一份 **JSContext**（每次 invoke 都新开一个，跟原仓库 Java 侧一致 ⇒ 无脏状态）
//   · 宿主 API 名字/语义照原仓库 `SourceModuleRuntime.java` 的 hostFunction 表：
//       fetch/fetchText（**同步**网络：URLSession + 信号量）、parseHtml、parseUrl、resolveUrl、
//       cacheGet/cacheSet、loadState/saveState、utf8Encode/Decode、hexEncode/Decode、base64Encode/Decode、
//       md5/sha256、gzip/gunzip、randomBytes、aesCbcEncrypt/Decrypt、finishMedia/prepareWebMedia、
//       dramaId/chapterId、source、exclusive/reserve/retries/maxPages、preferredSite、log …
//   · ⚠️ JS 侧要的是 Uint8Array（模块里会 `.subarray()` / `.set()`）⇒ 用 prelude 里的
//       `__vHexToBytes/__vBytesToHex` 两个小函数在 JS 里构造/读取字节数组，
//       避开 Swift 侧对「类型化数组下标」的 API 依赖 ⭐（最稳的写法）

// MARK: - 错误

enum VideoSourceError: LocalizedError {
    case unknownSource
    case runtime
    case missingMethod(String, String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .unknownSource: return "这个影视来源不存在"
        case .runtime: return "影视来源运行时起不来"
        case .missingMethod(let name, let method): return "\(name) 没有「\(method)」这个能力"
        case .message(let text): return text
        }
    }
}

// MARK: - 一个来源的会话态（缓存 / 状态 / cookie）

final class VideoModuleSession {
    struct CacheEntry {
        let value: String
        let isJSON: Bool
        let until: Date?
    }

    var cache: [String: CacheEntry] = [:]
    var state: [String: String] = [:]
    /// host → "k=v; k2=v2"
    var cookies: [String: String] = [:]
    /// 最近一次成功抓取的非媒体地址的 origin（host.preferredSite）
    var preferred: String = ""
    private var cacheBytes = 0

    func cacheGet(_ key: String) -> CacheEntry? {
        guard let entry = cache[key] else { return nil }
        if let until = entry.until, until <= Date() {
            cache.removeValue(forKey: key)
            return nil
        }
        return entry
    }

    func cacheSet(_ key: String, value: String, isJSON: Bool, ttl: Int) {
        guard !key.isEmpty, key.utf8.count <= 1024, value.utf8.count <= 1024 * 1024 else { return }
        cacheBytes -= cache[key]?.value.utf8.count ?? 0
        cache[key] = CacheEntry(value: value, isJSON: isJSON,
                                until: ttl > 0 ? Date().addingTimeInterval(TimeInterval(min(ttl, 86_400))) : nil)
        cacheBytes += value.utf8.count
        while cache.count > 128 || cacheBytes > 4 * 1024 * 1024 {
            guard let oldest = cache.keys.first else { break }
            cacheBytes -= cache[oldest]?.value.utf8.count ?? 0
            cache.removeValue(forKey: oldest)
        }
    }

    func mergeCookies(host: String, cookies: [HTTPCookie]) {
        guard !host.isEmpty, !cookies.isEmpty else { return }
        var jar: [String: String] = [:]
        for part in (self.cookies[host] ?? "").split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            if let eq = pair.firstIndex(of: "=") {
                jar[String(pair[..<eq])] = String(pair[pair.index(after: eq)...])
            }
        }
        for cookie in cookies { jar[cookie.name] = cookie.value }
        self.cookies[host] = jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }
}

// MARK: - JS 桥小工具

private enum VideoJSBridge {
    static let prelude = """
    function __vBytesToHex(v) {
      if (v === null || v === undefined) return "";
      if (typeof v === "string") return "s" + v;
      var n = v.length >>> 0, out = "";
      for (var i = 0; i < n; i++) {
        var b = v[i] & 255;
        out += (b < 16 ? "0" : "") + b.toString(16);
      }
      return "h" + out;
    }
    function __vHexToBytes(hex) {
      var n = hex.length >> 1, out = new Uint8Array(n);
      for (var i = 0; i < n; i++) out[i] = parseInt(hex.substr(i * 2, 2), 16);
      return out;
    }
    function __vJsonParse(text) { return JSON.parse(text); }
    """

    static func string(_ args: [JSValue], _ index: Int) -> String {
        guard index < args.count else { return "" }
        let value = args[index]
        if value.isUndefined || value.isNull { return "" }
        if value.isString { return value.toString() }
        if value.isNumber || value.isBoolean { return value.toString() }
        if let object = value.toObject() {
            if let text = object as? String { return text }
            if let number = object as? NSNumber { return number.stringValue }
            if JSONSerialization.isValidJSONObject(object),
               let data = try? JSONSerialization.data(withJSONObject: object),
               let text = String(data: data, encoding: .utf8) { return text }
        }
        return value.toString()
    }

    static func int(_ args: [JSValue], _ index: Int, _ fallback: Int) -> Int {
        guard index < args.count else { return fallback }
        let value = args[index]
        if value.isNumber { return Int(value.toDouble()) }
        if value.isString { return Int(value.toString().trimmingCharacters(in: .whitespaces)) ?? fallback }
        return fallback
    }

    static func dictionary(_ value: JSValue?) -> [String: Any] {
        guard let value, !value.isUndefined, !value.isNull, let object = value.toObject() else { return [:] }
        if let dict = object as? [String: Any] { return dict }
        if let dict = object as? NSDictionary {
            var out: [String: Any] = [:]
            for (key, item) in dict { out["\(key)"] = item }
            return out
        }
        return [:]
    }

    static func bytes(_ value: JSValue?, in context: JSContext) -> [UInt8] {
        guard let value, !value.isUndefined, !value.isNull else { return [] }
        if value.isString { return Array(value.toString().utf8) }
        guard let helper = context.objectForKeyedSubscript("__vBytesToHex"),
              let encoded = helper.call(withArguments: [value])?.toString() else { return [] }
        if encoded.hasPrefix("s") { return Array(encoded.dropFirst().utf8) }
        if encoded.hasPrefix("h") { return hexDecode(String(encoded.dropFirst())) }
        return []
    }

    static func typed(_ bytes: [UInt8], in context: JSContext) -> JSValue {
        var hex = ""
        hex.reserveCapacity(bytes.count * 2)
        for byte in bytes { hex += String(format: "%02x", byte) }
        if let helper = context.objectForKeyedSubscript("__vHexToBytes"),
           let value = helper.call(withArguments: [hex]), !value.isUndefined { return value }
        return JSValue(undefinedIn: context)
    }

    static func hexEncode(_ bytes: [UInt8]) -> String {
        var out = ""
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes { out += String(format: "%02x", byte) }
        return out
    }

    static func hexDecode(_ text: String) -> [UInt8] {
        let chars = Array(text)
        guard chars.count % 2 == 0 else { return [] }
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            guard let hi = chars[i].hexDigitValue, let lo = chars[i + 1].hexDigitValue else { return [] }
            out.append(UInt8(hi * 16 + lo))
            i += 2
        }
        return out
    }

    /// body 解码：优先 UTF-8，失败再试 GB18030（国内站常见）
    static func decodeText(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let text = String(data: data, encoding: String.Encoding(rawValue: gb)) { return text }
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - 运行时

final class VideoJSRuntime {
    static let shared = VideoJSRuntime()

    /// 串行队列：JS 执行 + 同步网络全在这里（不要在 main 上调）
    let queue = DispatchQueue(label: "qireaderlite.video.js", qos: .userInitiated)

    private let lock = NSLock()
    private var sessions: [String: VideoModuleSession] = [:]
    private var exclusiveDepth = 0
    private var packCache: VideoModulePack?

    private static let defaultUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private static let urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 40
        return URLSession(configuration: config)
    }()

    // MARK: 模块清单

    func pack() -> VideoModulePack {
        lock.lock(); defer { lock.unlock() }
        if let packCache { return packCache }
        let loaded = VideoModulePack.bundled()
        packCache = loaded
        return loaded
    }

    func modules() -> [VideoModuleEntry] { pack().usable }

    func module(_ id: String) -> VideoModuleEntry? {
        modules().first { $0.id == id }
    }

    func session(for sourceId: String) -> VideoModuleSession {
        lock.lock(); defer { lock.unlock() }
        if let existing = sessions[sourceId] { return existing }
        let session = VideoModuleSession()
        sessions[sourceId] = session
        return session
    }

    // MARK: 调用

    /// 调模块的一个导出方法（args 已经是从 Swift 传进去的参数）
    ///
    /// ⚠️ 必须在 `queue` 上调用（同步网络会阻塞当前线程）
    func invoke(sourceId: String, method: String, args: [Any]) throws -> Any? {
        guard let entry = module(sourceId) else { throw VideoSourceError.unknownSource }
        guard let context = JSContext() else { throw VideoSourceError.runtime }
        context.name = "VideoSource:\(sourceId)"
        var thrown: String?
        context.exceptionHandler = { _, exception in
            if let exception { thrown = exception.toString() ?? "error" }
        }
        _ = context.evaluateScript(VideoJSBridge.prelude, withSourceURL: URL(string: "https://qireaderlite.local/video/prelude.js"))
        let hostSession = self.session(for: sourceId)
        installHost(context, sourceId: sourceId, entry: entry, session: hostSession)

        let moduleObject = JSValue(newObjectIn: context)!
        moduleObject.setObject(JSValue(newObjectIn: context)!, forKeyedSubscript: "exports" as NSString)
        context.setObject(moduleObject, forKeyedSubscript: "module" as NSString)
        _ = context.evaluateScript(entry.code, withSourceURL: URL(string: "https://qireaderlite.local/video/\(sourceId)/main.js"))
        if let thrown { throw VideoSourceError.message(cleanError(thrown, entry: entry)) }

        guard let exports = moduleObject.objectForKeyedSubscript("exports"), !exports.isUndefined else {
            throw VideoSourceError.message(entry.name + " 模块没有导出")
        }
        guard let target = exports.forProperty(method), !target.isUndefined, !target.isNull else {
            throw VideoSourceError.missingMethod(entry.name, method)
        }
        context.setObject(exports, forKeyedSubscript: "__vExports" as NSString)
        let rawArgs = args
        guard let call = context.evaluateScript("(function(m, a) { return __vExports[m].apply(__vExports, a); })") else {
            throw VideoSourceError.runtime
        }
        let result = call.call(withArguments: [method, rawArgs])
        if let thrown { throw VideoSourceError.message(cleanError(thrown, entry: entry)) }
        guard let result, !result.isUndefined, !result.isNull else { return nil }
        if result.isString { return result.toString() }
        if result.isNumber { return result.toNumber() }
        if result.isBoolean { return result.toBool() }
        if let object = result.toObject() { return object }
        return nil
    }

    private func cleanError(_ raw: String, entry: VideoModuleEntry) -> String {
        let first = raw.split(separator: "\n").first.map(String.init) ?? raw
        let text = first.replacingOccurrences(of: "Error: ", with: "").trimmingCharacters(in: .whitespaces)
        // ⭐⭐⭐ build 1040（黑桃实测）：站方把播放页改成「会员专享」门页 ⇒ 模块读不到 player_aaaa 配置
        //   ⇒ 模块原文案「黑桃播放器未返回配置」对用户是天书 ⇒ 翻成人话（说清可能是会员/登录或改版）⭐
        if text.contains("未返回配置") { return entry.name + " 的播放页没给出播放配置（可能要会员/登录，或站点改版了）" }
        if text.contains("会员专享") || text.contains("请登录") { return entry.name + " 要会员/登录才能播" }
        if text.contains("来源地址无效") || text.contains("来源域名") { return entry.name + " 的接口地址不对，可能换域名了" }
        if text.contains("来源请求") || text.contains("来源网络") { return entry.name + " 网络请求失败，稍后再试" }
        if text.contains("HTTP ") { return entry.name + " 的服务器返回 " + text.replacingOccurrences(of: "HTTP ", with: "HTTP ") }
        if text.contains("来源") { return text }
        if text.contains("module") || text.contains("undefined is not") || text.contains("is not a function") || text.contains("JSON") {
            return entry.name + " 解析失败（站点可能改版了）"
        }
        if text.range(of: "[\\u4e00-\\u9fff]", options: .regularExpression) != nil {
            return String(text.prefix(80))
        }
        return entry.name + " 解析失败（站点可能改版了）"
    }

    // MARK: host 安装

    private func installHost(_ context: JSContext, sourceId: String, entry: VideoModuleEntry, session: VideoModuleSession) {
        let host = JSValue(newObjectIn: context)!
        host.setObject(sourceId, forKeyedSubscript: "source" as NSString)

        func define(_ name: String, _ body: @escaping ([JSValue], JSContext) throws -> Any?) {
            let block: @convention(block) () -> Any? = {
                guard let ctx = JSContext.current() else { return nil }
                let args = (JSContext.currentArguments() as? [JSValue]) ?? []
                do {
                    return try body(args, ctx)
                } catch {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    ctx.exception = JSValue(newErrorFromMessage: message, in: ctx)
                    return nil
                }
            }
            host.setObject(block, forKeyedSubscript: name as NSString)
        }

        let s = { (args: [JSValue], index: Int) in VideoJSBridge.string(args, index) }
        let bytes = { (args: [JSValue], index: Int, ctx: JSContext) in
            VideoJSBridge.bytes(index < args.count ? args[index] : nil, in: ctx)
        }

        define("dramaId") { a, _ in sourceId + ":" + s(a, 0) }
        define("chapterId") { a, _ in sourceId + ":" + s(a, 0) + ":" + s(a, 1) }
        define("parseUrl") { a, _ in VideoURLTools.parse(s(a, 0)) }
        define("resolveUrl") { a, _ in VideoURLTools.resolve(s(a, 0), s(a, 1)) }
        define("fetchText") { a, _ in try self.fetch(a, index: 0, text: true, session: session, sourceId: sourceId) }
        define("fetch") { a, _ in try self.fetch(a, index: 0, text: false, session: session, sourceId: sourceId) }
        define("fetchPlaylist") { a, ctx in
            let input = VideoJSBridge.dictionary(a.first)
            let payload = try self.performFetch(input, text: true, session: session, sourceId: sourceId)
            let body = VideoJSON.string(payload["body"])
            var duration = 0.0
            for line in body.split(separator: "\n") where line.hasPrefix("#EXTINF:") {
                let number = line.dropFirst(8).split(separator: ",").first.map(String.init) ?? ""
                duration += Double(number.trimmingCharacters(in: .whitespaces)) ?? 0
            }
            var out: [String: Any] = [
                "playlist": body,
                "url": VideoJSON.string(payload["url"]),
            ]
            if duration > 0 { out["durationMs"] = Int(duration * 1000) }
            return out
        }
        define("prepareWebMedia") { a, _ in VideoMediaPayload.normalize(VideoJSBridge.dictionary(a.first)) }
        define("finishMedia") { a, _ in VideoMediaPayload.normalize(VideoJSBridge.dictionary(a.first)) }
        define("preferredSite") { _, _ in session.preferred }
        define("reserve") { _, _ in 1 }
        define("retries") { _, _ in 1 }
        define("maxPages") { _, _ in 100 }
        define("sleep") { a, _ in
            let ms = max(0, min(10_000, VideoJSBridge.int(a, 0, 10_000)))
            usleep(useconds_t(ms * 1000))
            return nil
        }
        define("exclusive") { [weak self] a, _ in
            guard let fn = a.first, !fn.isUndefined, fn.isObject else {
                throw VideoSourceError.message("来源操作无法重入")
            }
            if let self, self.exclusiveDepth > 0 { throw VideoSourceError.message("来源操作无法重入") }
            self?.exclusiveDepth += 1
            defer { self?.exclusiveDepth -= 1 }
            return fn.call(withArguments: [])
        }
        define("cacheGet") { a, ctx in
            guard let entry = session.cacheGet(s(a, 0)) else { return nil }
            if entry.isJSON { return ctx.evaluateScript("__vJsonParse" + "(" + self.jsonStringLiteral(entry.value) + ")") }
            return entry.value
        }
        define("cacheSet") { a, _ in
            // ⭐ JS 沙盒权限（build 1044 · P3-8）：关掉写缓存 ⇒ 静默不写（脚本不报错）
            guard JSSandboxStore.allowsStorage(id: sourceId) else { return nil }
            let key = s(a, 0)
            guard a.count > 1 else { return nil }
            let raw = a[1]
            if raw.isUndefined || raw.isNull { return nil }
            let ttl = VideoJSBridge.int(a, 2, 0)
            if raw.isString {
                session.cacheSet(key, value: raw.toString(), isJSON: false, ttl: ttl)
            } else if let object = raw.toObject(), JSONSerialization.isValidJSONObject(object),
                      let data = try? JSONSerialization.data(withJSONObject: object),
                      let text = String(data: data, encoding: .utf8) {
                session.cacheSet(key, value: text, isJSON: true, ttl: ttl)
            } else {
                session.cacheSet(key, value: raw.toString(), isJSON: false, ttl: ttl)
            }
            return nil
        }
        define("loadState") { a, _ in session.state[s(a, 0)] ?? "" }
        define("saveState") { a, _ in
            guard JSSandboxStore.allowsStorage(id: sourceId) else { return nil }
            let key = s(a, 0)
            guard !key.isEmpty else { return nil }
            session.state[key] = s(a, 1)
            return nil
        }
        define("catalogContext") { _, _ in ["more": false, "background": false] }
        define("isKnown") { _, _ in false }
        define("reportProgress") { _, _ in nil }
        define("log") { _, _ in nil }
        define("parseHtml") { a, ctx in
            let tree = VideoHTMLTree.json(s(a, 0))
            return ctx.evaluateScript("__vJsonParse" + "(" + self.jsonStringLiteral(tree) + ")")
        }
        define("preserveIntegers") { a, _ in VideoHostText.preserveIntegers(s(a, 0)) }
        define("toLowerCase") { a, _ in s(a, 0).lowercased() }
        define("utf8Encode") { a, ctx in VideoJSBridge.typed(Array(s(a, 0).utf8), in: ctx) }
        define("utf8Decode") { a, ctx in String(decoding: bytes(a, 0, ctx), as: UTF8.self) }
        define("hexEncode") { a, ctx in VideoJSBridge.hexEncode(bytes(a, 0, ctx)) }
        define("hexDecode") { a, ctx in VideoJSBridge.typed(VideoJSBridge.hexDecode(s(a, 0)), in: ctx) }
        define("base64Encode") { a, ctx in Data(bytes(a, 0, ctx)).base64EncodedString() }
        define("base64Decode") { a, ctx in
            let raw = s(a, 0).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            let padded = raw + String(repeating: "=", count: (4 - raw.count % 4) % 4)
            return VideoJSBridge.typed(Array(Data(base64Encoded: padded) ?? Data()), in: ctx)
        }
        define("md5") { a, ctx in VideoJSBridge.typed(VideoJSBridge.md5(bytes(a, 0, ctx)), in: ctx) }
        define("sha256") { a, ctx in VideoJSBridge.typed(VideoJSBridge.sha256(bytes(a, 0, ctx)), in: ctx) }
        define("gzip") { a, ctx in
            guard let packed = VideoJSBridge.gzip(bytes(a, 0, ctx)) else {
                throw VideoSourceError.message("来源压缩失败")
            }
            return VideoJSBridge.typed(packed, in: ctx)
        }
        define("gunzip") { a, ctx in
            guard let plain = VideoJSBridge.gunzip(bytes(a, 0, ctx)) else {
                throw VideoSourceError.message("来源解压失败")
            }
            return VideoJSBridge.typed(plain, in: ctx)
        }
        define("randomBytes") { a, ctx in
            let count = max(0, min(65_536, VideoJSBridge.int(a, 0, 1024)))
            var out = [UInt8](repeating: 0, count: count)
            _ = SecRandomCopyBytes(kSecRandomDefault, count, &out)
            return VideoJSBridge.typed(out, in: ctx)
        }
        define("aesCbcEncrypt") { a, ctx in
            guard let boxed = VideoJSBridge.aesCBC(encrypt: true, key: bytes(a, 0, ctx), iv: bytes(a, 1, ctx), data: bytes(a, 2, ctx)) else {
                throw VideoSourceError.message("来源加密失败")
            }
            return VideoJSBridge.typed(boxed, in: ctx)
        }
        define("aesCbcDecrypt") { a, ctx in
            guard let boxed = VideoJSBridge.aesCBC(encrypt: false, key: bytes(a, 0, ctx), iv: bytes(a, 1, ctx), data: bytes(a, 2, ctx)) else {
                throw VideoSourceError.message("来源解密失败")
            }
            return VideoJSBridge.typed(boxed, in: ctx)
        }

        context.setObject(host, forKeyedSubscript: "host" as NSString)
    }

    private func jsonStringLiteral(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let array = String(data: data, encoding: .utf8), array.count >= 2 else { return "\"\"" }
        return String(array.dropFirst().dropLast())
    }

    // MARK: 同步网络

    private func fetch(_ args: [JSValue], index: Int, text: Bool, session: VideoModuleSession,
                       sourceId: String) throws -> Any? {
        let input = VideoJSBridge.dictionary(index < args.count ? args[index] : nil)
        return try performFetch(input, text: text, session: session, sourceId: sourceId)
    }

    private func performFetch(_ input: [String: Any], text: Bool, session: VideoModuleSession,
                              sourceId: String) throws -> [String: Any] {
        let rawURL = VideoJSON.string(input["url"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: rawURL), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host?.lowercased() else {
            throw VideoSourceError.message("来源地址无效")
        }
        // ⭐ JS 沙盒权限（build 1044 · P3-8）：这个来源的联网权限被关掉 / 主机不在白名单 ⇒ 直接拒
        guard JSSandboxStore.allowsNetwork(id: sourceId, host: host) else {
            throw VideoSourceError.message("这个来源的 JS 联网权限被关了（影视来源 → JS 沙盒权限里打开）")
        }
        var request = URLRequest(url: url)
        let timeoutMs = (input["timeoutMs"] as? NSNumber)?.doubleValue ?? 15_000
        request.timeoutInterval = min(30, max(3, timeoutMs / 1000))

        var body: Data?
        if let rawBody = input["body"] {
            if let text = rawBody as? String { body = text.data(using: .utf8) }
            else if let data = rawBody as? Data { body = data }
            else if let list = rawBody as? [Any] {
                body = Data(list.map { UInt8(truncatingIfNeeded: ($0 as? NSNumber)?.intValue ?? 0) })
            }
        }
        let requestedMethod = VideoJSON.string(input["method"]).uppercased()
        let method = requestedMethod.isEmpty ? (body != nil ? "POST" : "GET") : requestedMethod
        guard ["GET", "HEAD", "POST"].contains(method), !(body != nil && method != "POST") else {
            throw VideoSourceError.message("来源请求方法无效")
        }
        request.httpMethod = method
        if method == "POST" { request.httpBody = body }

        var headers: [String: String] = [
            "user-agent": VideoJSRuntime.defaultUserAgent,
            "accept": text ? "text/html,application/xml,text/xml;q=0.9,*/*;q=0.8" : "application/json, */*",
        ]
        if let map = input["headers"] as? [String: Any] {
            for (key, value) in map {
                let name = key.lowercased()
                let text = VideoJSON.string(value)
                if !text.isEmpty { headers[name] = text }
            }
        }
        let userAgent = VideoJSON.string(input["userAgent"])
        if !userAgent.isEmpty { headers["user-agent"] = userAgent }
        let referer = VideoJSON.string(input["referer"])
        if !referer.isEmpty { headers["referer"] = referer }
        // ⭐ JS 沙盒权限（build 1044 · P3-8）：不允许 Cookie ⇒ 不带
        let cookiesAllowed = JSSandboxStore.allowsCookies(id: sourceId)
        let cookie = VideoJSON.string(input["cookie"])
        if cookiesAllowed && !cookie.isEmpty { headers["cookie"] = cookie }
        else if cookiesAllowed, let jar = session.cookies[host], !jar.isEmpty { headers["cookie"] = jar }
        // ⭐⭐⭐ 影视登录态（build 1041）：该源在内置浏览器里登过 ⇒ 带上这份 Cookie
        //   （黑桃这类「会员专享」站：登了才给播放页的 player_aaaa 配置）⭐⭐⭐
        let login = cookiesAllowed ? VideoLoginStore.shared.cookie(for: sourceId) : ""
        if !login.isEmpty {
            if let existing = headers["cookie"], !existing.isEmpty { headers["cookie"] = existing + "; " + login }
            else { headers["cookie"] = login }
        }
        if body != nil && headers["content-type"] == nil { headers["content-type"] = "application/json" }
        request.allHTTPHeaderFields = headers

        // ⭐ 限速与反爬（build 1044 · P3-4）：按主机礼让（影视宿主是同步网络 ⇒ 同步等）
        if RateLimitPolicy.videoPacing() { HostPacer.shared.pace(host: host) }

        final class Box { var data: Data?; var response: HTTPURLResponse?; var error: Error? }
        let box = Box()
        let semaphore = DispatchSemaphore(value: 0)
        let task = VideoJSRuntime.urlSession.dataTask(with: request) { data, response, error in
            box.data = data
            box.response = response as? HTTPURLResponse
            box.error = error
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 40) == .timedOut {
            task.cancel()
            throw VideoSourceError.message("来源请求超时")
        }
        if let error = box.error {
            let text = (error as NSError).localizedDescription
            throw VideoSourceError.message("来源网络请求失败" + (text.isEmpty ? "" : "：\(text)"))
        }
        guard let response = box.response else { throw VideoSourceError.message("来源网络请求失败") }
        let data = box.data ?? Data()
        let status = response.statusCode
        // ⭐ 反爬（build 1044 · P3-4）：403/429/503 ⇒ 冷却这个主机
        HostPacer.shared.noteResponse(host: host, statusCode: status)
        // cookie 罐
        if let fields = response.allHeaderFields as? [String: String] {
            let found = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
            session.mergeCookies(host: host, cookies: found)
        }
        if status >= 400 && VideoJSON.bool(input["anyStatus"]) == false {
            throw VideoSourceError.message("HTTP \(status)")
        }
        let finalURL = response.url?.absoluteString ?? rawURL
        if text && status >= 200 && status < 300 {
            let origin = VideoURLTools.origin(finalURL)
            if !origin.isEmpty { session.preferred = origin }
        }
        var headerMap: [String: String] = [:]
        if let fields = response.allHeaderFields as? [String: String] {
            for (key, value) in fields {
                let name = key.lowercased()
                if let existing = headerMap[name] { headerMap[name] = existing + "\n" + value }
                else { headerMap[name] = value }
            }
        }
        var out: [String: Any] = [
            "status": status,
            "url": finalURL,
            "headers": headerMap,
            "blocked": false,
            "oversized": false,
        ]
        if !text && VideoJSON.bool(input["binary"]) {
            out["body"] = data
        } else {
            out["body"] = VideoJSBridge.decodeText(data)
        }
        return out
    }
}

// MARK: - 字节 / 加密

extension VideoJSBridge {
    static func md5(_ bytes: [UInt8]) -> [UInt8] {
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        _ = bytes.withUnsafeBytes { raw in
            CC_MD5(raw.baseAddress, CC_LONG(bytes.count), &digest)
        }
        return digest
    }

    static func sha256(_ bytes: [UInt8]) -> [UInt8] {
        Array(SHA256.hash(data: Data(bytes)))
    }

    static func aesCBC(encrypt: Bool, key: [UInt8], iv: [UInt8], data: [UInt8]) -> [UInt8]? {
        guard iv.count == 16, [16, 24, 32].contains(key.count), data.count % 16 == 0 else { return nil }
        if data.isEmpty { return [] }
        var out = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let status = CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                             CCAlgorithm(kCCAlgorithmAES),
                             CCOptions(0),
                             key, key.count, iv,
                             data, data.count,
                             &out, out.count, &moved)
        guard status == kCCSuccess else { return nil }
        return Array(out.prefix(moved))
    }

    static func gzip(_ input: [UInt8]) -> [UInt8]? {
        guard let deflated = deflateRaw(input) else { return nil }
        var out: [UInt8] = [0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03]
        out.append(contentsOf: deflated)
        var crc = crc32(input)
        var size = UInt32(truncatingIfNeeded: input.count)
        withUnsafeBytes(of: &crc) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &size) { out.append(contentsOf: $0) }
        return out
    }

    static func gunzip(_ input: [UInt8]) -> [UInt8]? {
        guard input.count > 18, input[0] == 0x1f, input[1] == 0x8b else { return nil }
        let flags = input[3]
        var offset = 10
        if flags & 0x04 != 0 {
            guard offset + 2 <= input.count else { return nil }
            offset += 2 + Int(input[offset]) | Int(input[offset + 1]) << 8
        }
        if flags & 0x08 != 0 {
            while offset < input.count && input[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 {
            while offset < input.count && input[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 }
        guard offset < input.count - 8 else { return nil }
        return inflateRaw(Array(input[offset..<(input.count - 8)]))
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
            table[i] = c
        }
        var crc: UInt32 = 0xFFFFFFFF
        for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }

    private static func inflateRaw(_ input: [UInt8]) -> [UInt8]? {
        guard !input.isEmpty else { return [] }
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let bufferSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        var out: [UInt8] = []
        var status: compression_status = COMPRESSION_STATUS_OK
        input.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            stream.pointee.src_ptr = base
            stream.pointee.src_size = input.count
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = bufferSize - stream.pointee.dst_size
                if produced > 0 { out.append(contentsOf: UnsafeBufferPointer(start: buffer, count: produced)) }
                if status != COMPRESSION_STATUS_OK { break }
                if stream.pointee.src_size == 0 && produced == 0 { break }
            }
        }
        if out.isEmpty && status != COMPRESSION_STATUS_END { return nil }
        return out
    }

    private static func deflateRaw(_ input: [UInt8]) -> [UInt8]? {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let bufferSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        var out: [UInt8] = []
        var status: compression_status = COMPRESSION_STATUS_OK
        input.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            stream.pointee.src_ptr = base
            stream.pointee.src_size = input.count
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = bufferSize - stream.pointee.dst_size
                if produced > 0 { out.append(contentsOf: UnsafeBufferPointer(start: buffer, count: produced)) }
                if status != COMPRESSION_STATUS_OK { break }
                if stream.pointee.src_size == 0 && produced == 0 { break }
            }
        }
        return out.isEmpty ? nil : out
    }
}
#endif
