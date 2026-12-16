import Foundation

/// ⭐⭐⭐ **猜你喜欢**（2026-12-16 用户拍板 · 批4）⭐⭐⭐
///
/// 思路（不引入任何推荐服务，全部用现有能力）：
///   ① 取书架里**最近读过**的书 → 抽作者（本地书没有站方可搜，跳过）
///   ② 用「那本书自己的源」搜作者（源失效就退回第一个启用源）
///   ③ 剔掉书架已有的、按作者去重 → 前 8 本
///
/// ⚠️ 纯编排：搜索仍走 `SourceService.shared.search`（与搜索页同一条路），
///    去重仍走 `BookDedup`，不新增网络路径。
@MainActor
enum GuessYouLike {
    /// 最多参考几本最近读过的书（作者各搜一次，别把引擎打满）
    private static let seedLimit = 3
    /// 面板最多展示几本
    static let displayLimit = 8

    static func suggest(library: LibraryStore, sources: SourceStore) async -> [Book] {
        // ① 最近读过的书（lastReadAt 优先，没读过的不参与）
        let seeds = library.items
            .filter { $0.lastReadAt != nil && $0.book.origin != "loc_book" }
            .sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }
        guard !seeds.isEmpty else { return [] }

        // ② 作者去重（同一作者只搜一次），最多 seedLimit 个
        var authors: [(author: String, origin: String)] = []
        for it in seeds {
            let a = it.book.author.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !a.isEmpty, !authors.contains(where: { $0.author == a }) else { continue }
            authors.append((a, it.book.origin))
            if authors.count >= seedLimit { break }
        }
        guard !authors.isEmpty else { return [] }

        // ③ 逐个作者搜（串行：引擎在单个 WKWebView 里，HTTP 本身串行）
        var collected: [Book] = []
        for seed in authors {
            let src = sources.source(id: seed.origin) ?? sources.enabled.first
            guard let s = src, s.enabled else { continue }
            let list = (try? await SourceService.shared.search(source: s, keyword: seed.author, page: 1)) ?? []
            collected.append(contentsOf: list)
        }

        // ④ 剔书架已有 + 去重 + 截断
        let fresh = BookDedup.unique(collected).filter { !library.contains($0) }
        return Array(fresh.prefix(displayLimit))
    }
}