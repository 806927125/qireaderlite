import SwiftUI

struct RootView: View {
    @State private var tab = 0
    /// ⭐⭐⭐ **全局主题**（壁纸 + 强调色）：改动后靠 `.id(revision)` 整棵重画 ⭐⭐⭐
    @ObservedObject private var appTheme = AppThemeStore.shared
    /// 外壳外观：浅色 / 深色 / 跟随系统（默认跟随系统）
    @AppStorage(ShellAppearance.key) private var shellAppearance: String = ShellAppearance.auto
    /// ⚠️ 这里读到的是**系统**外观（`.preferredColorScheme` 施加在下面的 TabView 上，不影响本层）
    @Environment(\.colorScheme) private var systemScheme

    /// 真正生效的那一套：设置写了就用设置，没写就跟随系统
    private var scheme: ColorScheme { ShellAppearance.scheme(shellAppearance) ?? systemScheme }

    /// ⭐⭐⭐ **顶栏渐隐的起点色**：跟页面背景的【顶部】走
    ///   ⇒ 有壁纸 = 壁纸顶边平均色；没有 = `Terminal.pageTop`（`TerminalBackdrop` 的顶色）⭐⭐⭐
    private var topScrim: Color {
        if let c = appTheme.wallpaperTopColor { return Color(uiColor: c) }
        return Terminal.pageTop
    }

    var body: some View {
        TabView(selection: $tab) {
            // ⭐⭐⭐⭐⭐ **「终端」首页**（2026-11-24 星澜终端换肤）⭐⭐⭐⭐⭐
            //   ⇒ 原型第一屏是「终端」（当前在读 + 继续阅读 + 快捷入口 + 最近阅读）⭐⭐⭐
            //   ⇒ 原来的「书架」列表**完整保留在终端首页下方** ⇒ 不丢任何功能 ⭐⭐⭐
            NavigationStack { BookshelfView() }
                .tabBump(active: tab == 0)
                .tabItem { Label("终端", systemImage: "dot.radiowaves.left.and.right") }
                .tag(0)

            // 栖阅是「书源列表 → 点进去才是某个书源的榜单」两级，
            // 所以发现这一格是 DiscoverView（列书源），不是直接甩榜单列表。
            // ⭐⭐⭐ **发现页的「筛选键」原样保留**（filterBar / filterChip 逻辑一字未动）⭐⭐⭐
            NavigationStack { DiscoverView() }
                .tabBump(active: tab == 1)
                .tabItem { Label("发现", systemImage: "safari") }
                .tag(1)

            NavigationStack { SearchView() }
                .tabBump(active: tab == 2)
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                .tag(2)

            NavigationStack { SettingsView() }
                .tabBump(active: tab == 3)
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(3)
        }
        // ⭐⭐⭐ 切标签用弹簧曲线（2026-12-06 用户：「多加一些动画效果」· 强度「明显」）⭐⭐⭐
        .animation(Motion.spring(), value: tab)
        // ⭐⭐⭐ **TabView 后面垫一层主题底色**（2026-12-06 真机：「过程中四周都是白色」）⭐⭐⭐
        //   ⇒ 标签切换的动效会让内容短暂缩放/半透明 ⇒ 任何露出来的缝都不能是系统白底
        //   ⇒ 这里垫上与 PageBackdrop 同一套的渐变 ⇒ 就算露缝也是深空色，不是白 ⭐⭐⭐
        .background(
            LinearGradient(colors: [Terminal.pageTop, Terminal.pageBottom],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .tint(Theme.accent)
        // ⭐⭐⭐ 全局主题改了 ⇒ 整棵重画（`Theme.accent` 是静态读 UserDefaults 的，不会自己刷新）⭐⭐⭐
        //   ⚠️ 只在【离开主题设置页】时才 bump ⇒ 不会把用户正在拖的色盘重建掉
        .id(appTheme.revision)
        .preferredColorScheme(ShellAppearance.scheme(shellAppearance))
        // ⭐⭐⭐⭐⭐ **导航栏：从上往下【渐隐】**（2026-12-06 用户：「顶部的这个能不能改成这种渐进的效果」）⭐⭐⭐⭐⭐
        //   ⇒ 原来是 `.ultraThinMaterial` ⇒ 一条**硬边**的磨砂带，底边直接切到壁纸/内容（真机截图实证）
        //   ⇒ 现在：上面是不透明的「页面顶部色」，**往下渐隐到透明** ⇒ 底边是虚的，内容从它底下穿过去
        //   ⚠️ 起点色跟页面背景的【顶部】走：有壁纸就取壁纸顶边平均色（`wallpaperTopColor`），
        //     否则浅色壁纸上会冒出一条不搭的色带 ⭐⭐⭐
        //   ⚠️ 前 78% 保持不透明 ⇒ 标题/返回键仍然清楚；只在最底下那一小截淡出 ⭐
        .toolbarBackground(
            LinearGradient(
                stops: [
                    .init(color: topScrim.opacity(0.95), location: 0),
                    .init(color: topScrim.opacity(0.95), location: 0.78),
                    .init(color: topScrim.opacity(0), location: 1),
                ],
                startPoint: .top, endPoint: .bottom),
            for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        // ⭐⭐⭐ `.toolbarColorScheme(scheme)` ⇒ 标题/按钮跟着外观走（深底浅字、浅底深字）⭐⭐⭐
        .toolbarColorScheme(scheme, for: .navigationBar)
        // ⭐⭐⭐ **标签栏【不要】再叠一层 material** ⭐⭐⭐
        //   ⇒ iOS 26 的 `TabView` 标签栏**本身就是系统液态玻璃**（自带高光和描边）⭐⭐⭐
        //   ⇒ 再叠 `.ultraThinMaterial` ⇒ **两个玻璃打架** ⇒ 出来是一坨灰糊（本仓库踩过）⭐⭐⭐
        //   ⇒ 只把配色切到深色，让系统玻璃自己在深空底上工作 ⭐⭐⭐
        .toolbarColorScheme(scheme, for: .tabBar)
    }
}

// MARK: - 书源选择器

/// 搜索/发现页共用：列出启用中的书源
struct SourcePicker: View {
    @EnvironmentObject private var store: SourceStore
    @Binding var selection: String?
    var allowAll = false

    var body: some View {
        Menu {
            if allowAll {
                Button("全部书源") { selection = nil }
            }
            ForEach(store.enabled) { s in
                Button {
                    selection = s.bookSourceUrl
                } label: {
                    if selection == s.bookSourceUrl {
                        Label(s.name, systemImage: "checkmark")
                    } else {
                        Text(s.name)
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
    }
}

// MARK: - 书籍行

struct BookRow: View {
    let book: Book
    var showSource = true

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CoverImage(url: book.cleanCover, width: 76, height: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if !book.kind.isEmpty {
                        PillTag(text: book.kind, color: Theme.tagPurple)
                    }
                    if !book.wordCount.isEmpty {
                        PillTag(text: book.wordCount, color: Theme.tagPink)
                    }
                    if showSource && !book.sourceName.isEmpty {
                        PillTag(text: book.sourceName, color: Theme.tagBlue)
                    }
                }
                if !book.intro.isEmpty {
                    Text(book.intro)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub.opacity(0.85))
                        .lineLimit(2)
                        .lineSpacing(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
        .contentShape(Rectangle())
    }
}

/// 多个书源同时搜时，同一本书的重复结果合并掉
enum BookDedup {
    /// 按 id 去重：List/ForEach 撞 id 会直接闪退，必须在渲染前挡掉
    static func unique(_ books: [Book]) -> [Book] {
        var seen = Set<String>()
        return books.filter { seen.insert($0.id).inserted }
    }

    static func merge(_ books: [Book]) -> [Book] {
        var seen = Set<String>()
        var out: [Book] = []
        for b in books {
            let key = b.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(b)
        }
        return out
    }
}
