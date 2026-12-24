import SwiftUI

// ⭐⭐⭐⭐⭐ **划词「AI 解释」**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐⭐⭐
//
//  链路：柴阅阅读器划词菜单「AI 解释」→ vendor 钩子 `ReaderAIAction.onExplain(text)`
//        → 宿主 `AIExplainCenter.shared.request(text)` → 阅读器那一层的 `.sheet` 弹本面板
//        → `AIClient.ask(explainMessages(text))`（DeepSeek，OpenAI 兼容）
//  ⚠️ 关着 AI / 没 key 时也会弹本面板，但里面**只给引导和去设置页的话**（不发明请求）⭐⭐⭐

@MainActor
final class AIExplainCenter: ObservableObject {
    struct Ask: Identifiable {
        let id = UUID()
        let text: String
    }

    static let shared = AIExplainCenter()
    @Published var ask: Ask?

    /// vendor 钩子调它（划词菜单点「AI 解释」）
    func request(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        ask = Ask(text: t)
    }
}

/// 划词「AI 解释」结果面板
struct AIExplainSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var answer: String?
    @State private var errorText: String?

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("AI 解释", systemImage: "sparkles")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }

                    Text(quoted)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(4)

                    if loading {
                        ProgressView()
                            .tint(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                        Text("正在问 \(AIConfig.model)…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity)
                    } else if let answer {
                        Text(answer)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                            .padding(.top, 4)
                        Button {
                            UIPasteboard.general.string = answer
                            Toast.show("已复制")
                        } label: {
                            Label("复制解释", systemImage: "doc.on.doc")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    } else if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                            .padding(.top, 4)
                        Text("没配好的话：去「设置 → AI」里打开开关、填 DeepSeek 的 API Key（只存 Keychain）。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(16)
            }
        }
        .task { await run() }
    }

    private var quoted: String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return "「" + String(t.prefix(120)) + (t.count > 120 ? "…" : "") + "」"
    }

    private func run() async {
        loading = true
        errorText = nil
        answer = nil
        do {
            let r = try await AIClient.ask(messages: AIClient.explainMessages(text: text))
            answer = r
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
