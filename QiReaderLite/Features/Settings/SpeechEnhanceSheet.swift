import SwiftUI
import AVFoundation

// ⭐⭐⭐ 朗读进阶面板（build 1045 · 2026-12-27「全做」清单 P2 余项）⭐⭐⭐
//
// 系统音色（按质量排序：高级 > 增强 > 标准）+ 语速档位 + 点一下试听
//   · 键跟阅读器同一对：speech.voice / speech.rate（跟 ReaderVoiceSheet 完全同一套键）
//   · 多角色音色 / 锁屏耳机控制 / 在线源失败退回系统语音（双模）/ 定时关闭 / 逐句预取：阅读器 vendor 已经自带
//   · 排序 / 文案 / 试听逻辑在 Core/SpeechEnhanced.swift（沙盒门禁真跑）

struct SpeechEnhanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("speech.voice") private var voiceID: String = ""
    @AppStorage("speech.rate") private var rate: Double = SpeechEnhanced.defaultRate
    @State private var voices: [SpeechVoiceOption] = []
    @State private var speaker = AVSpeechSynthesizer()
    @State private var previewID: String = ""

    private var sortedVoices: [SpeechVoiceOption] { SpeechEnhanced.sorted(voices) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    rateCard
                    voicesCard
                    Text("说明：朗读时锁屏 / 耳机控制（播放暂停、上一句下一句）、定时关闭、在线朗读源失败自动退回系统语音 —— 这些阅读器本身就有。这里选的是系统语音的音色与语速（和阅读器同一对键 speech.voice / speech.rate）。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("朗读进阶")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } }
            }
            .onAppear { loadVoices() }
        }
    }

    // MARK: - 语速

    private var rateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("语速")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(SpeechEnhanced.rateText(rate))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            Slider(value: $rate, in: SpeechEnhanced.minRate...SpeechEnhanced.maxRate, step: 0.05)
                .tint(Theme.accent)
            Text("0.50× 是正常速度；越大越快（阅读器里跟这里是同一个值）")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
        }
        .padding(14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: - 系统音色

    private var voicesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("系统音色（现在：\(SpeechEnhanced.summary(voiceID: voiceID, in: voices))）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                Spacer()
            }
            .padding(.top, 12)
            .padding(.bottom, 4)
            Button {
                voiceID = ""
                Toast.show("已回到系统默认音色")
            } label: {
                row(name: "系统默认", detail: "跟系统语言走，不指定音色", current: voiceID.isEmpty, preview: nil)
            }
            .buttonStyle(.plain)
            divider
            ForEach(sortedVoices) { v in
                Button {
                    voiceID = v.id
                    preview(v)
                } label: {
                    row(name: v.name, detail: v.languageName + " · " + v.qualityName, current: voiceID == v.id, preview: v)
                }
                .buttonStyle(.plain)
                divider
            }
            if sortedVoices.isEmpty {
                Text("系统没报出可用音色（真机上才有）")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func row(name: String, detail: String, current: Bool, preview: SpeechVoiceOption?) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 14, weight: current ? .semibold : .regular))
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer(minLength: 6)
            if let preview {
                Button {
                    previewVoice(preview)
                } label: {
                    Image(systemName: previewID == preview.id ? "speaker.wave.2.fill" : "play.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            if current {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }

    // MARK: - 动作

    private func loadVoices() {
        let all = AVSpeechSynthesisVoice.speechVoices().map { v in
            SpeechVoiceOption(id: v.identifier, name: v.name, language: v.language, quality: v.quality.rawValue)
        }
        voices = all
    }

    private func preview(_ v: SpeechVoiceOption) {
        previewVoice(v)
    }

    private func previewVoice(_ v: SpeechVoiceOption) {
        previewID = v.id
        let u = AVSpeechUtterance(string: ThemeFontStore.previewText)
        u.voice = AVSpeechSynthesisVoice(identifier: v.id)
        u.rate = Float(SpeechEnhanced.clampRate(rate))
        speaker.stopSpeaking(at: .immediate)
        speaker.speak(u)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [previewID] in
            if previewID == v.id { self.previewID = "" }
        }
    }
}
