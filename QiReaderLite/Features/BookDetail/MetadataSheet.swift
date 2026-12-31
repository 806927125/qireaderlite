import SwiftUI

// ⭐⭐⭐⭐⭐ **元数据补全**（2026-12-26「全做」P1；2026-12-31 用户：「元数据补全应该去百度里找候选」）⭐⭐⭐⭐⭐
//   · 按书名去**百度百科**搜索结果页找候选（标题 / 摘要 / 作者 / 年份）
//   · 点一个候选 ⇒ 写回书架 Book（作者 / 简介；候选没封面 ⇒ 封面原样不动）
struct MetadataSheet: View {
    let book: Book
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var loading = false
    @State private var candidates: [MetadataCandidate] = []
    @State private var applied = ""
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("《\(book.name)》" + (book.author.isEmpty ? "" : " · 作者 \(book.author)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text("按书名去百度百科找候选（标题 / 摘要 / 作者）；点「用这个」写回作者、简介（候选不带封面，封面保持原样）。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        Task { await search() }
                    } label: {
                        Label(loading ? "搜索中…" : "搜索候选", systemImage: "magnifyingglass")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(loading || book.name.isEmpty)

                    if !applied.isEmpty {
                        Label(applied, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                    }
                    if !errorText.isEmpty {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(.orange)
                    }
                    ForEach(candidates) { c in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 10) {
                                if !c.coverURL.isEmpty, let u = URL(string: c.coverURL) {
                                    AsyncImage(url: u) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: {
                                        Rectangle().fill(Terminal.glass2)
                                    }
                                    .frame(width: 48, height: 68).clipped().cornerRadius(6)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                                    Text((c.authors.isEmpty ? "（无作者）" : c.authors) + (c.year.isEmpty ? "" : " · " + c.year))
                                        .font(.system(size: 11)).foregroundStyle(Theme.sub)
                                    if !c.intro.isEmpty {
                                        Text(c.intro).font(.system(size: 10)).foregroundStyle(Theme.sub).lineLimit(3)
                                    }
                                    Text(c.sourceName).font(.system(size: 9)).foregroundStyle(Theme.sub)
                                }
                                Spacer()
                            }
                            Button {
                                apply(c)
                            } label: {
                                Label("用这个", systemImage: "arrow.down.circle")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                        .padding(10)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                    }
                }
                .padding(14)
            }
            .navigationTitle("元数据补全")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
        }
    }

    private func search() async {
        loading = true
        errorText = ""
        candidates = await MetadataEnrich.search(title: book.name, author: book.author)
        if candidates.isEmpty { errorText = "没找到候选（可以试试改书名/作者）" }
        loading = false
    }

    private func apply(_ c: MetadataCandidate) {
        library.update(book.id) { item in
            if !c.authors.isEmpty { item.book.author = c.authors }
            if !c.intro.isEmpty { item.book.intro = c.intro }
            if !c.coverURL.isEmpty { item.book.coverUrl = c.coverURL }
        }
        applied = "已应用：" + c.title + "（" + c.sourceName + "）"
        Toast.show("已更新元数据")
    }
}
