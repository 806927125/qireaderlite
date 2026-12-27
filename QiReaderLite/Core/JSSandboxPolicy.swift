import Foundation

// ⭐⭐⭐ JS 沙盒权限（build 1044 · 2026-12-27「全做」清单 P3 第 8 项）⭐⭐⭐
//
// 每个来源一份权限档案：这个来源的 JS 能干什么
//   · allowNetwork  联网（fetch / fetchText）—— 关掉 ⇒ 直接拒，报「联网权限已关」
//   · allowCookies  Cookie（登录态 / 站点 Cookie）
//   · allowStorage  写缓存（cacheSet / saveState）—— 关掉 ⇒ 静默不写（脚本不崩）
//   · allowHosts    域名白名单（空 = 不限制；非空 ⇒ 只认白名单和它的子域）
//
// ⚠️ 生效范围（写清楚，不装）：本 App 自己跑的 JS 宿主（影视来源模块，VideoJSRuntime）
//    ⇒ 联网 / 缓存 / 域名白名单在这条路上是真拦的
//    ⇒ 文字书源的脚本由引擎执行 ⇒ 这里的开关先只当「档案」，不拦引擎里的 java.ajax
//
// 纯 Foundation（UserDefaults 存 JSON）⇒ 沙盒能真编真测

struct JSSandboxPolicy: Codable, Equatable {
    var allowNetwork: Bool = true
    var allowCookies: Bool = true
    var allowStorage: Bool = true
    /// 域名白名单（空 = 不限制）
    var allowHosts: [String] = []

    init() {}

    init(allowNetwork: Bool = true, allowCookies: Bool = true, allowStorage: Bool = true, allowHosts: [String] = []) {
        self.allowNetwork = allowNetwork
        self.allowCookies = allowCookies
        self.allowStorage = allowStorage
        self.allowHosts = allowHosts
    }

    /// 这个主机能不能连：联网总开关关 ⇒ 一律不行；白名单非空 ⇒ 只认白名单 / 子域
    func allows(host: String) -> Bool {
        guard allowNetwork else { return false }
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !h.isEmpty else { return false }
        guard !allowHosts.isEmpty else { return true }
        return allowHosts.contains { allow in
            let a = allow.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !a.isEmpty else { return false }
            return h == a || h.hasSuffix("." + a)
        }
    }

    /// 默认档案（全开）
    var isDefault: Bool { self == JSSandboxPolicy() }

    /// 一句话摘要（列表里显示）
    var summary: String {
        if !allowNetwork { return "禁止联网" }
        var parts: [String] = ["联网"]
        if allowCookies { parts.append("Cookie") }
        if allowStorage { parts.append("缓存") }
        var s = "允许：" + parts.joined(separator: " / ")
        if !allowHosts.isEmpty { s += " · 仅 \(allowHosts.count) 个域名" }
        return s
    }
}

enum JSSandboxStore {
    static let prefix = "jsSandbox."

    static func policy(for id: String, defaults: UserDefaults = .standard) -> JSSandboxPolicy {
        guard !id.isEmpty, let data = defaults.data(forKey: prefix + id),
              let p = try? JSONDecoder().decode(JSSandboxPolicy.self, from: data) else { return JSSandboxPolicy() }
        return p
    }

    static func save(_ policy: JSSandboxPolicy, for id: String, defaults: UserDefaults = .standard) {
        guard !id.isEmpty else { return }
        guard let data = try? JSONEncoder().encode(policy) else { return }
        defaults.set(data, forKey: prefix + id)
    }

    static func reset(for id: String, defaults: UserDefaults = .standard) {
        guard !id.isEmpty else { return }
        defaults.removeObject(forKey: prefix + id)
    }

    /// 快捷判定（影视宿主用）
    static func allowsNetwork(id: String, host: String, defaults: UserDefaults = .standard) -> Bool {
        policy(for: id, defaults: defaults).allows(host: host)
    }

    static func allowsStorage(id: String, defaults: UserDefaults = .standard) -> Bool {
        policy(for: id, defaults: defaults).allowStorage
    }

    static func allowsCookies(id: String, defaults: UserDefaults = .standard) -> Bool {
        policy(for: id, defaults: defaults).allowCookies
    }
}
