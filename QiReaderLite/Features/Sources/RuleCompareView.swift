import SwiftUI

// ⭐⭐⭐⭐⭐ **新旧规则对拍**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
//   · 同一份响应上跑「旧规则 / 新规则」，并排看命中条数与样例
//   · 改规则前先对拍 ⇒ 确认新的不比旧的差再保存
struct RuleCompareView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var sourceURL = ""
    @State private var urlText = ""
    @State private var ruleA = ""
    @State private var ruleB = ""
    @State private var running = false
    @State private var result: Cmp?
    @State private var errorText: String?

    struct Cmp {
        var countA = ""; var countB = ""
        var samplesA: [String] = []; var samplesB: [String] = []
        var same = false
        var errorA = ""; var errorB = ""
    }

    private var sources: [BookSource] { store.enabled }
    private var picked: BookSource? { sources.first { $0.bookSourceUrl == sourceURL } ?? sources.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("用哪个源发请求", selection: $sourceURL) {
                        ForEach(sources, id: \.bookSourceUrl) { s in Text(s.name).tag(s.bookSourceUrl) }
                    }
                    .pickerStyle(.menu)
                    .onAppear { if sourceURL.isEmpty { sourceURL = sources.first?.bookSourceUrl ?? "" } }

                    field("URL", $urlText, "https://example.com/search?q=测试")
                    field("旧规则", $ruleA, "class.book@tag.a@href")
                    field("新规则", $ruleB, "class.books@tag.a@href")

                    Button {
                        Task { await run() }
                    } label: {
                        Label(running ? "对拍中…" : "跑对拍", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(running || urlText.isEmpty || ruleA.isEmpty || ruleB.isEmpty || picked == nil)

                    if let r = result {
                        Text(r.same ? "两边结果相同" : "两边有差异")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(r.same ? .green : .orange)
                        HStack(alignment: .top, spacing: 10) {
                            column("旧规则", r.countA, r.samplesA, r.errorA)
                            column("新规则", r.countB, r.samplesB, r.errorB)
                        }
                    }
                    if let errorText {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(.orange)
                    }
                }
                .padding(14)
            }
            .navigationTitle("规则对拍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
            TextField(hint, text: text, axis: .vertical)
                .font(.system(size: 12, design: .monospaced))
                .padding(8)
                .background(Terminal.glass2, in: .rect(cornerRadius: 8))
        }
    }

    private func column(_ title: String, _ count: String, _ samples: [String], _ err: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title + " · 命中 " + count + " 条")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.ink)
            if !err.isEmpty {
                Text("✗ " + err).font(.system(size: 11)).foregroundStyle(.red)
            }
            ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
                Text(s).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.sub).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
    }

    private func run() async {
        guard let src = picked else { return }
        running = true
        errorText = nil
        result = nil
        do {
            let raw = try await LegadoEngineBackend.shared.invokeAsync("ruleCompare",
                ["url": urlText, "ruleA": ruleA, "ruleB": ruleB], source: src)
            guard let d = raw as? [String: Any] else { errorText = "引擎没有返回"; running = false; return }
            if (d["ok"] as? Bool) == false {
                errorText = (d["error"] as? String) ?? "对拍失败"
            } else {
                var c = Cmp()
                c.countA = (d["countA"] as? String) ?? "0"
                c.countB = (d["countB"] as? String) ?? "0"
                c.samplesA = (d["samplesA"] as? [String]) ?? []
                c.samplesB = (d["samplesB"] as? [String]) ?? []
                c.same = (d["same"] as? Bool) ?? false
                c.errorA = (d["errorA"] as? String) ?? ""
                c.errorB = (d["errorB"] as? String) ?? ""
                result = c
            }
        } catch { errorText = error.localizedDescription }
        running = false
    }
}
