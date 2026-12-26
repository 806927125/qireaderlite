import SwiftUI

// ⭐⭐⭐⭐⭐ **生词本**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 来源：阅读器划词菜单「加入生词本」→ VocabStore.add（同词只留一条、新的排前面）
//   · 这页：列表（词 + 《书名》 · 章节）+ 删除单条 + 复制全部 + 清空（带确认）
struct VocabScreen: View {
    @State private var items: [VocabItem] = []
    @State private var confirmClear = false

    var body: some View {
        SettingsScreenScaffold(title: "生词本", subtitle: "读书时选中文字 → 菜单点「加入生词本」收进来（同词只留一条）") {
            if items.isEmpty {
                EmptyHint(icon: "text.badge.plus", title: "生词本还是空的", subtitle: "阅读器里划词 → 菜单点「加入生词本」")
                    .padding(.top, 10)
            } else {
                HStack(spacing: 12) {
                    Text("共 \(items.count) 个词 · 新的排前面")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = VocabStore.exportText()
                        Toast.show("已复制全部词条")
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
                LazyVStack(spacing: 8) {
                    ForEach(items, id: \.word) { it in row(it) }
                }
            }
        }
        .onAppear { items = VocabStore.load() }
        .alert("清空生词本？", isPresented: $confirmClear) {
            Button("清空", role: .destructive) {
                VocabStore.clear()
                items = []
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清掉就没了（不可恢复）")
        }
    }

    private func row(_ it: VocabItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(it.word)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                if !it.book.isEmpty || !it.chapter.isEmpty {
                    Text([it.book.isEmpty ? "" : "《" + it.book + "》", it.chapter]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button {
                VocabStore.remove(word: it.word)
                items = VocabStore.load()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
    }
}
