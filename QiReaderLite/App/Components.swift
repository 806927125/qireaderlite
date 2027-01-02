import SwiftUI

// MARK: - 栖阅风格的玻璃体系
//
// 参照栖阅 2027.01.01 真机截图还原：
//   · 页面底色是**浅蓝白**，不是纯白，也不是灰色
//   · 卡片是**半透明白玻璃**，能透出底下的背景
//   · 描边有一道很淡的高光（顶部亮、底部暗）
//   · 分类/字数这类元信息是**彩色胶囊**，不是灰色小字
//   · 顶栏按钮是**圆形玻璃**，右上是胶囊形控件组
//
// ⚠️ 背景插画是栖阅的美术资产，**不能直接打包**（盗用素材）。
//    这里用 GlassBackdrop 的半透明符号点缀替代观感，素材另换开源图。

extension Theme {
    /// 页面底色：纵向渐变（深色 = 深空平涂；浅色 = 初版那套浅蓝白 #DAE5F6 → #F2F6FB）
    static let pageTop = Terminal.pageTop
    static let pageBottom = Terminal.pageBottom
    /// 标签配色（终端的胶囊是多色的：青/紫/粉）
    static let tagPurple = Terminal.violet
    static let tagGreen = Terminal.cyan
    static let tagOrange = Terminal.pink
    static let tagBlue = Terminal.cyan
}

// MARK: - 页面底

/// 栖阅每个页面底下都有那层淡插画 + 浅蓝白底。
/// 插画用 GlassBackdrop（半透明符号）替代，底色改成蓝白渐变。
///
/// ⚠️ 这一层不只是好看 —— 它是玻璃的**折射对象**。
///    底下越接近纯色，glassEffect 的折射和高光越看不出来（就是一块灰白板）。
///    栖阅那种高饱和插画正是为此存在的，所以这里加了彩色光斑来给玻璃"咬东西"。
struct PageBackdrop: View {
    /// ⭐⭐⭐ **盯住全局主题**（2026-12-06）：壁纸换了**立刻**换底，不用等离开设置页 ⭐⭐⭐
    ///   （以前要靠 RootView 的 `.id(revision)` 整棵重画 ⇒ 现在壁纸自己会刷新）
    @ObservedObject private var appTheme = AppThemeStore.shared
    /// ⭐ build 1093：深色档可以用单独的遮罩强度（.qitheme 主题包深浅两档透明度不同）
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // ⭐⭐⭐⭐⭐ **全局主题：用户自定义了壁纸就用壁纸**（2026-12-05）⭐⭐⭐⭐⭐
        //   ⚠️ 壁纸上要盖一层很淡的纸色 ⇒ 玻璃卡片上的字才看得清 ⭐⭐⭐
        if let wp = appTheme.wallpaper {
            // ⚠️⚠️⚠️ **2026-12-06 真机实证的大坑**（用户：「所有页面的顶栏都有显示 bug 了」）⭐⭐⭐⭐⭐
            //   原来写的是 `Image(...).resizable().scaledToFill().ignoresSafeArea()`
            //   ⇒ `scaledToFill` 会**比屏幕还大**（按比例铺满会溢出）
            //   ⇒ 它的 frame 被父容器当成**布局尺寸** ⇒ **整页的安全区被吃掉**
            //   ⇒ 页面内容顶到屏幕最上沿、导航栏被挤下去 ⇒ **所有页面**顶栏都被状态栏盖住 ⭐⭐⭐
            //   ⇒ 正解：**GeometryReader 定尺寸 + clipped**（布局尺寸由 GeometryReader 决定，不由图片决定）⭐⭐⭐
            ZStack {
                GeometryReader { geo in
                    Image(uiImage: wp)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                .ignoresSafeArea()

                // 壁纸上盖一层很淡的纸色 ⇒ 玻璃卡片上的字才看得清
                // ⭐ build 1092：遮罩强度用户可调（默认 0.28 = 旧版写死值）
                // ⭐ build 1093：深色档可单独一档（.qitheme 的 darkBackgroundImageOpacity）
                Terminal.pageBottom.opacity(appTheme.mask(dark: scheme == .dark))
                    .ignoresSafeArea()
            }
            .allowsHitTesting(false)
        } else {
            // ⭐⭐⭐⭐⭐ **默认「星澜终端」深空背景**（2026-11-24）⭐⭐⭐⭐⭐
            //   ⇒ 深空底 + 星点 + 三个漂移光球（原型）⭐⭐⭐
            //   ⇒ ⚠️ 光斑**一律径向渐变、绝不 `.blur()`** ⇒ 零模糊成本 ⇒ 不会触发
            //      「scene-update watchdog」那个真机死机坑 ⭐⭐⭐
            TerminalBackdrop()
        }
    }
}

// MARK: - 玻璃卡片

struct GlassCard: ViewModifier {
    /// ⭐⭐⭐ 浅色底上「通透玻璃」等于没有卡片 ⇒ 白纱要一个下限 ⭐⭐⭐
    @Environment(\.colorScheme) private var scheme
    /// ⭐⭐⭐⭐⭐ **用户调的玻璃通透度**（2026-12-06 用户：「玻璃通透度不够」）⭐⭐⭐⭐⭐
    ///   ⇒ 滑块拉到底（几乎不要白纱）时，浅色底也换成 **`.clear`（真通透）**
    ///     否则 `.regular` 自带磨砂底 ⇒ 滑块调到 0 看着还是一块乳白板 ⭐⭐⭐
    @Environment(\.glassTint) private var glassTint
    var cornerRadius: CGFloat = 18
    var strong = false
    /// 档位：大卡片默认走 **`.clear`（通透）**。
    ///
    /// ⚠️ 为什么卡片跟阅读器面板分开：
    ///    · 卡片是**大面积**，压在彩色光斑上 → 要能透出底下的插画，才像"悬浮的玻璃"
    ///    · 阅读器面板是**正文后面** → 要磨砂底，字才看得清（那边直接用 `liquidGlass`，默认 `.regular`）
    ///    以前两边都 `.regular` → 卡片成了一块乳白板子（用户：「整块玻璃透明度不够」）
    var variant: GlassVariant = .clear

    func body(content: Content) -> some View {
        // ⚠️ 这里**必须**委托给 LiquidGlass，不要自己叠半透明白。
        //    LiquidGlass 内部已经处理好了两条路：
        //      · iOS 26+ → 系统 .glassEffect()（真折射 / 动态高光 / 自适应阴影）
        //      · 手搓四层（.ultraThinMaterial 真实模糊 + 镜面描边 + 双阴影）——
        //        部署目标已 iOS 26，这档只是老 SDK 兜底
        //    而且系统 glass 自带高光和描边，**再叠 background / overlay / shadow 会打架**，
        //    叠出来的效果是"半透明白卡片"，不是液态玻璃 —— 这坑我踩过一次。
        // ⭐⭐⭐ 玻璃里透出的环境色收进主题层（深色很薄 / 浅色更实）⭐⭐⭐
        let light = scheme == .light
        content.liquidGlass(
            cornerRadius: cornerRadius,
            tint: strong
                ? [Terminal.cardTintStrong, Terminal.cardTintStrong2]
                : [Terminal.cardTint, Terminal.cardTint2],
            strength: strong ? 1.15 : 1.0,
            // ⭐⭐⭐⭐⭐ **浅色底上换档：`.clear` → `.regular`**（build388 用户：「浅色不凸显液态玻璃」）⭐⭐⭐⭐⭐
            //   · 深色底用 `.clear`：`.regular` 自带不透明磨砂底 ⇒ 深空底上糊成一块乳白板（本仓库踩过）
            //   · 浅色底反过来：`.clear` 没有磨砂底，只能靠我们自己那层白纱硬撑 ⇒ 浅底上白纱叠白底
            //     = 一块平的白板，**没有折射、没有高光、没有自适应阴影** ⇒ 完全不像玻璃
            //   · `.regular` 会**采样背后内容**做磨砂 + 自适应 tint + 系统阴影 ⇒ 浅底上才是真玻璃 ⭐⭐⭐
            // ⭐⭐⭐ 浅色底：默认 `.regular`（有磨砂底才像玻璃）；
            //   但**用户把通透度拉到最低时换 `.clear`** ⇒ 真的能透出底下的壁纸 ⭐⭐⭐
            variant: light ? (glassTint < 0.08 ? .clear : .regular) : variant,
            // 深色底：大卡片不设白纱下限 —— 它就是要能一路透到底（透出底下的彩色光斑）
            // 浅色底：`.regular` 自己有磨砂底，白纱只补一点点通透感就够
            //   ⚠️ 下限本身也会被 LiquidGlass 按滑块再压一次（滑块 0 ⇒ 只剩 0.02）⭐⭐⭐
            minVeil: light ? 0.16 : 0
        )
    }
}

extension View {
    /// 栖阅那种半透明毛玻璃卡片
    func glassCard(cornerRadius: CGFloat = 18, strong: Bool = false,
                   variant: GlassVariant = .clear) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, strong: strong, variant: variant))
    }
}

// MARK: - 胶囊标签

/// 栖阅的书源分类 / 字数 / 评分都是这种彩色描边胶囊。
struct PillTag: View {
    let text: String
    var color: Color = Theme.accent
    var filled = false

    var body: some View {
        Text(text)
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            // ⚠️ 卡片本身就是玻璃了，标签再来一层半透明白会把玻璃糊掉，
            //    玻璃的折射/高光就没了。改成纯色调（低透明度的彩色块）。
            .background(
                Capsule().fill(filled ? color.opacity(0.22) : color.opacity(0.12))
            )
    }
}

// MARK: - 顶栏控件

/// 顶栏左侧那种圆形玻璃按钮（返回 / 设置 / 编辑）
struct GlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 40
    var action: (() -> Void)?

    var body: some View {
        Button {
            action?()
        } label: {
            Image(systemName: systemName)
                .font(.title3)
                .foregroundStyle(Theme.ink)
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .glassCircle()
    }
}

/// 顶栏右侧的胶囊形控件组容器
struct GlassCapsule<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        // 同 GlassCard：委托给 LiquidGlass，别自己叠半透明白
        HStack(spacing: 0) { content() }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .liquidGlass(cornerRadius: 999, strength: 1.1)
    }
}

/// 栖阅页面顶部那个超大标题（书库 / 设置）
struct BigTitle: View {
    let text: String
    var subtitle: String?

    /// Swift 的成员初始化器第一个参数是带标签的（`BigTitle(text:)`）。
    /// 页面标题是唯一用途，直接给个无标签版本，省得每个调用点都写 `text:`。
    init(_ text: String, subtitle: String? = nil) {
        self.text = text
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // ⭐⭐⭐ **衬线大字**（原型用 Noto Serif SC ⇒ iOS 没有 ⇒ 用系统 `.serif` 设计字型）
            //   ⇒ `.system(design: .serif)` 在中文下会落到系统的宋体/新宋体 ⇒ 观感接近 ⭐⭐⭐
            Text(text)
                .font(.system(size: 28, weight: .bold, design: .serif))
                .foregroundStyle(Theme.ink)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.sub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 书架卡片（照栖阅截图 4 还原）

struct ShelfCard: View {
    let item: LibraryItem
    /// ⭐⭐⭐ 封面位置盒（书架直开正文的开书动画起点；写盒子不触发重算 ⇒ 滚动零开销）⭐⭐⭐
    var coverBox: CoverFrameBox? = nil

    /// ⭐⭐⭐ **真进度**（2026-12-16 用户：「书架上的书阅读进度不会动」）：
    ///   以前这里写死 0 ⇒ 读多久都不动。现在用 readingProgress（有总章数才算比例）⭐⭐⭐
    private var progress: Double { item.readingProgress }

    private var progressText: String {
        if item.finished { return "读完" }
        if item.hasStartedReading {
            let ch = "第\(item.lastChapterIndex + 1)章"
            if item.knownChapterCount != nil {
                return ch + " · \(Int((progress * 100).rounded()))%"
            }
            return ch
        }
        return "未开始"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CoverImage(url: item.book.cleanCover, width: 92, height: 124)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { coverBox?.frame = geo.frame(in: .global) }
                            .onChange(of: geo.frame(in: .global)) { _, f in coverBox?.frame = f }
                    }
                )

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Text(item.book.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    // ⭐⭐⭐ **追更徽章**（2026-12-16）：检查到的新章节还没看 ⇒ 亮出来；打开书即消 ⭐⭐⭐
                    if item.pendingUpdates > 0 {
                        PillTag(text: "\(item.pendingUpdates) 章新", color: Theme.tagOrange, filled: true)
                    }
                    PillTag(text: progressText, color: Theme.accent, filled: true)
                }

                if !item.book.author.isEmpty {
                    Text(item.book.author)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }

                if !item.book.lastChapter.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                        Text(item.book.lastChapter)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                    }
                }

                // 元信息胶囊：分类 / 字数 / 状态
                HStack(spacing: 6) {
                    if !item.book.kind.isEmpty {
                        PillTag(text: item.book.kind, color: Theme.tagPurple)
                    }
                    if !item.book.wordCount.isEmpty {
                        PillTag(text: item.book.wordCount, color: Theme.tagPink)
                    }
                    if item.finished {
                        PillTag(text: "已完结", color: Theme.tagBlue)
                    }
                    Spacer(minLength: 0)
                }

                // 底部细进度条
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Terminal.glass2)
                        Capsule().fill(Theme.accent)
                            .frame(width: max(3, geo.size.width * progress))
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }
}

extension Theme {
    /// ⭐⭐⭐ 标签配色现在住在 `Terminal`（主题层）⇒ 换肤只改那一处 ⭐⭐⭐
    static let tagPink = Terminal.tagPink
}

// MARK: - 书源彩色图标

/// 栖阅每个书源前面那个彩色圆角方块（截图 2）：
/// 首字或 emoji 做主体，颜色按书源名稳定散列 —— 同一个源每次打开颜色一样。
struct SourceBadge: View {
    let name: String
    let isOn: Bool
    var size: CGFloat = 46

    /// ⚠️ 不要直接存 BookSource：它有三十多个字段，成员初始化器必须全给，
    ///    想"造一个空的"很别扭。这里只取需要的两个值。
    init(source: BookSource, size: CGFloat = 46) {
        self.name = source.bookSourceName
        self.isOn = source.enabled
        self.size = size
    }

    init(name: String, isOn: Bool = true, size: CGFloat = 46) {
        self.name = name
        self.isOn = isOn
        self.size = size
    }

    /// ⭐⭐⭐ 调色板住在 `Terminal`（主题层）⇒ 换肤只改那一处 ⭐⭐⭐
    private static let palette: [Color] = Terminal.sourcePalette

    private var tint: Color {
        let h = abs(name.hashValue)
        return Self.palette[h % Self.palette.count]
    }

    /// 书源名里如果有 emoji 就用它当图标（栖阅那个 🍅 / 🏰 就是这么来的）
    private var glyph: String {
        for ch in name {
            if let scalar = ch.unicodeScalars.first,
               scalar.value > 0x1F000 || (scalar.value >= 0x2600 && scalar.value <= 0x27BF) {
                return String(ch)
            }
        }
        return String(name.prefix(1)).isEmpty ? "书" : String(name.prefix(1))
    }

    var body: some View {
        Text(glyph)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(isOn ? Color.white : Theme.sub.opacity(0.5))
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(isOn ? tint : Theme.sub.opacity(0.18))
            )
    }
}
