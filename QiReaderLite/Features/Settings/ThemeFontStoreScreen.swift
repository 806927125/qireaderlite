import SwiftUI
import ChaiyueReader

// ⭐⭐⭐ 主题字体商店（build 1045 · 2026-12-27「全做」清单 P2 余项）⭐⭐⭐
//
// 「商店」不是联网买货：把 App 自带的 10 套主题 + 3 款字体摆成卡片，预览 + 一句人话介绍，点一下换到当前槽
//   · 主题同键：reader.lightTheme / reader.darkTheme / reader.customTheme（跟「阅读主题」页完全同一套键）
//   · 字体同键：reader.font / reader.customFont（跟「字体」页完全同一套键）
// 目录逻辑在 Core/ThemeFontStore.swift（沙盒门禁真跑）

struct ThemeFontStoreScreen: View {
    @AppStorage("reader.lightTheme") private var lightTheme: String = "xuan"
    @AppStorage("reader.darkTheme") private var darkTheme: String = "night"
    @AppStorage("reader.customTheme") private var customTheme: String = ""
    @AppStorage("reader.font") private var font: Int = ReaderFontChoice.song.rawValue
    @AppStorage("reader.customFont") private var customFont: String = ""
    @State private var slot = "dark"
    @State private var keyword = ""

    private var slotIsLight: Bool { slot == "light" }

    private var shownThemes: [StoreThemeEntry] { ThemeFontStore.searchThemes(keyword) }

    var body: some View {
        SettingsScreenScaffold(title: "主题字体商店", subtitle: "挑一套配色、换一种字体 —— 点一下就换") {
            slotCard
            themesGrid
            fontsCard
            Text("说明：“商店”里摆的是 App 自带的主题和字体（没有联网买货）；更多字体去「设置 → 字体」导入 ttf / otf。主题 / 字体用的键跟「阅读主题」「字体」页是同一套，两边实时同步。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var slotCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $slot) {
                Text("浅色档").tag("light")
                Text("深色档").tag("dark")
            }
            .pickerStyle(.segmented)
            Text(slotIsLight ? "现在选的是浅色档：点主题卡片 ⇒ 换阅读器「日间」的主题。" : "现在选的是深色档：点主题卡片 ⇒ 换阅读器「夜间 / 自动」的主题。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private var themesGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                TextField("搜主题（名字 / 标签）", text: $keyword)
                    .font(.system(size: 13))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(10)
            .background(Terminal.glass2, in: .rect(cornerRadius: 10))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(shownThemes) { e in
                    themeCard(e)
                }
            }
        }
    }

    private func themeCard(_ e: StoreThemeEntry) -> some View {
        let spec = ReaderThemeSpec.find(e.id)
        let bg = spec?.bg ?? Theme.ink.opacity(0.08)
        let fg = spec?.fg ?? Theme.ink
        let current = ThemeFontStore.isCurrent(e.id, slotIsLight: slotIsLight, light: lightTheme, dark: darkTheme, custom: customTheme)
        return Button {
            applyTheme(e)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(bg)
                        .frame(height: 62)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    Text("书")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(fg)
                }
                HStack(spacing: 6) {
                    Text(e.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(e.tag)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                    Spacer(minLength: 0)
                    if current {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.accent)
                    }
                }
                Text(e.blurb)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ThemeFontStore.slotHint(for: e))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.sub.opacity(0.8))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 14, strong: true)
        }
        .buttonStyle(.plain)
    }

    private func applyTheme(_ e: StoreThemeEntry) {
        customTheme = ""
        if slotIsLight { lightTheme = e.id } else { darkTheme = e.id }
        Toast.show((slotIsLight ? "浅色档" : "深色档") + " 已换成「" + e.name + "」")
    }

    private var fontsCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(ThemeFontStore.fonts.enumerated()), id: \.element.id) { index, f in
                if index > 0 { divider }
                Button {
                    applyFont(f)
                } label: {
                    fontRow(f)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func fontRow(_ f: StoreFontEntry) -> some View {
        HStack(spacing: 12) {
            Text(ThemeFontStore.previewChar)
                .font(fontPreview(f, size: 20))
                .foregroundStyle(Theme.ink)
                .frame(width: 34, height: 42)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                Text(f.blurb)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer(minLength: 6)
            if font == f.id && customFont.isEmpty {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func fontPreview(_ f: StoreFontEntry, size: CGFloat) -> Font {
        if f.postScript.isEmpty { return .system(size: size) }
        return .custom(f.postScript, size: size)
    }

    private func applyFont(_ f: StoreFontEntry) {
        font = f.id
        customFont = ""
        Toast.show("已换成「" + f.name + "」")
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}
