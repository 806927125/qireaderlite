#if os(iOS)
import CryptoKit
import Foundation
import WebKit

// ⭐⭐⭐⭐⭐ **【改造·完整移植 Leaflow 段评系统 · 3/3】WebViewDataStoreRegistry**（2026-12-17「段评完整移植，ui 不变」）⭐⭐⭐⭐⭐
//
// 来源：Leaflow `ReadMain/Core/SourceParser/WebViewDataStoreRegistry.swift`（逐字移植其确定性 UUID + LRU 缓存 +
//   持久化键记录；键归一化改用本项目的 URL host 提取，不依赖 Leaflow 的 CookiePersistenceService）。
//
// ⚠️⚠️⚠️ **为什么必须移植**（段评页「加载不了」的浏览器侧根因之一）⭐⭐⭐：
//   评论页（langge.uk 的 fanqie_comment / get_para_review）常在站方 WAF/人机校验后面：首次访问要跑一段 JS
//   挑战 ⇒ 往 **localStorage / IndexedDB / cookie** 写令牌 ⇒ 后续 fetch 评论数据才放行。Leaflow 给**每个书源**
//   一个**持久化** WKWebsiteDataStore（iOS17+ forIdentifier）⇒ 挑战令牌跨会话留得住、同源共享、跨源隔离 ⭐⭐⭐
//   ⇒ 这里照搬：段评浮层浏览器用「按书源」的持久罐（不再每次现建/共享默认罐），WAF 令牌留得住 ⇒ 评论数据加载得出 ⭐⭐⭐
@MainActor
public enum WebViewDataStoreRegistry {
    public static let maxCachedStores = 16
    private static var storeCache: [String: WKWebsiteDataStore] = [:]
    private static var accessOrder: [String] = []
    private static let persistedKeysDefaultsKey = "qireader.wkdatastore.knownKeys.v1"

    private static func recordPersistedKey(_ key: String) {
        var set = Set(UserDefaults.standard.stringArray(forKey: persistedKeysDefaultsKey) ?? [])
        if set.insert(key).inserted {
            UserDefaults.standard.set(Array(set), forKey: persistedKeysDefaultsKey)
        }
    }

    private static func touchKey(_ key: String) {
        if let idx = accessOrder.firstIndex(of: key) { accessOrder.remove(at: idx) }
        accessOrder.append(key)
        while accessOrder.count > maxCachedStores {
            let evicted = accessOrder.removeFirst()
            storeCache.removeValue(forKey: evicted)
        }
    }

    public static func trimMemoryCache() {
        storeCache.removeAll(keepingCapacity: false)
        accessOrder.removeAll(keepingCapacity: false)
    }

    /// 键归一化：取 URL 的 host（小写）；取不到 host 就用原串小写
    public static func normalizedKey(for sourceUrl: String?) -> String? {
        guard let raw = sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        var s = raw
        if let opt = s.range(of: #"\s*,\s*\{"#, options: .regularExpression) { s = String(s[..<opt.lowerBound]) }
        if let hash = s.firstIndex(of: "#") { s = String(s[..<hash]) }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let host = URL(string: s)?.host, !host.isEmpty { return host.lowercased() }
        if let host = URL(string: "https://\(s)")?.host, !host.isEmpty { return host.lowercased() }
        return s.lowercased()
    }

    /// 由键确定性派生 UUID（RFC 4122 v5）⇒ 同一书源每次拿到同一个持久罐
    public static func deterministicUUID(for key: String) -> UUID {
        let digest = SHA256.hash(data: Data("qireader.wkdatastore.v1:\(key)".utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// 该书源的持久化 WKWebsiteDataStore；sourceUrl 为空或 iOS17 以下回落默认罐
    public static func dataStore(forSourceUrl sourceUrl: String?) -> WKWebsiteDataStore {
        guard let key = normalizedKey(for: sourceUrl) else { return .default() }
        if let cached = storeCache[key] {
            touchKey(key)
            return cached
        }
        if #available(iOS 17.0, *) {
            let uuid = deterministicUUID(for: key)
            let store = WKWebsiteDataStore(forIdentifier: uuid)
            storeCache[key] = store
            touchKey(key)
            recordPersistedKey(key)
            return store
        } else {
            return .default()
        }
    }
}
#endif  // #if os(iOS)