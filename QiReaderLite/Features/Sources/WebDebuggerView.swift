import SwiftUI
import WebKit
import UIKit

// ⭐⭐⭐ 网页调试器（build 1044 · 2026-12-27「全做」清单 P3 第 6 项）⭐⭐⭐
//
// 在 App 里开一个真正能跑的网页（WKWebView）+ 注入钩子：
//   · console.log / info / warn / error ⇒ 日志
//   · window.onerror / 未处理的 Promise 拒绝 ⇒ 报错
//   · fetch / XMLHttpRequest ⇒ 请求（方法 / 地址 / 状态码 / 耗时）
// ⇒ 书源适配排查：接口地址、状态码、报错一眼看到，还能整份复制发出来
//
// 纯逻辑（摘要 / 筛选 / 导出）在 Core/WebDebugLog.swift（沙盒门禁真跑）

struct WebDebuggerView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = "https://"
    @State private var goToken = 0
    @State private var pageURL = ""
    @State private var entries: [WebDebugEntry] = []
    @State private var filterKind: WebDebugEntry.Kind? = nil

    private var shown: [WebDebugEntry] { WebDebugLog.filter(entries, kind: filterKind) }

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
                    Button("打开") { goToken += 1 }
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                DebugWebView(loadURL: urlText, goToken: goToken,
                             onEntry: { e in WebDebugLog.append(e, to: &entries) },
                             onPageURL: { pageURL = $0 })
                    .frame(height: 250)

                HStack(spacing: 10) {
                    Text(WebDebugLog.summary(entries) + (pageURL.isEmpty ? "" : " · " + pageURL))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button("复制全部") {
                        UIPasteboard.general.string = WebDebugLog.export(entries, url: pageURL)
                        Toast.show("已复制调试日志（\(entries.count) 条）")
                    }
                    .font(.system(size: 12))
                    .disabled(entries.isEmpty)
                    Button("清空") { entries.removeAll() }
                        .font(.system(size: 12))
                        .disabled(entries.isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)

                Picker("筛选", selection: $filterKind) {
                    Text("全部").tag(WebDebugEntry.Kind?.none)
                    Text("请求").tag(WebDebugEntry.Kind?.some(.request))
                    Text("日志").tag(WebDebugEntry.Kind?.some(.console))
                    Text("报错").tag(WebDebugEntry.Kind?.some(.error))
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

                List {
                    ForEach(shown) { e in
                        Text(WebDebugLog.format(e))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(colorWord(e))
                            .lineLimit(4)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                UIPasteboard.general.string = WebDebugLog.format(e)
                                Toast.show("已复制这一条")
                            }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("网页调试器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }

    private func colorWord(_ e: WebDebugEntry) -> Color {
        switch e.kind {
        case .error: return Theme.tagOrange
        case .request: return (e.status >= 400 || e.status == 0) ? Theme.tagOrange : Theme.accent
        case .console: return Theme.ink
        }
    }
}

/// WKWebView 包装：注入钩子，把 console / 报错 / 请求都通过 messageHandler 回传
struct DebugWebView: UIViewRepresentable {
    let loadURL: String
    let goToken: Int
    let onEntry: (WebDebugEntry) -> Void
    let onPageURL: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: DebugWebView.hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.add(context.coordinator, name: "dbg")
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

    /// 注入脚本：console / 报错 / fetch / XHR 全回传（不用任何反斜杠转义，避开 Swift 字符串坑）
    static let hookJS = """
    (function(){
      function post(o){ try { window.webkit.messageHandlers.dbg.postMessage(o); } catch(e){} }
      function show(a){
        if (typeof a === 'string') return a;
        try { return JSON.stringify(a); } catch(e) { return String(a); }
      }
      ['log','info','warn','error'].forEach(function(lv){
        var orig = console[lv];
        console[lv] = function(){
          try {
            var parts = [];
            for (var i = 0; i < arguments.length; i++) { parts.push(show(arguments[i])); }
            post({ kind: 'console', level: lv, text: parts.join(' ') });
          } catch(e){}
          return orig && orig.apply(console, arguments);
        };
      });
      window.addEventListener('error', function(e){
        try {
          var msg = (e && e.message) ? e.message : 'script error';
          var where = (e && e.filename) ? (' @ ' + e.filename + ':' + (e.lineno || 0)) : '';
          post({ kind: 'error', level: 'error', text: msg + where });
        } catch(err){}
      });
      window.addEventListener('unhandledrejection', function(e){
        try { post({ kind: 'error', level: 'error', text: '未处理的 Promise 拒绝：' + (e && e.reason ? String(e.reason) : '') }); } catch(err){}
      });
      var of = window.fetch;
      if (of) {
        window.fetch = function(input, init){
          var u = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
          var m = (init && init.method) || (input && input.method) || 'GET';
          var t0 = Date.now();
          return of.apply(this, arguments).then(function(resp){
            try { post({ kind: 'request', level: 'log', method: String(m), url: String(u), text: String(u), status: resp ? resp.status : 0, ms: Date.now() - t0 }); } catch(e){}
            return resp;
          }, function(err){
            try { post({ kind: 'request', level: 'log', method: String(m), url: String(u), text: String(u), status: 0, ms: Date.now() - t0 }); } catch(e){}
            throw err;
          });
        };
      }
      var oo = XMLHttpRequest.prototype.open;
      var os = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(method, url){
        this.__dbgMethod = method; this.__dbgUrl = url;
        return oo.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function(){
        var xhr = this, t0 = Date.now();
        xhr.addEventListener('loadend', function(){
          try { post({ kind: 'request', level: 'log', method: String(xhr.__dbgMethod || 'GET'), url: String(xhr.__dbgUrl || ''), text: String(xhr.__dbgUrl || ''), status: xhr.status || 0, ms: Date.now() - t0 }); } catch(e){}
        });
        return os.apply(this, arguments);
      };
    })();
    """

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: DebugWebView
        var lastToken = -1

        init(_ parent: DebugWebView) { self.parent = parent }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let d = message.body as? [String: Any] else { return }
            let kindRaw = (d["kind"] as? String) ?? "console"
            let kind: WebDebugEntry.Kind = kindRaw == "request" ? .request : (kindRaw == "error" ? .error : .console)
            let levelRaw = (d["level"] as? String) ?? "log"
            let level = WebDebugEntry.Level(rawValue: levelRaw) ?? .log
            let text = (d["text"] as? String) ?? (d["url"] as? String) ?? ""
            let entry = WebDebugLog.make(kind: kind, level: level, text: text,
                                         method: (d["method"] as? String) ?? "",
                                         status: (d["status"] as? NSNumber)?.intValue ?? 0,
                                         ms: (d["ms"] as? NSNumber)?.intValue ?? 0)
            guard !entry.text.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.parent.onEntry(entry) }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let u = webView.url?.absoluteString ?? ""
            DispatchQueue.main.async { [weak self] in self?.parent.onPageURL(u) }
        }
    }
}
