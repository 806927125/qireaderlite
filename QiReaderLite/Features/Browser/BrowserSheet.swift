import SwiftUI
import WebKit

/// 内嵌浏览器 —— 书源的 `java.startBrowser` / `startBrowserAwait` 用它。
///
/// ## 为什么必须内嵌，不能跳系统 Safari
/// 聚合源的「🍅番茄登录 / 🔐注册书源 / 🏝用户后台 / 📐使用教程」这些按钮，
/// 全都是 **打开网页 → 用户扫码/授权 → 站方从页面里拿 token 或 cookie**。
/// 跳 Safari 的话，登录后的 cookie 落在 Safari 的罐里，**我们读不回来**，
/// 番茄的 token 就永远拿不到 → 番茄的书依然读不了。
///
/// ## 关键点
/// · `websiteDataStore = .default()` —— 共享 WK 的 cookie 罐，登录态留得住
/// · 关闭时把 WK 的 cookie **同步进 `HTTPCookieStorage.shared`** ——
///   引擎发请求走的是 URLSession，用的是 shared 那个罐，两边得对上
///
/// ## ⭐⭐⭐⭐⭐ cookie「有没有拿到」的结果窗口（2026-12-05 用户要求）
/// 以前：关掉浏览器就完了 ⇒ 用户根本不知道登录成没成、cookie 有没有进 App。
/// 现在：
/// · **地址栏下面一条实时状态条**：每加载完一页就数一次 cookie ⇒ 登录过程中就能看到
/// · **关闭时弹一个结果窗**：`✅ 已拿到 N 条（含登录态 cookie）` / `⚠️ 没拿到 cookie`
/// · **下滑关闭也同步**（`onDisappear` 兜底）+ Toast 提示 ⇒ 以前下滑关掉是**不同步**的
struct BrowserSheet: View {
    let url: String
    let title: String
    /// 关闭时把当前页面交回去（HTML / URL / Cookie 串）
    var onFinish: (String, String, String) -> Void
    /// ⭐⭐⭐⭐⭐ **每观察到一次 Cookie 变化就把 Cookie 头交回去**（2026-12-11 · 照抄 Leaflow 的 `onCookieObserved`）⭐⭐⭐⭐⭐
    ///   ⇒ 以前只有「关闭时」才交 ⇒ 登录面板**看不到**浏览器里到底拿到了什么 ⭐⭐⭐
    ///   ⇒ 现在：**每加载完一页就报一次** ⇒ 登录面板能实时显示「浏览器里观察到的 Cookie」⭐⭐⭐
    var onCookieObserved: (String) -> Void = { _ in }
    /// ⭐⭐⭐ **书源请求头（含登录头）**（2026-12-17 用户：「段评有些书源点开弹窗出来但是加载不了」）⭐⭐⭐
    ///   起点系（qimo 等）评论页要 Authorization Bearer Token ⇒ 首次加载带进 URLRequest ⭐⭐⭐
    var headers: [String: String] = [:]

    @Environment(\.dismiss) private var dismiss
    @State private var webView: WKWebView?
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var address = ""

    // ⭐⭐⭐⭐⭐ cookie 状态（2026-12-05）
    @State private var cookieNames: [String] = []
    @State private var showCookieResult = false
    @State private var cookieVerdict = ""
    @State private var cookieDetail: [String] = []
    @State private var pendingHTML = ""
    @State private var pendingURL = ""
    @State private var pendingCookie = ""
    /// `onFinish` 只许调一次（按钮关 / 下滑关 / 结果窗关 三条路）
    @State private var didFinish = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                addressBar
                cookieBar
                Divider()
                BrowserWebView(url: url,
                               webView: $webView,
                               headers: headers,
                               onNav: { back, fwd in canGoBack = back; canGoForward = fwd },
                               onLoaded: { refreshCookies() })
            }
            .navigationTitle(title.isEmpty ? "浏览器" : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { close() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { webView?.goBack() } label: { Image(systemName: "chevron.left") }
                        .disabled(!canGoBack)
                    Button { webView?.goForward() } label: { Image(systemName: "chevron.right") }
                        .disabled(!canGoForward)
                    Button { reload() } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            // ⭐⭐⭐⭐⭐ **结果窗口**（用户：「加个 cookie 有没有获取成功的窗口」）⭐⭐⭐⭐⭐
            .alert("cookie 获取结果", isPresented: $showCookieResult) {
                Button("知道了") { finishAndDismiss() }
            } message: {
                Text(cookieVerdict + (cookieDetail.isEmpty ? "" : "\n\n" + cookieDetail.joined(separator: "\n")))
            }
            .onAppear { refreshCookies() }
            // ⭐⭐⭐ **下滑关闭的兜底**（以前下滑关掉【不同步】⇒ cookie 白拿）⭐⭐⭐
            .onDisappear { syncOnDisappear() }
        }
    }

    private var addressBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            TextField("地址", text: $address)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { go(address) }
            Button { go(address) } label: {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.bg)
    }

    /// ⭐⭐⭐⭐⭐ **实时 cookie 状态条**（登录过程中就能看到「有没有拿到」）⭐⭐⭐⭐⭐
    private var cookieBar: some View {
        HStack(spacing: 6) {
            Image(systemName: cookieNames.isEmpty ? "exclamationmark.triangle" : "checkmark.seal.fill")
                .font(.system(size: 11))
                .foregroundStyle(cookieNames.isEmpty ? Theme.sub : Color.green)
            Text(cookieNames.isEmpty
                 ? "还没有 cookie（登录成功后会出现在这里）"
                 : "已有 \(cookieNames.count) 条 cookie：" + cookieNames.prefix(4).joined(separator: "、"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
            Spacer()
            Button { refreshCookies() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.sub)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Theme.bg)
    }

    private func go(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "https://" + s }
        if let u = URL(string: s) { webView?.load(URLRequest(url: u)) }
    }

    private func reload() {
        webView?.reload()
    }

    /// ⭐ 每加载完一页就数一次 cookie（登录完马上能看到）
    private func refreshCookies() {
        guard let wv = webView else { return }
        Task { @MainActor in
            let (cookie, names) = await Self.syncCookies(from: wv)
            cookieNames = names
            // ⭐⭐⭐⭐⭐ **观察到的 Cookie 头交回宿主**（Leaflow 的 `_latestObservedCookieHeader`）⭐⭐⭐⭐⭐
            //   ⚠️ 只**观察 + 展示**，**不写登录头槽**（那个槽归站方管 ⇒ 宿主写它就是历史那个坑）⭐⭐⭐
            onCookieObserved(cookie)
        }
    }

    /// 关闭：把页面 HTML / 当前 URL / cookie 交回去 **并弹结果窗**
    private func close() {
        guard let wv = webView else {
            finish(html: "", url: "", cookie: "")
            return
        }
        let current = wv.url?.absoluteString ?? ""
        Task { @MainActor in
            let html = await Self.html(of: wv)
            let (cookie, names) = await Self.syncCookies(from: wv)
            pendingHTML = html
            pendingURL = current
            pendingCookie = cookie
            cookieNames = names
            let verdict = CookieVerdict.make(for: names)
            cookieVerdict = verdict.title
            cookieDetail = verdict.detail
            showCookieResult = true
        }
    }

    private func finishAndDismiss() {
        finish(html: pendingHTML, url: pendingURL, cookie: pendingCookie)
    }

    private func finish(html: String, url: String, cookie: String) {
        guard !didFinish else { return }
        didFinish = true
        onFinish(html, url, cookie)
        dismiss()
    }

    /// ⭐⭐⭐ **下滑关闭的兜底**：同步 cookie + Toast（不拦截下滑）⭐⭐⭐
    private func syncOnDisappear() {
        guard !didFinish else { return }
        guard let wv = webView else { return }
        didFinish = true
        let current = wv.url?.absoluteString ?? ""
        Task { @MainActor in
            let (cookie, names) = await Self.syncCookies(from: wv)
            onFinish("", current, cookie)
            let verdict = CookieVerdict.make(for: names)
            Toast.show(verdict.title)
        }
    }

    /// 页面 HTML
    private static func html(of wv: WKWebView) async -> String {
        await withCheckedContinuation { cont in
            wv.evaluateJavaScript("document.documentElement.outerHTML") { v, _ in
                cont.resume(returning: (v as? String) ?? "")
            }
        }
    }

    /// 把 WK 的 cookie 同步进 `HTTPCookieStorage.shared`（引擎发请求用那个罐）
    /// - Returns: (cookie 串, cookie 名字列表)
    private static func syncCookies(from wv: WKWebView) async -> (String, [String]) {
        let all = await allCookies(of: wv)
        var parts: [String] = []
        var names: [String] = []
        for c in all {
            // 只同步当前站点的（别把别的站的 cookie 倒过去）
            if let host = wv.url?.host, !c.domain.contains(host) && !host.contains(c.domain) { continue }
            HTTPCookieStorage.shared.setCookie(c)
            parts.append("\(c.name)=\(c.value)")
            if !names.contains(c.name) { names.append(c.name) }
        }
        // ⭐⭐⭐ **写罐后落盘**（2026-12-17）⇒ 会话 cookie（起点 ywkey/ywguid）重启不丢 ⭐⭐⭐
        CookieJar.persist()
        return (parts.joined(separator: "; "), names)
    }

    /// 只数当前站点的 cookie 名字（状态条用，不写罐）
    private static func cookieNames(of wv: WKWebView) async -> [String] {
        let all = await allCookies(of: wv)
        var names: [String] = []
        for c in all {
            if let host = wv.url?.host, !c.domain.contains(host) && !host.contains(c.domain) { continue }
            if !names.contains(c.name) { names.append(c.name) }
        }
        return names
    }

    private static func allCookies(of wv: WKWebView) async -> [HTTPCookie] {
        let store = wv.configuration.websiteDataStore.httpCookieStore
        return await withCheckedContinuation { cont in
            store.getAllCookies { cont.resume(returning: $0) }
        }
    }
}

/// WKWebView 的 SwiftUI 壳
private struct BrowserWebView: UIViewRepresentable {
    let url: String
    @Binding var webView: WKWebView?
    /// ⭐⭐⭐ 书源请求头（含登录头）⇒ 首次加载带上（2026-12-17 段评「弹窗加载不了」）⭐⭐⭐
    var headers: [String: String] = [:]
    var onNav: (Bool, Bool) -> Void
    /// ⭐ 每加载完一页（登录跳转回来也算）⇒ 让外面数一次 cookie
    var onLoaded: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        // ⚠️ 必须是 default：共享的 cookie 罐，登录态才留得住
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        webView = wv
        if let u = URL(string: url) {
            // ⭐⭐⭐ 首次请求带书源头（Authorization 这类登录头）；后续跳转靠共享 cookie 罐 ⭐⭐⭐
            var req = URLRequest(url: u)
            for (name, value) in headers { req.setValue(value, forHTTPHeaderField: name) }
            wv.load(req)
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: BrowserWebView
        init(_ p: BrowserWebView) { parent = p }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onNav(webView.canGoBack, webView.canGoForward)
            parent.onLoaded()
        }
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(.allow)
        }
    }
}
