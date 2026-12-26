import SwiftUI

// ⭐⭐⭐⭐⭐ **手机端规则调试器**（2026-12-25 用户：「手机端规则调试器也做」）⭐⭐⭐⭐⭐
//
//   · 输入：选一个书源（用它�� header / cookie / jsLib）+ URL + 规则
//   · 输出：状态码 / 字节 / **命中条数** / 命中样本 / 报错（人话）⭐⭐⭐
//   · 引擎侧出口：`ChaiyueRuleDebug.debug`（真发一次请求 + 真跑一次规则）⭐⭐⭐
//
// ⚠️ 为什么放手机上：改规则的人往往就在手机上（站方改版 ⇒ 现场调一条规则）⭐⭐⭐
struct SourceRuleDebugView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    /// 用哪个源发请求（决定 header / cookie / jsLib / 登录态）
    @State private var sourceURL: String = ""
    @State private var urlText: String = ""
    @State private var ruleText: String = ""
    @State private var running = false
    @State private var result: DebugResult?
    @State private var errorText: String?

    struct DebugResult {
        var finalURL: String = ""
        var status: String = ""
        var bytes: String = ""
        var count: String = ""
        var samples: [String] = []
        var error: String = ""
        /// 响应正文（存抓包快照用）
        var body: String = ""
    }

    private var sources: [BookSource] { store.enabled }
    private var picked: BookSource? { sources.first { $0.bookSourceUrl == sourceURL } ?? sources.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("用哪个源发请求", selection: $sourceURL) {
                        ForEach(sources, id: \.bookSourceUrl) { s in
                            Text(s.name).tag(s.bookSourceUrl)
                        }
                    }
                    .pickerStyle(.menu)
                    .onAppear { if sourceURL.isEmpty { sourceURL = sources.first?.bookSourceUrl ?? "" } }

                    field("URL", text: $urlText, hint: "https://example.com/search?q=测试")
                    field("规则", text: $ruleText, hint: "class.book@tag.a@href  或  $.data.list  或  @js:…")

                    Button {
                        Task { await run() }
                    } label: {
                        Label(running ? "调试中…" : "跑一次", systemImage: "play.circle")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(running || urlText.isEmpty || ruleText.isEmpty || picked == nil)

                    if let result {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("最终URL：\(result.finalURL)")
                            Text("状态码：\(result.status)　字节：\(result.bytes)")
                            Text("命中：\(result.count) 条")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(result.count == "0" ? .orange : .green)
                            if !result.body.isEmpty {
                                Button {
                                    let saved = CaptureStore.add(sourceURL: picked?.bookSourceUrl ?? sourceURL,
                                                                 url: urlText, finalURL: result.finalURL,
                                                                 status: result.status, body: result.body)
                                    Toast.show(saved ? "已存为抓包快照" : "这份响应已存过（或正文为空）")
                                } label: {
                                    Label("存为抓包快照", systemImage: "square.and.arrow.down")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                            }
                            if !result.error.isEmpty {
                                Text("报错：\(result.error)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                            if !result.samples.isEmpty {
                                Text("命中样本")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.sub)
                                ForEach(Array(result.samples.enumerated()), id: \.offset) { _, s in
                                    Text(s)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Theme.ink)
                                        .textSelection(.enabled)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                                }
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(14)
            }
            .navigationTitle("规则调试器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            TextField(hint, text: text, axis: .vertical)
                .font(.system(size: 13, design: .monospaced))
                .textFieldStyle(.plain)
                .padding(8)
                .background(Terminal.glass2, in: .rect(cornerRadius: 8))
        }
    }

    private func run() async {
        guard let src = picked else { return }
        running = true
        errorText = nil
        result = nil
        do {
            let raw = try await LegadoEngineBackend.shared.invokeAsync("ruleDebug",
                ["url": urlText, "rule": ruleText], source: src)
            guard let dict = raw as? [String: Any] else {
                errorText = "引擎没有返回调试结果"
                running = false
                return
            }
            var r = DebugResult()
            r.finalURL = (dict["最终URL"] as? String) ?? ""
            r.status = (dict["状态码"] as? String) ?? ""
            r.bytes = (dict["响应字节"] as? String) ?? ""
            r.count = (dict["命中条数"] as? String) ?? "0"
            r.samples = (dict["命中样本"] as? [String]) ?? []
            r.error = (dict["错误"] as? String) ?? ""
            r.body = (dict["body"] as? String) ?? ""
            result = r
        } catch {
            errorText = error.localizedDescription
        }
        running = false
    }
}
