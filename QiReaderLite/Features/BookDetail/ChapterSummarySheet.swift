import SwiftUI

// ⭐⭐⭐⭐⭐ **章节摘要时间线**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 数据来自阅读器「更多 → AI 本章小结」生成成功后自动存的摘要（ChapterSummaryStore，按书的 bookUrl）
//   · 按**当前目录顺序**排（ChapterSummaryStore.aligned）；目录里找不到的（换过源）排最后并标出来
//   · 点一条 ⇒ 回详情页开那一章（onOpen 由详情页的 startReading 接）
//   ⚠️ 本文件只 import SwiftUI ⇒ Book / Chapter 是宿主自己的模型 ⭐⭐⭐
struct ChapterSummarySheet: View {
    let book: Book
    let chapters: [Chapter]
    let onOpen: (Chapter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var summaries: [ChapterSummary] = []
    @State private var confirmClear = false

    private var plain: [Chapter] { chapters.filter { !$0.isVolume } }
    private var rows: [(index: Int?, summary: ChapterSummary)] {
        ChapterSummaryStore.aligned(summaries: summaries, chapterTitles: plain.map { $0.title })
    }
    private var bookUrl: String { book.cleanBookUrl }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if summaries.isEmpty {
                            EmptyHint(icon: "text.bubble",
                                      title: "还没有章节摘要",
                                      subtitle: "阅读器里「更多 → AI 本章小结」生成过的摘要会自动存到这里")
                                .padding(.top, 24)
                        } else {
                            Text("共 \(summaries.count) 章摘要 · 按目录顺序排（点一条跳到那一章）")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.sub)
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                rowView(row.index, row.summary)
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("章节摘要时间线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空", role: .destructive) { confirmClear = true }
                        .disabled(summaries.isEmpty)
                }
            }
            .task { summaries = ChapterSummaryStore.load(bookUrl: bookUrl) }
            .alert("清空这本书的摘要？", isPresented: $confirmClear) {
                Button("清空", role: .destructive) {
                    ChapterSummaryStore.clear(bookUrl: bookUrl)
                    summaries = []
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("清掉后时间线就空了（重读时再点 AI 本章小结会重新生成）")
            }
        }
    }

    private func rowView(_ idx: Int?, _ s: ChapterSummary) -> some View {
        let ch: Chapter? = idx.flatMap { plain.indices.contains($0) ? plain[$0] : nil }
        return Button {
            if let ch {
                dismiss()
                onOpen(ch)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(s.chapterTitle.isEmpty ? "（无标题）" : s.chapterTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Self.timeFormatter.string(from: Date(timeIntervalSince1970: s.time)))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.sub)
                    if ch != nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.35))
                    }
                }
                Text(s.text)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                if ch == nil {
                    Text("（当前目录里找不到这一章，可能换过源）")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Terminal.glass2, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(ch == nil)
    }
}
