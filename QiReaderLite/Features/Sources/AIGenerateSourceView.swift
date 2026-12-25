import SwiftUI

// ⭐⭐⭐⭐⭐ **AI 书源生成器**（2026-12-25 用户：「ai 书源生成器也做」）⭐⭐⭐⭐⭐
//
//   · 输入站点网址 ⇒ 抓页面 HTML ⇒ AI 按书源规范写一份完整书源 JSON
//   · 校验（必填字段 / 规则对象里的必填项）⇒ 有问题就列出来 ⇒ 确认后导入书源列表
//   · 导入后可直接「测书源」验证（AI 写的规则不一定一次对 ⇒ 测书源 + AI 修源闭环）⭐⭐⭐
struct AIGenerateSourceView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var siteURL: String = ""
    @State private var useSource: BookSource?
    @State private var phase = ""
    @State private var running = false
    @State private var generated: AISourceGen.Generated?
    @State private var rawAnswer = ""
    @State private var errorText: String?
    @State private var imported = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("给一个站点网址，AI 抓页面后按轻阅的书源规范写一份规则（搜索 / 详情 / 目录 / 正文），导入后用「测书源」验证。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    TextField("https://example.com", text: $siteURL)
                        .font(.system(size: 13, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(8)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))

                    Picker("用哪个源抓页面", selection: $useSource) {
                        Text("不用（直接抓）").tag(nil as BookSource?)
                        ForEach(store.enabled, id: \.bookSourceUrl) { s in
                            Text(s.name).tag(s as BookSource?)
                        }
                    }
                    .pickerStyle(.menu)

                    if !AIConfig.isReady {
                        Text("还没开 AI 或没填 Key ⇒ 去「设置 → AI 设置」开一下再回来。")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                    }

                    Button {
                        Task { await run() }
                    } label: {
                        Label(running ? (phase.isEmpty ? "生成中…" : phase) : "生成书源", systemImage: "wand.and.stars")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(running || siteURL.isEmpty || !AIConfig.isReady)

                    if let g = generated {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("生成结果：" + (g.name.isEmpty ? "（未命名）" : g.name))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            if g.problems.isEmpty {
                                Text("校验通过（必填字段都在）")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.green)
                            } else {
                                Text("校验问题：\n" + g.problems.map { "· " + $0 }.joined(separator: "\n"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.orange)
                            }
                            Text(jsonText(g.json))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.sub)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if imported {
                                Label("已导入书源列表（去「测书源」验证）", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.green)
                            } else {
                                Button {
                                    importSource(g)
                                } label: {
                                    Label("导入这个书源", systemImage: "square.and.arrow.down")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Theme.accent)
                            }
                        }
                        .padding(10)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                    if !rawAnswer.isEmpty && generated == nil {
                        Text("AI 原文：\n" + rawAnswer.prefix(800))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.sub)
                            .textSelection(.enabled)
                    }
                }
                .padding(14)
            }
            .navigationTitle("AI 书源生成器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }

    private func jsonText(_ json: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "（JSON 序列化失败）" }
        return s.count > 4000 ? String(s.prefix(4000)) + "…" : s
    }

    private func run() async {
        running = true
        errorText = nil
        generated = nil
        rawAnswer = ""
        imported = false
        do {
            phase = "抓页面…"
            let htmlText = try await fetchHTML()
            phase = "AI 写规则…"
            let answer = try await AIClient.ask(messages: AIClient.genSourceMessages(siteURL: siteURL, html: htmlText), timeout: 240)
            rawAnswer = answer
            phase = "解析…"
            guard let g = AISourceGen.parse(answer) else {
                errorText = "AI 没按约定回书源 JSON（原文见下）"
                running = false
                return
            }
            generated = g
        } catch {
            errorText = error.localizedDescription
        }
        running = false
        phase = ""
    }

    /// 抓页面 HTML（用选定源的 header/cookie/jsLib；没选就按站方默认）
    private func fetchHTML() async throws -> String {
        var src = BookSource()
        src.bookSourceUrl = siteURL
        if let u = useSource { src = u }
        let raw = try await LegadoEngineBackend.shared.invokeAsync("ruleFetch", ["url": siteURL], source: src)
        guard let dict = raw as? [String: Any] else { throw ServiceError.engineFailed("抓页面失败") }
        if let err = dict["error"] as? String, !err.isEmpty { throw ServiceError.engineFailed(err) }
        return (dict["body"] as? String) ?? ""
    }

    private func importSource(_ g: AISourceGen.Generated) {
        guard let data = try? JSONSerialization.data(withJSONObject: g.json) else {
            errorText = "书源 JSON 序列化失败"
            return
        }
        do {
            let parsed = try BookSourceParser.parse(data, archive: false)
            guard !parsed.list.isEmpty else {
                errorText = "解析出来的书源是空的"
                return
            }
            store.importSources(parsed.list, raws: parsed.raws)
            imported = true
            Toast.show("已导入：" + g.name)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
