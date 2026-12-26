import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **一键换源**（2026-12-16 用户拍板：「一键换源」）⭐⭐⭐⭐⭐
//
// 流程：拿书名并发搜全部启用源（跳过当前源）⇒ 按「书名一致 + 作者不冲突」列候选
//   ⇒ 点一个 ⇒ 详情 + 目录 ⇒ **进度迁移走柴阅的 `ChapterMatcher`**
//   （Jaro-Winkler 章节名相似 + 章节序号兜底，与 Legado `BookHelp.getDurChapter` 同算法）
//   ⇒ 回调宿主落库（书架条目原地换书，进度不清零）⭐⭐⭐
//
// ⚠️ 命名纪律：本文件 import ChaiyueReader（要 ChapterMatcher）⇒ 柴阅的 Book/BookSource
//   进了命名空间 ⇒ 宿主模型一律写 `QiBook` / `QiChapter` / `QiBookSource`（见 ChaiyueReaderAdapter）⭐⭐⭐
// ⚠️ 下标口径：`ChapterMatcher` 吃**整表下标（含卷）**，宿主进度是**正章节下标**
//   ⇒ 两边都要过 `ChaiyueReaderAdapter.chapters` 的换算表，不许混 ⭐⭐⭐
struct SourceSwitchSheet: View {
    /// 当前书（详情页实时状态）
    let book: QiBook
    /// 当前目录（迁移进度时取旧章名用；可能还没加载完 ⇒ 空表也允许换）
    let chapters: [QiChapter]
    /// ⭐⭐⭐⭐⭐ 自动换源（推荐）：搜完直接挑排序第一的候选去换（2026-12-26「全做」P1）
    var autoPick: Bool = false
    /// 换源成功回调：新书 / 新目录 / 新正章节下标 / 站方标的形态
    let onSwitched: (QiBook, [QiChapter], Int, Int?) -> Void

    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    /// sourceUrl → 候选书
    @State private var results: [String: [QiBook]] = [:]
    /// sourceUrl → 状态文案（搜索中… / 失败原因）
    @State private var status: [String: String] = [:]
    @State private var searching = true
    @State private var applying: String?
    @State private var applyError: String?

    /// ⭐⭐⭐⭐⭐ **智能换源排序**（2026-12-26「全做」P1）：同作者 > 同名 > 字数多 排前面
    private var candidates: [(source: QiBookSource, books: [QiBook])] {
        let scored = sources.enabled.compactMap { s -> (QiBookSource, [QiBook], Int)? in
            guard let list = results[s.bookSourceUrl], !list.isEmpty else { return nil }
            var best = 0
            for b in list {
                var sc = 0
                if !book.author.isEmpty && b.author == book.author { sc += 4 }
                if b.name == book.name { sc += 2 }
                sc += min(2, Self.wordCountScore(b.wordCount))
                best = max(best, sc)
            }
            return (s, list, best)
        }
        return scored.sorted { $0.2 > $1.2 }.map { ($0.0, $0.1) }
    }

    /// 字数文本 → 0/1/2 分（越多越靠前）
    private static func wordCountScore(_ s: String) -> Int {
        let digits = s.filter { $0.isNumber }
        guard let n = Int(digits) else { return 0 }
        if s.contains("万") { return n >= 50 ? 2 : (n >= 20 ? 1 : 0) }
        return n >= 500_000 ? 2 : (n >= 200_000 ? 1 : 0)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("《\(book.name)》· 当前源：\(book.sourceName.isEmpty ? "未知" : book.sourceName)")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.sub)
                            .padding(.horizontal, 2)
                        if searching && candidates.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("正在 \(sources.enabled.count) 个书源里找同名书…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.sub)
                            }
                            .padding(.vertical, 20)
                        } else if candidates.isEmpty && !searching {
                            EmptyHint(icon: "magnifyingglass",
                                      title: "别的源没找到这本书",
                                      subtitle: "只有书名完全一致的才算候选（作者冲突的也剔掉）")
                                .padding(.top, 20)
                        }
                        ForEach(candidates, id: \.source.bookSourceUrl) { pair in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(pair.source.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 2)
                                ForEach(pair.books) { b in
                                    Button {
                                        Task { await apply(source: pair.source, candidate: b) }
                                    } label: {
                                        BookRow(book: b, showSource: false)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(applying != nil)
                                }
                            }
                        }
                        // 失败/无结果的源也要看得见（不然用户以为没搜过）
                        if !searching {
                            let quiet = sources.enabled.filter {
                                $0.bookSourceUrl != book.origin
                                    && (results[$0.bookSourceUrl] ?? []).isEmpty
                            }
                            if !quiet.isEmpty {
                                Text(quiet.map { s in
                                    "\(s.name)：\(status[s.bookSourceUrl] ?? "无同名书")"
                                }.joined(separator: "\n"))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.sub.opacity(0.8))
                                .padding(.horizontal, 2)
                            }
                        }
                    }
                    .padding(14)
                }
                if applying != nil {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("换源中…（详情 + 目录 + 进度迁移）")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(24)
                    .glassCard(cornerRadius: 16, strong: true)
                }
            }
            .navigationTitle("一键换源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await searchAll()
                if autoPick { await autoApplyTop() }
            }
            .alert("换源失败", isPresented: Binding(
                get: { applyError != nil }, set: { if !$0 { applyError = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(applyError ?? "") }
        }
    }

    /// 自动换源：取智能排序后的第一个候选直接换
    private func autoApplyTop() async {
        guard applying == nil, let first = candidates.first, let cand = first.books.first else { return }
        await apply(source: first.source, candidate: cand)
    }

    // MARK: - 搜索

    private func searchAll() async {
        searching = true
        defer { searching = false }
        let targets = sources.enabled.filter { $0.bookSourceUrl != book.origin }
        var pending = targets.makeIterator()
        await withTaskGroup(of: (String, [QiBook], String?).self) { group in
            func addNext() -> Bool {
                guard let s = pending.next() else { return false }
                group.addTask {
                    do {
                        let found = try await Self.withTimeout(seconds: 20) {
                            try await SourceService.shared.search(source: s, keyword: book.name)
                        }
                        let matches = found.filter { Self.isSameBook($0, as: book) }
                        return (s.bookSourceUrl, BookDedup.merge(matches), nil)
                    } catch {
                        return (s.bookSourceUrl, [], "搜索失败")
                    }
                }
                return true
            }
            for _ in 0..<3 { if !addNext() { break } }
            while let (url, books, err) = await group.next() {
                _ = addNext()
                results[url] = books
                if let err { status[url] = err }
            }
        }
    }

    /// 书名完全一致（去空白、忽略大小写）；两边作者都非空且不同 ⇒ 剔除
    private nonisolated static func isSameBook(_ b: QiBook, as old: QiBook) -> Bool {
        let n1 = b.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let n2 = old.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n2.isEmpty, n1.caseInsensitiveCompare(n2) == .orderedSame else { return false }
        let a1 = b.author.trimmingCharacters(in: .whitespacesAndNewlines)
        let a2 = old.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a1.isEmpty, !a2.isEmpty, a1.caseInsensitiveCompare(a2) != .orderedSame { return false }
        return true
    }

    // MARK: - 应用换源

    private func apply(source: QiBookSource, candidate: QiBook) async {
        applying = candidate.id
        defer { applying = nil }
        do {
            var newBook = try await Self.withTimeout(seconds: 25) {
                let info = try await SourceService.shared.bookInfo(
                    source: source, bookUrl: candidate.cleanBookUrl, fallback: candidate)
                return candidate.merged(with: info)
            }
            newBook.origin = source.bookSourceUrl
            newBook.sourceName = source.name
            let res = try await Self.withTimeout(seconds: 60) {
                try await SourceService.shared.tocDetailed(
                    source: source,
                    tocUrl: newBook.tocUrl.isEmpty ? newBook.cleanBookUrl : newBook.tocUrl,
                    bookUrl: newBook.cleanBookUrl, book: newBook)
            }
            let newChapters = res.chapters
            guard !newChapters.filter({ !$0.isVolume }).isEmpty else {
                applyError = "新源的目录是空的（站方可能没收录这本书），换一家试试"
                return
            }
            // ⭐⭐⭐ 进度迁移：正章下标 → 旧整表下标 → ChapterMatcher → 新整表下标 → 新正章下标 ⭐⭐⭐
            let oldConverted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: book.cleanBookUrl)
            let newConverted = ChaiyueReaderAdapter.chapters(newChapters, bookUrl: newBook.cleanBookUrl)
            let oldPlainIndex = library.item(for: book.id)?.lastChapterIndex ?? 0
            let oldWhole = oldConverted.plainIndexes[safe: oldPlainIndex] ?? oldPlainIndex
            let oldTitle = chapters[safe: oldWhole]?.title
            let matchedWhole = ChapterMatcher.index(oldIndex: oldWhole, oldTitle: oldTitle,
                                                    newChapters: newConverted.all,
                                                    oldCount: chapters.count)
            let newPlainIndex = newConverted.plainIndexes.firstIndex(of: matchedWhole)
                ?? min(oldPlainIndex, max(0, newConverted.plainIndexes.count - 1))
            onSwitched(newBook, newChapters, newPlainIndex, res.bookType)
            dismiss()
        } catch {
            applyError = "换源失败：\(error.localizedDescription)"
        }
    }

    /// UI 级超时（op 兜底是 360 秒，不能让弹窗一直转圈；与详情页同一套做法）
    private nonisolated static func withTimeout<T>(seconds: Double,
                                                 _ work: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw CancellationError()
            }
            guard let first = try await group.next() else { throw CancellationError() }
            group.cancelAll()
            return first
        }
    }
}

/// 安全下标（文件私有，不给全 App 加扩展）
private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}