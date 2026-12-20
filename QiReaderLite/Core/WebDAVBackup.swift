import Foundation

/// ⭐⭐⭐ **WebDAV 备份恢复**（2026-12-16 用户拍板 · 批5）⭐⭐⭐
///
/// 备份内容（一个 JSON 信封，不依赖 zip）：
///   · library.json（书架 + 阅读进度）
///   · book_sources.json（书源）
///   · source_subscriptions.json（书源订阅）
///   · reader.* / search.history 等 UserDefaults 键
///
/// 协议：标准 WebDAV（坚果云 / Alist / Nextcloud 都兼容）
///   · 上传 = PUT   · 列表 = PROPFIND Depth:1   · 下载 = GET
///   · 认证 = Basic（账号 + 应用密码）
///
/// ⚠️ 纯 Foundation ⇒ Linux 门禁能真编；恢复后**重启 App 生效**
///   （两个 Store 都是 init 时异步加载 ⇒ 运行中热替换会把内存旧值写回盖掉新档）
enum WebDAVBackup {
    // MARK: - 配置（UserDefaults；密码建议用 WebDAV 服务商的「应用密码」而不是主密码）

    static let urlKey = "webdav.url"
    static let userKey = "webdav.user"
    static let passKey = "webdav.pass"

    static var isConfigured: Bool {
        let d = UserDefaults.standard
        return !(d.string(forKey: urlKey) ?? "").isEmpty
            && !(d.string(forKey: userKey) ?? "").isEmpty
    }

    /// 备份目录：服务器地址下的 QingYueBackup/（不存在就 MKCOL）
    static func baseURL() throws -> URL {
        let raw = UserDefaults.standard.string(forKey: urlKey) ?? ""
        guard var u = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              u.scheme != nil, u.host != nil else {
            throw ServiceError.engineFailed("WebDAV 地址不对（要 https://… 完整地址）")
        }
        if !u.path.hasSuffix("/") { u = URL(string: u.absoluteString + "/")! }
        return u.appendingPathComponent("QingYueBackup", isDirectory: true)
    }

    static func authRequest(_ url: URL, method: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 60
        let d = UserDefaults.standard
        let user = d.string(forKey: userKey) ?? ""
        let pass = d.string(forKey: passKey) ?? ""
        let token = Data("\(user):\(pass)".utf8).base64EncodedString()
        req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        return req
    }

    // MARK: - 备份信封

    /// 要备份的 UserDefaults 前缀/键（reader.* 全量 + 搜索历史）
    static let defaultsPrefixes = ["reader."]
    static let defaultsKeys = ["search.history"]

    /// 备份的数据文件（书架 / 书源 / 书源订阅）
    static var dataFiles: [URL] {
        [AppPaths.libraryFile, AppPaths.sourcesFile,
         AppPaths.documents.appendingPathComponent("source_subscriptions.json")]
    }

    /// 打包：书架 + 书源 + 设置 ⇒ 一个 JSON（文件内容 base64，不丢字节）
    static func makePayload() throws -> Data {
        var files: [String: String] = [:]
        for u in dataFiles {
            if let d = try? Data(contentsOf: u) {
                files[u.lastPathComponent] = d.base64EncodedString()
            }
        }
        guard files["library.json"] != nil || files["book_sources.json"] != nil else {
            throw ServiceError.engineFailed("书架和书源都还没落盘，先打开一次 App 再备份")
        }
        let d = UserDefaults.standard
        var defaults: [String: Any] = [:]
        for (k, v) in d.dictionaryRepresentation() {
            if defaultsPrefixes.contains(where: { k.hasPrefix($0) }) || defaultsKeys.contains(k) {
                // 只收 plist 原生类型（NSDate/NSData/NSNumber/NSString/Array/Dictionary）
                if PropertyListSerialization.propertyList(v, isValidFor: .binary) {
                    defaults[k] = v
                }
            }
        }
        let defaultsData = try PropertyListSerialization.data(fromPropertyList: defaults,
                                                              format: .binary, options: 0)
        let envelope: [String: Any] = [
            "app": "qireaderlite",
            "version": 1,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "appVersion": AppPaths.appVersionLine,
            "files": files,
            "defaultsPlist": defaultsData.base64EncodedString(),
        ]
        return try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys])
    }

    /// 恢复：验明正身再落盘（不是轻阅的备份直接拒绝）
    static func restore(_ data: Data) throws -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["app"] as? String == "qireaderlite",
              let files = obj["files"] as? [String: String] else {
            throw ServiceError.engineFailed("这不是轻阅的备份文件")
        }
        var count = 0
        let allowed = Set(dataFiles.map(\.lastPathComponent))
        for (name, b64) in files {
            guard allowed.contains(name), let d = Data(base64Encoded: b64) else { continue }
            try d.write(to: AppPaths.documents.appendingPathComponent(name), options: .atomic)
            count += 1
        }
        if let b64 = obj["defaultsPlist"] as? String,
           let d = Data(base64Encoded: b64),
           let defaults = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] {
            for (k, v) in defaults { UserDefaults.standard.set(v, forKey: k) }
            // ⭐⭐⭐ build942：备份可能带进老键 ⇒ 迁移守卫作废 + 键缓存重建（下次读重新查）⭐
            SourceVariables.resetMigrationGuard()
        }
        return "恢复 \(count) 个数据文件（createdAt: \(obj["createdAt"] as? String ?? "?")）"
    }

    // MARK: - WebDAV 动作

    /// 上传备份 ⇒ 返回文件名
    static func upload() async throws -> String {
        let dir = try baseURL()
        try await ensureDir(dir)
        let payload = try makePayload()
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let name = "qingyue-\(fmt.string(from: Date())).json"
        var req = authRequest(dir.appendingPathComponent(name), method: "PUT")
        req.httpBody = payload
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (_, resp) = try await URLSession.shared.data(for: req)
        try check(resp, ok: [200, 201, 204])
        return name
    }

    /// 列出服务器上的备份文件名（新→旧）
    static func list() async throws -> [String] {
        let dir = try baseURL()
        var req = authRequest(dir, method: "PROPFIND")
        req.setValue("1", forHTTPHeaderField: "Depth")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try check(resp, ok: [207])
        let xml = String(data: data, encoding: .utf8) ?? ""
        // href 里抓文件名（各家命名空间前缀不同 ⇒ 按 local-name 匹配）
        var names: [String] = []
        let pattern = "<(?:[A-Za-z0-9]+:)?href[^>]*>([^<]+)</(?:[A-Za-z0-9]+:)?href>"
        if let re = try? NSRegularExpression(pattern: pattern) {
            let ns = xml as NSString
            for m in re.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
                let href = ns.substring(with: m.range(at: 1))
                let last = href.split(separator: "/").last.map(String.init) ?? ""
                let decoded = last.removingPercentEncoding ?? last
                if decoded.hasPrefix("qingyue-") && decoded.hasSuffix(".json") {
                    names.append(decoded)
                }
            }
        }
        return names.sorted(by: >)
    }

    /// 下载指定备份
    static func download(name: String) async throws -> Data {
        let req = authRequest(try baseURL().appendingPathComponent(name), method: "GET")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try check(resp, ok: [200])
        return data
    }

    private static func ensureDir(_ dir: URL) async throws {
        var req = authRequest(dir, method: "MKCOL")
        req.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        let (_, resp) = try await URLSession.shared.data(for: req)
        // 405 = 目录已存在（WebDAV 规范）；201 = 刚建好
        try check(resp, ok: [200, 201, 405])
    }

    private static func check(_ resp: URLResponse, ok codes: [Int]) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard codes.contains(http.statusCode) else {
            let hint: String
            switch http.statusCode {
            case 401: hint = "账号或应用密码不对"
            case 403: hint = "没有写入权限（坚果云要用「应用密码」）"
            case 404: hint = "路径不存在（检查地址里要不要带 /dav）"
            default: hint = "HTTP \(http.statusCode)"
            }
            throw ServiceError.engineFailed("WebDAV 失败：\(hint)")
        }
    }
}