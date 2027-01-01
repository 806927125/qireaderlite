import SwiftUI

// =============================================================================
// ⭐⭐⭐⭐⭐ **「星澜终端」首页**（2026-11-24，按 HTML 原型 `v-terminal` 重做）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么把「书架」改成「终端首页」**：
//   原型是一套「终端」信息架构：当前在读 + 继续阅读 + 三个快捷入口 + 最近阅读轨道 ⭐⭐⭐
//   ⇒ 而轻阅原来的「书架」只有一张列表 ⇒ ⇒ 把书���变成终端首页，**列表照旧留在下面** ⭐⭐⭐
//   ⇒ ⇒ **不删任何功能**：搜索/编辑/加书工具栏、完整书库列表、右键菜单全保留 ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **进度环的诚实原则** ⭐⭐⭐⭐⭐
//   原型那圈 62% 是**装饰**（虚构的书）⇒ 我们不能照抄一个假百分比 ⭐⭐⭐
//   ⇒ 2026-12-16 起：打开书/追更检查会记下**总章数**（knownChapterCount）
//     ⇒ 有总章数就画**真比例**（readingProgress）；没有就环空着 + 写「第 N 章」⭐⭐⭐
//   ⇒ 宁可环空着，也不给用户一个假的进度 ⭐⭐⭐
// =============================================================================

struct BookshelfView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var sources: SourceStore
    /// ⭐⭐⭐ **追更检查**（2026-12-16 用户拍板：「书架追更通知」）⭐⭐⭐
    @ObservedObject private var updater = ShelfUpdateCenter.shared
    /// ⭐⭐⭐ **书架直开正文**（2026-12-16 用户：「进出都会经过详情页」）：
    ///   点书原地开阅读器，一个页面都不 push（详见 ShelfReaderLauncher）⭐⭐⭐
    @StateObject private var launcher = ShelfReaderLauncher()
    /// ⭐ P4（build 1047）：Spotlight / Handoff / 快捷指令要求开哪本书
    @ObservedObject private var router = AppRouter.shared
    /// ⭐⭐⭐ **书架分组**（2026-12-16 用户拍板）：分组名列表 + 当前选中的组（nil = 全部）⭐⭐⭐
    @ObservedObject private var groups = ShelfGroupStore.shared
    @State private var selectedGroup: String? = nil
    @State private var creatingGroup = false
    @State private var newGroupName = ""
    @State private var renamingGroup: String? = nil
    @State private var renameText = ""
    /// ⭐⭐⭐ **批量管理**（2026-12-16 用户拍板）：编辑模式下选中的书 id ⭐⭐⭐
    @State private var selectedIds: Set<String> = []
    @State private var confirmingDelete = false
    @State private var search = ""
    @State private var showAdd = false
    @State private var editing = false
    /// ⭐⭐⭐ **每日金句**（2026-12-18 用户拍板）：每天一句，点「换一句」手动切换 ⭐⭐⭐
    @State private var quote = DailyQuote.current()
    /// AI 正在生成（端侧模型要一两秒）⇒ 按钮置灰防连点；旧句继续显示不闪空
    @State private var quoteBusy = false
    /// ⭐⭐⭐ 放大转场用的命名空间（书源频道 / 快捷气泡 → 子页面）⭐⭐⭐
    @Namespace private var zoomNS

    /// ⭐⭐⭐ **书架派生数据：整个视图只排一次序**（2026-12-13 性能优化）
    ///   ⇒ 以前 `shown` / `currentItem` / `recentItems` 各自 `sorted` 整个书库
    ///   ⇒ 书多+滚动时同一次 body 里排三遍。现在一次排完，四处共用 ⭐⭐⭐
    private struct ShelfData {
        let shown: [LibraryItem]       // 搜索过滤后的列表（已去重、已排序、不含私密书）
        let current: LibraryItem?      // 驾驶舱「当前在读」
        let recent: [LibraryItem]      // 最近阅读轨道（前 12 本）
        let visibleCount: Int          // 普通书架本数（私密书不计数，不露存在感）
        let privateCount: Int          // 私密书架本数（只给入口行用）
    }

    /// ⭐ P4（build 1047）：打开路由指定的书（书架里找得到才开）
    private func openPendingBook() {
        guard let id = router.pendingBookId, !id.isEmpty else { return }
        router.pendingBookId = nil
        guard let item = library.items.first(where: { $0.book.id == id }) else {
            Toast.show("书架上没找到这本书")
            return
        }
        launcher.open(item.book, key: "lib-" + item.id, sources: sources, library: library)
    }

    private func deriveShelf() -> ShelfData {
        // ForEach 的 id 撞了会直接闪退 ⇒ 排序时顺手去重
        // ⭐⭐⭐ **私密书先剔掉**（2026-12-16 私密书架）：驾驶舱/最近阅读/搜索都不许露脸 ⭐⭐⭐
        var seen = Set<String>()
        let sorted = library.items
            .filter { !$0.inPrivateShelf }
            .sorted { ($0.lastReadAt ?? $0.addedAt) > ($1.lastReadAt ?? $1.addedAt) }
            .filter { seen.insert($0.id).inserted }
        // ⭐⭐⭐ 分组过滤 + 搜索过滤（2026-12-16 书架分组）：都只过滤，**不再排序**（全视图仍只排一次）⭐⭐⭐
        let shown = sorted.filter { item in
            (selectedGroup == nil || item.shelfGroup == selectedGroup)
                && (search.isEmpty
                    || item.book.name.localizedCaseInsensitiveContains(search)
                    || item.book.author.localizedCaseInsensitiveContains(search))
        }
        // ⭐⭐⭐ **当前在读的那本**（最近读过、且没读完；都没有就取最近一本）⭐⭐⭐
        let current = sorted.first { !$0.finished && $0.lastChapterIndex > 0 } ?? sorted.first
        return ShelfData(shown: shown, current: current,
                         recent: Array(sorted.prefix(12)),
                         visibleCount: sorted.count,
                         privateCount: library.items.filter { $0.inPrivateShelf }.count)
    }

    var body: some View {
        let shelf = deriveShelf()
        ZStack {
            PageBackdrop()

            ScrollView {
                VStack(spacing: 14) {
                    // ── ① 品牌顶栏（原型 `.topbar`）────────────────────────────
                    TerminalTitle(
                        kicker: "READING TERMINAL",
                        title: "星澜终端",
                        trailing: AnyView(
                            NavigationLink { SourcesView().pageZoomDestination("top-sources", in: zoomNS) } label: {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Terminal.ink)
                                    .frame(width: 38, height: 38)
                                    .background(Terminal.glass2, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .stroke(Terminal.edge, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .pageZoomSource("top-sources", in: zoomNS)
                        )
                    )
                    .padding(.top, 6)

                    // ── ② 驾驶舱（原型 `.cabin`）──────────────────────────────
                    cabin(shelf.current)

                    // ── ③ 三个快捷气泡（原型 `.quick`）────────────────────────
                    quickBar

                    // ── ③½ 每日金句（2026-12-18 用户拍板：「书架上增加个每日金句，点击切换按钮切换」）──
                    dailyQuoteCard

                    // ── ④ 最近阅读轨道（原型 `.rail`）──────────────────────────
                    recentRail(shelf.recent)

                    // ── ④½ 私密书架入口（2026-12-16 用户拍板）─────────────────
                    //   移进去的书在这页任何地方都不露脸；进去要过 Face ID/密码 ⭐⭐⭐
                    NavigationLink {
                        PrivateShelfView()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Terminal.cyan)
                            Text("私密书架")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Terminal.ink)
                            Text("\(shelf.privateCount) 本")
                                .font(.system(size: 12))
                                .foregroundStyle(Terminal.dim)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Terminal.dim)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .terminalCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)

                    // ── ④¾ 阅读统计入口（2026-12-16 用户拍板：「阅读时长统计」）──
                    NavigationLink {
                        ReadingStatsView()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "chart.bar.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Terminal.cyan)
                            Text("阅读统计")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Terminal.ink)
                            Text("今日 \(ReadingTimeLedger.todayMinutes) 分钟")
                                .font(.system(size: 12))
                                .foregroundStyle(Terminal.dim)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Terminal.dim)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .terminalCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)

                    // ── ④⅞ 本地导入入口（2026-12-16 用户拍板：「本地导入 TXT/EPUB」）──
                    //   拷进沙盒 → 解析验证 → 入书架；点书走书架直开（本地分支，不联网）⭐⭐⭐
                    Button {
                        LocalBooksBridge.pickAndImport(into: library)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.badge.plus")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Terminal.cyan)
                            Text("导入本地书")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Terminal.ink)
                            Text("TXT / EPUB")
                                .font(.system(size: 12))
                                .foregroundStyle(Terminal.dim)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Terminal.dim)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .terminalCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)

                    // ── ⑤ 完整书库（原有功能全保留）────────────────────────────
                    HStack {
                        Text("我的藏书")
                            .font(.system(size: 17, weight: .bold, design: .serif))
                            .foregroundStyle(Terminal.ink)
                        // ⭐⭐⭐ **追更检查**（2026-12-16）：手动刷全书架目录，有增量打徽章 + Toast ⭐⭐⭐
                        Button {
                            Task {
                                let r = await updater.checkAndReport(notify: false)
                                Toast.show(r.summary)
                            }
                        } label: {
                            if updater.isChecking {
                                ProgressView().controlSize(.mini)
                                    .frame(width: 26, height: 26)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Terminal.dim)
                                    .frame(width: 26, height: 26)
                                    .background(Terminal.glass2, in: Circle())
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(updater.isChecking || library.items.isEmpty)
                        .accessibilityLabel("检查追更")
                        Spacer()
                        // ⭐⭐⭐ 数字滚动（藏书数量变化时上下翻滚）⭐⭐⭐
                        HStack(spacing: 3) {
                            RollingNumber(value: shelf.visibleCount,
                                          font: .system(size: 12),
                                          color: Terminal.dim)
                            Text("本")
                                .font(.system(size: 12))
                                .foregroundStyle(Terminal.dim)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.top, 6)

                    // ⭐⭐⭐ 分组胶囊行（2026-12-16 书架分组）：全部 + 各组 + 新建；
                    //   长按组胶囊可重命名/删除（删除只清归属，不删书）⭐⭐⭐
                    groupChips

                    shelfList(shelf.shown)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            // ⭐⭐⭐ 滚动时冻结背景光球（松手无缝续播）⇒ 帧预算全留给滚动 ⭐⭐⭐
            .motionScrollGate()

            // ⭐⭐⭐ 批量管理操作栏（2026-12-16 用户拍板）：编辑模式才出现 ⭐⭐⭐
            if editing {
                VStack {
                    Spacer()
                    editBar(shelf.shown)
                }
            }
        }
        // ⭐⭐⭐ **书架直开正文**（2026-12-16）：阅读器盖在书架上（透明底），
        //   合书动画把封面飞回书架卡片原位 ⇒ 进出都不经过详情页 ⭐⭐⭐
        .shelfDirectReader(launcher)
        .searchable(text: $search, prompt: "搜书库里的书")
        // ⭐⭐⭐ 新建分组（2026-12-16 书架分组）⭐⭐⭐
        .alert("新建分组", isPresented: $creatingGroup) {
            TextField("分组名", text: $newGroupName)
            Button("创建") {
                if groups.add(newGroupName) {
                    Toast.show("分组「\(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines))」已创建（长按书 → 移入分组）")
                } else {
                    Toast.show("分组名不能为空或重复")
                }
                newGroupName = ""
            }
            Button("取消", role: .cancel) { newGroupName = "" }
        }
        // ⭐⭐⭐ 重命名分组：成员书的归属一起改（ShelfGroupStore.rename）⭐⭐⭐
        .alert("重命名分组", isPresented: Binding(
            get: { renamingGroup != nil },
            set: { if !$0 { renamingGroup = nil } }
        )) {
            TextField("分组名", text: $renameText)
            Button("保存") {
                if let old = renamingGroup {
                    let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    groups.rename(old, to: trimmed, library: library)
                    if selectedGroup == old, groups.names.contains(trimmed) { selectedGroup = trimmed }
                }
                renamingGroup = nil
            }
            Button("取消", role: .cancel) { renamingGroup = nil }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    withAnimation { editing.toggle() }
                    // 退出编辑清空勾选（下次进来从头选）
                    if !editing { selectedIds = [] }
                } label: {
                    Text(editing ? "完成" : "编辑")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        // 同 GlassCapsule：走真玻璃，别叠半透明白
                        .liquidGlass(cornerRadius: 999, strength: 1.1)
                }
                .buttonStyle(.plain)
            }
            ToolbarItem(placement: .topBarTrailing) {
                // 搜索已经回到底栏了，这里只留「加书」——之前塞了两个
                // 长得一模一样、都通往搜索页的按钮，纯属重复。
                NavigationLink { SearchView() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .liquidGlass(cornerRadius: 999)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - ② 驾驶舱

    @ViewBuilder
    private func cabin(_ item: LibraryItem?) -> some View {
        if !library.isLoaded {
            // 异步加载还没回来：给一张「正在读盘」的卡，不冒充「没有在读的书」
            // ⭐ build 1084：统一骨架屏（卡骨架自带玻璃卡，不再叠 terminalCard）
            SkeletonCard()
                .padding(.vertical, 8)
        } else if let item = item {
            // ⭐⭐⭐ 继续阅读 = 原地开书（2026-12-16：不 push 任何页面，开书动画从这张封面原位开始）⭐⭐⭐
            Button {
                launcher.open(item.book, key: "cabin-" + item.id, sources: sources, library: library)
            } label: {
                VStack(spacing: 12) {
                    // 进度环 + 封面（原型 `.cabin .ring`）
                    // ⚠️ `center` 是 **AnyView**（不是闭包）⇒ **不能用尾随闭包语法** ⭐⭐⭐
                    //   （`swiftc -parse` 只查语法、查不出这种「参数标签/尾随闭包」错 ⇒ 只有 Xcode 编译抓得到）⭐⭐⭐
                    // ⭐⭐⭐ 进度环用真比例（2026-12-16：有总章数才画比例，没有就空着 —— 诚实原则不变）⭐⭐⭐
                    ProgressRing(
                        progress: item.readingProgress,
                        size: 128,
                        center: AnyView(
                            CoverImage(url: item.book.cleanCover, width: 92, height: 92)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(Terminal.edge, lineWidth: 1)
                                )
                                // 记封面位置 ⇒ 开书动画从原位开始（写盒子不触发重算 ⇒ 零开销）⭐⭐⭐
                                .background(
                                    GeometryReader { geo in
                                        Color.clear
                                            .onAppear { launcher.frameBox(for: "cabin-" + item.id).frame = geo.frame(in: .global) }
                                            .onChange(of: geo.frame(in: .global)) { _, f in
                                                launcher.frameBox(for: "cabin-" + item.id).frame = f
                                            }
                                    }
                                )
                        )
                    )

                    // 书名（衬线大字）
                    Text(item.book.name)
                        .font(.system(size: 20, weight: .bold, design: .serif))
                        .foregroundStyle(Terminal.ink)
                        .lineLimit(1)

                    // 作者 · 进度说明
                    Text(cabinSubtitle(item))
                        .font(.system(size: 12))
                        .foregroundStyle(Terminal.dim)
                        .lineLimit(1)

                    // 进度条（2026-12-16：有真比例才画；没有总章数就不画 —— 不给假百分比）⭐⭐⭐
                    if item.readingProgress > 0 {
                        // ⚠️ **宽度必须用 GeometryReader 给** ⇒ 否则 overlay 里的 Capsule
                        //   会按「父视图整个宽度」铺满 ⇒ 永远是 100%（假进度）⭐⭐⭐
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Terminal.track)
                                Capsule().fill(Terminal.gradient)
                                    .frame(width: geo.size.width * item.readingProgress, height: 6)
                            }
                        }
                        .frame(height: 6)
                        .frame(maxWidth: 220)
                    }

                    // 「继续阅读」按钮（原型 `.cgo`）
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").font(.system(size: 12))
                        Text(item.finished ? "再读一遍" : "继续阅读")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Terminal.bg)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 11)
                    .terminalGradientButton()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .padding(.horizontal, 18)
                .terminalCard()
            }
            .buttonStyle(.plain)
        } else {
            // 空态也给一张玻璃卡（别让首页空荡荡）
            VStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 30))
                    .foregroundStyle(Terminal.cyan)
                Text("还没有在读的书")
                    .font(.system(size: 17, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Text("去「搜索」找一本，加进来就能读")
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
            .terminalCard()
        }
    }

    /// ⭐⭐⭐ **驾驶舱副标题**（有据可依的进度文案，不编百分比）⭐⭐⭐
    private func cabinSubtitle(_ item: LibraryItem) -> String {
        let author = item.book.author.isEmpty ? "未知作者" : item.book.author
        if item.finished { return "\(author) · 已读完" }
        if item.lastChapterIndex > 0 {
            let chapter = item.book.lastChapter.isEmpty ? "" : " · \(item.book.lastChapter)"
            return "\(author) · 在读第 \(item.lastChapterIndex + 1) 章\(chapter)"
        }
        return "\(author) · 还没开始"
    }

    // MARK: - ④ 最近阅读轨道（数据由 deriveShelf 一次算好）

    @ViewBuilder
    private func recentRail(_ items: [LibraryItem]) -> some View {
        if !items.isEmpty {
            HStack {
                Text("最近阅读")
                    .font(.system(size: 17, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Spacer()
                Text("全部 ›")
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
            }
            .padding(.horizontal, 2)
            .padding(.top, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        // ⭐⭐⭐ 点书脊 = 原地开书（不经过详情页）；开书动画从这张封面原位开始 ⭐⭐⭐
                        Button {
                            launcher.open(item.book, key: "rail-" + item.id, sources: sources, library: library)
                        } label: {
                            RecentSpine(item: item, coverBox: launcher.frameBox(for: "rail-" + item.id))
                        }
                        .buttonStyle(.plain)
                        .cardAppear(i)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - ⑤ 完整书库（数据由 deriveShelf 一次算好）

    @ViewBuilder
    private func shelfList(_ items: [LibraryItem]) -> some View {
        if items.isEmpty {
            // 加载没回来之前不喊「书库还是空的」（那是假空态）
            if library.isLoaded {
                EmptyHint(icon: "books.vertical",
                          title: search.isEmpty ? "书库还是空的" : "没有匹配的书",
                          subtitle: search.isEmpty ? "去「搜索」找本书，加进来就能离线读了" : "")
                    .padding(.top, 40)
            } else {
                // ⭐ build 1084：统一骨架屏（书库还在读盘）
                SkeletonStack(count: 4, book: true)
                    .padding(.top, 6)
            }
        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    // ⭐⭐⭐ 点藏书卡 = 原地开书（2026-12-16：进出都不经过详情页）⭐⭐⭐
                    // ⭐⭐⭐ 批量管理（2026-12-16 用户拍板）：编辑模式下点卡 = 勾选/取消，不开书 ⭐⭐⭐
                    Button {
                        if editing {
                            if selectedIds.contains(item.id) { selectedIds.remove(item.id) }
                            else { selectedIds.insert(item.id) }
                        } else {
                            launcher.open(item.book, key: "lib-" + item.id, sources: sources, library: library)
                        }
                    } label: {
                        ShelfCard(item: item, coverBox: launcher.frameBox(for: "lib-" + item.id))
                            .overlay(alignment: .topTrailing) {
                                if editing {
                                    Image(systemName: selectedIds.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 22))
                                        .foregroundStyle(selectedIds.contains(item.id) ? Terminal.cyan : Terminal.dim)
                                        .padding(10)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .cardAppear(i)
                    // List 换成 ScrollView 后没有 swipeActions，
                    // 长按菜单是唯一入口 —— 空出来就是"能看不能删"，不可接受
                    .contextMenu {
                        Button(role: .destructive) {
                            library.remove(item.book.id)
                        } label: { Label("移出书库", systemImage: "trash") }
                        Button {
                            let want = !item.finished
                            library.update(item.book.id) { $0.finished = want }
                        } label: {
                            Label(item.finished ? "标记为在读" : "标记已读完",
                                  systemImage: item.finished ? "book" : "checkmark.circle")
                        }
                        // ⭐⭐⭐ 私密书架（2026-12-16）：移进去后这页任何地方都不露脸 ⭐⭐⭐
                        Button {
                            library.update(item.book.id) { $0.isPrivate = true }
                            Toast.show("已移入私密书架（进书架的「私密书架」查看）")
                        } label: { Label("移入私密书架", systemImage: "lock.fill") }
                        // ⭐⭐⭐ 书架分组（2026-12-16 用户拍板）：移入/移出/新建 ⭐⭐⭐
                        Menu {
                            ForEach(groups.names, id: \.self) { g in
                                Button {
                                    library.update(item.book.id) { $0.shelfGroup = g }
                                    Toast.show("已移入「\(g)」")
                                } label: {
                                    if item.shelfGroup == g {
                                        Label(g, systemImage: "checkmark")
                                    } else {
                                        Text(g)
                                    }
                                }
                            }
                            if item.shelfGroup != nil {
                                Button {
                                    library.update(item.book.id) { $0.shelfGroup = nil }
                                } label: { Label("移出分组", systemImage: "folder.badge.minus") }
                            }
                            Button {
                                creatingGroup = true
                            } label: { Label("新建分组…", systemImage: "plus") }
                        } label: { Label("移入分组", systemImage: "folder") }
                    }
                }
            }
        }
    }

    // MARK: - 批量管理操作栏（2026-12-16 用户拍板）

    private func editBar(_ shown: [LibraryItem]) -> some View {
        HStack(spacing: 14) {
            Button {
                if selectedIds.count == shown.count { selectedIds = [] }
                else { selectedIds = Set(shown.map(\.id)) }
            } label: {
                Text(selectedIds.count == shown.count && !shown.isEmpty ? "取消全选" : "全选")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Terminal.ink)
            }
            .buttonStyle(.plain)
            Text("已选 \(selectedIds.count) 本")
                .font(.system(size: 12))
                .foregroundStyle(Terminal.dim)
            Spacer()
            Menu {
                ForEach(groups.names, id: \.self) { g in
                    Button("移入「\(g)」") {
                        for id in selectedIds { library.update(id) { $0.shelfGroup = g } }
                        Toast.show("已把 \(selectedIds.count) 本移入「\(g)」")
                    }
                }
                Button("移入私密书架") {
                    for id in selectedIds { library.update(id) { $0.isPrivate = true } }
                    Toast.show("已把 \(selectedIds.count) 本移入私密书架")
                    selectedIds = []
                }
                Button("标记已读完") {
                    for id in selectedIds { library.update(id) { $0.finished = true } }
                    Toast.show("已标记 \(selectedIds.count) 本读完")
                }
            } label: {
                Text("移动/标记")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Terminal.ink)
            }
            .disabled(selectedIds.isEmpty)
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                Text("删除")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selectedIds.isEmpty ? Terminal.dim : Color.red)
            }
            .buttonStyle(.plain)
            .disabled(selectedIds.isEmpty)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .terminalCard(cornerRadius: 20)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        // ⭐⭐⭐ 删除必须确认（批量删书不可逆）⭐⭐⭐
        .confirmationDialog("移出 \(selectedIds.count) 本书？（阅读进度会一并删除）",
                            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("移出书库", role: .destructive) {
                for id in selectedIds { library.remove(id) }
                Toast.show("已移出 \(selectedIds.count) 本")
                selectedIds = []
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 分组胶囊行（2026-12-16 书架分组）

    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                groupChip("全部", group: nil)
                ForEach(groups.names, id: \.self) { g in
                    groupChip(g, group: g)
                        .contextMenu {
                            Button {
                                renamingGroup = g
                                renameText = g
                            } label: { Label("重命名", systemImage: "pencil") }
                            Button(role: .destructive) {
                                groups.remove(g, library: library)
                                if selectedGroup == g { selectedGroup = nil }
                                Toast.show("分组已删除（书还在「全部」里）")
                            } label: { Label("删除分组", systemImage: "trash") }
                        }
                }
                Button {
                    creatingGroup = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Terminal.dim)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .terminalCard(cornerRadius: 999)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    private func groupChip(_ title: String, group: String?) -> some View {
        let selected = selectedGroup == group
        return Button {
            withAnimation(Motion.spring(0.3, 0.8)) { selectedGroup = group }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Terminal.bg : Terminal.ink)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background {
                    if selected {
                        Capsule().fill(Terminal.gradient)
                    } else {
                        Capsule().fill(Terminal.glass2)
                            .overlay(Capsule().stroke(Terminal.edge, lineWidth: 1))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - ③ 快捷气泡

    private var quickBar: some View {
        HStack(spacing: 12) {
            NavigationLink { SourcesView().pageZoomDestination("quick-sources", in: zoomNS) } label: {
                QuickBubble(icon: "dot.radiowaves.left.and.right",
                            title: "书源频道",
                            sub: "\(sources.enabled.count) 个")
            }
            .buttonStyle(.plain)
            .pageZoomSource("quick-sources", in: zoomNS)

            NavigationLink { SearchView().pageZoomDestination("quick-search", in: zoomNS) } label: {
                QuickBubble(icon: "magnifyingglass",
                            title: "找书",
                            sub: "搜索书源")
            }
            .buttonStyle(.plain)
            .pageZoomSource("quick-search", in: zoomNS)

            NavigationLink { SettingsView().pageZoomDestination("quick-settings", in: zoomNS) } label: {
                QuickBubble(icon: "person.crop.circle",
                            title: "我的",
                            sub: "数据中心")
            }
            .buttonStyle(.plain)
            .pageZoomSource("quick-settings", in: zoomNS)
        }
    }

    // MARK: - ③½ 每日金句（2026-12-18 用户拍板）

    private var dailyQuoteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Terminal.cyan)
                Text("每日金句")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Terminal.dim)
                Spacer()
                // ⭐⭐⭐ 换一句三级链：① 在线一言（国行可用）⇒ ② 端侧 AI（非国行）
                //   ⇒ ③ 本地池偏移 +1（永不空）。三级都弹簧过渡（动画不砍）⭐⭐⭐
                Button {
                    quoteBusy = true
                    Task {
                        var q = await QuoteRemote.fresh()
                        if q == nil { q = await QuoteAI.fresh() }
                        if q == nil { Toast.show("在线金句没取到，先用本地金句") }
                        withAnimation(Motion.spring(0.35, 0.8)) {
                            quote = q ?? DailyQuote.advance()
                        }
                        quoteBusy = false
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Terminal.cyan)
                        .frame(width: 30, height: 30)
                        .background(Terminal.glass2, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(quoteBusy)
                .opacity(quoteBusy ? 0.5 : 1)
                .accessibilityLabel("换一句")
            }
            Text(quote.text)
                .font(.system(size: 15, weight: .medium, design: .serif))
                .foregroundStyle(Terminal.ink)
                .fixedSize(horizontal: false, vertical: true)
                .id(quote.text)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .move(edge: .bottom)),
                    removal: .opacity))
            Text("—— \(quote.from)")
                .font(.system(size: 12))
                .foregroundStyle(Terminal.dim)
                .id("from-" + quote.text)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .terminalCard(cornerRadius: 16)
        // 跨天回到书架 ⇒ 换今天那句（手动偏移也在 DailyQuote 里按天归零）
        .onAppear {
            quote = DailyQuote.current()
            openPendingBook()
        }
        // ⭐ P4（build 1047）：路由传来「要开哪本书」
        .onChange(of: router.pendingBookId) { _, _ in openPendingBook() }
        // ⭐⭐⭐ 今天那句三级链：① 在线一言（当天缓存秒回，没有才拉）⇒ ② 端侧 AI
        //   ⇒ ③ 保持本地句。先显本地句，好了再弹簧过渡上去（卡片永不空）⭐⭐⭐
        .task {
            if let q = await QuoteRemote.today() {
                withAnimation(Motion.spring(0.35, 0.8)) { quote = q }
                return
            }
            guard QuoteAI.isAvailable else { return }
            if let q = await QuoteAI.today() {
                withAnimation(Motion.spring(0.35, 0.8)) { quote = q }
            }
        }
    }
}

// MARK: - 快捷气泡（原型 `.quick .qb`）

struct QuickBubble: View {
    let icon: String
    let title: String
    let sub: String

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Terminal.cyan)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Terminal.ink)
                .padding(.top, 8)
            Text(sub)
                .font(.system(size: 11))
                .foregroundStyle(Terminal.dim)
                .padding(.top, 3)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .terminalCard(cornerRadius: 18)
        .contentShape(Rectangle())
    }
}

// MARK: - 最近阅读书脊（原型 `.rail .doc`）

struct RecentSpine: View {
    let item: LibraryItem
    /// ⭐⭐⭐ 封面位置盒（开书动画起点；写盒子不触发重算 ⇒ 滚动零开销）⭐⭐⭐
    var coverBox: CoverFrameBox? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CoverImage(url: item.book.cleanCover, width: 110, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Terminal.edge, lineWidth: 1)
                )
                .overlay(alignment: .leading) {
                    // 书脊（原型 `.spine::before` 那条竖线）
                    Rectangle()
                        .fill(Terminal.spine)
                        .frame(width: 5)
                }
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { coverBox?.frame = geo.frame(in: .global) }
                            .onChange(of: geo.frame(in: .global)) { _, f in coverBox?.frame = f }
                    }
                )
            Text(item.book.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Terminal.ink)
                .lineLimit(1)
                .padding(.top, 9)
            Text(item.book.author.isEmpty ? "—" : item.book.author)
                .font(.system(size: 11))
                .foregroundStyle(Terminal.dim)
                .lineLimit(1)
                .padding(.top, 3)
        }
        .frame(width: 110)
        .contentShape(Rectangle())
    }
}
