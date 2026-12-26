import SwiftUI

// ⭐⭐⭐⭐⭐ **书源历史快照**（2026-12-26 用户：「全做」P0 第 2 件）⭐⭐⭐⭐⭐
//
//   · 每次 AI 修源 / 规则补丁写入前自动存一版（改之前的原始 JSON）
//   · 每个源最多 12 版；可看时间、原因，一键恢复到任意一版
struct SourceSnapshotSheet: View {
    let source: BookSource
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var snaps: [SourceSnapshot] = []
    @State private var restored = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("每次 AI 修源 / 补丁写入前自动存一版；点「恢复」回到那一版（《\(source.name)》）。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                    if !restored.isEmpty {
                        Label(restored, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                    if snaps.isEmpty {
                        Text("还没有快照（改过一次规则或补丁后就会出现）。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                    ForEach(Array(snaps.enumerated()), id: \.offset) { _, s in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.timeText(s.time))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.ink)
                                Text(s.reason.isEmpty ? "（无说明）" : s.reason)
                                    .font(.system(size: 10))
                                    .foregroundStyle(Theme.sub)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button("恢复") { restore(s) }
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(8)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                    }
                }
                .padding(14)
            }
            .navigationTitle("历史快照")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } }
            }
            .onAppear { snaps = SourceSnapshotStore.load(for: source.bookSourceUrl) }
        }
    }

    private func restore(_ s: SourceSnapshot) {
        guard let parsed = SourceSnapshotStore.parse(s) else {
            restored = "快照解析失败"
            return
        }
        store.importSources(parsed.list, raws: parsed.raws)
        restored = "已恢复到 " + Self.timeText(s.time) + " 的版本"
        Toast.show("已恢复快照")
    }

    static func timeText(_ t: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }
}
