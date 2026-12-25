import SwiftUI

// ⭐⭐⭐⭐⭐ **正则生成器**（2026-12-25 用户：「正则生成器」）⭐⭐⭐⭐⭐
//
//   · 贴一段正文样本 + 要删/要匹配的片段 ⇒ 自动生成候选正则 + Legado 净化规则
//   · 当场预览替换结果与命中次数；可一键复制规则
//   · 背后：Core/RegexTool.swift（纯 Foundation，门禁真跑）
struct RegexToolView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var sample = ""
    @State private var target = ""
    @State private var replacement = ""
    @State private var pattern = ""
    @State private var output = ""
    @State private var count = 0
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("贴一段正文样本，再填要删掉/要匹配的片段，自动生成 Legado 净化规则（##正则##替换##）。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    label("样本（正文片段）")
                    TextEditor(text: $sample)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 90)
                        .padding(6)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                    label("要匹配/删除的片段")
                    TextField("例如：请记住本站！", text: $target)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(8)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                    label("替换成（留空 = 删掉）")
                    TextField("留空就是删掉", text: $replacement)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(8)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))

                    Button {
                        generate()
                    } label: {
                        Label("生成正则并预览", systemImage: "wand.and.rays")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if !pattern.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            label("正则")
                            Text(pattern)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.ink)
                                .textSelection(.enabled)
                            label("Legado 净化规则（可复制到书源 replaceRegex / 净化规则）")
                            Text(RegexTool.buildReplaceRule(pattern: pattern, replacement: replacement))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                                .textSelection(.enabled)
                            if !errorText.isEmpty {
                                Text("✗ " + errorText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                            } else {
                                Text("命中 \(count) 处")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(count > 0 ? .green : .orange)
                                label("替换后预览")
                                Text(output)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Theme.ink)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                    }
                }
                .padding(14)
            }
            .navigationTitle("正则生成器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
        }
    }

    private func label(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.sub)
    }

    private func generate() {
        errorText = ""
        output = ""
        count = 0
        guard let p = RegexTool.suggestPattern(from: sample, target: target) else {
            errorText = "要匹配的片段是空的"
            pattern = ""
            return
        }
        pattern = p
        let r = RegexTool.preview(sample: sample, pattern: p, replacement: replacement)
        output = r.output
        count = r.count
        errorText = r.error ?? ""
    }
}
