import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **书内搜索**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 「搜已缓存」：只读柴阅的章节缓存（不联网，秒出）—— 搜正文 + 章节标题
//   · 「联网搜全书」：逐章抓正文（未缓存的会顺手缓存下来）→ 边搜边出结果，可取消
//   · 点结果 ⇒ 回到详情页开那一章（onPick 由详情页的 startReading 接）
//
//   ⚠️ 命名纪律：本文件 import ChaiyueReader（要用 ChapterStore / BookContentService）
//      ⇒ 宿主模型一律写 `QiBook` / `QiChapter` / `QiBookSource` ⭐⭐⭐
struct BookSearchSheet: View {
    let book: QiBook
    let chapters: [QiChapter]
    let source: QiBookSource?
    let onPick: (QiChapter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var hits: [BookSearchHit] = []
    @State private var searched = false
    @State private var cachedCount = 0
    @State private var onlineBusy = false
    @State private var progress = ""
    @State private var onlineTask: Task<Void, Never>?

    private let center = OfflineCenter.shared
    private var plain: [QiChapter] { chapters.filter { !$0.isVolume } }
    private var bookUrl: String { book.cleanBookUrl }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                VStack(spacing: 0) {
                    searchBar
                    actionRow
                    if !progress.isEmpty {
                        Text(progress)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 4)
                    }
                    results
                }
            }
            .navigationTitle("书内搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
            .task { countCached() }
            .onDisappear { onlineTask?.cancel() }
        }
    }

    // MARK: 搜索框

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(Theme.ink.opacity(0.55))
            TextField("搜正文 / 章节标题…", text: $keyword)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { searchCached() }
            if !keyword.isEmpty {
                Button { keyword = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .glassCapsule(noMaterial: true)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    // MARK: 动作行

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                searchCached()
            } label: {
                Label("搜已缓存（\(cachedCount) 章）", systemImage: "magnifyingglass.circle")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if onlineBusy {
                Button("取消联网搜索") {
                    onlineTask?.cancel()
                    onlineBusy = false
                    progress = "已取消（前面搜到的还留着）"
                }
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(.bordered)
            } else {
                Button {
                    searchOnline()
                } label: {
                    Label("联网搜全书", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .disabled(source == nil || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: 结果

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if !searched && !onlineBusy {
                    Text("输入关键词搜正文（已缓存的 \(cachedCount) 章能离线搜）；点「联网搜全书」会逐章抓下来再搜。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                } else if searched && hits.isEmpty && !onlineBusy {
                    Text("没搜到「\(keyword.trimmingCharacters(in: .whitespacesAndNewlines))」")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                }
                ForEach(Array(hits.enumerated()), id: \.offset) { _, hit in
                    hitRow(hit)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func hitRow(_ hit: BookSearchHit) -> some View {
        let ch = plain.indices.contains(hit.chapterIndex) ? plain[hit.chapterIndex] : nil
        return Button {
            if let ch { onPick(ch) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(hit.title.isEmpty ? "（无标题）" : hit.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("命中 \(hit.count) 次")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                    if ch != nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.35))
                    }
                }
                if !hit.snippet.isEmpty {
                    Text(hit.snippet)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Terminal.glass2, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    // MARK: 逻辑

    private func countCached() {
        let store = center.chapterStore
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl).all
        var n = 0
        for (i, c) in chapters.enumerated() where !c.isVolume {
            if i < converted.count, store.content(bookUrl: bookUrl, chapter: converted[i]) != nil { n += 1 }
        }
        cachedCount = n
    }

    /// 只搜已缓存的章节（不联网）
    private func searchCached() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        onlineTask?.cancel()
        onlineBusy = false
        let store = center.chapterStore
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl).all
        var rows: [(index: Int, title: String, text: String)] = []
        var n = 0
        for (plainIdx, item) in chapters.enumerated().filter({ !$0.element.isVolume }).enumerated() {
            let text: String
            if item.offset < converted.count, let cached = store.content(bookUrl: bookUrl, chapter: converted[item.offset]) {
                text = cached
                n += 1
            } else {
                text = ""
            }
            rows.append((plainIdx, item.element.title, text))
        }
        cachedCount = n
        hits = BookTextSearch.search(chapters: rows, keyword: kw)
        searched = true
        progress = "已缓存 \(n) 章里搜到 \(hits.count) 章（共 \(hits.reduce(0) { $0 + $1.count }) 处命中）"
    }

    /// 联网搜全书：逐章抓正文（未缓存的会顺手缓存）→ 边搜边出结果
    private func searchOnline() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, let source, let engineSource = ChaiyueReaderAdapter.source(source) else { return }
        onlineTask?.cancel()
        onlineBusy = true
        hits = []
        searched = true
        progress = "准备联网搜索…"
        let bookUrl = self.bookUrl
        let engineBook = ChaiyueReaderAdapter.book(book, sourceName: source.name, sourceType: source.bookSourceType)
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl).all
        let store = center.chapterStore
        let targets: [(plainIdx: Int, whole: Int, title: String)] = chapters.enumerated()
            .filter { !$0.element.isVolume }
            .enumerated()
            .map { (plainIdx: $0.offset, whole: $0.element.offset, title: $0.element.element.title) }
        let total = targets.count
        onlineTask = Task { @MainActor in
            let service = BookContentService(source: engineSource, environment: ChaiyueRuntime.environment,
                                             store: store, localBooks: nil, images: nil)
            var found: [BookSearchHit] = []
            var done = 0
            for t in targets {
                if Task.isCancelled { break }
                if t.whole < converted.count {
                    let next = t.whole + 1 < converted.count ? converted[t.whole + 1] : nil
                    if let text = try? await service.content(for: engineBook, chapter: converted[t.whole], nextChapter: next) {
                        found += BookTextSearch.search(chapters: [(index: t.plainIdx, title: t.title, text: text)], keyword: kw)
                        hits = found
                    }
                }
                done += 1
                progress = "联网搜索 \(done)/\(total) 章 · \(found.count) 章命中"
            }
            if !Task.isCancelled {
                progress = "联网搜完 \(total) 章 · \(found.count) 章命中（共 \(found.reduce(0) { $0 + $1.count }) 处）"
            }
            onlineBusy = false
        }
    }
}
