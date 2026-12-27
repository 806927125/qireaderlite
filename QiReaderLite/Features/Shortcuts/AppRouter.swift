import SwiftUI

// ⭐⭐⭐ 深链路由（build 1047）：快捷指令 / Spotlight / Handoff 都往这儿扔 ⭐⭐⭐
//
// 路由解析在 Core/DeepLinkRoute.swift（纯逻辑，沙盒真测）；这里只把结果落到界面：
//   · 切 tab（0 终端 / 2 搜索）
//   · pendingSearch ⇒ SearchView 看到后填关键词并搜
//   · pendingBookId ⇒ BookshelfView 看到后直接开书

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var tab: Int = 0
    @Published var pendingSearch: String?
    @Published var pendingBookId: String?
    /// ⭐ 分享扩展转交过来的文字 / 链接（build 1050）
    @Published var pendingShare: String?

    func goHome() { tab = 0 }
    func search(_ keyword: String) { pendingSearch = keyword; tab = 2 }
    func openBook(_ id: String) { pendingBookId = id; tab = 0 }

    /// 外部 URL（qireaderlite://search?q=… / book?id=… / home）
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard let route = DeepLink.route(for: url) else { return false }
        apply(route)
        return true
    }

    func apply(_ route: DeepLinkRoute) {
        switch route {
        case .search(let kw):
            if kw.isEmpty { tab = 2 } else { search(kw) }
        case .book(let id):
            if id.isEmpty { tab = 0 } else { openBook(id) }
        case .share(let text):
            if text.isEmpty { tab = 0 } else { pendingShare = text; tab = 0 }
        case .home:
            tab = 0
        }
    }
}
