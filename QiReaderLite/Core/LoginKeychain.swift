import Foundation
#if canImport(Security)
import Security
#endif

/// ⭐⭐⭐⭐⭐ **登录凭据的 Keychain 存储**（2026-07-22 · 移植 Yuedu-reader 的做法）⭐⭐⭐⭐⭐
///
/// ⚠️⚠️⚠️ **为什么要搬**（真机症状：「网页登录之后获取完 登录信息保存不了，尤其重启 App 之后」）⭐⭐⭐⭐⭐
///   · 以前登录信息（站方 `putLoginInfo` 的账号 / 口令 / token）落在 **UserDefaults** ⭐⭐⭐
///   · UserDefaults 当存储的三个坑：
///     ① 写入是**异步**的 ⇒ 登录完立刻被杀 / 闪退 ⇒ 这份就丢了 ⭐⭐⭐
///     ② 系统在存储紧张时可能**清掉**它（登录凭据不该跟缓存同命）⭐⭐⭐
///     ③ 明文躺在 plist 里 ⭐⭐⭐
///   · **Yuedu-reader 的做法**（CHANG-JUI-LIN/Yuedu-reader）：
///     - `KeychainHelper.swift`：loginInfo 存 Keychain，service = `com.yuedu.loginCredentials` ⭐⭐⭐
///       （注释原文：*"Passwords are never stored in UserDefaults — Keychain is the only accepted location"*）⭐⭐⭐
///     - 读取用 `kSecAttrAccessibleAfterFirstUnlock`（**不是**默认的 WhenUnlocked）
///       ⇒ 锁屏 / 后台也能读；默认档会让「半夜锁屏后」读不到 ⇒ 键看起来"自己消失了"⭐⭐⭐
///     - **透明迁移**：先读 Keychain，没有就读旧 UserDefaults ⇒ 搬进 Keychain ⇒ 删旧 ⇒ 老用户无感升级 ⭐⭐⭐
///
/// ⚠️ **登录头（loginHeader）与 cookie 不搬**：它们不是密码级敏感（Yuedu 那边也是放 UserDefaults）⭐⭐⭐
enum LoginKeychain {

    /// 服务名（与 Yuedu 的 `com.yuedu.loginCredentials` 同思路）
    static let service = "com.qireaderlite.loginCredentials"

    /// ⭐⭐⭐ **当前是不是【真 Keychain】**⭐⭐⭐
    ///   ⇒ 沙盒（Linux）没有 Security ⇒ 退化成 UserDefaults ⇒ **这时不能删旧键**（同键自我抹除）⭐⭐⭐
    static var isRealStore: Bool {
        #if canImport(Security)
        return true
        #else
        return false
        #endif
    }

    /// ⭐⭐⭐ **索引**：Keychain **不能枚举键** ⇒ 得自己记一份「哪些源的登录信息在 Keychain 里」⭐⭐⭐
    ///   ⇒ 放 UserDefaults（只有源 URL，无凭据内容）⇒ 供 `allSourceUrls()` 反查 ⭐⭐⭐
    private static let indexKey = "qireader.loginKeychain.index"

    // MARK: 读写删

    /// 存一条（**覆盖式**：先 update 再 add）
    #if canImport(Security)
    @discardableResult
    static func save(_ data: String, account: String) -> Bool {
        guard let bytes = data.data(using: .utf8) else { return false }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: bytes,
            // ⚠️⚠️ **AfterFirstUnlock**（Yuedu 同款）⭐⭐⭐
            //   ⇒ 锁屏 / 后台也能读；默认的 WhenUnlocked 会让「半夜锁屏后」读不到 ⭐⭐⭐
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(base as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = base
        add.merge(attrs) { _, new in new }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// 读一条（没有就 nil）
    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 删一条
    @discardableResult
    static func delete(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
    #else
    // ⚠️ **沙盒（Linux）没有 Security 框架** ⇒ 这里退化成 UserDefaults（只为了让门禁能编过）
    //   ⇒ **真机（iOS）永远走上面的真 Keychain 分支** ⭐⭐⭐
    // ⚠️ 兜底**用同一个键名**（account）⇒ 沙盒里的行为与旧 UserDefaults 一致 ⭐⭐⭐
    private static func fallbackKey(_ account: String) -> String { account }
    @discardableResult
    static func save(_ data: String, account: String) -> Bool {
        UserDefaults.standard.set(data, forKey: fallbackKey(account)); return true
    }
    static func load(account: String) -> String? {
        UserDefaults.standard.string(forKey: fallbackKey(account))
    }
    @discardableResult
    static func delete(account: String) -> Bool {
        UserDefaults.standard.removeObject(forKey: fallbackKey(account)); return true
    }
    #endif

    // MARK: 索引（Keychain 不能枚举 ⇒ 自己记）

    static func index() -> [String] {
        UserDefaults.standard.stringArray(forKey: indexKey) ?? []
    }

    static func addToIndex(_ account: String) {
        guard !account.isEmpty else { return }
        var list = index()
        if list.contains(account) { return }
        list.append(account)
        UserDefaults.standard.set(list, forKey: indexKey)
    }

    static func removeFromIndex(_ account: String) {
        guard !account.isEmpty else { return }
        let list = index().filter { $0 != account }
        UserDefaults.standard.set(list, forKey: indexKey)
    }
}
