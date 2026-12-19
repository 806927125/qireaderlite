import SwiftUI
import Openhongguo

/// ⭐⭐⭐ **红果短剧页**（导航栏新栏，2026-12-19 用户：「可以的话在导航栏再开一栏」）⭐⭐⭐
///
/// 结构：推荐流（discover）+ 搜索（search，提交才换结果 ⇒ 打字不重排）+ 游标续页。
/// 点卡片 → HongguoSeriesView（详情 + 选集 + 播放）。
///
/// ⚠️ 老坑照防：
///   · ForEach 撞 id 直接闪退（BookDedup 的教训）⇒ 追加前按 id 去重
///   · 搜索/推荐来回切时旧请求还在飞 ⇒ 代数（generation）守卫，旧响应直接丢弃
///   · 动画不砍：PageBackdrop / motionScrollGate / blockAppear / Pressable 全接
struct HongguoView: View {
    @State private var items: [SeriesSummary] = []
    @State private var cursor = ""
    @State private var hasMore = false
    @State private var loading = false
    @State private var errorText = ""
    @State private var loaded = false
    /// 搜索框实时文本（只绑框，不触发加载）
    @State private var search = ""
    /// 已提交的搜索词；空 ⇒ 推荐流
    @State private var query = ""
    /// 代数：每次 reload 自增；旧代请求的响应不许落进当前列表
    @State private var generation = 0

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    private var coverW: CGFloat { max(90, (UIScreen.main.bounds.width - 56) / 3) }

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                if items.isEmpty && !loading {
                    if errorText.isEmpty {
                        EmptyHint(icon: "film", title: "暂无短剧", subtitle: "下拉或稍后再试")
                            .frame(minHeight: 320)
                    } else {
                        VStack(spacing: 14) {
                            ErrorHint(message: errorText)
                            Button { reload() } label: {
                                Label("重试", systemImage: "arrow.clockwise")
                                    .padding(.horizontal, 18).padding(.vertical, 8)
                            }
                            .glassCapsule()
                        }
                        .frame(minHeight: 320)
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(items, id: \.id) { s in
                            NavigationLink(value: s.id) { card(s) }
                                .buttonStyle(Pressable())
                                .onAppear {
                                    if s.id == items.last?.id {
                                        Task { await loadMore() }
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .blockAppear(query)
                    if loading {
                        ProgressView().padding(16)
                    } else if !errorText.isEmpty {
                        // 已有内容时续页失败：不抹已出的卡片，只给一条重试
                        Button { Task { await loadMore() } } label: {
                            Label("加载失败，点按重试", systemImage: "arrow.clockwise")
                                .font(.footnote)
                                .foregroundStyle(Theme.sub)
                                .padding(12)
                        }
                    }
                }
            }
            .motionScrollGate()
        }
        .navigationTitle(query.isEmpty ? "短剧" : "搜索：\(query)")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索红果短剧")
        .onSubmit(of: .search) {
            let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
            guard q != query else { return }
            query = q
            reload()
        }
        .onChange(of: search) { _, newValue in
            // 清空搜索框 ⇒ 回推荐流（不用等提交）
            if newValue.isEmpty && !query.isEmpty {
                query = ""
                reload()
            }
        }
        .navigationDestination(for: String.self) { id in
            HongguoSeriesView(seriesId: id)
        }
        .task {
            guard !loaded else { return }
            loaded = true
            reload()
        }
    }

    private func card(_ s: SeriesSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverImage(url: s.coverUrl, width: coverW, height: coverW * 1.4)
            Text(s.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if s.episodeCount > 0 {
                PillTag(text: "\(s.episodeCount)集", color: Theme.tagPink)
            }
        }
        .contentShape(Rectangle())
    }

    /// 换频道（推荐 ↔ 搜索）：清列表 + 代数自增 ⇒ 在飞的旧响应作废
    private func reload() {
        generation += 1
        items = []
        cursor = ""
        hasMore = false
        errorText = ""
        let gen = generation
        Task { await fetch(gen: gen, more: false) }
    }

    private func loadMore() async {
        guard hasMore, !loading, !cursor.isEmpty else { return }
        await fetch(gen: generation, more: true)
    }

    private func fetch(gen: Int, more: Bool) async {
        loading = true
        do {
            let page = query.isEmpty
                ? try await HongguoService.shared.discover(cursor: more ? cursor : nil)
                : try await HongguoService.shared.search(query, cursor: more ? cursor : nil)
            guard gen == generation else { return }
            // ⚠️ ForEach 撞 id 会闪退 ⇒ 跨页去重（同 BookDedup 的教训）
            var seen = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
            cursor = page.cursor
            hasMore = page.hasMore
            errorText = ""
        } catch {
            guard gen == generation else { return }
            errorText = HongguoService.message(error)
        }
        if gen == generation { loading = false }
    }
}