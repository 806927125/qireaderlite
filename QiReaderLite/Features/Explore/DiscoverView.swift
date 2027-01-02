import SwiftUI

/// 发现页 —— 书源列表（照用户截图改版 · 2026-12-05）
///
/// 截图那套：**顶栏（齿轮 + 标题 + 「全部▾ / 列表 / +」胶囊）** + 搜索框 + 彩色方图标卡片
///（名字后面带 📌 置顶标记，第二行是「文件夹 + 分组 + 站点」）
///
/// ⚠️ 原来这里是 `BigTitle + .searchable + SourceCard`（系统导航栏那套）
///   ⇒ 现在自己画顶栏（导航栏隐藏）⇒ 「上排按钮」齐全：齿轮 / 分组筛选 / 列表·网格 / 加号 ⭐⭐⭐
struct DiscoverView: View {
    @EnvironmentObject private var store: SourceStore
    @State private var search = ""
    /// ⭐⭐⭐⭐⭐ **真正拿去过滤的关键词**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐⭐⭐
    ///   ⇒ 搜索框就压在卡片列表**上面** ⇒ 每敲一个字，下面整列卡片就重新过滤 + 重新入场动画
    ///     ⇒ 输入法的「组合中」被这轮重排打断 ⇒ **字打一半被清掉**（真机实证）⭐⭐⭐
    ///   ⇒ 改成：停手 200ms 之后才过滤 ⇒ 打字期间下面**纹丝不动** ⇒ 输入法不被打断 ⭐⭐⭐
    ///   ⚠️ 搜索框本身仍然实时显示（它绑的是 search）⇒ 手感不变 ⭐⭐⭐
    @State private var searchApplied = ""
    /// 防抖任务句柄（放普通类里 ⇒ 不用 @State 存 Task ⇒ 也避开「Accessing State outside of being installed」那个警告）⭐⭐⭐
    @State private var searchDebounce = SearchDebouncer()
    /// 分组筛选（「全部 ▾」）
    @State private var group = DiscoverView.all
    /// 列表 / 网格
    @State private var grid = false
    /// 置顶的书源（截图里名字后面那个 📌）
    @AppStorage("discover.pinned") private var pinnedRaw: String = ""
    /// ⭐⭐⭐ **锁定的书源**（2026-12-17 用户：「这个锁我要自定义，可以在发现页长按源弹出的框里加，设置置顶那里」）
    ///   ⇒ 长按卡片 →「锁定书源」⇒ 进这个源要过 Face ID/Touch ID/密码；没锁的源直接进 ⭐⭐⭐
    @AppStorage("discover.locked") private var lockedRaw: String = ""
    /// 齿轮 / 加号 ⇒ 书源管理页（导入、启用、分组都在那儿）
    @State private var showSources = false
    /// ⭐⭐⭐ 放大转场用的命名空间（卡片 → 书源榜单，2026-12-06 用户：「多加一些动画效果」）⭐⭐⭐
    @Namespace private var zoomNS

    static let all = "全部"
    static let ungrouped = "未分组"

    /// ⭐⭐⭐ **打字防抖器**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐
    ///   ⇒ 用普通类存 Task ⇒ 不把 Task 塞进 @State（@State 是给值类型用的）
    ///   ⇒ 新的输入会把上一次还没应用的过滤**取消掉** ⇒ 最后只应用一次 ⭐⭐⭐
    private final class SearchDebouncer {
        var task: Task<Void, Never>?
        func schedule(_ value: String, apply: @escaping (String) -> Void) {
            task?.cancel()
            task = Task {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                apply(value)
            }
        }
        deinit { task?.cancel() }
    }

    private var pinned: Set<String> {
        Set(pinnedRaw.split(separator: "\n").map(String.init))
    }

    /// 锁定的书源集合（长按菜单里设的；进这些源要过系统验证）
    private var lockedSet: Set<String> {
        Set(lockedRaw.split(separator: "\n").map(String.init))
    }

    /// 只列「启用 + **真的有**发现页」的源（判据同旧版：去掉空白后还剩东西才算有）
    /// ⭐ build 1088：合并源没有自己的 exploreUrl，但发现页路由到子源 ⇒ 也算「有发现页」
    private var base: [BookSource] {
        store.enabled.filter { s in
            AggregateSource.hasExplore(url: s.bookSourceUrl, exploreUrl: s.exploreUrl)
        }
    }

    /// 分组清单（「全部」+ 出现过的分组，未分组的补一个「未分组」）
    private var groups: [String] {
        var set: [String] = []
        var hasUngrouped = false
        for s in base {
            let g = s.bookSourceGroup.trimmingCharacters(in: .whitespacesAndNewlines)
            if g.isEmpty { hasUngrouped = true } else if !set.contains(g) { set.append(g) }
        }
        var out = [Self.all] + set.sorted()
        if hasUngrouped { out.append(Self.ungrouped) }
        return out
    }

    private var usable: [BookSource] {
        var list = base
        if group != Self.all {
            list = list.filter { groupOf($0) == group }
        }
        // ⚠️ 用 searchApplied（停手 200ms 后的那个），**不是** search ⭐⭐⭐
        //   ⇒ 打字期间下面的卡片不动 ⇒ 输入法的「组合中」不被重排打断 ⭐⭐⭐
        if !searchApplied.isEmpty {
            let kw = searchApplied.lowercased()
            list = list.filter {
                $0.bookSourceName.lowercased().contains(kw)
                    || $0.bookSourceGroup.lowercased().contains(kw)
                    || hostOf($0).lowercased().contains(kw)
            }
        }
        // ⭐ 置顶的排前面（其余保持原顺序）
        let pin = pinned
        return list.enumerated().sorted { a, b in
            let pa = pin.contains(a.element.bookSourceUrl), pb = pin.contains(b.element.bookSourceUrl)
            if pa != pb { return pa }
            return a.offset < b.offset
        }.map(\.element)
    }

    var body: some View {
        ZStack {
            PageBackdrop()

            // ⭐⭐⭐⭐⭐ **搜索框只渲染【一处】**（2026-12-08 用户真机录屏：「打字会自动断掉」）⭐⭐⭐⭐⭐
            //   以前：「有结果」时搜索框在 ScrollView 里、「没结果」时又在一个 VStack 里 ⇒ **两个分支各有一份**
            //     ⇒ 每当过滤结果在「空 / 非空」之间来回切（打字时必然发生），
            //       SwiftUI 就把这个 TextField **销毁重建** ⇒ 键盘被关、字被清空、输入法组合被打断 ⭐⭐⭐
            //   ⇒ 现在：**永远**只有这一个 ScrollView，搜索框永远是它的第一项
            //     ⇒ 身份不变 ⇒ 永不重建 ⇒ 键盘不关、字不丢 ⭐⭐⭐
            //   ⚠️ 搜索栏仍然跟着内容一起滚走（2026-12-06 用户要的）⭐⭐⭐
            ScrollView {
                searchField
                content
            }
            // ⭐⭐⭐ 滚动时冻结背景光球（松手无缝续播）⇒ 帧预算全留给滚动 ⭐⭐⭐
            .motionScrollGate()
            // ⚠️ 这里【不再】加 .padding(.horizontal) ⇒ 滚动条贴屏幕边缘 ⭐⭐⭐
        }
        .navigationTitle("发现")
        .navigationBarTitleDisplayMode(.inline)
        // ⭐⭐⭐ **顶栏那排按钮放进【系统导航栏】**（2026-12-06 用户：「发现上面按钮显示 bug」）⭐⭐⭐
        //   ⚠️⚠️⚠️ 原来是自己画顶栏 + 隐藏导航栏 ⇒ 内容顶到屏幕最上沿
        //     ⇒ 齿轮 / 标题 / 胶囊**被状态栏和灵动岛盖住**（真机截图实证）⭐⭐⭐
        //   ⇒ 改用 toolbar：安全区由系统管，按钮在系统玻璃里（单层，不再自己叠玻璃）⭐⭐⭐
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { gearButton }
            ToolbarItem(placement: .topBarTrailing) { trailingCapsule }
        }
        .navigationDestination(isPresented: $showSources) { SourcesView() }
        // ⭐⭐⭐⭐⭐ **打字时先别重排下面的卡片**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐⭐⭐
        //   ⇒ 停手 200ms 再过滤 ⇒ 打字期间下面纹丝不动 ⇒ 输入法的「组合中」不被重排打断 ⭐⭐⭐
        //   ⚠️ 新的输入会把上一次待应用的过滤取消掉 ⇒ 不会闪一下旧结果 ⭐⭐⭐
        .onChange(of: search) { _, newValue in
            searchDebounce.schedule(newValue) { searchApplied = $0 }
        }
    }

    /// ⭐⭐⭐ 进入书源榜单的**放大转场**（卡片自己放大成页面，2026-12-06 用户：「多加一些动画效果」）⭐⭐⭐
    ///   ⚠️ 强度「明显」：用 iOS 18+ 的 navigationTransition(.zoom) ⇒ 卡片原位放大成榜单页
    /// ⭐⭐⭐ 2026-12-17 用户：「我想要进源上锁，app锁」⇒ 目的地包一层**进源锁门**（SourceEntryLockView）
    ///   ⇒ 卡片放大成的是这层门（锁面板 / 榜单）⇒ zoom 转场链原样保留 ⭐⭐⭐
    /// ⭐⭐⭐ 同日用户：「这个锁我要自定义…长按源弹出的框里加」⇒ 锁哪些源由长按菜单决定（lockedSet）⭐⭐⭐
    @ViewBuilder
    private func zoomDestination(_ s: BookSource) -> some View {
        SourceEntryLockView(s: s, locked: lockedSet.contains(s.bookSourceUrl))
            .navigationTransition(.zoom(sourceID: s.id, in: zoomNS))
    }

    // MARK: - 顶栏（截图那排按钮 · 放进系统导航栏）

    /// 齿轮 ⇒ 书源管理
    private var gearButton: some View {
        Button { showSources = true } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 16, weight: .medium))
                // ⭐ 点下去图标弹一下（**不改按钮样式** ⇒ 系统玻璃胶囊原样保留）⭐
                .iconBounce(showSources)
        }
    }

    /// 右侧那排：分组筛选「全部▾」+ 列表/网格 + 加号
    private var trailingCapsule: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(groups, id: \.self) { g in
                    Button { group = g } label: {
                        HStack {
                            Text(g)
                            if g == group { Image(systemName: "checkmark") }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(group)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
            }

            Button { grid.toggle() } label: {
                Image(systemName: grid ? "square.grid.2x2" : "list.bullet")
                    .font(.system(size: 16, weight: .medium))
                    // ⭐ 列表 ⇄ 网格 切换时图标弹一下 ⭐
                    .iconBounce(grid)
            }

            Button { showSources = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .medium))
            }
        }
    }

    // MARK: - 搜索框

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(Theme.sub)
            TextField("搜索站点或配置", text: $search)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.sub.opacity(0.6))
                }
                // ⭐ 按压回弹（原来 .plain ⇒ 现在 Pressable）⭐
                .buttonStyle(Pressable())
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        // ⭐⭐⭐⭐⭐ **无 Material 版**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐⭐⭐
        //   ⇒ Material 会跟着动画背景反复重采样 ⇒ 输入法的「组合中」被打断 ⇒ 字打一半被清掉 ⭐⭐⭐
        .glassCapsule(noMaterial: true)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: - 列表

    /// 搜索框下面的内容（列表 / 空态）—— **和搜索框在同一个 ScrollView 里**
    ///
    /// ⚠️⚠️⚠️ **这里绝对不许再放第二个 searchField**（2026-12-08 真机录屏实证）：
    ///   两个分支各有一份搜索框 ⇒ 结果在「空 / 非空」之间切时 TextField 被**销毁重建**
    ///   ⇒ 键盘被关、字被清空、输入法组合被打断（用户原话：「打字会自动断掉」）⭐⭐⭐
    @ViewBuilder
    private var content: some View {
        // ⚠️⚠️⚠️ **左右留白放在【内容】上，不放 ScrollView 上**（2026-12-06 用户：「下拉的右边方块条不在边缘上」）
        //   ⇒ 放在 ScrollView 上 ⇒ 滚动条被内缩 14pt ⇒ 不贴屏幕边缘 ⭐⭐⭐
        // ⭐⭐⭐ **置顶集合只算一次**（2026-12-15 滑动卡顿优化）：
        //   以前每张卡片 / 每个长按菜单都各自 `pinned`（拆字符串 + 建 Set）⇒ 滚动造行时反复白算 ⭐⭐⭐
        let pin = pinned
        if !store.isLoaded {
            // ⭐ build 1084：统一骨架屏（书源还在读盘时给网格骨架，不再直接显示空态）
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(0..<6, id: \.self) { _ in SkeletonSourceTile() }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        } else if usable.isEmpty {
            EmptyHint(icon: "safari",
                      title: searchApplied.isEmpty ? "还没有可用的书源" : "没匹配到书源",
                      subtitle: searchApplied.isEmpty
                        ? "书源要先在「设置 → 书源」里导入并启用，还要带发现页"
                        : "")
                .padding(.top, 60)
        } else if grid {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(usable.enumerated()), id: \.element.id) { i, s in
                    NavigationLink { zoomDestination(s) } label: { gridCard(s, pin: pin) }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: s.id, in: zoomNS)
                        .contextMenu { pinMenu(s, pin: pin) }
                        .cardAppear(i)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(usable.enumerated()), id: \.element.id) { i, s in
                    NavigationLink { zoomDestination(s) } label: { card(s, pin: pin) }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: s.id, in: zoomNS)
                        .contextMenu { pinMenu(s, pin: pin) }
                        .cardAppear(i)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func pinMenu(_ s: BookSource, pin: Set<String>) -> some View {
        Button {
            togglePin(s.bookSourceUrl)
        } label: {
            Label(pin.contains(s.bookSourceUrl) ? "取消置顶" : "置顶",
                  systemImage: pin.contains(s.bookSourceUrl) ? "pin.slash" : "pin")
        }
        // ⭐⭐⭐ **进源锁自定义**（2026-12-17 用户：「这个锁我要自定义…设置置顶那里」）⭐⭐⭐
        //   锁定：立刻生效（上锁不需要验证）；取消锁定：先过系统验证（防止别人拿到手机直接解锁）⭐⭐⭐
        if lockedSet.contains(s.bookSourceUrl) {
            Button {
                Task {
                    let ok = await AppLockController.shared.authenticate(reason: "取消锁定「\(s.bookSourceName)」")
                    if ok {
                        toggleLock(s.bookSourceUrl)
                        Toast.show("已取消锁定")
                    } else {
                        Toast.show("验证没过，保持锁定")
                    }
                }
            } label: {
                Label("取消锁定", systemImage: "lock.open")
            }
        } else {
            Button {
                toggleLock(s.bookSourceUrl)
                Toast.show("已锁定，进入需验证")
            } label: {
                Label("锁定书源", systemImage: "lock.fill")
            }
        }
    }

    private func togglePin(_ url: String) {
        var set = pinned
        if set.contains(url) { set.remove(url) } else { set.insert(url) }
        pinnedRaw = set.sorted().joined(separator: "\n")
    }

    private func toggleLock(_ url: String) {
        var set = lockedSet
        if set.contains(url) { set.remove(url) } else { set.insert(url) }
        lockedRaw = set.sorted().joined(separator: "\n")
    }

    // MARK: - 卡片（截图那套：彩色方图标 + 名字 + 📌 + 分组/站点行 + 箭头）

    private func card(_ s: BookSource, pin: Set<String>) -> some View {
        HStack(spacing: 12) {
            SourceBadge(source: s, size: 46)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if pin.contains(s.bookSourceUrl) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.accent)
                    }
                }
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.sub.opacity(0.7))
                    Text(groupOf(s))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                    Text(subtitleOf(s))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub.opacity(0.8))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub.opacity(0.5))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        // ⭐⭐⭐ 圆角照截图加大（2026-12-06 用户：「圆角弧度这些跟截图不一致」）：18 → 24 ⭐⭐⭐
        .glassCard(cornerRadius: 24)
        .contentShape(Rectangle())
    }

    private func gridCard(_ s: BookSource, pin: Set<String>) -> some View {
        VStack(spacing: 8) {
            SourceBadge(source: s, size: 46)
            HStack(spacing: 4) {
                Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if pin.contains(s.bookSourceUrl) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                }
            }
            Text(subtitleOf(s))
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .glassCard(cornerRadius: 24)
        .contentShape(Rectangle())
    }

    // MARK: - 小工具

    private func groupOf(_ s: BookSource) -> String {
        let g = s.bookSourceGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        return g.isEmpty ? Self.ungrouped : g
    }

    /// ⭐ build 1088：卡片副标题 —— 普通源显示域名；合并源显示「N 个子源 · 选「平台」切换」
    ///   （合并源 URL 是 qireaderlite-merge://<uuid> ⇒ 显示域名会是一串没意义的 uuid）
    private func subtitleOf(_ s: BookSource) -> String {
        if AggregateSource.isAggregate(s.bookSourceUrl) {
            return "\((s.mergeChildren ?? []).count) 个子源 · 选「平台」切换"
        }
        return hostOf(s)
    }

    private func hostOf(_ s: BookSource) -> String {
        URL(string: s.bookSourceUrl)?.host ?? s.bookSourceUrl
    }
}

/// ⭐⭐⭐⭐⭐ **进源锁门**（2026-12-17 用户：「我想要进源上锁，app锁」+「这个锁我要自定义…长按源弹出的框里加」）⭐⭐⭐⭐⭐
///
/// 规则：
///   ① 这个源被长按菜单锁了（locked）⇒ 进来先过 **Face ID / Touch ID / 锁屏密码**
///     （AppLockController.authenticate，与 App 锁同一条系统降级链；App 锁开关没开也能用，同私密书架）⭐⭐⭐
///   ② 没锁的源 ⇒ 直接进榜单，行为与原来完全一致 ⭐⭐⭐
///   ③ 验证没过 ⇒ ExploreView **根本不渲染**（不实例化 ⇒ 不发请求、榜单内容一帧都不露）⭐⭐⭐
///   ④ 返回发现页再进来 ⇒ 重新验证（视图销毁 ⇒ @State 归零，同私密书架）；
///     进书页详情再返回 ⇒ **不**重复弹（push 盖上来不算离开）；
///     真退后台（lock.locked = true）⇒ 重新上锁，回前台解完 App 锁还要再过这道门 ⭐⭐⭐
///   ⚠️ 不在 onDisappear 里重置：NavigationStack push 详情也会触发 onDisappear，
///     在那儿重置会导致「看一本书返回就要再扫一次脸」⭐⭐⭐
private struct SourceEntryLockView: View {
    let s: BookSource
    /// 这个源是否被锁定（发现页长按卡片 →「锁定书源」；存 discover.locked）
    let locked: Bool
    @ObservedObject private var lock = AppLockController.shared
    @State private var unlocked = false
    @State private var verifying = false
    @State private var failed = false

    var body: some View {
        ZStack {
            PageBackdrop()
            if !locked || unlocked {
                ExploreView(source: s)
            } else {
                lockPanel
            }
        }
        // ⭐⭐⭐ 真退后台才重新上锁（App 锁自己也会盖锁屏；这道门跟着一起锁）⭐⭐⭐
        .onChange(of: lock.locked) { _, locked in
            if locked { unlocked = false; failed = false }
        }
    }

    // MARK: - 验证门（照私密书架那套面板）

    private var lockPanel: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 40))
                .foregroundStyle(Terminal.cyan)
            Text("书源已上锁")
                .font(.system(size: 18, weight: .bold, design: .serif))
                .foregroundStyle(Terminal.ink)
            Text(failed
                 ? "验证没过（设备没设锁屏密码的话，先去系统设置设一个）"
                 : "验证 \(lock.biometryName) 后进入「\(s.bookSourceName)」")
                .font(.system(size: 13))
                .foregroundStyle(Terminal.dim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            if verifying {
                ProgressView()
            } else {
                Button {
                    Task { await verify() }
                } label: {
                    Label(failed ? "重试验证" : "立即验证", systemImage: "faceid")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Terminal.bg)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 11)
                        .terminalGradientButton()
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // ⭐⭐⭐ 一进这页就自动弹系统验证（不用先点一下按钮）⭐⭐⭐
        .task { await verify() }
    }

    private func verify() async {
        guard !unlocked, !verifying else { return }
        verifying = true
        defer { verifying = false }
        let ok = await lock.authenticate(reason: "进入书源「\(s.bookSourceName)」")
        unlocked = ok
        failed = !ok
    }
}

/// 书源卡片（旧版组件，保留给别处引用）
struct SourceCard: View {
    let source: BookSource

    var body: some View {
        HStack(spacing: 12) {
            SourceBadge(source: source, size: 50)

            VStack(alignment: .leading, spacing: 4) {
                Text(source.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(hostOf)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub.opacity(0.85))
                        .lineLimit(1)
                    PillTag(text: "看榜单", color: Theme.accent)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub.opacity(0.5))
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
        .contentShape(Rectangle())
    }

    private var hostOf: String {
        if let h = source.sourceIconURL,
           let host = URL(string: h)?.host { return host }
        return URL(string: source.bookSourceUrl)?.host ?? source.bookSourceName
    }
}
