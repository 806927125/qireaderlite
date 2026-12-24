import SwiftUI

// ⭐⭐⭐⭐⭐ **「AI 修源」**（2026-12-24 用户：「AI 修源你要自动把规则给改好啊」「把诊断全部内容丢给 ai」）⭐⭐⭐⭐⭐
//
//  链路：**对应书源的「测书源」页**（SourceTestView）工具栏「AI 修源」按钮 → 弹本面板
//        → `AIClient.ask(messages: AIClient.fixMessages(log: input))`（DeepSeek，OpenAI 兼容）
//        → 输入 = **本源**名称/地址 + 完整书源 JSON + 完整测试报告 + 全部诊断日志（**不截断**）
//        → AI 按约定回一个 JSON（reason + changes[path,value]）
//        → `AISourceFix.parsePlan` 解析 → 面板列出将改的字段 → 点「应用修改」
//        → `AISourceFix.applyToRaw`（全有或全无）→ `BookSourceParser.parse` → `store.importSources` **写回书源**
//  ⚠️ 关着 AI / 没 key 时也会弹本面板，只给引导和去设置页的话（不发明请求）⭐⭐⭐
//  ⚠️ 写回的是**这个源**（source.bookSourceUrl 定位）；**书源 JSON 的任何字段都能改**（含 bookSourceUrl —— 改了会删旧 key）⭐⭐⭐

struct AIFixSheet: View {
    let input: String
    let source: BookSource
    /// 写回成功后的回调（测书源页用来清掉旧报告，提示重新测试）
    var onApplied: (() -> Void)? = nil

    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var answer: String?
    @State private var errorText: String?
    @State private var plan: AIFixPlan?
    @State private var applied = false
    @State private var applyError: String?

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("AI 修源", systemImage: "wand.and.stars")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }

                    Text("《\(source.name)》· 完整诊断 \(input.count) 字（全部发给 AI，不截断）")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)

                    if loading {
                        ProgressView()
                            .tint(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                        Text("正在分析并生成修改（\(AIConfig.model)）…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity)
                    } else if let plan {
                        planView(plan)
                    } else if let answer {
                        Text("AI 没按约定格式回（解析不出可自动应用的修改）。原文：")
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                        Text(answer)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = answer
                            Toast.show("已复制")
                        } label: {
                            Label("复制原文", systemImage: "doc.on.doc")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    } else if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                            .padding(.top, 4)
                        Text("没配好的话：去「设置 → AI」里打开开关、填 API Key（只存 Keychain）。\n诊断内容较多时 AI 要算一会儿（最多等 180 秒）。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                        // ⭐ 「请求超时」时不用关掉重开：原地再试一次（2026-12-25 用户真机：「网络失败：请求超时」）
                        Button {
                            Task { await run() }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
                .padding(16)
            }
        }
        .task { await run() }
    }

    // MARK: - 方案视图

    @ViewBuilder
    private func planView(_ plan: AIFixPlan) -> some View {
        if !plan.reason.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("诊断")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                Text(plan.reason)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            }
        }

        if plan.changes.isEmpty {
            Text("AI 没给出可自动应用的修改。")
                .font(.system(size: 13))
                .foregroundStyle(.orange)
            if !plan.note.isEmpty {
                Text(plan.note)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            if let answer {
                Text(answer)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .textSelection(.enabled)
            }
        } else {
            Text("将修改 \(plan.changes.count) 处规则")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub)
            ForEach(plan.changes.indices, id: \.self) { i in
                let ch = plan.changes[i]
                VStack(alignment: .leading, spacing: 4) {
                    Text(ch.path)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.accent)
                    Text(preview(ch.value))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Terminal.glass2, in: .rect(cornerRadius: 10))
            }

            if applied {
                Label("已写回书源，关掉本页后点「重新测试」验证", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.green)
            } else {
                Button {
                    applyPlan(plan)
                } label: {
                    Label("应用修改（写入书源）", systemImage: "square.and.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
            if let applyError {
                Text(applyError)
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
            }
            if !plan.note.isEmpty {
                Text(plan.note)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
        }
    }

    /// 新值预览（字符串直接看；数组/对象转成 JSON 文本；太长只显示前 300 字）
    private func preview(_ value: Any) -> String {
        if let s = value as? String {
            return s.count > 300 ? String(s.prefix(300)) + "…（\(s.count) 字）" : s
        }
        if JSONSerialization.isValidJSONObject(value),
           let d = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
           let t = String(data: d, encoding: .utf8) {
            return t.count > 300 ? String(t.prefix(300)) + "…" : t
        }
        return String(describing: value)
    }

    // MARK: - 应用修改（写回书源）

    private func applyPlan(_ plan: AIFixPlan) {
        applyError = nil
        // 基准 = 这个源的**原始 JSON 存档**（保留模型不认识的字段）；没有存档就用模型编码
        var base: [String: Any]
        if let raw = SourceRawArchive.raw(for: source.bookSourceUrl) {
            base = raw
        } else if let d = try? AppEncoder.encode(source),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            base = obj
        } else {
            applyError = "读不到这个源当前的 JSON，没法改"
            return
        }
        switch AISourceFix.applyToRaw(plan, raw: base) {
        case .failure(let e):
            applyError = e.errorDescription ?? "应用失败"
        case .success(let patched):
            do {
                let data = try JSONSerialization.data(withJSONObject: patched)
                let parsed = try BookSourceParser.parse(data, archive: false)
                guard parsed.list.count == 1, let updated = parsed.list.first else {
                    applyError = "改完解析出来的书源不是 1 个（\(parsed.list.count)）"
                    return
                }
                store.importSources(parsed.list, raws: parsed.raws)
                // ⭐ 如果连 bookSourceUrl 都改了（现在全部字段都能改）⇒ 旧 key 那条要删，不然一个源变两条
                if updated.bookSourceUrl != source.bookSourceUrl {
                    store.remove(ids: [source.bookSourceUrl])
                }
                applied = true
                Toast.show("已写回书源：改了 \(plan.changes.count) 处")
                engineLog("[AI 修源] 已写回书源《\(updated.name)》· \(plan.changes.count) 处")
                onApplied?()
            } catch {
                applyError = error.localizedDescription
            }
        }
    }

    // MARK: - 跑

    private func run() async {
        loading = true
        errorText = nil
        answer = nil
        plan = nil
        applied = false
        applyError = nil
        if input.isEmpty {
            loading = false
            errorText = "没有可分析的诊断内容"
            return
        }
        do {
            // ⚠️ 全量诊断 prompt 很大 ⇒ 给 180s（默认 90s 真机会「请求超时」）⭐⭐⭐
            let r = try await AIClient.ask(messages: AIClient.fixMessages(log: input), timeout: 180)
            answer = r
            plan = AISourceFix.parsePlan(r)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
