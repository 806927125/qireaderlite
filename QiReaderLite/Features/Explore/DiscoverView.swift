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
    /// 分组筛选（「全部 ▾」）
    @State private var group = DiscoverView.all
    /// 列表 / 网格
    @State private var grid = false
    /// 置顶的书源（截图里名字后面那个 📌）
    @AppStorage("discover.pinned") private var pinnedRaw: String = ""
    /// 齿轮 / 加号 ⇒ 书源管理页（导入、启用、分组都在那儿）
    @State private var showSources = false

    static let all = "全部"
    static let ungrouped = "未分组"

    private var pinned: Set<String> {
        Set(pinnedRaw.split(separator: "\n").map(String.init))
    }

    /// 只列「启用 + **真的有**发现页」的源（判据同旧版：去掉空白后还剩东西才算有）
    private var base: [BookSource] {
        store.enabled.filter { s in
            guard let u = s.exploreUrl else { return false }
            return !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        if !search.isEmpty {
            let kw = search.lowercased()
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

            VStack(spacing: 0) {
                topBar
                searchField
                if usable.isEmpty {
                    EmptyHint(icon: "safari",
                              title: search.isEmpty ? "还没有可用的书源" : "没匹配到书源",
                              subtitle: search.isEmpty
                                ? "书源要先在「设置 → 书源」里导入并启用，还要带发现页"
                                : "")
                        .padding(.top, 60)
                    Spacer()
                } else {
                    list
                }
            }
        }
        // ⭐ 自己画顶栏 ⇒ 隐藏系统导航栏（push 出去的页面不受影响）
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showSources) { SourcesView() }
    }

    // MARK: - 顶栏（截图那排按钮）

    private var topBar: some View {
        HStack(spacing: 10) {
            // 齿轮 ⇒ 书源管理
            Button { showSources = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .glassCapsule()
            }
            .buttonStyle(.plain)

            Text("发现")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.ink)

            Spacer(minLength: 0)

            // 右侧胶囊：分组筛选 + 列表/网格 + 加号
            HStack(spacing: 0) {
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
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 8)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }

                Button { grid.toggle() } label: {
                    Image(systemName: grid ? "square.grid.2x2" : "list.bullet")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button { showSources = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .glassCapsule()
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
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
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .glassCapsule()
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: - 列表

    private var list: some View {
        // ⚠️⚠️⚠️ **左右留白放在【内容】上，不放 ScrollView 上**（2026-12-06 用户：「下拉的右边方块条不在边缘上」）
        //   ⇒ 放在 ScrollView 上 ⇒ 滚动条被内缩 14pt ⇒ 不贴屏幕边缘 ⭐⭐⭐
        ScrollView {
            if grid {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                    GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(usable) { s in
                        NavigationLink { ExploreView(source: s) } label: { gridCard(s) }
                            .buttonStyle(.plain)
                            .contextMenu { pinMenu(s) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(usable) { s in
                        NavigationLink { ExploreView(source: s) } label: { card(s) }
                            .buttonStyle(.plain)
                            .contextMenu { pinMenu(s) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        // ⚠️ 这里【不再】加 .padding(.horizontal) ⇒ 滚动条贴屏幕边缘 ⭐⭐⭐
    }

    @ViewBuilder
    private func pinMenu(_ s: BookSource) -> some View {
        Button {
            togglePin(s.bookSourceUrl)
        } label: {
            Label(pinned.contains(s.bookSourceUrl) ? "取消置顶" : "置顶",
                  systemImage: pinned.contains(s.bookSourceUrl) ? "pin.slash" : "pin")
        }
    }

    private func togglePin(_ url: String) {
        var set = pinned
        if set.contains(url) { set.remove(url) } else { set.insert(url) }
        pinnedRaw = set.sorted().joined(separator: "\n")
    }

    // MARK: - 卡片（截图那套：彩色方图标 + 名字 + 📌 + 分组/站点行 + 箭头）

    private func card(_ s: BookSource) -> some View {
        HStack(spacing: 12) {
            SourceBadge(source: s, size: 46)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if pinned.contains(s.bookSourceUrl) {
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
                    Text(hostOf(s))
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

    private func gridCard(_ s: BookSource) -> some View {
        VStack(spacing: 8) {
            SourceBadge(source: s, size: 46)
            HStack(spacing: 4) {
                Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if pinned.contains(s.bookSourceUrl) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                }
            }
            Text(hostOf(s))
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

    private func hostOf(_ s: BookSource) -> String {
        URL(string: s.bookSourceUrl)?.host ?? s.bookSourceUrl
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
