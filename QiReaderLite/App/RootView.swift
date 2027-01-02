import SwiftUI
import UIKit

struct RootView: View {
    @State private var tab = 0
    /// ⭐ P4（build 1047）：深链 / 快捷指令 / Spotlight 的路由（切 tab 用）
    @ObservedObject private var router = AppRouter.shared
    /// ⭐⭐⭐ **全局主题**（壁纸 + 强调色）：改动后靠 `.id(revision)` 整棵重画 ⭐⭐⭐
    @ObservedObject private var appTheme = AppThemeStore.shared
    /// 外壳外观：浅色 / 深色 / 跟随系统（默认跟随系统）
    @AppStorage(ShellAppearance.key) private var shellAppearance: String = ShellAppearance.auto
    /// ⚠️ 这里读到的是**系统**外观（`.preferredColorScheme` 施加在下面的 TabView 上，不影响本层）
    @Environment(\.colorScheme) private var systemScheme

    /// 真正生效的那一套：设置写了就用设置，没写就跟随系统
    private var scheme: ColorScheme { ShellAppearance.scheme(shellAppearance) ?? systemScheme }

    var body: some View {
        TabView(selection: $tab) {
            // ⭐⭐⭐⭐⭐ **「终端」首页**（2026-11-24 星澜终端换肤）⭐⭐⭐⭐⭐
            //   ⇒ 原型第一屏是「终端」（当前在读 + 继续阅读 + 快捷入口 + 最近阅读）⭐⭐⭐
            //   ⇒ 原来的「书架」列表**完整保留在终端首页下方** ⇒ 不丢任何功能 ⭐⭐⭐
            NavigationStack { BookshelfView() }
                .tabBump(active: tab == 0)
                .tabItem { tabLabel("终端", "bookshelf", systemImage: "dot.radiowaves.left.and.right") }
                .tag(0)

            // 栖阅是「书源列表 → 点进去才是某个书源的榜单」两级，
            // 所以发现这一格是 DiscoverView（列书源），不是直接甩榜单列表。
            // ⭐⭐⭐ **发现页的「筛选键」原样保留**（filterBar / filterChip 逻辑一字未动）⭐⭐⭐
            NavigationStack { DiscoverView() }
                .tabBump(active: tab == 1)
                .tabItem { tabLabel("发现", "explore", systemImage: "safari") }
                .tag(1)

            NavigationStack { SearchView() }
                .tabBump(active: tab == 2)
                .tabItem { tabLabel("搜索", "search", systemImage: "magnifyingglass") }
                .tag(2)

            // ⭐⭐⭐ **红果短剧**（2026-12-19 用户：「这个是红果的接口，你看下能接入吗，可以的话在导航栏再开一栏」）⭐⭐⭐
            //   ⇒ openhongguo SDK（SPM 钉 0.4.1，匿名设备免登录）⇒ 推荐流 / 搜索 / 选集播放
            NavigationStack { HongguoView() }
                .tabBump(active: tab == 3)
                .tabItem { Label("短剧", systemImage: "play.rectangle") }
                .tag(3)

            NavigationStack { SettingsView() }
                .tabBump(active: tab == 4)
                .tabItem { tabLabel("设置", "settings", systemImage: "gearshape") }
                .tag(4)
        }
        // ⭐⭐⭐ 切标签用弹簧曲线（2026-12-06 用户：「多加一些动画效果」· 强度「明显」）⭐⭐⭐
        .animation(Motion.spring(), value: tab)
        // ⭐ P4（build 1047）：路由要求切 tab（快捷指令 / 深链）
        .onChange(of: router.tab) { _, v in if v != tab { tab = v } }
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
        // ⭐⭐⭐⭐⭐ **顶栏边缘：从【硬边】改成【柔和模糊】**（2026-12-06 用户：「27 就变成这样了，说是要改个 api」）⭐⭐⭐⭐⭐
        //
        // ⚠️⚠️⚠️ **为什么上一版（自定义渐变 toolbarBackground）没用** ⭐⭐⭐
        //   iOS 27 把「顶栏背景色带」**带回来了**，而且系统是在我们的 toolbarBackground **之上**再画
        //   一层滚动边缘效果 ⇒ 自己画的渐变被盖掉 / 与它互相干扰（Apple 明确说自定义 bar 背景
        //   「might overlay or interfere with Liquid Glass or other effects that the system provides,
        //     such as the scroll edge effect」）⇒ 真机上「还是一样」⭐⭐⭐
        //
        // ✅ **正解 = 改系统那个 API**（Apple 开发者论坛 831168 的答案）：
        //   `ScrollEdgeEffectStyle`（Apple 文档原文）：
        //     · `.hard` = 「线性、**近乎不透明**的边界」  ← 就是你截图里那条硬边带子
        //     · `.soft` = 「在固定控件和滚动内容之间形成一道**微妙的模糊边界**」← 你要的渐进
        //   ⇒ `.scrollEdgeEffectStyle(.soft, for: .top)` ⭐⭐⭐
        //
        // ⚠️ `scrollEdgeEffectStyle(_:for:)` 是 **iOS 26+** 的 API（部署目标 26.0，CI 用 Xcode 26.2
        //   / iOS 26 SDK ⇒ 编得到）⭐
        .scrollEdgeEffectStyle(.soft, for: .top)
        // 顶栏自己的背景仍然要「可见」（否则标题后面什么都没有）
        .toolbarBackground(.visible, for: .navigationBar)
        // ⭐⭐⭐ `.toolbarColorScheme(scheme)` ⇒ 标题/按钮跟着外观走（深底浅字、浅底深字）⭐⭐⭐
        .toolbarColorScheme(scheme, for: .navigationBar)
        // ⭐⭐⭐ **标签栏【不要】再叠一层 material** ⭐⭐⭐
        //   ⇒ iOS 26 的 `TabView` 标签栏**本身就是系统液态玻璃**（自带高光和描边）⭐⭐⭐
        //   ⇒ 再叠 `.ultraThinMaterial` ⇒ **两个玻璃打架** ⇒ 出来是一坨灰糊（本仓库踩过）⭐⭐⭐
        //   ⇒ 只把配色切到深色，让系统玻璃自己在深空底上工作 ⭐⭐⭐
        .toolbarColorScheme(scheme, for: .tabBar)
    }

    /// ⭐ build 1093：Tab 图标 —— 栖阅主题包（.qitheme）带了就用它的图（原色），没有就用系统 SF Symbol
    ///   （短剧在主题包里没有对应 ⇒ 永远系统图标）
    @ViewBuilder
    private func tabLabel(_ title: String, _ key: String, systemImage: String) -> some View {
        if let icon = appTheme.tabIcon(for: key) {
            Label {
                Text(title)
            } icon: {
                Image(uiImage: icon).renderingMode(.original)
            }
        } else {
            Label(title, systemImage: systemImage)
        }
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
