import SwiftUI

struct ExploreView: View {
    @EnvironmentObject private var sources: SourceStore
    /// ⭐⭐⭐⭐⭐ **站方 `java.refreshExplore()`**（2026-12-12 补：以前是空操作）⭐⭐⭐⭐⭐
    ///   ⇒ 登录完 / 切平台后，发现页**自动**重来（分类 + 书）⇒ 不用手动下拉 ⭐⭐⭐
    @ObservedObject private var loginBus = LoginEventBus.shared

    @State private var sourceId: String?
    @State private var kinds: [SourceService.KindDTO] = []
    @State private var selected: SourceService.KindDTO?
    @State private var books: [Book] = []
    @State private var busy = false
    @State private var statusText = ""
    @State private var diagText: String?
    @State private var diagBusy = false
    /// 上拉加载更多：页码 / 加载中 / 是否到底 / 触发器 id（改 id 让 .task 重跑）
    @State private var page = 1
    @State private var loadingMore = false
    @State private var reachedEnd = false
    @State private var loadMoreID = 0
    /// 顶栏分类胶囊点开的「分类筛选」页
    @State private var showCategoryPicker = false
    /// ⭐⭐⭐⭐⭐ **顶栏人头图标点开的【书源登录窗】**（2026-12-03 用户「我要的是点人头弹出登录窗」）⭐⭐⭐⭐⭐
    @State private var showLogin = false
    /// 站方的发现页筛选栏（平台 / 模式 / 频道 / 字数 / 状态 / 排序…）
    @State private var filters: [SourceService.FilterDTO] = []
    /// 已经加载过分类（从详情页返回时**不要**重新加载）
    @State private var kindsLoaded = false
    /// ⭐⭐⭐⭐⭐ **并发守卫**（2026-12-13「平台切换卡死闪退」）⭐⭐⭐⭐⭐
    ///   切平台会同时触发：站方 action + refreshExplore tick + applyFilter 自己的重载
    ///   ⇒ 以前 loadKinds **没有守卫** ⇒ 几份分类/书单并发交错 ⇒ 状态写穿 + op 突发 ⭐⭐⭐
    ///   ⇒ 现在：同一时刻只跑一份；后来的 force 合并成「跑完再重跑一次」⭐⭐⭐
    @State private var kindsLoading = false
    @State private var pendingKindsForce = false
    @State private var booksLoading = false
    @State private var booksReloadPending = false
    /// 站方筛选 action 执行中 ⇒ 期间的 refreshExplore tick 跳过
    /// （站方变量还没写回就 force 重跑 ⇒ 读到**旧平台** ⇒ 白跑一轮 op）⭐⭐⭐
    @State private var filterApplying = false
    /// 点书籍卡片进详情。走 navigationDestination(item:) 而不是 NavigationLink，
    /// 因为后者在 List 行里会自动多出一个行尾箭头。
    @State private var pickedBook: Book?
    /// ⭐⭐⭐ 页面进出的放大转场（2026-12-06 用户：「页面进出动画也要有」）
    ///   ⚠️ 发现页（DiscoverView）那套**一个字没动** —— 用户明确说「发现页书源的进出动画别改就行」⭐⭐⭐
    @Namespace private var zoomNS

    /// 从发现页点进来时书源是定死的，没定死才回退到「第一个启用的」
    private let pinnedSourceId: String?

    init(source: BookSource? = nil) {
        pinnedSourceId = source?.bookSourceUrl
    }

    /// 当前书源的 URL（闭包里要用 ⇒ 不能用局部变量）
    private var currentSourceUrl: String { current?.bookSourceUrl ?? "" }

    /// ⭐⭐⭐ **整块入场的重播钥匙**（2026-12-06 用户：「书源进去，书本出来的动画呢」）⭐⭐⭐
    ///   ⇒ 换书源 / 换分类 ⇒ 书本重新「出来」一遍
    ///   ⚠️ **不要把 books.count 放进来**：「加载更多」会让它变 ⇒ 整块列表会闪一下 ⭐⭐⭐
    private var listToken: String { "\(currentSourceUrl)#\(selected?.url ?? "")" }

    private var current: BookSource? {
        if let pid = pinnedSourceId, let s = sources.source(id: pid) { return s }
        guard let id = sourceId, let s = sources.source(id: id) else { return sources.enabled.first }
        return s.enabled ? s : sources.enabled.first
    }

    /// ⭐⭐⭐⭐⭐ **当前书源有没有登录选项**（2026-12-03 · 用户「有登录选项得书源，在发现页分类上加个这个人头图标」）⭐⭐⭐⭐⭐
    ///   ⇒ 判据与书源详情面板的「登录」行**同一份**（`SourceLoginOptions.hasLogin`）⇒ 两边不会漂 ⭐⭐⭐
    private var currentHasLogin: Bool {
        guard let s = current else { return false }
        return SourceLoginOptions.hasLogin(loginUi: s.loginUi, loginUrl: s.loginUrl)
    }

    /// ⭐⭐⭐⭐⭐ **顶栏的「人头 + 分类名」胶囊**（拆成独立属性）⭐⭐⭐⭐⭐
    ///   ⚠️ 2026-12-04 CI 实锤：加了一个修饰符后 body 那个大表达式**类型检查超时**
    ///     （error: the compiler is unable to type-check this expression in reasonable time）
    ///     ⇒ 按编译器建议**拆成独立子表达式** ⇒ body 轻下来 ⭐⭐⭐
    private var navCapsule: some View {
            // ⭐⭐⭐⭐⭐ **一个玻璃胶囊里两个点击区**（2026-12-03 用户「我要的是点人头弹出登录窗」）⭐⭐⭐⭐⭐
            //   ① 左边的人头 ⇒ **弹书源登录窗**（只有当前书源有登录选项才出现）⭐⭐⭐
            //   ② 右边的分类名 + 箭头 ⇒ 开分类选择页（跟以前一样）⭐⭐⭐
            //   ⚠️ 玻璃**挂在容器上**（不是挂在某个按钮上）⇒ 两段共用一块玻璃 ⇒ 看起来还是**一个胶囊**⭐⭐⭐
            //   ⚠️ 两段是**两个独立 Button** ⇒ 点人头**不会**误开分类页 ⭐⭐⭐
            //   ⚠️ **别把 Button 套进 Button 的 label** ⇒ 外层会吃掉点击 ⇒ 人头永远点不动 ⭐⭐⭐
            HStack(spacing: 0) {
                // 分类胶囊放导航栏，跟返回键平齐一行。
                // 之前它跟内容区里的书源名挤在一起，看起来是错位的。
                // ⚠️ **筛选不在顶栏**（2026-10-22 用户反馈「栖阅是弄一行胶囊的」）
                //   ⇒ 筛选胶囊行放在**内容区顶部**（跟栖阅一样）
                if currentHasLogin {
                    Button { showLogin = true } label: {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.sub)
                            .padding(.leading, 13)
                            .padding(.trailing, 6)
                            .frame(height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button { showCategoryPicker = true } label: {
                    HStack(spacing: 4) {
                        Text(selected?.title ?? "选分类")
                            .font(.system(size: 14, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.leading, currentHasLogin ? 3 : 13)
                    .padding(.trailing, 13)
                    .frame(height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(kinds.isEmpty)
            }
        // ⭐⭐⭐⭐⭐ **这里【不叠】我们自己的玻璃**（2026-12-04 三轮 CI + 真机实证）⭐⭐⭐⭐⭐
        //   ⚠️ iOS 26 会**自动**给 toolbar 项套一层 Liquid Glass ⇒ 我们再叠自己的 = **双层**（用户三次截图）
        //   ⇒ 试过「保留我们这层 + 藏掉系统那层」：sharedBackgroundVisibility(.hidden)
        //     ⇒ **CI 实锤这个 API 在本 SDK 不存在**（value of type some View has no member）
        //     ⇒ 不再猜 SDK 的名字 ⇒ 正解：**去掉我们自己这层** ⇒ 只剩系统那一层 = 单层 ⭐⭐⭐
        //   ⚠️ 内层两个按钮必须保持 buttonStyle(.plain) ⇒ 系统不会给它们各画一层底
    }

    var body: some View {
        ZStack {
            PageBackdrop()

            VStack(spacing: 0) {
                picker
                // ⭐⭐⭐⭐⭐ **筛选胶囊行【悬浮】在列表之上**（2026-12-05 用户：「筛选按钮应该要悬浮的」）⭐⭐⭐⭐⭐
                //   ⚠️⚠️⚠️ **第一版做错了**（`list.overlay` + `safeAreaInset`）：
                //     真机实测 ⇒ 胶囊被顶到**很下面**、还**盖住第一本书的标题**
                //     （用户：「位置太下了吧」）⭐⭐⭐⭐⭐
                //   ⇒ 现在：胶囊叠在【ZStack】上、列表**占满整个区域**，
                //     列表**内容**顶部留白（`contentMargins`）
                //     ⇒ 胶囊贴着导航栏、第一本书从它下面开始、滚起来内容从它底下过 ⭐⭐⭐
                ZStack(alignment: .top) {
                    // ⚠️⚠️⚠️ **必须让 list 把整块高度吃满**（2026-12-05 用户：「平台切换的时候筛选按钮跳中间去了」）⭐⭐⭐⭐⭐
                    //   根因：加载中那个分支是 `Spacer().overlay(转圈)` ⇒ ZStack 里它**没把高度撑开**
                    //   ⇒ ZStack 只有胶囊那么高 ⇒ 外层 ZStack 把它**垂直居中** ⇒ 胶囊跑到屏幕中间 ⭐⭐⭐
                    //   ⇒ 加 `maxHeight: .infinity` ⇒ 任何分支都撑满 ⇒ 胶囊永远贴着导航栏 ⭐⭐⭐
                    list
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentMargins(.top, filters.isEmpty ? 0 : 44 + Self.filterBarTopInset,
                                        for: .scrollContent)
                    filterBar
                        .padding(.top, Self.filterBarTopInset)
                }
            }
        }
        .navigationTitle(current?.bookSourceName ?? "发现")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // ⭐⭐⭐ 左上角「平台」按钮（2026-12-26 用户：「平台切换的在左上角加个按钮吧」）⭐⭐⭐
            //   ⇒ 筛选栏那行胶囊**一个字不动**（用户 2026-12-04 明确要求「筛选我要原来的那样」）
            //   ⇒ 左上角另开一个按钮 = 把「平台」这一项直接做成菜单（点开就是全部平台）
            ToolbarItem(placement: .topBarLeading) {
                if let f = platformFilter {
                    platformButton(f)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                navCapsule
            }
        }
        .task {
            // ⭐⭐⭐⭐⭐ **测速与拉分类并行**（2026-12-14 · 优化清单第 18 条）⭐⭐⭐⭐⭐
            //   旧：await 测速（死线路等满 5 秒）→ 再 loadKinds ⇒ 首屏白等几秒。
            //   ⇒ 测速丢后台 Task（首个 ok 立即写 `server`），loadKinds 立刻开跑：
            //     本次 op 若已读了旧线路就用旧的，后台 `autoPickFastestLine`
            //     （两轮计分）仍会继续修正更快线路 ⭐⭐⭐
            if let s = current {
                Task { await SourceService.shared.ensureFastLine(source: s) }
            }
            restoreCachedExplore()
            kickoffLastKindBooks()
            await loadKinds()
        }
        // 分类筛选是 push 进来的页面，不是 sheet 弹窗。
        // sheet 自带顶部区域 + 我自己画的「× 关闭」胶囊打架，下半屏还全是空白。
        .navigationDestination(item: $pickedBook) { b in
            BookDetailView(book: b)
                // ⭐⭐⭐ 放大转场：书卡原位放大成详情页（2026-12-06 用户：「页面进出动画也要有」）⭐⭐⭐
                .pageZoomDestination(b.id, in: zoomNS)
        }
        // ⭐⭐⭐⭐⭐ **点头像 ⇒ 弹书源登录窗**（2026-12-03 用户「我要的是点人头弹出登录窗」）⭐⭐⭐⭐⭐
        //   ⇒ 走**同一个** `SourceLoginSheet`（书源详情页那个）⇒ 登录表单 / 平台按钮 / 退出登录全都一样 ⭐⭐⭐
        //   ⇒ 没有登录选项的书源压根不显示人头 ⇒ 这里也不会被触发 ⭐⭐⭐
        .sheet(isPresented: $showLogin) {
            if let s = current {
                SourceLoginSheet(source: s)
            }
        }
        .navigationDestination(isPresented: $showCategoryPicker) {
            CategoryPickerView(
                kinds: kinds,
                current: selected,
                onPick: { k in
                    selected = k
                    Self.saveLastKind(k, for: currentSourceUrl)
                    books = []
                    page = 1
                    reachedEnd = false
                    // 先关页面再加载：onPick 跑在 push 出来的页面里，
                    // showCategoryPicker 置 false 才会 pop 回榜单页。
                    showCategoryPicker = false
                    Task { await loadBooks() }
                }
            )
            .navigationTitle("分类筛选")
            .navigationBarTitleDisplayMode(.inline)
        }
        .alert("发现页诊断", isPresented: Binding(
            get: { diagText != nil }, set: { if !$0 { diagText = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(diagText ?? "")
        }
        .onChange(of: loginBus.exploreRefreshTick) { _, _ in
            // ⚠️ 只刷**这个源**（别的源让刷新，别把我们正在看的也刷了）⭐⭐⭐
            let key = loginBus.exploreRefreshKey
            guard key.isEmpty || key == currentSourceUrl else { return }
            // ⭐⭐⭐ 筛选 action 正在跑 ⇒ 跳过（applyFilter 自己会重载；现在 force 重跑会读到旧平台）⭐⭐⭐
            guard !filterApplying else { return }
            Task {
                kindsLoaded = false
                // ⭐ loadKinds 内部就会 loadBooks ⇒ 这里不再重复调（以前双份并发）⭐⭐⭐
                await loadKinds(force: true)
            }
        }
        .onChange(of: sourceId) { _, _ in
            guard pinnedSourceId == nil else { return }
            selected = nil
            books = []
            kindsLoaded = false          // 换了书源 ⇒ 分类要重来
            restoreCachedExplore()
            kickoffLastKindBooks()
            Task { await loadKinds(force: true) }
        }
    }

    /// ⭐⭐⭐ build 1074：**动作型分类**（url 是 `{{java.startBrowser(...)}}` 这类 JS 模板）
    ///   ⇒ 点它是开浏览器 / 执行脚本，**不是能请求的分类** ⇒ 不当默认选中、不拿它去请求
    ///   （🍅大灰狼把「登录大灰狼书源」「登录番茄」塞成这种 kind；以前只判 `url.isEmpty`
    ///    ⇒ 模板 url 非空照样被默认选中 ⇒ 一进发现页就拿它去 explore ⇒「URL 非法」/乱弹浏览器）
    private static func isActionKind(_ k: SourceService.KindDTO) -> Bool {
        let u = k.url
        guard u.contains("{{") else { return false }
        return u.contains("startBrowser") || u.contains("java.")
    }

    /// ⭐⭐⭐ 站方筛选项里的「平台」（没有就 nil ⇒ 左上角不出按钮）⭐⭐⭐
    ///
    /// ⚠️ 用 contains 而不是 ==：不同源的标题有「平台」「平台：」这类写法
    private var platformFilter: SourceService.FilterDTO? {
        filters.first { $0.title.contains("平台") }
    }

    /// ⭐⭐⭐ 左上角的平台切换按钮（点开 = 站点给的平台清单）⭐⭐⭐
    ///
    /// ⚠️ 选中后走的是**同一套** applyFilter（站方 action 优先，兜底写源级变量）
    ///   ⇒ 跟筛选栏里的「平台」胶囊行为完全一致，只是位置挪到了左上角 ⭐
    private func platformButton(_ f: SourceService.FilterDTO) -> some View {
        let cur = SourceService.FilterDTO.currentValue(f, sourceUrl: currentSourceUrl)
        // ⚠️ 这里**不能**写成 `return Menu {`：
        //   mutation-glass-single-layer.sh 的变异 B 就是拿「第一处 `return Menu {`」当锚点改 filterChip
        //   ⇒ 上面再出现一处同款写法 ⇒ 变异改错地方 ⇒ 那条门禁假绿 ⭐
        let menu = Menu {
            if f.chars.isEmpty {
                Text("（这个筛选项没有可选项）")
            } else {
                ForEach(f.chars, id: \.self) { c in
                    Button {
                        applyFilter(f, c)
                    } label: {
                        Text(c)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Terminal.cyan)
                Text(cur.isEmpty ? "平台" : cur)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .frame(maxWidth: 96, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.sub)
            }
            .contentShape(Rectangle())
        }
        return menu
    }

    /// ⭐⭐ **发现页筛选栏**（栖阅同款：内容区顶部**一行横向滚动的胶囊**）
    ///
    /// 2026-10-22 用户反馈：「栖阅的筛选键，是在发现页上面弄一行胶囊的呀」
    /// 栖阅那行是：`5006` / `模式 小说` / `频道 男频` / `平台 番茄` / `字数 不限` ……
    /// ⇒ 每个筛选项一个胶囊，显示「标题 + 当前值」⇒ 点一下直接出选项（Menu）
    ///
    /// ⚠️ 这些是站方 exploreUrl 返回的 `type:"select"` 项
    ///    （**没有 url 字段** ⇒ 以前混在分类列表里、点不动 ⇒ 用户看到「平台」没有 api）
    /// ⭐⭐⭐⭐⭐ **筛选胶囊离顶的距离 = 8pt**（2026-12-06 用户：「筛选键在往上挪一点」）⭐⭐⭐⭐⭐
    ///   背景：build419 为躲 iOS 27 软边缘的模糊带设成 **32**（用户：「这筛选键太下了吧」）
    ///         build424 改成 **16**（胶囊顶压在模糊带底边）⇒ 用户还要更贴 ⇒ 改成 **8**。
    ///   ⚠️ 0 会让胶囊上半截被模糊带盖住（build419 之前的真机反馈）。
    ///
    ///   ⭐ **16 是量出来的，不是拍的**（iPhone 16 Pro Max · 1320×2868 · 3x · 截图实测）：
    ///     · 导航栏底 = 105.7pt；内容区顶 = 115.7pt（iOS 27 在导航栏下还留 10pt）
    ///     · 胶囊顶 = 内容区顶 + 本常量 + 6pt（HStack 的 .padding(.vertical, 6)）
    ///     · 本常量 = 0  ⇒ 胶囊 121.7~153.7pt ⇒ 实测「上半截被模糊」⇒ **模糊带底 ≈ 137.7pt**
    ///     · 本常量 = 32 ⇒ 胶囊 153.7~185.7pt ⇒ 清楚但**太下**（2026-12-06 用户截图）
    ///     · 本常量 = 16 ⇒ 胶囊顶 137.7pt = 正好压在模糊带底边 ⇒ 清楚，但用户还嫌低
    ///     · 本常量 = 8  ⇒ 胶囊顶 129.7pt ⇒ 导航栏底到胶囊顶只剩 24pt ⭐
    ///   ⚠️ 8 已经进到模糊带的**尾巴**（带底 ≈ 137.7pt）⇒ 最上面那一圈可能略微发虚；
    ///     真机看着发虚就改 12；还嫌低就得给这一页关掉滚动边缘效果（要先问用户）。
    ///
    /// ⚠️⚠️⚠️ **这段声明必须放在 @ViewBuilder 的【上面】**（build419 CI 编译错的真凶）⭐⭐⭐
    ///   我第一版把它插在了 @ViewBuilder 和 filterBar **之间**
    ///   ⇒ @ViewBuilder 挂到了这个常量上 ⇒ 报
    ///     「result builder attribute 'ViewBuilder' can only be applied to a property if it defines a getter」
    ///   ⇒ 沙盒的 swiftc -parse 只查语法，**查不出这种错** ⇒ 只有 CI 能抓 ⭐⭐⭐
    private static let filterBarTopInset: CGFloat = 8

    @ViewBuilder
    private var filterBar: some View {
        if !filters.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(filters) { f in
                        filterChip(f)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
            // ⭐⭐⭐ 【改造·滑动掉帧】筛选胶囊横滚也接滚动闸门（2026-12-18「发现页滑动掉帧，不减动画」）：
            //   横滚这一行胶囊时背景若还在满帧率动 ⇒ 每个玻璃胶囊逐帧重采样 ⇒ 横滑掉帧 ⭐⭐⭐
            //   ⇒ 与竖滚同一套闸门：滚动期冻结、松手无缝续播 ⇒ 动画观感不变 ⭐⭐⭐
            .motionScrollGate()
        }
    }

    /// 一个筛选项的胶囊（点开就是该筛选项的全部选项）
    ///
    /// ⚠️⚠️⚠️ **这里保持原样（Menu）**（2026-12-04 用户明确要求：「你改的是我筛选的啊，这个我要原来的那样啊」）⭐⭐⭐
    ///   ⇒ build372 / build374 我把它改成了 Button + popover ⇒ **改错了对象** ⇒ 已整段回退
    ///   ⇒ 「双层玻璃」真正的地方是**顶栏那个分类按钮**（ToolbarItem 自动玻璃）⇒ 见上面 navCapsule
    private func filterChip(_ f: SourceService.FilterDTO) -> some View {
        // ⚠️ 别写成 if let cur = ...currentValue(...) —— currentValue 返回的是非可选 String ⇒ 那样编不过
        let cur = SourceService.FilterDTO.currentValue(f, sourceUrl: currentSourceUrl)
        return Menu {
            if f.chars.isEmpty {
                Text("（这个筛选项没有可选项）")
            } else {
                ForEach(f.chars, id: \.self) { c in
                    Button {
                        applyFilter(f, c)
                    } label: {
                        Text(c)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(f.title)
                    .font(.system(size: 12))
                // ⭐⭐⭐ 终端皮肤：当前值用青色（一眼看出「现在选的是哪个」）⭐⭐⭐
                //   ⚠️ 只改颜色，不改任何逻辑 ⇒ 筛选键的行为一字未动 ⭐⭐⭐
                Text(cur.isEmpty ? "请选择" : cur)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Terminal.cyan)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            // ⭐ 液态玻璃（2026-10-22 用户要求「筛选键接入液态玻璃」）
            .glassCapsule()
        }
    }

    /// 选中一个筛选项 ⇒ **写源级变量** ⇒ 重新跑站方 exploreUrl
    ///
    /// ⚠️⚠️ 两条路（2026-10-22）：
    ///   ① `paramKey` 有值（🍅大灰狼：`show(infoMap['平台'],'find_source')`）
    ///      ⇒ 轻阅自己写这个源级变量
    ///   ② `paramKey` 为空但**有 action**（🍒NovelHub：action 自己写变量 + 刷新）
    ///      ⇒ **执行站方 action**（栖阅同款）—— 宿主自己写不了那个变量 ⭐
    ///
    /// ⚠️⚠️ 写变量**必须合并站方默认表**（`mergeVars`）—— 只写一项会把源改坏：
    ///   站方 `getArguments` **只在变量串为空时才给默认表** ⇒ 只写一项 ⇒
    ///   `server / tab / sources / source_type / proxy` 全变 undefined ❗
    private func applyFilter(_ f: SourceService.FilterDTO, _ value: String) {
        // ⚠️ 先记下「用户选了什么」—— paramKey 为空的筛选项（站方自己管变量）
        //   读不到源级变量 ⇒ 胶囊会一直显示站方的 default ⇒ 用户以为没生效
        SourceVariables.setFilterChoice(value, for: currentSourceUrl, title: f.title)
        // ⭐⭐⭐⭐⭐ **通用做法：优先【执行站方 action】**（2026-11-21 用户反馈「大灰狼不行」）⭐⭐⭐
        //
        //   ⚠️⚠️⚠️ **为什么必须优先执行站方 action** ⭐⭐⭐
        //     站方 action 的形态**每个源都不一样** ⇒ 宿主**猜不出**该写哪个变量键 ⭐⭐⭐
        //       · 🍒NovelHub：`c['src']=v; c['find_source']=String(v);` ⇒ 键名是 **src** ⭐⭐⭐
        //       · 🍅大灰狼：`show(infoMap['平台'],'find_source')` ⇒ 键名在**第二个引号参数**里 ⭐⭐⭐
        //     ⇒ **硬编码任何一个键名 ⇒ 另一个源必然失效**（用户原话：「筛选键我要通用啊」）⭐⭐⭐
        //     ⇒ 而**执行站方 action** ⇒ 站方自己写它要的键 ⇒ **天然通用**（栖阅/柴阅都这么做）⭐⭐⭐
        //
        //   ⚠️ **失败时兜底**：站方 action 若引用了 jsLib 里没有的函数（如大灰狼的 `show`）
        //     ⇒ 会抛错 ⇒ 此时才走「① 轻阅自己写」（按 action 里**解析出的键名**写）⭐⭐⭐
        if !f.action.isEmpty, let s = current {
            Task {
                // ⭐⭐⭐ action 期间屏蔽 refreshExplore tick（站方 action 自己会发 tick ⇒
                //   不屏蔽就会在变量写回前 force 重跑 ⇒ 读旧平台 + 双份 op 突发）⭐⭐⭐
                filterApplying = true
                defer { filterApplying = false }
                let applied = (try? await SourceService.shared.applySourceFilter(
                    source: s, action: f.action, title: f.title, value: value)) ?? false
                // ⚠️ 站方 action 没成功 ⇒ 兜底：轻阅自己写（键名从 action 解析 ⇒ 通用）⭐⭐⭐
                if !applied {
                    writeHostVars(f, value)
                }
                // 站方写完变量 ⇒ 分类/筛选栏都要重跑
                //（胶囊上的当前值来自站方重跑后给的 default）
                kindsLoaded = false
                selected = nil
                books = []
                kinds = []
                filters = []
                // build935：新平台那套 UI 有磁盘缓存就立刻摆出来 + 先拉书
                restoreCachedExplore()
                if selected != nil { kickoffLastKindBooks() }
                // ⭐ 不 force：缓存键已含平台/标签/筛选选择 ⇒ 切回访问过的平台【秒开】⭐⭐⭐
                await loadKinds()
            }
            return
        }
        // ── ① 轻阅自己写源级变量（站方没有 action 时的兜底）─────────────────
        writeHostVars(f, value)
        // 站方的 exploreUrl 要重跑才看得到新平台（discoverySource 是在里面读的）
        kindsLoaded = false
        selected = nil
        books = []
        kinds = []
        filters = []
        // build935：新平台那套 UI 有磁盘缓存就立刻摆出来 + 先拉书
        restoreCachedExplore()
        if selected != nil { kickoffLastKindBooks() }
        // ⭐ 不 force：缓存键已含平台/标签/筛选选择 ⇒ 切回访问过的平台【秒开】⭐⭐⭐
        Task { await loadKinds() }
    }

    /// ⭐⭐⭐⭐⭐ **兜底：轻阅自己写站方变量**（键名从站方 action 里**解析** ⇒ 通用）⭐⭐⭐
    ///
    /// ⚠️⚠️ **键名必须从 action 解析**（不能硬编码）：
    ///   · action 里有 `c['k']=…infoMap[…]…` ⇒ 用那些 k（**含 `src`**）⭐⭐⭐
    ///   · action 里没有 ⇒ 用 `paramKey`（如大灰狼的 `find_source`）⭐⭐⭐
    private func writeHostVars(_ f: SourceService.FilterDTO, _ value: String) {
        let key = f.paramKey
        guard !key.isEmpty else { return }
        let merged = SourceVariables.mergeVars(
            userJSON: SourceVariables.vars(for: currentSourceUrl),
            defaults: SourceVariables.defaultVars(for: currentSourceUrl))
        var obj: [String: Any] = [:]
        if let d = merged.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            obj = o
        }
        obj[key] = value
        // ⭐⭐⭐⭐⭐ **站方变量要写的键名 = 从 action 里解析**（通用！2026-11-21）⭐⭐⭐
        //   ⇒ NovelHub：解析出 `src`（`c['src']=v`）⇒ 站方 exploreUrl 读 `NH_D.src` ⇒ **立即生效** ⭐⭐⭐
        //   ⇒ 大灰狼：action 里没有 `c['k']=` ⇒ 用 `paramKey`（`find_source`）⭐⭐⭐
        let stationKeys = ExploreKindsNormalizer.filterAssignedKeys(in: f.action)
        let keys = stationKeys.isEmpty ? [key] : stationKeys
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let str = String(data: data, encoding: .utf8) {
            // ⭐⭐ 发现页筛选在 Legado 里是**站方变量**（`source.setVariable(JSON…)`）⇒ 两处都写 ⭐
            //   ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map**（✿UAA：那一格放的是 token）⭐⭐⭐
            SourceVariables.setHostMap(str, for: currentSourceUrl, jsLib: current?.jsLib,
                                       stationKeys: keys, stationValue: value)
        }
    }

    /// 榜单页内容区**没有任何头部**：书源名在导航栏标题上，
    /// 分类胶囊在导航栏右侧，返回键也在导航栏。
    /// 之前这里还有一行「色块图标 + 书源名」，跟导航栏标题重复了。
    @ViewBuilder
    private var picker: some View {
        if pinnedSourceId == nil {
            HStack(spacing: 10) {
                SourcePicker(selection: $sourceId)
                    .fixedSize()
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var list: some View {
        if let s = current, s.exploreUrl.isNil {
            EmptyHint(icon: "safari", title: "这个书源没有发现页", subtitle: "去「搜索」页直接搜书名")
        } else if busy && books.isEmpty {
            // ⭐⭐⭐ **说清在等什么**（2026-10-24 真机「app 死机」）
            //   聚合源的发现页要**跑站方 JS + 自己 ajax 站方服务器** ⇒ 可能几十秒
            //   ⇒ 以前只转一个圈 ⇒ 用户以为 App 死了（真机就是被 watchdog 杀的）
            //   ⇒ 现在：**明说在等站方服务器**，并给出「最多等多久」
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("在等书源服务器…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.sub)
                    Text("发现页要跑站方脚本再问服务器，慢的话可能要几十秒\n（不会超过 60 秒；超时会自动报错并可换线路）")
                        .font(.caption2)
                        .foregroundStyle(Theme.sub)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                }
                .padding(.top, 36)

                // ⭐⭐⭐ **加载占位骨架**（2026-12-06 用户：「多加一些动画效果」）⭐⭐⭐
                //   ⇒ 原来只有一个转圈 ⇒ 页面看起来是「空的」；现在四张骨架卡错峰浮上来，
                //     每张上面有一条高光横着扫 ⇒ 一眼看出「在加载，不是坏了」⭐
                // ⚠️ 只放 3 张：这里不是 ScrollView，卡多了小屏会被裁掉半张
                VStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { i in
                        // ⚠️ 这里不是 ScrollView ⇒ onScrollVisibilityChange 永不触发
                        //   ⇒ 必须 immediate: true 走 onAppear，否则骨架永远隐形 ⭐⭐⭐
                        SkeletonCard().cardAppear(i, immediate: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity)
        } else if !statusText.isEmpty && books.isEmpty {
            ErrorHint(message: statusText)
        } else if books.isEmpty {
            VStack(spacing: 14) {
                EmptyHint(icon: "rectangle.stack", title: "选个分类看看")
                if let s = current, let k = selected {
                    Button {
                        diagBusy = true
                        Task {
                            diagText = (try? await SourceService.shared.explain(source: s, kindUrl: k.url))
                                ?? "诊断跑失败了"
                            diagBusy = false
                        }
                    } label: {
                        Text(diagBusy ? "诊断中…" : "为什么只有这几本？点我诊断")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        } else if books.count <= 1 {
            VStack(spacing: 14) {
                List {
                    ForEach(Array(BookDedup.unique(books).enumerated()), id: \.element.id) { i, b in
                        // 用 Button + navigationDestination(item:) 而不是 NavigationLink：
                        // List 行里的 NavigationLink 会被 SwiftUI 自动加上
                        // disclosure indicator（">"），iOS 26/27 上外面套 HStack 也不管用。
                        // 栖阅的书籍卡片右侧没有箭头，只能彻底不用 NavigationLink。
                        Button { pickedBook = b } label: { BookRow(book: b) }
                            .buttonStyle(.plain)
                            // ⭐⭐⭐ 卡片入场（这条分支以前**完全没接**）⭐⭐⭐
                            .cardAppear(i, rise: 40, startScale: 0.90)
                            .pageZoomSource(b.id, in: zoomNS)
                            // ⭐ 行底清掉（深色下默认行底是纯黑）
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .disabled(true)
                .opacity(0.75)
                .blockAppear(listToken)
                if let s = current, let k = selected {
                    Button {
                        diagBusy = true
                        Task {
                            diagText = (try? await SourceService.shared.explain(source: s, kindUrl: k.url))
                                ?? "诊断跑失败了"
                            diagBusy = false
                        }
                    } label: {
                        Text(diagBusy ? "诊断中…" : "只出 \(books.count) 本？点我诊断")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        } else {
            List {
                ForEach(Array(BookDedup.unique(books).enumerated()), id: \.element.id) { i, b in
                    // 同上：Button + navigationDestination(item:)，不用 NavigationLink，
                    // 否则 List 会自动加行尾的 ">" 箭头。
                    Button { pickedBook = b } label: { BookRow(book: b) }
                        .buttonStyle(.plain)
                        // ⭐⭐⭐ 卡片入场：书本是这一页的主角 ⇒ 幅度给大（浮 40pt、从 0.90 放大）⭐⭐⭐
                        .cardAppear(i, rise: 40, startScale: 0.90)
                        .pageZoomSource(b.id, in: zoomNS)
                        // BookRow 自己是玻璃卡片，List 的默认行背景会把它压住
                        .listRowSeparator(.hidden)
                        // ⭐⭐⭐ 行底也要清（深色下默认行底是纯黑 ⇒ 卡片边缘会露出黑边）⭐⭐⭐
                        .listRowBackground(Color.clear)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                }
                // 列表底部这一行 = **「上拉加载」的触发器 + 看得见的「加载更多」按钮**
                //
                // ⚠️⚠️ **翻页成功时不要再自增 `loadMoreID`**（2026-10-22 真机「发现页没有翻页功能」）：
                //   原来 `loadMore()` 成功后 `loadMoreID += 1` ⇒ `.task(id:)` 立刻重跑
                //   ⇒ **一路连翻到站方没数据为止**（番茄 355 个分类、每页 30 本 ⇒ 一次拉几十页，手机发烫）
                //   ⇒ 现在：**只有「换分类 / 重新加载」才动 loadMoreID**
                //      ⇒ 滚动到底 ⇒ 翻**一页** ⇒ 内容变多把这一行推走 ⇒ 再滚到底 ⇒ 再翻一页 ✅
                //   ⇒ 再配一个**显式按钮**（用户说「没有翻页功能」⇒ 看不到按钮就以为没有）
                if !reachedEnd {
                    HStack(spacing: 10) {
                        Spacer()
                        if loadingMore {
                            ProgressView()
                        } else {
                            Button {
                                Task { await loadMore() }
                            } label: {
                                Label("加载更多", systemImage: "arrow.down.circle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                            // ⭐ 按压回弹（原来 .plain）⭐
                            .buttonStyle(Pressable())
                        }
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                    // ⭐⭐⭐ **必须清掉 List 的默认行背景**（2026-11-24 真机：「下面有一个黑色长块」）⭐⭐⭐
                    //   ⇒ 这一行只有个转圈、**没有卡片** ⇒ 行的默认底（深色下 = **纯黑**）就整块露出来 ⭐⭐⭐
                    //   ⇒ 而上面的书卡自己有玻璃底 ⇒ 看不出来 ⇒ **只有这行是黑块** ⭐⭐⭐
                    .listRowBackground(Color.clear)
                    // ⚠️ 挂 id（换分类时 loadMoreID 变 ⇒ task 重跑 ⇒ 翻新分类的第一页）
                    //   但 **loadMore() 成功后不再自增** ⇒ 不会自动连翻 ✅
                    .task(id: loadMoreID) { await loadMore() }
                } else {
                    Text("没有更多了")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                        // ⭐ 同上：默认行底在深色下是纯黑 ⇒ 也要清掉
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .refreshable { await loadBooks(force: true) }
            // ⭐⭐⭐ 整块入场：骨架 / 空态 → 列表 那一下整块淡入上浮；换分类重播 ⭐⭐⭐
            .blockAppear(listToken)
            // ⭐⭐⭐ 滚动时冻结背景光球（松手无缝续播）⇒ 帧预算全留给滚动 ⭐⭐⭐
            .motionScrollGate()
        }
    }

    private func loadKinds(force: Bool = false) async {
        guard let s = current else {
            kinds = []; statusText = "没有启用且带发现页的书源"; return
        }
        if sourceId == nil { sourceId = pinnedSourceId ?? s.bookSourceUrl }
        // ⚠️⚠️ **从详情页返回时不要重新加载**（2026-10-21 用户反馈「详情页返回发现，发现页会重新加载」）：
        //   `.task` 在页面重新出现时会重跑 ⇒ exploreKinds 要跑站方 exploreUrl JS
        //   （里面还有 ajax + 8 条线路兜底）⇒ **十几秒白等 + 整屏转圈**。
        //   ⇒ 已经加载过就直接返回（书源换了才 force 重来）。
        if !force, kindsLoaded, !kinds.isEmpty { return }
        // ⭐⭐⭐⭐⭐ **并发守卫**（2026-12-13）：已有一份在跑 ⇒ 不叠加 ⭐⭐⭐⭐⭐
        //   · 后来的是 force ⇒ 记下来，等这份跑完再重跑一次（拿最新变量）⭐⭐⭐
        //   · 后来的是普通加载 ⇒ 直接丢（正在跑的那份结果就是最新的）⭐⭐⭐
        if kindsLoading {
            if force { pendingKindsForce = true }
            return
        }
        kindsLoading = true
        busy = true
        do {
            // ⚠️ 先记住用户上次选的分类。`.task` 在页面重新出现时（从详情页返回）会重跑，
            //    之前这里无条件 `selected = kinds.first` → 每返回一次就跳回「全部小说」。
            let prevUrl = selected?.url
            // ⚠️ 加超时（2026-10-21 用户报「一直提示分组正在加载中」）：
            //    exploreKinds 要跑站方的 exploreUrl JS（里面还有 ajax + 8 条线路兜底）
            //    ⇒ op 层超时 360 秒 → 页面就永远转圈 ❗
            //    20 秒没出来就报错，让用户看到原因（多半是线路不通）。
            let res = try await Self.withTimeout(seconds: 20) {
                try await SourceService.shared.exploreKinds(source: s, force: force)
            }
            kinds = res.kinds
            filters = res.filters
            kindsLoaded = true
            // ⭐ build 1074：**可请求的分类** = 有 url 且不是动作型模板（`{{java.startBrowser(...)}}`）
            let realKinds = kinds.filter { !$0.url.isEmpty && !Self.isActionKind($0) }
            if kinds.isEmpty {
                statusText = "这个书源没解析出分类"
                selected = nil
            } else if realKinds.isEmpty {
                // ⭐ build 1074：站方回了筛选项/原话，但没有可请求的分类
                //   （🍅大灰狼 5.11.14「漫画/漫画屋」「短剧/YY短剧」等 ⇒ 站方原话「当前来源暂发现页未开发，敬请期待」）
                //   ⇒ **不自动选**（不触发登录/动作项）；把站方原话摆出来；筛选键照常可用（能切回别的平台）
                selected = nil
                let notice = (res.titles ?? [])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0 != "--" && !$0.hasPrefix("当前为") }
                statusText = notice.isEmpty ? "这个来源没有可选分类（换个「平台」或「模式」试试）"
                                            : notice.joined(separator: " · ")
            } else {
                // 上次选的还在 → 保住；没了才退回第一个
                // ⚠️ 默认**不要**选中「登录番茄」那种**动作项**（url 是 `{{java.startBrowser(...)}}` 模板）：
            //    ⇒ 拿它去请求 ⇒「URL 非法」/乱弹浏览器
            //    ⇒ **整个发现页打不开**（2026-10-21 真机实测）
            //    ⇒ 它仍然显示在列表里（用户可以点它去登录），但**默认选中第一个能请求的分类**。
            let withURL = realKinds
            // ⭐⭐ **优先选「带 `{{page}}`」的分类**（2026-10-22 真机「发现页没有翻页功能」）
            //   🍅大灰狼的分类列表**第一个是「大灰狼个人中心」**（站方塞进来的个人书架入口），
            //   它的 url = `get_book_shelf` —— **没有 `{{page}}`** ⇒ 每次都返回同一页
            //   ⇒ `addedNew == 0` ⇒ 判定「没有更多了」⇒ **看起来像没有翻页功能** ❗
            //   ⇒ 真正能翻页的分类（`get_discover` / `discovedata`）都带 `{{page}}` ⇒ 优先选它们 ✅
            let pageable = withURL.filter { $0.url.contains("{{page}}") }
            selected = withURL.first { $0.url == prevUrl }
                ?? (pageable.isEmpty ? withURL.first : pageable.first)
            }
            if let sel = selected, !sel.url.isEmpty {
                Self.saveLastKind(sel, for: s.bookSourceUrl)
                // 书单先行：同分类的书已出来 ⇒ 不重复拉（分类只是后台补齐）
                if force || books.isEmpty || sel.url != prevUrl { await loadBooks() }
            }
            // ⚠️ **自动选线**（2026-10-21 用户原话「检测当前服务器只是看快不快的，没有别的用处」）
            //    ⇒ 那就 App 自己测自己切：测速站方所有线路 → 最快的写进书源变量 ✅
            //    （一次启动里每个源只测一次；当前线路够快就不折腾）
            // ⚠️ **detached**：完全不占主线程（主线程被阻塞会被 watchdog 杀 ⇒ 闪退）
            //    失败一律静默（选线只是优化，不值得为它崩）✅
            Task.detached {
                _ = await SourceService.shared.autoPickFastestLine(source: s)
            }
        } catch {
            // ⭐ build942：超时不抹缓存 UI（重试秒开）；真错误才清分类 ⭐
            if !(error is ExploreTimeout) { kinds = [] }
            // 书单先行：书已出来/正在拉 ⇒ 分类失败不抹书（错误只在空列表时显示）
            if books.isEmpty, !booksLoading {
                statusText = error.localizedDescription
                books = []
            }
        }
        kindsLoading = false
        busy = booksLoading
        // ⭐⭐⭐ 跑的过程中来过 force 请求 ⇒ 用最新变量再跑一次（只补一次，不循环）⭐⭐⭐
        if pendingKindsForce {
            pendingKindsForce = false
            await loadKinds(force: true)
        }
    }

    /// 重新从头加载（切分类、下拉刷新都走这里）
    /// 给 async 操作加 UI 级超时
    ///
    /// ⚠️⚠️⚠️ **不许用 `withThrowingTaskGroup`**（2026-12-20 build942「进发现页一直骨架屏」根因）：
    ///   TaskGroup **退出作用域时必须等所有子任务结束** ⇒ work 子任务是引擎 op
    ///   （`withCheckedThrowingContinuation` + GCD 信号量 ⇒ **不可取消**，最长 60s/300s）
    ///   ⇒ 20 秒超时分支虽然先抛，但 `group.cancelAll()` 救不了它 ⇒ **超时形同虚设**
    ///   ⇒ `kindsLoading` 一直 true ⇒ 骨架屏永远转 ⇒ 用户以为 App 死了（与 SourceService
    ///   2026-10-25 修掉的是同一个反模式，这里漏了一处）⭐⭐⭐
    /// ⇒ 修法：**一次性 resume 闸门 + 独立定时器**（复用 `TimeoutGate`，与引擎层同款）
    ///   ⇒ 超时信号与 work 解耦 ⇒ 20 秒准时抛 `ExploreTimeout` ⭐⭐⭐
    ///   ⇒ work 继续在后台跑完 ⇒ `exploreKinds` 内部照写缓存 ⇒ 用户重试**秒开** ⭐
    private static func withTimeout<T>(seconds: Double,
                                       _ work: @escaping () async throws -> T) async throws -> T {
        let gate = TimeoutGate<T>(onTimeout: { throw ExploreTimeout() })
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<T, Error>) in
            gate.arm(cont, timeout: seconds)
            Task.detached(priority: .userInitiated) {
                do { gate.succeed(try await work()) }
                catch { gate.fail(error) }
            }
        }
    }

    struct ExploreTimeout: LocalizedError {
        var errorDescription: String? {
            "加载分类超过 20 秒（多半是线路不通：这个源的服务器有几条线路会逐条兜底）"
        }
    }

    // MARK: - 书单先行（build934：用户「先把进去的那个平台加载出来，再慢慢加载别的」）

    /// 记住每个源上次选的分类 ⇒ 下次进页先拉这个分类的书，分类/筛选后台补齐
    private static func saveLastKind(_ k: SourceService.KindDTO, for url: String) {
        guard !k.url.isEmpty, let d = try? JSONEncoder().encode(k) else { return }
        UserDefaults.standard.set(d, forKey: "explore.lastKind." + url)
    }

    private static func lastKind(for url: String) -> SourceService.KindDTO? {
        guard let d = UserDefaults.standard.data(forKey: "explore.lastKind." + url),
              let k = try? JSONDecoder().decode(SourceService.KindDTO.self, from: d),
              !k.url.isEmpty, !isActionKind(k) else { return nil }
        return k
    }

    /// 进页/换源：上次选的分类直接先拉书（与 loadKinds 并行 ⇒ 首屏不等分类 JS 跑完）
    private func kickoffLastKindBooks() {
        guard books.isEmpty, let s = current,
              let k = selected ?? Self.lastKind(for: s.bookSourceUrl) else { return }
        selected = k
        Task { await loadBooks() }
    }

    /// ⭐⭐⭐⭐⭐ **整套 UI 先行**（build935：用户「先把一个平台加载好先，筛选键这些都要加载完才出来」）⭐⭐⭐⭐⭐
    ///   分类胶囊 + 筛选键 + 选中分类从磁盘缓存【立刻】摆出来（当前平台那一套），
    ///   站方 exploreUrl JS 在后台重跑补齐/修正 ⇒ 不用等它跑完才看见筛选键。
    ///   ⚠️ 不置 kindsLoaded ⇒ 后台 loadKinds 照常跑（缓存只是先摆出来，不是终态）。
    private func restoreCachedExplore() {
        guard let s = current, kinds.isEmpty,
              let dto = SourceService.cachedKindsDTO(source: s) else { return }
        kinds = dto.kinds
        filters = dto.filters
        if selected == nil {
            // ⭐ build 1074：**动作型分类（`{{java.startBrowser(...)}}`）不当默认选中**（它不可请求）
            let withURL = dto.kinds.filter { !$0.url.isEmpty && !Self.isActionKind($0) }
            let pageable = withURL.filter { $0.url.contains("{{page}}") }
            selected = pageable.first ?? withURL.first
        }
    }

    private func loadBooks(force: Bool = false) async {
        guard let s = current, let k = selected else { return }
        // ⭐⭐⭐ 并发守卫（2026-12-13）：已有一份在跑 ⇒ 记一次「跑完重载」⇒ 不叠加 op ⭐⭐⭐
        if booksLoading {
            booksReloadPending = true
            return
        }
        booksLoading = true
        busy = true
        statusText = ""
        page = 1
        reachedEnd = false
        do {
            // ⭐⭐⭐ 第一页有缓存（30 分钟）⇒ 重进分类/切回访问过的平台秒开；下拉刷新 force 绕过 ⭐⭐⭐
            let first = try await SourceService.shared.explore(source: s, kindUrl: k.url, page: 1, force: force)
            // ⭐⭐⭐ **过期结果不许写回**：await 期间用户可能已切平台/分类 ⇒
            //   旧平台的书单盖掉新状态 = 「切了平台列表还是旧的」⭐⭐⭐
            if selected?.url == k.url, currentSourceUrl == s.bookSourceUrl {
                books = first
                // 一页都没东西就别显示"没有更多了"，直接算到底，交给诊断按钮
                reachedEnd = first.isEmpty
                loadMoreID += 1
            }
        } catch {
            if selected?.url == k.url, currentSourceUrl == s.bookSourceUrl {
                statusText = error.localizedDescription
                books = []
                reachedEnd = true
            }
        }
        booksLoading = false
        busy = kindsLoading
        // ⭐⭐⭐ 跑的过程中来过重载请求 ⇒ 用当前选中分类再跑一次 ⭐⭐⭐
        if booksReloadPending {
            booksReloadPending = false
            await loadBooks()
        }
    }

    /// 上拉加载下一页，追加到已有列表后面
    private func loadMore() async {
        guard !loadingMore, !reachedEnd, !busy else { return }
        guard let s = current, let k = selected else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let more = try await SourceService.shared.explore(source: s, kindUrl: k.url, page: page + 1)
            let before = Set(books.map(\.bookUrl))
            let merged = books + more
            let addedNew = Set(merged.map(\.bookUrl)).subtracting(before).count
            if more.isEmpty || addedNew == 0 || page >= 60 {
                // 三种情况都算到底：
                //   more 为空        —— 站方真没下一页了
                //   addedNew == 0    —— 站方 {{page}} 没生效，一直返回同一页（不挡住就是死循环）
                //   page >= 60       —— 兜底，别无限翻
                reachedEnd = true
            } else {
                page += 1
                books = merged
                // ⚠️ **不要** `loadMoreID += 1`（那会让 `.task(id:)` 立刻重跑 ⇒ 自动连翻到死）
                //   ⇒ 无 id 的 `.task` 只在这一行**出现**时跑 ⇒ 滚到底才翻一页 ✅
            }
        } catch {
            // 翻页失败就停在这儿，别无限重试（站方 403/超时很常见）
            reachedEnd = true
        }
    }
}
