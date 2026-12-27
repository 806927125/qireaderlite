import UIKit

// ⭐⭐⭐ 分享扩展（build 1050 · P4 补余）⭐⭐⭐
//
// 在别的 App（浏览器 / 微信 / 笔记…）里点「分享 → 轻阅」：
//   读出分享的文字或链接 ⇒ 拼成 qireaderlite://share?text=… ⇒ 打开轻阅 ⇒ 应用里接住：
//     · 书源 JSON / 配置分享码 / 进度码 ⇒ 直接导入
//     · 其它文字 / 链接 ⇒ 带回搜索框
//   ⚠️ 扩展本身不存数据（不靠 App Group）：只负责把文本交给主 App

final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()
    private var handled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        statusLabel.text = "正在把内容交给轻阅…"
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.font = .systemFont(ofSize: 15, weight: .medium)
        statusLabel.textColor = .label
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !handled else { return }
        handled = true
        collectText { [weak self] text in
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                self?.statusLabel.text = "没读到可分享的文字或链接"
                return
            }
            var comps = URLComponents()
            comps.scheme = "qireaderlite"
            comps.host = "share"
            // 太长就截一下（待在 URL 里，得控长度）
            comps.queryItems = [URLQueryItem(name: "text", value: String(cleaned.prefix(2000)))]
            guard let url = comps.url else {
                self?.statusLabel.text = "内容没法转交（拼不出链接）"
                return
            }
            self?.extensionContext?.open(url) { ok in
                DispatchQueue.main.async {
                    if ok {
                        self?.extensionContext?.completeRequest(returningItems: nil)
                    } else {
                        self?.statusLabel.text = "打不开轻阅（先确认已安装）"
                    }
                }
            }
        }
    }

    /// 从分享上下文里收文字 / 链接（拿不到就返回空串）
    private func collectText(_ done: @escaping (String) -> Void) {
        var texts: [String] = []
        let group = DispatchGroup()
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        for item in items {
            for provider in (item.attachments ?? []) {
                let type: String
                if provider.hasItemConformingToTypeIdentifier("public.url") {
                    type = "public.url"
                } else if provider.hasItemConformingToTypeIdentifier("public.plain-text") {
                    type = "public.plain-text"
                } else {
                    continue
                }
                group.enter()
                provider.loadItem(forTypeIdentifier: type, options: nil) { data, _ in
                    if let url = data as? URL {
                        texts.append(url.absoluteString)
                    } else if let s = data as? String {
                        texts.append(s)
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { done(texts.joined(separator: "\n")) }
    }
}
