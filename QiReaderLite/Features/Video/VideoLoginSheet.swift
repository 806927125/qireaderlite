import SwiftUI

// ⭐⭐⭐ 影视来源登录（build 1041）⭐⭐⭐
//
// 黑桃（heitao）这类站把播放页改成「会员专享」⇒ 必须登录才有播放配置（player_aaaa）
//   · 站方登录表单 = POST /index.php/user/login + 图形验证码 ⇒ App 里没法自动填 ⇒ **用内置浏览器登**
//   · BrowserSheet 每加载完一页会把 Cookie 头交回来（onCookieObserved）⇒ 这里马上存进 VideoLoginStore
//   · VideoJSRuntime.performFetch 抓取该源时带上这份 Cookie ⇒ 登录过的会员页才给播放配置
//
// 纯逻辑（拆/并/存/登录页地址）在 Core/VideoLogin.swift（Linux 门禁真跑）

/// 登录态仓（Documents/video_login.json）
final class VideoLoginStore: ObservableObject {
    static let shared = VideoLoginStore()

    /// 已登录的来源（界面靠它显示「已登录」）
    @Published private(set) var loggedIn: Set<String> = []
    private var book = VideoLoginBook()
    private let fileURL: URL

    init(fileURL: URL = AppPaths.documents.appendingPathComponent("video_login.json")) {
        self.fileURL = fileURL
        book = VideoLoginBook.decode((try? Data(contentsOf: fileURL)) ?? Data())
        loggedIn = Set(book.loggedInIds)
    }

    func cookie(for sourceId: String) -> String { book.cookie(for: sourceId) }
    func hasLogin(_ sourceId: String) -> Bool { book.hasLogin(sourceId) }

    /// 合并一次 Cookie 头；返回新增/变化的条数
    @discardableResult
    func merge(_ header: String, for sourceId: String) -> Int {
        let changed = book.merge(header, for: sourceId)
        if changed > 0 { save() }
        return changed
    }

    func clear(_ sourceId: String) {
        if book.clear(sourceId) { save() }
    }

    private func save() {
        loggedIn = Set(book.loggedInIds)
        try? book.encoded().write(to: fileURL, options: .atomic)
    }
}

/// 登录用内置浏览器：打开站方登录页，登完自动把 Cookie 存下来
struct VideoLoginSheet: View {
    let moduleId: String
    let name: String
    let loginURL: String
    /// 存到/变化了 Cookie 时回调（宿主用来 Toast）
    var onCookie: (Int) -> Void = { _ in }

    @ObservedObject private var store = VideoLoginStore.shared

    var body: some View {
        BrowserSheet(url: loginURL, title: name + " 登录", onFinish: { _, _, cookie in
            var changed = 0
            if !cookie.isEmpty { changed = store.merge(cookie, for: moduleId) }
            onCookie(changed)
        }, onCookieObserved: { cookie in
            // 每加载一页报一次 ⇒ 登录成功那一刻就落盘（不用等用户点关闭）
            if !cookie.isEmpty {
                let changed = store.merge(cookie, for: moduleId)
                if changed > 0 { onCookie(changed) }
            }
        })
    }
}
