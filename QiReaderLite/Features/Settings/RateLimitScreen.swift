import SwiftUI

// ⭐⭐⭐ 限速与反爬页（build 1044 · 2026-12-27「全做」清单 P3 第 4 项）⭐⭐⭐
//
// 两件事：
//   ① 统一请求间隔：写进书源并发率（引擎按它在两次请求之间等）—— 用户点「套用」才写
//   ② 反爬：本 App 自己发的请求（图片 / 影视接口）按主机礼让；遇 403/429 冷却该主机（连挂翻倍）
//
// 纯逻辑在 Core/RateLimitPolicy.swift（沙盒门禁真跑）；这里只是设置界面

struct RateLimitScreen: View {
    @EnvironmentObject private var store: SourceStore
    @AppStorage(RateLimitPolicy.intervalKey) private var intervalMs = 0
    @AppStorage(RateLimitPolicy.cooldownEnabledKey) private var cooldownOn = true
    @AppStorage(RateLimitPolicy.cooldownSecondsKey) private var cooldownSeconds = 60
    @AppStorage(RateLimitPolicy.imagePacingKey) private var imagePacing = true
    @AppStorage(RateLimitPolicy.videoPacingKey) private var videoPacing = true
    @State private var applyNote = ""

    /// 已经自己写了并发率的源（套用会覆盖它们）
    private var presetCount: Int {
        RateLimitPolicy.configuredCount(sources: store.sources.map { (url: $0.bookSourceUrl, existing: $0.concurrentRate) })
    }

    private var intervalTitle: String {
        if intervalMs <= 0 { return "不限" }
        if intervalMs % 1000 == 0 { return "\(intervalMs / 1000) 秒" }
        return String(format: "%.1f 秒", Double(intervalMs) / 1000)
    }

    private func intervalLabel(_ ms: Int) -> String {
        if ms <= 0 { return "不限" }
        if ms % 1000 == 0 { return String(ms / 1000) + " 秒" }
        return String(format: "%.1f 秒", Double(ms) / 1000)
    }

    private var cooldownTitle: String {
        cooldownSeconds >= 60 ? "\(cooldownSeconds / 60) 分钟" : "\(cooldownSeconds) 秒"
    }

    var body: some View {
        SettingsScreenScaffold(title: "限速与反爬", subtitle: "请求别打太快：书源并发率 + 遇 403/429 自动冷却") {
            intervalCard
            antiCrawlCard
            Text("说明：书源的搜索 / 目录 / 正文请求走引擎，按书源并发率排队；本 App 自己发的图片和影视接口请求按这里的间隔礼让。套用会覆盖书源自带的并发率（现在有 \(presetCount) 个源自带）。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - ① 统一请求间隔

    private var intervalCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("统一请求间隔（写进书源并发率）")
            HStack(spacing: 10) {
                Image(systemName: "timer")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.tagBlue)
                    .frame(width: 26)
                Text("两次请求最少间隔")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 6)
                Picker("", selection: $intervalMs) {
                    ForEach(RateLimitPolicy.intervalChoices, id: \.self) { ms in
                        Text(intervalLabel(ms)).tag(ms)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            .padding(.vertical, 10)
            divider
            Button {
                let n = store.applyConcurrentRate(ms: intervalMs)
                applyNote = n > 0 ? "已把「\(intervalTitle)」写进 \(n) 个书源" : "书源列表是空的"
                if n > 0 { Toast.show("已给 \(n) 个书源套用请求间隔") }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 14))
                        .foregroundStyle(store.sources.isEmpty ? Theme.sub : Theme.accent)
                    Text(store.sources.isEmpty ? "还没有书源" : "套用到全部 \(store.sources.count) 个书源（间隔 \(intervalTitle)）")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(store.sources.isEmpty ? Theme.sub : Theme.accent)
                    Spacer(minLength: 6)
                }
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.sources.isEmpty)
            if !applyNote.isEmpty {
                Text(applyNote)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: - ② 反爬

    private var antiCrawlCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("反爬")
            SettingsToggleRow(icon: "hand.raised",
                              title: "遇到 403 / 429 自动冷却",
                              subtitle: "被站方拒了 / 请求太频繁 ⇒ 这个主机先歇一会儿（连挂翻倍，最多 10 分钟）",
                              isOn: $cooldownOn, tint: Theme.tagOrange)
            divider
            HStack(spacing: 10) {
                Image(systemName: "hourglass")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.tagOrange)
                    .frame(width: 26)
                Text("冷却时长（第一次）")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 6)
                Picker("", selection: $cooldownSeconds) {
                    ForEach([30, 60, 120, 300], id: \.self) { s in
                        Text(s >= 60 ? "\(s / 60) 分钟" : "\(s) 秒").tag(s)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            .padding(.vertical, 10)
            .opacity(cooldownOn ? 1 : 0.5)
            divider
            SettingsToggleRow(icon: "photo",
                              title: "图片请求跟着礼让",
                              subtitle: "封面 / 漫画图按主机间隔排队",
                              isOn: $imagePacing, tint: Theme.tagBlue)
            divider
            SettingsToggleRow(icon: "play.rectangle",
                              title: "影视接口跟着礼让",
                              subtitle: "影视来源的 fetch / fetchText 按主机间隔排队",
                              isOn: $videoPacing, tint: Theme.tagPurple)
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: - 小零件

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.sub)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}
