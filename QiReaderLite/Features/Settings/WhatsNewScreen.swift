import SwiftUI

// ⭐⭐⭐⭐⭐ **「新版本有什么」更新日志**（build 1083 · 用户 2027-01-01 点单第 4 条）⭐⭐⭐⭐⭐
//   · WhatsNewSheet：升级后弹一次（只列这次区间里新增的条目）
//   · WhatsNewHistoryScreen：设置 → 更新日志（全部历史）
//   · WhatsNewList：两者共用的列表

/// 升级后弹的「新版本有什么」
struct WhatsNewSheet: View {
    let entries: [WhatsNewEntry]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WhatsNewList(entries: entries)
                .navigationTitle("新版本有什么")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("知道了") { dismiss() }
                    }
                }
        }
    }
}

/// 设置里的「更新日志」：全部历史
struct WhatsNewHistoryScreen: View {
    var body: some View {
        WhatsNewList(entries: WhatsNewStore.entries)
            .navigationTitle("更新日志")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// 条目列表（弹窗和设置页共用）
struct WhatsNewList: View {
    let entries: [WhatsNewEntry]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(entries) { e in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.accent)
                            Text(e.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Text(e.date)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.sub)
                        }
                        ForEach(Array(e.items.enumerated()), id: \.offset) { _, it in
                            HStack(alignment: .top, spacing: 6) {
                                Text("•")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                                Text(it)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.ink.opacity(0.88))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(cornerRadius: 16)
                }
            }
            .padding(14)
        }
        .background { PageBackdrop() }
    }
}
