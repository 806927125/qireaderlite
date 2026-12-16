#if os(iOS)
// ⭐⭐⭐⭐⭐ **【改造·新增】划线批注列表**（2026-12-16 用户拍板：「段落划线批注」）⭐⭐⭐⭐⭐
//   · 菜单「批注」打开；按 章+偏移 排序；点一条 ⇒ 关面板直接跳到那一页 ⭐⭐⭐
//   · 长按：写想法 / 删除；左滑也能删（删完立刻刷新页面高亮）⭐⭐⭐
import ChaiyueReaderKit
import ChaiyueModels
import ChaiyueReaderServices
import SwiftUI

struct ReaderAnnotationsPanel: View {
    @Environment(AppModel.self) private var app
    let model: ReaderModel

    @State private var editing: ReaderAnnotation?
    @State private var noteText = ""

    private var marks: [ReaderAnnotation] {
        AnnotationStore.shared.marks(for: model.book.bookUrl)
            .sorted { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) }
    }

    var body: some View {
        let theme = model.theme
        VStack(spacing: 0) {
            HStack {
                Text("批注")
                    .font(.serif(18))
                    .foregroundStyle(theme.fg)
                Text("\(marks.count) 条")
                    .font(.ui(12))
                    .foregroundStyle(theme.fg2)
                Spacer()
                Button {
                    model.panel = nil
                } label: {
                    Image(icon: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.fg2)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 8)

            if marks.isEmpty {
                VStack(spacing: 10) {
                    Image(icon: "highlighter")
                        .font(.system(size: 30))
                        .foregroundStyle(theme.fg2)
                    Text("还没有批注")
                        .font(.ui(15, .medium))
                        .foregroundStyle(theme.fg)
                    Text("长按正文选字 → 「划线」")
                        .font(.ui(13))
                        .foregroundStyle(theme.fg2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(marks) { mark in
                        row(mark)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in
                        for i in offsets {
                            AnnotationStore.shared.remove(id: marks[i].id, for: model.book.bookUrl)
                        }
                        model.onSpokenChange?()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(model.theme.bg)
        .qSheet([.fraction(0.76), .large])
        .alert("写想法", isPresented: Binding(
            get: { editing != nil },
            set: { if !$0 { editing = nil } }
        )) {
            TextField("想法", text: $noteText)
            Button("保存") {
                if let mark = editing {
                    AnnotationStore.shared.updateNote(id: mark.id, note: noteText, for: model.book.bookUrl)
                }
                editing = nil
            }
            Button("取消", role: .cancel) { editing = nil }
        }
    }

    private func row(_ mark: ReaderAnnotation) -> some View {
        let theme = model.theme
        let chapters = model.session.chapters
        let title = chapters.indices.contains(mark.chapter) ? chapters[mark.chapter].title : "第 \(mark.chapter + 1) 章"
        return Button {
            model.panel = nil
            model.menuVisible = false
            model.jump(chapter: mark.chapter, offset: mark.offset)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.withoutEmoji)
                    .font(.ui(12, .medium))
                    .foregroundStyle(theme.fg2)
                    .lineLimit(1)
                Text(mark.text)
                    .font(.serif(15))
                    .foregroundStyle(theme.fg)
                    .lineLimit(3)
                if !mark.note.isEmpty {
                    Label(mark.note, systemImage: "bubble.left")
                        .font(.ui(13))
                        .foregroundStyle(Tok.accent)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button {
                editing = mark
                noteText = mark.note
            } label: { Label("写想法", systemImage: "square.and.pencil") }
            Button(role: .destructive) {
                AnnotationStore.shared.remove(id: mark.id, for: model.book.bookUrl)
                model.onSpokenChange?()
            } label: { Label("删除", systemImage: "trash") }
        }
    }
}
#endif  // #if os(iOS)