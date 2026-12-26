import SwiftUI
import Openhongguo

/// ⭐⭐⭐ **红果短剧页**（导航栏新栏，2026-12-19 用户：「可以的话在导航栏再开一栏」）⭐⭐⭐
///
/// 结构：筛选面板（官方「筛选」页同款维度行）+ 推荐流（discover）+ 筛选流（shortFilter）
///       + 搜索（search，提交才换结果 ⇒ 打字不重排）+ 游标续页。
/// 点卡片 → HongguoSeriesView（详情 + 选集 + 播放）。
///
/// ⚠️ 老坑照防：
///   · ForEach 撞 id 直接闪退（BookDedup 的教训）⇒ 追加前按 id 去重
///   · 搜索/推荐/筛选来回切时旧请求还在飞 ⇒ 代数（generation）守卫，旧响应直接丢弃
///   · 面板也一样：换体裁 ⇒ 重拉面板 ⇒ panelGen 守卫，旧面板不许盖新面板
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

    // ── 筛选面板（2026-12-19 用户：「红果发现给我匹配一下」＋官方筛选页截图）──
    /// 维度行（体裁/主题/设定/背景/推荐/受众/时间…有哪些行取决于体裁）
    @State private var panel: [FilterRow] = []
    @State private var panelLoading = false
    @State private var panelError = ""
    /// 展开/收起（官方同款「收起 ⌃」）
    @State private var panelExpanded = true
    /// 每行单选：行 key → 选中值；缺行 = 全部
    @State private var selections: [String: String] = [:]
    /// 面板代数：换体裁重拉面板时，旧响应不许盖新面板
    @State private var panelGen = 0

    /// 生效的筛选（空 ⇒ 推荐流）；SDK 要 [String: [String]]
    private var activeSelections: [String: [String]]? {
        let sel = selections.filter { !$0.value.isEmpty }
        return sel.isEmpty ? nil : sel.mapValues { [$0] }
    }

    /// 收起时胶囊上带的已选摘要（「筛选：爱情 · 女频」）
    private var filterSummary: String {
        let names = panel.flatMap { row in
            row.options.filter { $0.value == selections[row.key] }.map(\.name)
        }
        return names.isEmpty ? "筛选" : "筛选：\(names.joined(separator: " · "))"
    }

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    private var coverW: CGFloat { max(90, (UIScreen.main.bounds.width - 56) / 3) }

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                // 筛选面板只在推荐/筛选模式出（搜索模式让位给结果）
                if query.isEmpty {
                    filterPanelView
                }
                if items.isEmpty && !loading {
                    if errorText.isEmpty {
                        EmptyHint(icon: "film", title: "暂无短剧",
                                  subtitle: activeSelections == nil ? "下拉或稍后再试" : "没有符合筛选条件的短剧，换换条件试试")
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
        // ⭐⭐⭐ 影视入口（build 1027 · 合入 hongguo-android-cast 的影视来源）⭐⭐⭐
        //   ⚠️ 不新开 tab：RootView 那 5 个 tab 不动 ⇒ 从短剧页右上角进
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    VideoHomeView()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "film")
                            .font(.system(size: 12))
                        Text("影视")
                            .font(.system(size: 13, weight: .medium))
                    }
                }
            }
        }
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
            loadPanel(genre: "")
        }
    }

    // MARK: - 筛选面板（官方「筛选」页同款：维度行 + 全部胶囊 + 收起）

    @ViewBuilder private var filterPanelView: some View {
        if panel.isEmpty {
            if panelLoading {
                ProgressView().padding(.vertical, 10)
            } else if !panelError.isEmpty {
                // 面板挂了不挡推荐流：只给一条重试
                Button { loadPanel(genre: selections["genre"] ?? "") } label: {
                    Label("筛选面板加载失败，点按重试", systemImage: "arrow.clockwise")
                        .font(.footnote)
                        .foregroundStyle(Theme.sub)
                        .padding(.vertical, 8)
                }
                .buttonStyle(Pressable())
            }
        } else {
            VStack(spacing: 10) {
                if panelExpanded {
                    ForEach(panel, id: \.key) { row in
                        filterRow(row)
                    }
                }
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        panelExpanded.toggle()
                    }
                } label: {
                    Label(panelExpanded ? "收起" : filterSummary,
                          systemImage: panelExpanded ? "chevron.up" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                }
                .glassCapsule()
                .buttonStyle(Pressable())
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
    }

    /// 一行维度：首个胶囊 =「全部X」（清掉这一行），后面是选项（单选）
    private func filterRow(_ row: FilterRow) -> some View {
        // ⚠️ ForEach 撞 id 直接闪退（BookDedup 同款教训）⇒ 选项按 value 去重
        var seen = Set<String>()
        let opts = row.options.filter { seen.insert($0.value).inserted }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: row.name, selected: (selections[row.key] ?? "").isEmpty) {
                    pick(row: row.key, value: "")
                }
                ForEach(opts, id: \.value) { opt in
                    chip(title: opt.name, selected: selections[row.key] == opt.value) {
                        pick(row: row.key, value: opt.value)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.accent : Theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(selected ? Theme.accent.opacity(0.16) : Theme.card, in: Capsule())
                .overlay(Capsule().stroke(selected ? Theme.accent.opacity(0.5) : Theme.line, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    /// 选中一项 ⇒ 立刻换列表（代数守卫把在飞的旧响应作废）
    /// ⚠️ 体裁特殊：换体裁 ⇒ 维度行整套变 ⇒ 清掉其它选择 + 重拉面板（官方同款）
    private func pick(row: String, value: String) {
        if row == "genre" {
            let old = selections["genre"] ?? ""
            selections = value.isEmpty ? [:] : ["genre": value]
            if old != value { loadPanel(genre: value) }
        } else {
            selections[row] = value.isEmpty ? nil : value
        }
        reload()
    }

    /// 拉面板（panelGen 守卫：换体裁连点时旧面板不许盖新面板）
    private func loadPanel(genre: String) {
        panelGen += 1
        let gen = panelGen
        panelLoading = true
        panelError = ""
        Task {
            do {
                let rows = try await HongguoService.shared.filterPanel(genre: genre)
                guard gen == panelGen else { return }
                // ⚠️ ForEach 撞 id 直接闪退 ⇒ 维度行按 key 去重
                var seenKeys = Set<String>()
                panel = rows.filter { seenKeys.insert($0.key).inserted }
            } catch {
                guard gen == panelGen else { return }
                panelError = HongguoService.message(error)
            }
            if gen == panelGen { panelLoading = false }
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

    /// 换频道（推荐 ↔ 筛选 ↔ 搜索）：清列表 + 代数自增 ⇒ 在飞的旧响应作废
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
            // 三路同形（Page）⇒ 去重/游标/代数守卫原样复用：搜索 > 筛选 > 推荐
            let page: Page<SeriesSummary>
            if !query.isEmpty {
                page = try await HongguoService.shared.search(query, cursor: more ? cursor : nil)
            } else if let sel = activeSelections {
                page = try await HongguoService.shared.filterList(selections: sel, cursor: more ? cursor : nil)
            } else {
                page = try await HongguoService.shared.discover(cursor: more ? cursor : nil)
            }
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