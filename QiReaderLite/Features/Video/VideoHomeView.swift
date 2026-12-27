import SwiftUI

// ⭐⭐⭐ 影视（build 1027）——合入 hongguo-android-cast 的「影视来源」⭐⭐⭐
//
// 入口：短剧页右上角的「影视」按钮（RootView 的 5 个 tab 不动）
// 结构：换来源（22 个模块）→ 分类胶囊 + 封面网格（游标翻页）+ 搜索（提交才换结果）
// 点卡片 → VideoDetailView（详情 + 选集）→ DirectVideoPlayerView（App 内播，带 Referer）
//
// ⚠️ 老坑照防：
//   · ForEach 撞 id 直接闪退 ⇒ 每次落列表都按 id 去重
//   · 搜索/换分类/换来源来回切 ⇒ 代数（generation）守卫，旧响应直接丢
//   · 空页但 hasMore 为真 ⇒ 当到底（防无限翻页）
struct VideoHomeView: View {
    @AppStorage("video.sourceId") private var savedSource = ""
    @State private var modules: [VideoModuleEntry] = []
    @State private var sourceId = ""
    @State private var categories: [VideoCategory] = []
    @State private var categoryId = ""
    @State private var items: [VideoDrama] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var loading = false
    @State private var errorText = ""
    @State private var search = ""
    @State private var query = ""
    @State private var generation = 0
    @State private var loaded = false
    /// ⭐⭐⭐ 影视来源登录（build 1041）：登录态 + 登录面板开没开 ⭐⭐⭐
    @ObservedObject private var loginStore = VideoLoginStore.shared
    @State private var showLogin = false
    /// ⭐ JS 沙盒权限（build 1044 · P3-8）：当前影视来源的联网 / 缓存 / 域名权限
    @State private var showSandbox = false
    /// ⭐⭐⭐ **点封面进的详情（build 1031 修「点封面没反应」）** ⭐⭐⭐
    ///   ⚠️ 这里**不用** `NavigationLink(value:) + navigationDestination(for:)`：
    ///     本页是从「短剧」页里 **push 进来的二级页**（短剧页自己是栈根）
    ///     栈根那套 `NavigationLink(value:)` 好好的；但二级页里再声明 `navigationDestination(for:)`
    ///     真机上点了**静默不动**（SwiftUI 找不到 destination 就打这条日志，不报错）
    ///   ⇒ 跟发现页 / 搜索页同一个写法（它们也是 push 进来的二级页，都好好的）：
    ///     `Button { picked = drama }` + `.navigationDestination(item:)` ⭐
    @State private var picked: VideoDrama?

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    private var coverW: CGFloat { max(90, (UIScreen.main.bounds.width - 56) / 3) }

    private var current: VideoModuleEntry? { modules.first { $0.id == sourceId } }

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                if !categories.isEmpty {
                    categoryRow
                }
                content
            }
            .motionScrollGate()
        }
        .navigationTitle(current?.name ?? "影视")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索片名")
        .onSubmit(of: .search) {
            let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
            guard q != query else { return }
            query = q
            reload()
        }
        .onChange(of: search) { _, value in
            if value.isEmpty && !query.isEmpty {
                query = ""
                reload()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { loginButton }
            ToolbarItem(placement: .topBarTrailing) { sourceMenu }
        }
        .sheet(isPresented: $showLogin) {
            VideoLoginSheet(moduleId: sourceId, name: current?.name ?? "来源",
                            loginURL: VideoLogin.loginURL(baseUrl: current?.baseUrl ?? "")) { changed in
                if changed > 0 { Toast.show("已保存 \(current?.name ?? "来源") 的登录态 · 再点一集试试") }
            }
        }
        .sheet(isPresented: $showSandbox) {
            JSSandboxSheet(ownerId: sourceId, title: current?.name ?? "")
        }
        .navigationDestination(item: $picked) { drama in
            VideoDetailView(sourceId: drama.source, rawId: drama.sourceId,
                            title: drama.title, cover: drama.cover)
        }
        .task {
            guard !loaded else { return }
            loaded = true
            modules = VideoSourceService.shared.modules
            let wanted = sourceId.isEmpty ? savedSource : sourceId
            let target = modules.contains { $0.id == wanted } ? wanted : (modules.first?.id ?? "")
            use(target)
        }
    }

    /// ⭐ 登录按钮（build 1041）：苹果 CMS 站（黑桃这类）登完才给播放配置
    private var loginButton: some View {
        Button {
            showLogin = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: loginStore.hasLogin(sourceId) ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                    .font(.system(size: 13))
                Text(loginStore.hasLogin(sourceId) ? "已登录" : "登录")
                    .font(.system(size: 13, weight: .medium))
            }
        }
        .disabled(VideoLogin.loginURL(baseUrl: current?.baseUrl ?? "").isEmpty)
    }

    // MARK: - 换来源

    private var sourceMenu: some View {
        Menu {
            ForEach(modules, id: \.id) { entry in
                Button {
                    use(entry.id)
                } label: {
                    Text(entry.name + (entry.adult ? " · 18+" : "") + (entry.id == sourceId ? "  ✓" : ""))
                }
            }
            Divider()
            Button { showSandbox = true } label: { Text("JS 沙盒权限（当前来源）") }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 12))
                Text("换来源")
                    .font(.system(size: 13, weight: .medium))
            }
        }
    }

    // MARK: - 分类胶囊

    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { cat in
                    chip(title: cat.name, selected: cat.id == categoryId) {
                        guard cat.id != categoryId else { return }
                        categoryId = cat.id
                        query = ""
                        search = ""
                        reload()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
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

    // MARK: - 列表

    @ViewBuilder private var content: some View {
        if items.isEmpty && loading {
            VStack(spacing: 12) {
                ProgressView()
                Text("在等 \(current?.name ?? "来源") 的服务器…")
                    .font(.footnote)
                    .foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        } else if items.isEmpty {
            if errorText.isEmpty {
                EmptyHint(icon: "film", title: query.isEmpty ? "这个来源暂时没内容" : "没搜到",
                          subtitle: query.isEmpty ? "换一个来源试试（右上角「换来源」）" : "换个词，或换个来源再搜")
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
                ForEach(items, id: \.id) { drama in
                    Button { picked = drama } label: { card(drama) }
                        .buttonStyle(Pressable())
                        .onAppear {
                            if drama.id == items.last?.id {
                                Task { await loadMore() }
                            }
                        }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .blockAppear(query + categoryId + sourceId)
            if loading {
                ProgressView().padding(16)
            } else if !errorText.isEmpty {
                Button { Task { await loadMore() } } label: {
                    Label("加载失败，点按重试", systemImage: "arrow.clockwise")
                        .font(.footnote)
                        .foregroundStyle(Theme.sub)
                        .padding(12)
                }
            }
        }
    }

    private func card(_ drama: VideoDrama) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverImage(url: drama.cover, width: coverW, height: coverW * 1.4)
            Text(drama.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !drama.remark.isEmpty {
                PillTag(text: drama.remark, color: Theme.tagPink)
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: - 数据

    private func use(_ id: String) {
        guard !id.isEmpty else { return }
        let changed = id != sourceId
        sourceId = id
        savedSource = id
        if changed {
            categories = []
            categoryId = ""
            query = ""
            search = ""
        }
        reload()
    }

    /// 换来源 / 换分类 / 换搜索词：清列表 + 代数自增 ⇒ 在飞的旧响应作废
    private func reload() {
        generation += 1
        let gen = generation
        items = []
        page = 1
        hasMore = true
        errorText = ""
        loading = true
        Task {
            if categories.isEmpty {
                let list = await VideoSourceService.shared.categories(sourceId: sourceId)
                guard gen == generation else { return }
                categories = list
                if !list.contains(where: { $0.id == categoryId }) {
                    categoryId = list.first?.id ?? ""
                }
            }
            await fetch(gen: gen, target: 1, append: false)
        }
    }

    private func loadMore() async {
        guard hasMore, !loading else { return }
        await fetch(gen: generation, target: page + 1, append: true)
    }

    private func fetch(gen: Int, target: Int, append: Bool) async {
        loading = true
        do {
            let result: VideoCatalogPage
            if query.isEmpty {
                result = try await VideoSourceService.shared.catalog(sourceId: sourceId, page: target, category: categoryId)
            } else {
                result = try await VideoSourceService.shared.search(sourceId: sourceId, page: target, keyword: query)
            }
            guard gen == generation else { return }
            if append {
                var seen = Set(items.map(\.id))
                items.append(contentsOf: result.items.filter { seen.insert($0.id).inserted })
            } else {
                var seen = Set<String>()
                items = result.items.filter { seen.insert($0.id).inserted }
            }
            page = target
            hasMore = result.hasMore && !result.items.isEmpty
            errorText = ""
        } catch {
            guard gen == generation else { return }
            errorText = error.localizedDescription
            if append { hasMore = false }
        }
        if gen == generation { loading = false }
    }
}
