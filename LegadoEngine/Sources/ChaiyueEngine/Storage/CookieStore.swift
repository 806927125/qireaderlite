import Foundation

/// 对应 Legado `CookieStore`：按可注册域名（非网址原样）保存 Cookie 字符串
public final class CookieStore: @unchecked Sendable {
    private let store: KeyValueStore
    private static let prefix = "cookie_"
    // ⭐⭐⭐⭐⭐ **站方显式写的 cookie 键要「钉住」**（2026-12-17 修「发现页内容不可空」）⭐⭐⭐⭐⭐
    //
    // ⚠️⚠️⚠️ **真凶**：qimo 发现页 JS `cookie.setCookie("https://m.qidian.com","_csrfToken=8")`
    //   与榜单 URL 里的 `_csrfToken=8` **必须成对**（站方校验 cookie 与 query 一致）⭐⭐⭐
    //   ⇒ 登录浏览器把起点**真实随机 `_csrfToken`**（域 .qidian.com）写进宿主罐 ⇒ 902 落盘回灌后
    //   ⇒ 每个 op 开头 cookieSnapshot 注入走 replaceCookie 合并 ⇒ **把 8 覆盖成随机真值** ⭐⭐⭐
    //   ⇒ 站方回 {"code":1,"msg":"失败"} ⇒ 书单空 ⇒ 详情页兜底 init "$.Data" 取不到
    //   ⇒ setContent(nil) ⇒ 「内容不可空（Content cannot be null）」⇒ 发现页全挂 ⭐⭐⭐
    //   ⇒ 正解：站方 JS 显式写过的键（setCookie/replaceCookie）**钉住** ⇒
    //   ⇒ 后台合并（宿主快照/浏览器同步/响应回写）**不许覆盖**，其余键照常合并 ⭐⭐⭐
    //   ⇒ 钉住表与 cookie 罐同库持久化（cookiePinned_ 前缀 ⇒ 重启后依然生效）⭐⭐⭐
    private static let pinnedPrefix = "cookiePinned_"

    public init(store: KeyValueStore) {
        self.store = store
    }

    private func domainKey(_ url: String) -> String {
        Self.prefix + URLUtils.subDomain(url)
    }

    private func pinnedKey(_ url: String) -> String {
        Self.pinnedPrefix + URLUtils.subDomain(url)
    }

    public func getCookie(url: String) -> String {
        store.string(forKey: domainKey(url)) ?? ""
    }

    public func getKey(url: String, key: String) -> String {
        Self.cookieToMap(getCookie(url: url)).first { $0.0 == key }?.1 ?? ""
    }

    /// 站方 JS `cookie.setCookie`：整罐替换，且这些键从此**钉住**（后台合并不许覆盖）
    public func setCookie(url: String, cookie: String) {
        store.set(cookie, forKey: domainKey(url))
        store.set(cookie.isBlank ? nil : cookie, forKey: pinnedKey(url))
    }

    /// 与已有 Cookie 合并，新值覆盖同名项；**钉住的键除外**（站方显式写的值优先）
    public func replaceCookie(url: String, cookie: String) {
        guard !cookie.isBlank else { return }
        let old = getCookie(url: url)
        var merged = Self.merge(Self.cookieToMap(old), Self.cookieToMap(cookie))
        let pinned = store.string(forKey: pinnedKey(url)) ?? ""
        if !pinned.isBlank {
            merged = Self.merge(merged, Self.cookieToMap(pinned))
        }
        store.set(Self.mapToCookie(merged), forKey: domainKey(url))
    }

    /// 站方 JS `cookie.replaceCookie`：显式写 ⇒ 合并进罐，且把写到的键**更新进钉住表**
    public func replaceCookieBySource(url: String, cookie: String) {
        replaceCookie(url: url, cookie: cookie)
        guard !cookie.isBlank else { return }
        let pinned = store.string(forKey: pinnedKey(url)) ?? ""
        let merged = Self.merge(Self.cookieToMap(pinned), Self.cookieToMap(cookie))
        store.set(Self.mapToCookie(merged), forKey: pinnedKey(url))
    }

    public func removeCookie(url: String) {
        store.set(nil, forKey: domainKey(url))
        store.set(nil, forKey: Self.prefix + url)
        store.set(nil, forKey: pinnedKey(url))
        store.set(nil, forKey: Self.pinnedPrefix + url)
    }

    /// 全部 Cookie 的摘要，只用于比较前后是否有变化
    public func digest() -> String {
        let joined = store.keys(withPrefix: Self.prefix).sorted()
            .map { "\($0)\u{1}\(store.string(forKey: $0) ?? "")" }
            .joined(separator: "\u{2}")
        return Hex.encode(Digests.digest("MD5", Data(joined.utf8)) ?? Data())
    }

    /// 解析 `a=1; b=2`，保持顺序；值中的 `=` 原样保留
    static func cookieToMap(_ cookie: String) -> [(String, String)] {
        var out: [(String, String)] = []
        for part in cookie.split(separator: ";") {
            guard let eq = part.firstIndex(of: "=") else { continue }
            let key = String(part[..<eq]).trimmedWhitespace
            let value = String(part[part.index(after: eq)...]).trimmedWhitespace
            guard !key.isEmpty, !value.isBlank || value == "null" else { continue }
            if let i = out.firstIndex(where: { $0.0 == key }) {
                out[i].1 = value
            } else {
                out.append((key, value))
            }
        }
        return out
    }

    static func merge(_ base: [(String, String)], _ overrides: [(String, String)]) -> [(String, String)] {
        var out = base
        for (k, v) in overrides {
            if let i = out.firstIndex(where: { $0.0 == k }) {
                out[i].1 = v
            } else {
                out.append((k, v))
            }
        }
        return out
    }

    static func mapToCookie(_ map: [(String, String)]) -> String {
        map.map { "\($0.0)=\($0.1)" }.joined(separator: "; ")
    }
}
