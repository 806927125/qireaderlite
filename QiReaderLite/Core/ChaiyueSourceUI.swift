import Foundation
import SwiftUI
import UIKit
import LegadoEngine

#if canImport(WebKit) && !os(Linux)
// ⭐⭐⭐⭐⭐ **轻阅的浏览器 / 验证码 呈现入口**（2026-11-21 移植柴阅的登录配套设施）⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么需要它**：
//   柴阅的 `SourceUIDelegate` 要求宿主实现「浏览器 / 验证码 / toast / 复制 / 外链 / 视频」⭐⭐⭐
//   ⇒ 轻阅之前**没有实现** ⇒ 站方登录要开浏览器/要验证码时 ⇒ **静默失败** ⭐⭐⭐
//   ⇒ 聚合源的「🍅番茄登录 / 🔐注册书源 / 🏝用户后台」这些按钮**全是浏览器流程** ⭐⭐⭐
//     ⇒ 浏览器不工作 ⇒ 拿不到 token/cookie ⇒ **登录永远失败** ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **为什么用轻阅自己的 `BrowserSheet`（而不是柴阅的 WebViewRenderer）**：
//   · 轻阅的 `BrowserSheet` **已经写好**了（注释里就写着「书源的 java.startBrowser 用它」）⭐⭐⭐
//     但**一直没人调用** ⇒ 现在把它接上 ⭐⭐⭐
//   · 用户可见、可交互（地址栏/前进后退）⇒ 登录体验对 ⭐⭐⭐
//   · `html` 场景（站方直接给 HTML）⇒ 有 URL 就直接加载 URL；只有 HTML 就用可见浮层
//     （2026-12-13 起**不再走后台不可见渲染** ⇒ 登录按钮「不会跳转」的根因）⭐⭐⭐
//
// ⭐⭐⭐ **全局入口的必要性**：`SourceUIDelegate` 的方法在**引擎工作线程**上被调用
//   ⇒ 必须切到主线程 ⇒ 且 SwiftUI 的 `.sheet` 只能挂在 View 上 ⇒ ⇒ 需要一个**全局的 @MainActor 持有者** ⭐⭐⭐

// MARK: - 全局浏览器入口（App 根 View 用 `.sheet(item:)` 挂它）

/// ⭐⭐⭐⭐⭐ **全局浏览器入口**（引擎 → 主线程 → SwiftUI 的唯一桥梁）⭐⭐⭐
@MainActor
final class BrowserPresenter: ObservableObject {
    static let shared = BrowserPresenter()

    /// 当前要呈现的浏览器（`nil` = 没在呈现）
    @Published var item: BrowserItem?

    /// ⭐⭐⭐⭐⭐ **阅读器在场吗**（2026-11-27 真机「段评的浏览器要先回详情页才看得到」）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **为什么需要**（真机实证）⭐⭐⭐：
    ///   浏览器原本用 `.sheet(item:)` 挂在 **App 根 View** 上 ⇒ 而阅读器是 **`fullScreenCover`**
    ///   ⇒ ⇒ **fullScreenCover 的呈现层级高于根上的 sheet** ⇒ **浏览器被压在阅读器下面** ⭐⭐⭐
    ///   ⇒ ⇒ 用户看到的现象：「点段评 → 浏览器不见了 → 得先关掉阅读器回详情页才看得到」⭐⭐⭐
    ///   ⇒ 正解：**浏览器改挂在【阅读器那一层】**（柴阅原版就是「浏览器浮在阅读器之上」）⭐⭐⭐
    ///   ⇒ 本标志用来决定「这次浏览器由根 View 还是由阅读器承载」⭐⭐⭐
    @Published var readerPresented = false

    /// ⭐⭐⭐ 呈现一个浏览器页面；关闭时把 (html, url, cookie) 交回去 ⭐⭐⭐
    ///   ⭐⭐⭐ 2026-12-17 段评「弹窗加载不了」⇒ 多了 headers（书源请求头，含登录头；默认空 ⇒ 旧调用点不断）⭐⭐⭐
    func present(url: String, title: String,
                 headers: [String: String] = [:],
                 onFinish: @escaping (String, String, String) -> Void,
                 onCookieObserved: @escaping (String) -> Void = { _ in }) {
        // ⚠️ **阅读器在场 ⇒ 由阅读器承载**（否则会被阅读器盖住 ⇒ 看不见）⭐⭐⭐
        item = BrowserItem(url: url, title: title, onReader: readerPresented,
                           headers: headers, onFinish: onFinish, onCookieObserved: onCookieObserved)
    }

    /// ⭐⭐⭐ **阅读器消失时**（用户直接关阅读器，浏览器还开着）⇒ 把浏览器收掉并**回调 nil** ⭐⭐⭐
    ///   ⚠️ 不回调 ⇒ 站方那边等的 `startBrowserAwait` 结果**永远不来** ⇒ 卡死 ⭐⭐⭐
    func dismissIfReading() {
        guard let item, item.onReader else { return }
        self.item = nil
        item.onFinish("", "", "")   // 空内容 ⇒ 调用方按「没有结果」处理 ⭐⭐⭐
    }
}

/// ⭐⭐⭐ **一次浏览器呈现**（`Identifiable` ⇒ `.sheet(item:)` 要用）
struct BrowserItem: Identifiable {
    let id = UUID()
    let url: String
    let title: String
    /// ⭐⭐⭐⭐⭐ **这次浏览器该由【阅读器】承载吗**（2026-11-27）⭐⭐⭐⭐⭐
    ///   · `true`  ⇒ 阅读器在场 ⇒ 由**阅读器那层**的 `.sheet` 呈现（浮在阅读器之上）⭐⭐⭐
    ///   · `false` ⇒ 没有阅读器 ⇒ 由 **App 根 View** 的 `.sheet` 呈现（详情页/书架等场景）⭐⭐⭐
    let onReader: Bool
    /// ⭐⭐⭐ **书源请求头（含登录头）**（2026-12-17 段评「弹窗加载不了」）⇒ 首次加载带进 URLRequest ⭐⭐⭐
    let headers: [String: String]
    /// 关闭时回传：页面 HTML / 当前 URL / cookie 串
    let onFinish: (String, String, String) -> Void
    /// ⭐⭐⭐ **每观察到一次 Cookie 变化就回传 Cookie 头**（2026-12-11 · 照抄 Leaflow）⭐⭐⭐
    let onCookieObserved: (String) -> Void
}

// MARK: - 柴阅的 `SourceInteractionPresenter` 实现

/// ⭐⭐⭐⭐⭐ **轻阅实现柴阅的 `SourceInteractionPresenter`**（2026-11-21 移植柴阅）⭐⭐⭐
///
/// ⇒ 柴阅的 `PlatformSourceUI`（= `SourceUIDelegate` 的完整实现）通过它把
///   「开浏览器 / 要验证码 / 复制 / 外链 / 视频」交给轻阅的 UI ⭐⭐⭐
@MainActor
final class ChaiyueInteractionPresenter: NSObject, LegadoEngineHost.InteractionPresenter {
    static let shared = ChaiyueInteractionPresenter()

    /// ⭐⭐⭐ **浏览器**（`java.startBrowser` / `startBrowserAwait` / `showBrowser`）⭐⭐⭐
    func presentBrowser(_ request: LegadoEngineHost.BrowserRequest,
                        completion: @escaping @MainActor @Sendable (LegadoEngineHost.BrowserResult?) -> Void) {
        // ⭐⭐⭐⭐⭐ **html 场景也必须【可见】**（2026-12-13 真机「有些网页登录按钮不会跳转」）⭐⭐⭐⭐⭐
        //   ⚠️⚠️⚠️ 旧实现：html 非空 ⇒ 柴阅 `renderWebView` **后台不可见渲染** ⭐⭐⭐
        //     ⇒ NovelHub 的 `nhOpenLogin`（番茄/爱丽丝…登录）全走 `java.showBrowser(url, html)`
        //     ⇒ 用户**根本看不到浏览器** ⇒ 「点了登录没反应」；而直接 `startBrowser(url)`
        //       的平台走下面的可见路径 ⇒ 「有些又可以」⭐⭐⭐
        //   ⇒ 修法：
        //     · html + 可用 http(s) URL ⇒ **可见完整浏览器直接加载 URL**
        //       （真实 WKWebView 带正常请求头 ⇒ 页面干净、可交互、AJAX 登录可用）⭐⭐⭐
        //     · 只有 html、没有可用 URL ⇒ **可见浮层**（loadHTMLString）⇒ 看得到、能交互 ⭐⭐⭐
        let hasHTML = !(request.html ?? "").isEmpty
        let urlUsable: Bool = {
            guard let u = URL(string: request.url), let scheme = u.scheme?.lowercased() else { return false }
            return (scheme == "http" || scheme == "https") && u.host != nil
        }()
        if hasHTML && !urlUsable {
            ChaiyueBrowserOverlayBridge.present(request: request,
                                          environment: ChaiyueRuntime.environment) { result in
                if request.waitsForResult {
                    completion(result)
                } else {
                    completion(nil)
                }
            }
            return
        }
        // ⭐⭐⭐⭐⭐ **【浮层】场景（`showReadingBrowser` = 段评等）⇒ 用柴阅的轻量浮层浏览器** ⭐⭐⭐⭐⭐
        //   2026-11-27 真机：「点段评反应很慢」⇒ 原因：宿主用的是**完整 `BrowserSheet`**
        //   （每次**现建 WKWebView** + 完整 NavigationStack/地址栏）⇒ 首帧慢 ⭐⭐⭐
        //   ⇒ 柴阅原版的段评是 **0.8 屏高浮层 + 无地址栏** ⇒ 轻得多、快得多 ⭐⭐⭐
        //   ⇒ 而且它用 **UIKit present 到「最顶层 VC」** ⇒ **天然浮在阅读器之上**（不用再靠 sheet 层级）⭐⭐⭐
        if !hasHTML, case .sheet = request.style {
            // ⭐⭐⭐⭐⭐ **【浮层】= 段评等 ⇒ 柴阅的轻量浮层 + **cookie 同步** ⭐⭐⭐⭐⭐
            //   ⇒ 段评页**带站方登录态** ⇒ 打开即用（不再等站方/跳登录 ⇒ 那个「很慢」）⭐⭐⭐
            //   ⇒ 而且它 UIKit present 到**最顶层 VC** ⇒ 天然浮在阅读器之上 ⭐⭐⭐
            ChaiyueBrowserOverlayBridge.present(request: request,
                                          environment: ChaiyueRuntime.environment) { result in
                if request.waitsForResult {
                    completion(result)
                } else {
                    completion(nil)
                }
            }
            return
        }
        // ⭐⭐⭐ **其余 URL 场景（登录等完整浏览器）⇒ 弹轻阅自己的 `BrowserSheet`**（用户可见可交互）⭐⭐⭐
        //   ⚠️⚠️ **也要同步 cookie**（2026-11-27）⭐⭐⭐：宿主自己实现 presenter ⇒ 绕过了柴阅
        //     `PlatformSourceUI.present` 里的 cookie 同步 ⇒ 登录页/站方页**没有站方登录态**
        //   ⇒ 现在呈现前 push、关闭后 pull ⇒ 与柴阅行为一致 ⭐⭐⭐
        let environment = ChaiyueRuntime.environment
        Task { @MainActor in
            await ChaiyueBrowserOverlayBridge.prepareCookies(url: request.url, environment: environment)
            BrowserPresenter.shared.present(url: request.url, title: request.title, headers: request.headers, onFinish: { html, url, _ in
                Task { @MainActor in
                    await ChaiyueBrowserOverlayBridge.collectCookies(url: url.isEmpty ? request.url : url,
                                                            environment: environment,
                                                            sourceKey: request.sourceKey)
                    // ⚠️⚠️ **站方在等结果时必须回 URL 与 HTML** ⭐⭐⭐
                    //   （不等待时也给 URL，站方能用它做后续）⭐⭐⭐
                    if request.waitsForResult {
                        completion(LegadoEngineHost.BrowserResult(url: url, body: html))
                    } else {
                        completion(nil)
                    }
                }
            }, onCookieObserved: { _ in
                // ⭐⭐⭐⭐⭐ **每加载完一页就把 cookie 拉回引擎**（2026-12-13「网页登录了状态不会保存」）⭐⭐⭐⭐⭐
                //   ⚠️ 以前只在**关闭时**拉 ⇒ 站方在浏览器还开着时就要读 cookie
                //     （`loginCheckJs` / `java.ajax` 判登录）⇒ 读到空 ⇒ 「登录了还抓不到登录状态」⭐⭐⭐
                //   ⇒ 现在逐页回收 ⇒ 登录成功那一刻引擎里就有 cookie ⭐⭐⭐
                Task { @MainActor in
                    await ChaiyueBrowserOverlayBridge.collectCookies(url: request.url,
                                                            environment: environment,
                                                            sourceKey: request.sourceKey)
                }
            })
        }
        return
    }

    /// ⭐⭐⭐⭐⭐ **验证码**（`java.getVerificationCode`）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **真机 bug（2026-12-12 用户截图）** ⭐⭐⭐：
    ///   旧实现 `alert.message = imageURL` ⇒ 用户看到的是**一长串 `data:image/png;base64,iVBOR…`**
    ///   ⇒ **图片从来没被画出来** ⇒ 「这个验证码是啥都不知道」⇒ 登录卡死 ⭐⭐⭐
    ///
    /// ⭐⭐⭐ 现在：**真的把图画出来**（`data:` 解 base64 / `http(s)` 异步加载）+ 输入框 + 取消/确定 +「换一张」
    func presentVerificationCode(imageURL: String, sourceKey: String,
                                 completion: @escaping @MainActor @Sendable (String?) -> Void) {
        guard let top = ChaiyueRuntime.topPresenter else { completion(nil); return }
        // ⚠️⚠️ `completion` 是 **@MainActor @Sendable** ⇒ 这个闭包（非隔离）里不能直接调
        //   ⇒ 包一层 Task（与 `clearLoginHeader` 那次 CI 实锤同一类问题）⭐⭐⭐
        let finish: (String?) -> Void = { code in
            Task { @MainActor in
                top.dismiss(animated: true)
                completion(code)
            }
        }
        let host = UIHostingController(rootView: VerificationCodeSheet(imageURL: imageURL, onDone: finish))
        // ⚠️ **不许下滑关掉**：下滑不会回调 ⇒ 引擎那边 `getVerificationCode` 的 Promise 永远悬着 ⭐⭐⭐
        host.isModalInPresentation = true
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        top.present(host, animated: true)
    }

    /// ⭐⭐⭐ **复制文本**（`java.copyText`）⭐⭐⭐
    func copyText(_ text: String) {
        UIPasteboard.general.string = text
    }

    /// ⭐⭐⭐ **外部链接**（`java.openUrl` 的非网页 scheme）⭐⭐⭐
    func openExternalURL(_ url: URL) {
        UIApplication.shared.open(url)
    }

    /// ⭐⭐⭐ **视频播放器**（`java.openVideoPlayer`）⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **真机（2026-12-21）：UAA / 禁漫 点视频直接跳系统 Safari** ⭐⭐⭐⭐⭐
    ///   旧实现是 `UIApplication.shared.open(u)` ⇒ 把地址**甩给系统浏览器** ⭐⭐⭐
    ///   ⇒ 站方本来有 try/catch 兜底到 `java.startBrowser`（宿主**内置**浏览器），
    ///     但 openVideoPlayer **不抛错** ⇒ 兜底永不触发 ⇒ **必跳 Safari** ⭐⭐⭐
    /// ⇒ 现在：**App 内播**（AVPlayer：m3u8 / mp4 都行，站方请求头也带上 ⇒ CDN 防盗链不失效）⭐⭐⭐
    ///   ⇒ 拿不到可播地址 ⇒ 退回**内置浏览器**（不是系统 Safari）⭐⭐⭐
    func presentVideoPlayer(url: String, title: String?, sourceKey: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // ⭐⭐⭐ 地址可能带 `url<分隔符>{headers}`（Legado 逗号 / 站方自定义）⇒ 统一拆 ⭐⭐⭐
        guard let split = VideoURLResolver.split(trimmed),
              let u = URL(string: split.url) else {
            BrowserPresenter.shared.present(url: trimmed, title: title ?? "视频播放器", headers: [:],
                                           onFinish: { _, _, _ in })
            return
        }
        guard let top = ChaiyueRuntime.topPresenter else { return }
        let player = DirectVideoPlayerView(url: u, headers: split.headers, title: title ?? "视频播放器") {
            top.dismiss(animated: true)
        }
        let host = UIHostingController(rootView: player)
        top.present(host, animated: true)
    }
}

// MARK: - 验证码面板（2026-12-12）

/// ⭐⭐⭐⭐⭐ **验证码面板**（真机：旧弹窗把 data URL 当文本显示 ⇒ 图片根本没画出来）⭐⭐⭐⭐⭐
struct VerificationCodeSheet: View {
    let imageURL: String
    let onDone: (String?) -> Void

    @State private var code = ""
    @State private var image: UIImage?
    @State private var failed = false
    @State private var loading = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(8)
                    } else if failed {
                        Text("验证码图片加载失败\n点「换一张」重试")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
                .frame(minHeight: 140)

                // ⚠️⚠️ **不能用 `.numberPad`**（旧弹窗就是这么写的）⭐⭐⭐
                //   ⇒ 验证码常常是**数字 + 字母**（用户实证：「弹出的是数字键盘不能切换」）
                //   ⇒ `.asciiCapable` = 字母数字键盘（带 123 键，能切数字）⭐⭐⭐
                //   ⚠️ 关掉自动大写 / 自动纠正：验证码**区分大小写** ⇒ 自动纠正会把它改坏 ⭐⭐⭐
                TextField("验证码", text: $code)
                    .keyboardType(.asciiCapable)
                    .textContentType(.oneTimeCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 20, weight: .medium, design: .monospaced))

                // ⚠️⚠️ **data URL 的图换不了**（站方一次性下发、图片已内嵌在地址里）⭐⭐⭐
                //   ⇒ 以前照样给「换一张」⇒ 点了还是同一张 ⇒ 骗人 ⭐⭐⭐
                if !VerificationImage.isDataURL(imageURL) {
                    Button { Task { await load() } } label: {
                        Label("换一张", systemImage: "arrow.clockwise")
                            .font(.footnote)
                    }
                    .disabled(loading)
                } else {
                    Text("这张图是站方一次性下发的（内嵌在地址里）⇒ 换不了；要新的请重新触发登录")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(20)
            .navigationTitle("请输入验证码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onDone(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") { onDone(code) }
                }
            }
            .task { await load() }
        }
    }

    /// ⭐⭐⭐ **把 URL 变成图**：`data:` 解 base64 / `http(s)` 异步加载 ⭐⭐⭐
    private func load() async {
        loading = true
        failed = false
        image = nil
        defer { loading = false }
        let raw = imageURL.trimmingCharacters(in: .whitespacesAndNewlines)
        // ① `data:image/png;base64,XXXX` ⇒ 载荷解析抽在纯函数里（门禁能真跑）⭐⭐⭐
        if VerificationImage.isDataURL(raw) {
            if let data = VerificationImage.dataURLPayload(raw), let img = UIImage(data: data) {
                image = img
            } else {
                failed = true
            }
            return
        }
        // ② 普通 http(s) ⇒ 异步拉
        guard let url = URL(string: raw) else { failed = true; return }
        // ⭐⭐⭐⭐⭐ **必须带 UA / Referer**（2026-12-12）⭐⭐⭐⭐⭐
        //   ⇒ 站方验证码接口常按 UA / Referer 判定（换个 UA 就给**另一张图** ⇒ 填的码对不上）⭐⭐⭐
        var req = URLRequest(url: url)
        req.setValue(EngineLogPanel.userAgent, forHTTPHeaderField: "User-Agent")
        if let scheme = url.scheme, let host = url.host {
            req.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            if let img = UIImage(data: data) { image = img } else { failed = true }
        } catch {
            failed = true
        }
    }
}

#endif
