import SwiftUI

// ⭐⭐⭐⭐⭐ **内置 JS Console**（2026-12-25 用户：「内置 jsconsole」）⭐⭐⭐⭐⭐
//
//   · 选一个书源（用它的上下文：java / source / cookie / cache / jsLib 全都能用）
//   · 敲一段 JS 直接跑 ⇒ 看返回值 / 报错 / 耗时
//   · 适合调 @js: 规则、看 java.ajax、看 source.getVariable、试 Packages 垫片
//   · 引擎侧出口：ChaiyueRuleDebug.evalJS（RuleSession 真跑）
struct JSConsoleView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var sourceURL: String = ""
    @State private var script: String = ""
    @State private var running = false
    @State private var history: [Entry] = []

    struct Entry: Identifiable {
        let id = UUID()
        let script: String
        let output: String
        let error: String
        let ms: String
        let ok: Bool
    }

    private var sources: [BookSource] { store.enabled }
    private var picked: BookSource? { sources.first { $0.bookSourceUrl == sourceURL } ?? sources.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("用哪个源的上下文", selection: $sourceURL) {
                        ForEach(sources, id: \.bookSourceUrl) { s in
                            Text(s.name).tag(s.bookSourceUrl)
                        }
                    }
                    .pickerStyle(.menu)
                    .onAppear { if sourceURL.isEmpty { sourceURL = sources.first?.bookSourceUrl ?? "" } }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("脚本")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.sub)
                        TextEditor(text: $script)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(minHeight: 110)
                            .padding(6)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Text("可用：java.* / source.* / cookie.* / cache / Packages …（走所选书源的 jsLib）")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task { await run() }
                        } label: {
                            Label(running ? "运行中…" : "运行", systemImage: "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .disabled(running || script.isEmpty || picked == nil)

                        Button("清空结果") { history.removeAll() }
                            .font(.system(size: 12))
                    }

                    ForEach(history) { h in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("▶ " + String(h.script.prefix(120)).replacingOccurrences(of: "\n", with: " "))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.sub)
                            if !h.output.isEmpty {
                                Text(h.output)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.ink)
                                    .textSelection(.enabled)
                            }
                            if !h.error.isEmpty {
                                Text("✗ " + h.error)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                            Text("耗时 " + h.ms + " ms")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.sub)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                    }
                }
                .padding(14)
            }
            .navigationTitle("JS Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }

    private func run() async {
        guard let src = picked else { return }
        running = true
        let code = script
        do {
            let raw = try await LegadoEngineBackend.shared.invokeAsync("jsEval", ["script": code], source: src)
            guard let dict = raw as? [String: Any] else {
                history.insert(Entry(script: code, output: "", error: "引擎没有返回", ms: "0", ok: false), at: 0)
                running = false
                return
            }
            let ok = (dict["ok"] as? Bool) ?? false
            history.insert(Entry(script: code,
                                 output: (dict["output"] as? String) ?? "",
                                 error: (dict["error"] as? String) ?? "",
                                 ms: (dict["ms"] as? String) ?? "0",
                                 ok: ok), at: 0)
        } catch {
            history.insert(Entry(script: code, output: "", error: error.localizedDescription, ms: "0", ok: false), at: 0)
        }
        running = false
    }
}
