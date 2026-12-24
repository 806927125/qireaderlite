import SwiftUI

// ⭐⭐⭐⭐⭐ **「AI 修源」**（2026-12-24 用户：「等的时间把后续的功能也做了」）⭐⭐⭐⭐⭐
//
//  链路：**对应书源的「测书源」页**（SourceTestView）工具栏「AI 修源」按钮 → 弹本面板
//        → `AIClient.ask(messages: AIClient.fixMessages(log: input))`（DeepSeek，OpenAI 兼容）
//        → 输入 = **本源**名称/地址 + 测试结果 + 五段规则 + 诊断日志（**留尾巴截断 ≤8000 字**：最新报错一定在内）
//  ⚠️ 关着 AI / 没 key 时也会弹本面板，只给引导和去设置页的话（不发明请求）⭐⭐⭐
//  ⚠️ 只给建议：改书源规则仍由用户在书源编辑页里动手 ⭐⭐⭐

struct AIFixSheet: View {
    let input: String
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
                        Label("AI 修源", systemImage: "wand.and.stars")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }

                    Text("本源规则 + 测试结果 + 日志共 \(input.count) 字（只把最新 ≤\(AIClient.maxFixChars) 字发给 AI）· 只给建议，改规则仍由你动手")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)

                    if loading {
                        ProgressView()
                            .tint(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                        Text("正在分析诊断日志（\(AIConfig.model)）…")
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
                            Label("复制建议", systemImage: "doc.on.doc")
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
                        Text("没配好的话：去「设置 → AI」里打开开关、填 API Key（只存 Keychain）。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(16)
            }
        }
        .task { await run() }
    }

    private func run() async {
        loading = true
        errorText = nil
        answer = nil
        do {
            let r = try await AIClient.ask(messages: AIClient.fixMessages(log: input))
            answer = r
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
