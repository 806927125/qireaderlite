import SwiftUI

// ⭐⭐⭐⭐⭐ **抓包快照 / 离线回放**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
//   · 规则调试器抓到页面后可「存为抓包快照」
//   · 这里列出来：选一条快照 + 填规则 ⇒ 走引擎 evalRule **离线回放**（不联网）
struct CaptureSheet: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var sourceURL = ""
    @State private var captures: [CaptureItem] = []
    @State private var selectedID = ""
    @State private var rule = ""
    @State private var running = false
    @State private var count = ""
    @State private var samples: [String] = []
    @State private var errorText = ""

    private var picked: BookSource? { store.sources.first { $0.bookSourceUrl == sourceURL } ?? store.sources.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("书源", selection: $sourceURL) {
                        ForEach(store.sources, id: \.bookSourceUrl) { s in Text(s.name).tag(s.bookSourceUrl) }
                    }
                    .pickerStyle(.menu)
                    .onAppear {
                        if sourceURL.isEmpty { sourceURL = store.sources.first?.bookSourceUrl ?? "" }
                        reload()
                    }
                    .onChange(of: sourceURL) { _, _ in reload() }

                    if captures.isEmpty {
                        Text("还没有抓包快照 —— 去「规则调试器」跑一次后点「存为抓包快照」。")
                            .font(.system(size: 12)).foregroundStyle(Theme.sub)
                    }
                    ForEach(captures, id: \.id) { c in
                        HStack(spacing: 8) {
                            Image(systemName: selectedID == c.id ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(selectedID == c.id ? Theme.accent : Theme.sub)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.finalURL.isEmpty ? c.url : c.finalURL)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.ink).lineLimit(2)
                                Text("HTTP " + c.status + " · " + String(c.body.count) + " 字 · " + timeText(c.time))
                                    .font(.system(size: 10)).foregroundStyle(Theme.sub)
                            }
                            Spacer()
                            Button {
                                CaptureStore.remove(id: c.id); reload()
                            } label: { Image(systemName: "trash").foregroundStyle(Theme.sub) }
                            .buttonStyle(.plain)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { selectedID = c.id }
                        .padding(8)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                    }

                    if !captures.isEmpty {
                        Text("回放规则（在这条快照的正文上跑，不联网）")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
                        TextField("class.book@tag.a@href", text: $rule, axis: .vertical)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(8)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                        Button {
                            Task { await replay() }
                        } label: {
                            Label(running ? "回放中…" : "离线回放", systemImage: "play.circle")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        .disabled(running || selectedID.isEmpty || rule.isEmpty)
                        if !count.isEmpty {
                            Text("命中 " + count + " 条").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                        }
                        if !errorText.isEmpty {
                            Text("✗ " + errorText).font(.system(size: 12)).foregroundStyle(.red)
                        }
                        ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
                            Text(s).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.sub)
                                .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Terminal.glass2, in: .rect(cornerRadius: 6))
                        }
                    }
                }
                .padding(14)
            }
            .navigationTitle("抓包快照")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
        }
    }

    private func reload() {
        captures = CaptureStore.load(for: sourceURL)
        if selectedID.isEmpty || !captures.contains(where: { $0.id == selectedID }) {
            selectedID = captures.first?.id ?? ""
        }
    }

    private func timeText(_ t: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    private func replay() async {
        guard let src = picked, let c = captures.first(where: { $0.id == selectedID }) else { return }
        running = true
        count = ""; samples = []; errorText = ""
        do {
            let raw = try await LegadoEngineBackend.shared.invokeAsync("ruleEvalBody",
                ["body": c.body, "baseUrl": c.finalURL.isEmpty ? c.url : c.finalURL, "rule": rule], source: src)
            guard let d = raw as? [String: Any] else { errorText = "引擎没有返回"; running = false; return }
            if (d["ok"] as? Bool) == false { errorText = (d["error"] as? String) ?? "回放失败" }
            else {
                count = (d["count"] as? String) ?? "0"
                samples = (d["samples"] as? [String]) ?? []
                errorText = (d["error"] as? String) ?? ""
            }
        } catch { errorText = error.localizedDescription }
        running = false
    }
}
