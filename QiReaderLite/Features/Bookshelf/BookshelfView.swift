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
//   ⇒ 书架里**没有总章数**（`Book` 不带章节总数，要联网抓目录才有）⭐⭐⭐
//   ⇒ 所以：**只有「已读完」才画满环**；在读就写「第 N 章」；没开始就写「还没开始」⭐⭐⭐
//   ⇒ 宁可环空着，也不给用户一个假的进度 ⭐⭐⭐
// =============================================================================

struct BookshelfView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var sources: SourceStore
    /// ⭐⭐⭐ **追更检查**（2026-12-16 用户拍板：「书架追更通知」）⭐⭐⭐
    @ObservedObject private var updater = ShelfUpdateCenter.shared
    @State private var search = ""
    @State private var showAdd = false
    @State private var editing = false
    /// ⭐⭐⭐ 放大转场用的命名空间（书脊 / 藏书卡 → 书籍详情）⭐⭐⭐
    @Namespace private var zoomNS

    /// ⭐⭐⭐ 放大转场目的地（2026-12-06 用户：「多加一些动画效果」· 强度「明显」）⭐⭐⭐
    ///   ⚠️ **sourceID 必须区分「最近阅读」和「我的藏书」**：同一本书可能同时出现在两处，
    ///     共用一个 id 会让 matchedTransitionSource 撞车 ⇒ 转场直接失效 ⭐⭐⭐
    @ViewBuilder
    private func zoomDestination(_ item: LibraryItem, key: String) -> some View {
        // ⭐⭐⭐ 书架点书直接进正文（2026-12-13 用户要求）：详情页只当跳板，
        //   目录一就绪就按上次进度开书；合书直接回书架 ⭐⭐⭐
        BookDetailView(book: item.book, autoOpen: true)
            .navigationTransition(.zoom(sourceID: key, in: zoomNS))
    }

    /// ⭐⭐⭐ **书架派生数据：整个视图只排一次序**（2026-12-13 性能优化）
    ///   ⇒ 以前 `shown` / `currentItem` / `recentItems` 各自 `sorted` 整个书库
    ///   ⇒ 书多+滚动时同一次 body 里排三遍。现在一次排完，四处共用 ⭐⭐⭐
    private struct ShelfData {
        let shown: [LibraryItem]       // 搜索过滤后的列表（已去重、已排序）
        let current: LibraryItem?      // 驾驶舱「当前在读」
        let recent: [LibraryItem]      // 最近阅读轨道（前 12 本）
    }

    private func deriveShelf() -> ShelfData {
        // ForEach 的 id 撞了会直接闪退 ⇒ 排序时顺手去重
        var seen = Set<String>()
        let sorted = library.items
            .sorted { ($0.lastReadAt ?? $0.addedAt) > ($1.lastReadAt ?? $1.addedAt) }
            .filter { seen.insert($0.id).inserted }
        let shown = search.isEmpty
            ? sorted
            : sorted.filter {
                $0.book.name.localizedCaseInsensitiveContains(search)
                    || $0.book.author.localizedCaseInsensitiveContains(search)
              }
        // ⭐⭐⭐ **当前在读的那本**（最近读过、且没读完；都没有就取最近一本）⭐⭐⭐
        let current = sorted.first { !$0.finished && $0.lastChapterIndex > 0 } ?? sorted.first
        return ShelfData(shown: shown, current: current,
                         recent: Array(sorted.prefix(12)))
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

                    // ── ④ 最近阅读轨道（原型 `.rail`）──────────────────────────
                    recentRail(shelf.recent)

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
                            RollingNumber(value: library.items.count,
                                          font: .system(size: 12),
                                          color: Terminal.dim)
                            Text("本")
                                .font(.system(size: 12))
                                .foregroundStyle(Terminal.dim)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.top, 6)

                    shelfList(shelf.shown)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            // ⭐⭐⭐ 滚动时冻结背景光球（松手无缝续播）⇒ 帧预算全留给滚动 ⭐⭐⭐
            .motionScrollGate()
        }
        .searchable(text: $search, prompt: "搜书库里的书")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    withAnimation { editing.toggle() }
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
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 46)
                .terminalCard()
        } else if let item = item {
            NavigationLink {
                BookDetailView(book: item.book, autoOpen: true)
                    .pageZoomDestination("cabin-" + item.id, in: zoomNS)
            } label: {
                VStack(spacing: 12) {
                    // 进度环 + 封面（原型 `.cabin .ring`）
                    // ⚠️ `center` 是 **AnyView**（不是闭包）⇒ **不能用尾随闭包语法** ⭐⭐⭐
                    //   （`swiftc -parse` 只查语法、查不出这种「参数标签/尾随闭包」错 ⇒ 只有 Xcode 编译抓得到）⭐⭐⭐
                    ProgressRing(
                        progress: item.finished ? 1 : 0,
                        size: 128,
                        center: AnyView(
                            CoverImage(url: item.book.cleanCover, width: 92, height: 92)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(Terminal.edge, lineWidth: 1)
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

                    // 进度条（**只在「已读完」时满**；在读时不给假百分比）⭐⭐⭐
                    if item.finished {
                        // ⚠️ **宽度必须用 GeometryReader 给** ⇒ 否则 overlay 里的 Capsule
                        //   会按「父视图整个宽度」铺满 ⇒ 永远是 100%（假进度）⭐⭐⭐
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Terminal.track)
                                Capsule().fill(Terminal.gradient)
                                    .frame(width: geo.size.width, height: 6)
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
            .pageZoomSource("cabin-" + item.id, in: zoomNS)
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
                        NavigationLink {
                            zoomDestination(item, key: "rail-" + item.id)
                        } label: {
                            RecentSpine(item: item)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: "rail-" + item.id, in: zoomNS)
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
            }
        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    NavigationLink {
                        zoomDestination(item, key: "lib-" + item.id)
                    } label: {
                        ShelfCard(item: item)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: "lib-" + item.id, in: zoomNS)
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
                    }
                }
            }
        }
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
