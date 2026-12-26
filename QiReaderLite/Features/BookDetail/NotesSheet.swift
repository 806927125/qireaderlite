import SwiftUI

// ⭐⭐⭐⭐⭐ **批注本**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 读 vendor 写在 UserDefaults `reader.annotations` 的划线批注（同形结构，见 Core/ReaderNotes.swift）
//   · 按章 + 章内偏移排；显示 摘录 + 想法；点一条跳那一章；可删单条 / 复制全部 Markdown / 清空
//   · 高亮渲染仍在阅读器里（vendor 自己的批注面板）；这页只管「看 / 管 / 导出」
//   ⚠️ 本文件只 import SwiftUI ⇒ Book / Chapter 是宿主自己的模型 ⭐⭐⭐
struct NotesSheet: View {
    let book: Book
    let chapters: [Chapter]
    let onOpen: (Chapter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var marks: [ReaderNote] = []
    @State private var confirmClear = false

    private var bookUrl: String { book.cleanBookUrl }
    private var titles: [String] { chapters.map { $0.title } }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if marks.isEmpty {
                            EmptyHint(icon: "highlighter",
                                      title: "这本书还没有批注",
                                      subtitle: "阅读时长按选字 → 菜单点「划线」→ 在批注里写想法；这里会按章列出来")
                                .padding(.top, 20)
                        } else {
                            HStack(spacing: 12) {
                                Text("共 \(marks.count) 条批注 · 按章顺序")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.sub)
                                Spacer()
                                Button {
                                    copyAll()
                                } label: {
                                    Label("复制全部", systemImage: "doc.on.doc")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                Button(role: .destructive) {
                                    confirmClear = true
                                } label: {
                                    Label("清空", systemImage: "trash")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                            }
                            ForEach(marks) { m in
                                row(m)
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("批注本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
            .task { reload() }
            .alert("清空这本书的批注？", isPresented: $confirmClear) {
                Button("清空", role: .destructive) {
                    ReaderNotesStore.clear(bookUrl: bookUrl)
                    reload()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("清掉就没了（高亮也会一起消失）")
            }
        }
    }

    private func row(_ m: ReaderNote) -> some View {
        let whole = m.chapter
        let ch: Chapter? = chapters.indices.contains(whole) ? chapters[whole] : nil
        let title = chapters.indices.contains(whole) ? chapters[whole].title : ""
        return HStack(alignment: .top, spacing: 8) {
            Button {
                if let ch {
                    dismiss()
                    onOpen(ch)
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title.isEmpty ? "第 \(whole + 1) 章" : title)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if ch != nil {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.ink.opacity(0.35))
                        }
                    }
                    Text(m.text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    if !m.note.isEmpty {
                        Text("想法：" + m.note)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Terminal.glass2, in: .rect(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(ch == nil)
            Button {
                ReaderNotesStore.remove(bookUrl: bookUrl, id: m.id)
                reload()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                    .padding(.top, 12)
            }
            .buttonStyle(.plain)
        }
    }

    private func reload() {
        marks = ReaderNotesStore.marks(bookUrl: bookUrl)
    }

    private func copyAll() {
        UIPasteboard.general.string = ReaderNotesStore.exportMarkdown(book: book.name, chapterTitles: titles, marks: marks)
        Toast.show("已复制批注（Markdown）")
    }
}
