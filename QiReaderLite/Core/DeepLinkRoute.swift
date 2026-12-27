import Foundation

// ⭐⭐⭐ 深链路由（build 1047 · 快捷指令 / Spotlight / Handoff 共用）⭐⭐⭐
//
// qireaderlite://search?q=剑来  ⇒ 切到搜索页并搜
// qireaderlite://book?id=xxx      ⇒ 打开书架上某本书
// qireaderlite://home             ⇒ 回书架
//
// 纯 Foundation ⇒ 沙盒能真编真测（AppRouter 只负责把路由结果落到界面）

enum DeepLinkRoute: Equatable {
    case search(String)
    case book(String)
    case home
    /// ⭐ 分享扩展转交过来的文字 / 链接（qireaderlite://share?text=…）
    case share(String)
}

enum DeepLink {
    static let scheme = "qireaderlite"

    static func route(for url: URL) -> DeepLinkRoute? {
        route(for: url.absoluteString)
    }

    static func route(for urlString: String) -> DeepLinkRoute? {
        let t = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: t), comps.scheme?.lowercased() == scheme else { return nil }
        let host = (comps.host ?? "").lowercased()
        func q(_ name: String) -> String {
            (comps.queryItems ?? []).first { $0.name.lowercased() == name }?.value ?? ""
        }
        switch host {
        case "search":
            let kw = q("q").isEmpty ? q("keyword") : q("q")
            return .search(kw)
        case "book":
            return .book(q("id"))
        case "share":
            return .share(q("text"))
        case "home", "":
            return .home
        default:
            return nil
        }
    }
}
