import SwiftUI

// ⭐⭐⭐⭐⭐ **AI 设置页**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐⭐⭐
//
//  · 默认 = DeepSeek（`https://api.deepseek.com/v1` / `deepseek-chat`）—— OpenAI 兼容
//  · **API Key 只存 Keychain**（`AIConfig.setKey` → LoginKeychain），界面只显示脱敏形态
//  · 可切 通义千问 / 智谱 / OpenRouter / 自定义 baseURL（同一份 /chat/completions 代码）
//  · 「测试连接」：向模型发一句「只回复 OK」—— 地址/Key/模型哪个不对，这里最先看出来
struct AISettingsScreen: View {
    @AppStorage(AIConfig.enabledKey) private var enabled = false
    @AppStorage(AIConfig.baseURLKey) private var baseURL = AIConfig.defaultBaseURL
    @AppStorage(AIConfig.modelKey) private var model = AIConfig.defaultModel

    @State private var keyDraft = ""
    @State private var keyMasked = ""
    @State private var testing = false
    @State private var result: String?
    @State private var failed = false

    var body: some View {
        SettingsScreenScaffold(title: "AI",
                               subtitle: "DeepSeek（OpenAI 兼容）· API Key 只存 Keychain · 默认关闭") {
            // ── 开关 ──
            VStack(spacing: 0) {
                SettingsToggleRow(icon: "sparkles", title: "启用 AI",
                                  subtitle: "关着 ⇒ 划词不出现「AI 解释」，也不发任何请求",
                                  isOn: $enabled, tint: Theme.tagPurple)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ── 服务商（预设）──
            VStack(spacing: 0) {
                sectionTitle("服务商（都是 OpenAI 兼容）")
                ForEach(Array(AIConfig.presets.enumerated()), id: \.offset) { _, preset in
                    Button {
                        baseURL = preset.base
                        model = preset.model
                        result = nil
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: baseURL == preset.base ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(baseURL == preset.base ? Theme.accent : Theme.sub.opacity(0.6))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.ink)
                                Text(preset.model)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.sub)
                            }
                            Spacer(minLength: 6)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    divider
                }
                fieldRow("baseURL", text: $baseURL, placeholder: AIConfig.defaultBaseURL)
                divider
                fieldRow("模型名", text: $model, placeholder: AIConfig.defaultModel)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ── API Key（Keychain）──
            VStack(spacing: 0) {
                sectionTitle("API Key（DeepSeek 控制台生成的 sk-…）")
                HStack(spacing: 8) {
                    SecureField("粘贴 API Key", text: $keyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                    Button("保存") {
                        AIConfig.setKey(keyDraft)
                        keyDraft = ""
                        refreshKey()
                        result = AIConfig.hasKey ? "已保存到 Keychain（\(keyMasked)）" : "已清空 Key"
                        failed = false
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.vertical, 11)
                divider
                HStack(spacing: 10) {
                    Image(systemName: AIConfig.hasKey ? "checkmark.seal.fill" : "exclamationmark.triangle")
                        .font(.system(size: 15))
                        .foregroundStyle(AIConfig.hasKey ? Theme.tagGreen : Theme.tagOrange)
                        .frame(width: 26)
                    Text(AIConfig.hasKey ? "已保存：\(keyMasked)（Keychain）" : "还没保存 Key")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    Spacer()
                    if AIConfig.hasKey {
                        Button("清除") {
                            AIConfig.setKey("")
                            refreshKey()
                            result = "已清空 Key"
                            failed = false
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.tagOrange)
                    }
                }
                .padding(.vertical, 10)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ── 测试连接 ──
            VStack(spacing: 0) {
                Button {
                    test()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "bolt.horizontal.circle")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.tagBlue)
                            .frame(width: 26)
                        Text(testing ? "正在连接…" : "测试连接")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        if testing { ProgressView().tint(Theme.accent) }
                    }
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(testing)
                if let result {
                    divider
                    Text(result)
                        .font(.system(size: 12))
                        .foregroundStyle(failed ? Theme.tagOrange : Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            Text("Key 从哪来：DeepSeek 官方 → platform.deepseek.com（API keys）；MiniMax → platform.minimax.cn\n（控制台 Billing → M Plan 里的「订阅 Key」——和按量 API Key 是两把）。\n选「MiniMax · DeepSeek-Flash（M Plan）」+ MiniMax 订阅 Key，就能调到同一个 DeepSeek-Flash。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)

            Text("说明：Key 只存在本机 Keychain，不进 UserDefaults、不进日志；划词解释（最多 1200 字）/ 本章小结（最多 6000 字）/ AI 修源（测书源页，完整诊断全部发给 AI，并自动写回规则）各自只把对应文本发给\n\(AIConfig.baseURL) 的服务商。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
        .task { refreshKey() }
    }

    // MARK: - 小件

    private var divider: some View {
        Rectangle()
            .fill(Theme.ink.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, 36)
    }

    private func sectionTitle(_ t: String) -> some View {
        HStack {
            Text(t)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Spacer()
        }
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    private func fieldRow(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub)
                .frame(width: 72, alignment: .leading)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.ink)
        }
        .padding(.vertical, 11)
    }

    private func refreshKey() {
        let k = AIConfig.apiKey
        keyMasked = k.isEmpty ? "" : AIConfig.maskKey(k)
    }

    private func test() {
        guard !testing else { return }
        if !enabled { result = "先把上面的开关打开"; failed = true; return }
        if AIConfig.apiKey.isEmpty { result = "先填 API Key 并保存"; failed = true; return }
        testing = true
        failed = false
        result = "正在连接 \(AIConfig.model)…"
        Task { @MainActor in
            do {
                let r = try await AIClient.ping()
                result = "✅ 连接成功（模型回了：\(r.prefix(40))）"
                failed = false
            } catch {
                result = "❌ " + error.localizedDescription
                failed = true
            }
            testing = false
        }
    }
}
