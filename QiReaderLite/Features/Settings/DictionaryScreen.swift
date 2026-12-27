import SwiftUI

// ⭐⭐⭐ 离线词典页（build 1045 · 2026-12-27「全做」清单 P2 余项）⭐⭐⭐
//
// 不联网也能查：字 16141 条 + 常用词 20000 条（带拼音 + 释义）
// 逻辑在 Core/OfflineDict.swift（沙盒门禁真跑）；这里只是查词界面

struct DictionaryScreen: View {
    @State private var keyword = ""
    @State private var exact: OfflineDictEntry?
    @State private var others: [OfflineDictEntry] = []

    private var isEmptyQuery: Bool {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        SettingsScreenScaffold(title: "离线词典", subtitle: "不联网也能查：字 + 常用词，带拼音和释义") {
            searchCard

            if let exact {
                card(exact, tint: Theme.accent)
            }
            if !others.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle("其他匹配（\(others.count)）")
                    ForEach(Array(others.enumerated()), id: \.offset) { _, e in
                        Button {
                            exact = e
                        } label: {
                            row(e)
                        }
                        .buttonStyle(.plain)
                        divider
                    }
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
            }
            if isEmptyQuery {
                Text("输一个字或一个词就能查。词表打包在 App 里（字 16141 条 + 常用词 20000 条），断网也能用。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            } else if exact == nil && others.isEmpty {
                Text("没查到「\(keyword)」—— 换个写法，或者只输第一个字试试。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: keyword) { _, _ in runSearch() }
    }

    private var searchCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub)
            TextField("查字或词（如 龙 / 词典）", text: $keyword)
                .font(.system(size: 15))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !keyword.isEmpty {
                Button {
                    keyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.sub)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func card(_ e: OfflineDictEntry, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(e.word)
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                    .foregroundStyle(Theme.ink)
                if !e.pinyin.isEmpty {
                    Text(e.pinyin)
                        .font(.system(size: 14))
                        .foregroundStyle(tint)
                }
                Spacer(minLength: 0)
            }
            Text(e.explanation)
                .font(.system(size: 14))
                .foregroundStyle(Theme.ink.opacity(0.9))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func row(_ e: OfflineDictEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(e.word)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.ink)
            if !e.pinyin.isEmpty {
                Text(e.pinyin)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.accent)
            }
            Text(e.explanation)
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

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

    private func runSearch() {
        let result = OfflineDict.lookup(keyword)
        exact = result.exact
        others = result.others
    }
}
