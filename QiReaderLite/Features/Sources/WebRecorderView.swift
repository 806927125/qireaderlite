import SwiftUI
import WebKit
import UIKit

// ⭐⭐⭐⭐⭐ **内置浏览器录制**（2026-12-25 用户：「内置浏览器录制」）⭐⭐⭐⭐⭐
//
//   · 在 App 里打开目标站点，hook fetch / XMLHttpRequest，把真实接口请求录下来
//   · 列表里点一条即可复制 URL（拿去当 searchUrl / 目录接口 / 正文接口）
//   · 比让 AI 猜接口准得多；录到的请求可以配合「AI 书源生成器」「规则调试器」用
struct RecordedRequest: Identifiable, Equatable {
    let id = UUID()
    let kind: String     // fetch / xhr
    let method: String
    let url: String
    let body: String
}

struct WebRecorderView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = "https://"
    @State private var pageURL = ""
    @State private var goToken = 0
    @State private var requests: [RecordedRequest] = []
    /// ⭐ 录制 → 书源草稿（build 1046 · P4）：把录到的请求推成一份草稿书源
    @State private var draftTemplate: SourceTemplate?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("https://example.com", text: $urlText)
                        .font(.system(size: 12, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(8)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                    Button("打开") {
                        goToken += 1
                    }
                    .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                RecorderWebView(loadURL: urlText, goToken: goToken,
                                onRequests: { requests = $0 },
                                onPageURL: { pageURL = $0 })
                    .frame(height: 300)

                HStack {
                    Text("已录制 \(requests.count) 个请求" + (pageURL.isEmpty ? "" : " · " + pageURL))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                    Spacer()
                    Button("生成书源草稿") { makeDraft() }
                        .font(.system(size: 12))
                        .disabled(requests.isEmpty)
                    Button("清空") { requests.removeAll() }
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)

                List {
                    ForEach(requests, id: \.id) { r in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.kind.uppercased() + " " + r.method + (r.body.isEmpty ? "" : " · body \(r.body.count) 字"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                            Text(r.url)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(3)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            UIPasteboard.general.string = r.url
                            Toast.show("已复制 URL")
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("浏览器录制")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $draftTemplate) { t in SourceTemplateDetailSheet(template: t) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }
}

extension WebRecorderView {
    /// ⭐ 录制 → 书源草稿（build 1046 · P4 第 9 项）
    fileprivate func makeDraft() {
        let reqs = requests.map { RecordedSourceGen.Req(kind: $0.kind, method: $0.method, url: $0.url, body: $0.body) }
        let site = pageURL.isEmpty ? urlText : pageURL
        let d = RecordedSourceGen.draft(siteURL: site, requests: reqs)
        draftTemplate = SourceTemplate(id: "recorded-draft", name: "录制草稿", site: "录制生成",
                                       summary: "从录到的 \(requests.count) 个请求推的草稿（★\(d.confidence)）",
                                       json: d.json, tips: d.notes)
    }
}

/// WKWebView 包装：注入 fetch / XHR hook，把请求通过 messageHandler 回传
struct RecorderWebView: UIViewRepresentable {
    let loadURL: String
    let goToken: Int
    let onRequests: ([RecordedRequest]) -> Void
    let onPageURL: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        let js = """
        (function(){
          function post(o){ try { window.webkit.messageHandlers.recorder.postMessage(o); } catch(e){} }
          var of = window.fetch;
          if (of) {
            window.fetch = function(input, init){
              try {
                var u = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
                var m = (init && init.method) || (input && input.method) || 'GET';
                var b = (init && typeof init.body === 'string') ? init.body.slice(0, 600) : '';
                post({kind:'fetch', method:String(m), url:String(u), body:b});
              } catch(e){}
              return of.apply(this, arguments);
            };
          }
          var oo = XMLHttpRequest.prototype.open;
          XMLHttpRequest.prototype.open = function(method, url){
            try { post({kind:'xhr', method:String(method || 'GET'), url:String(url), body:''}); } catch(e){}
            return oo.apply(this, arguments);
          };
        })();
        """
        ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.add(context.coordinator, name: "recorder")
        config.userContentController = ucc
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.lastToken != goToken else { return }
        context.coordinator.lastToken = goToken
        context.coordinator.parent = self
        guard let u = URL(string: loadURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        webView.load(URLRequest(url: u))
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: RecorderWebView
        var lastToken = -1
        private var items: [RecordedRequest] = []

        init(_ parent: RecorderWebView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let d = message.body as? [String: Any] else { return }
            let item = RecordedRequest(kind: (d["kind"] as? String) ?? "xhr",
                                       method: (d["method"] as? String) ?? "GET",
                                       url: (d["url"] as? String) ?? "",
                                       body: (d["body"] as? String) ?? "")
            guard !item.url.isEmpty else { return }
            if items.contains(where: { $0.url == item.url && $0.method == item.method }) { return }
            items.insert(item, at: 0)
            let snapshot = items
            DispatchQueue.main.async { [weak self] in
                self?.parent.onRequests(snapshot)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let u = webView.url?.absoluteString ?? ""
            DispatchQueue.main.async { [weak self] in
                self?.parent.onPageURL(u)
            }
        }
    }
}
