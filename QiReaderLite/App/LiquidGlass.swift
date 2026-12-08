import SwiftUI

/// 液态玻璃（Liquid Glass）质感。
///
/// 两条路，自动选：
///   · iOS 26+ 且用 Xcode 26+ 编译 → **系统 `glassEffect()`**（真·液态玻璃：透镜折射、陀螺仪高光、动态阴影）
///   · 其余情况 → 手搓版（四层玻璃感，视觉上 90% 还原）
///
/// ── 为什么必须有 `#if compiler(>=6.2)` ──
/// `if #available(iOS 26.0, *)` **挡不住编译期不存在的 API**。
/// 用老 SDK（Xcode 16.x / iOS 18.5）编译时，编译器照样会编译那个分支，
/// 然后报 `no member 'glassEffect'` / `cannot find 'Glass' in scope`。
/// `#if compiler(...)` 才是编译期开关 —— Xcode 26 = Swift 6.2。
///
/// ── CI 报 glassEffect 相关的错怎么办 ──
/// 把下面 `USE_SYSTEM_GLASS` 改成 `false` 立刻回退到手搓版，不影响其它功能。
/// 改完推一次，CI 会重编。
///
/// ── 手搓版为什么还留着 ──
/// 部署目标已经提到 **iOS 26**（2026-10-19 用户要求「给我走 26」），
/// 所以手搓版在 iOS 上**永远走不到**。留着只是因为
/// `#if compiler(>=6.2)` 之外的编译器（Xcode 16 及更早）还需要它兜底，
/// 免得老 SDK 直接编不过。
private let USE_SYSTEM_GLASS = true

/// ⭐⭐⭐ **玻璃模式：系统玻璃 / 轻量玻璃**（2026-10-24 真机崩溃日志实证）
///
/// ⚠️ 系统 `glassEffect` 要**采样背后的内容**（backdrop）⇒ 代价：
///   ① 每个玻璃视图一次采样 + 折射 + 阴影合成
///   ② 背景越复杂越贵（我们的背景有 6 个光斑）
///   ⇒ iOS 27（Beta）上，**页面弹出的那一瞬间**就可能超过 10 秒
///   ⇒ 真机崩溃日志：`scene-update watchdog`（推页面 > 10 秒）⇒ **app 死机**⭐⭐⭐
///
/// ⇒ 「轻量玻璃」= **手搓版**（几层半透明 + 描边，**零采样、零合成**）⇒ 快一个数量级
/// ⇒ ⚠️ iOS 27+ **默认轻量**（那正是出问题的版本）；iOS 26 保持系统玻璃（好看且不卡）
/// ⇒ 开关在「引擎日志」面板里 ⇒ 一键切
enum GlassMode {
    static let key = "qr.glass.light"
    /// 是否用轻量玻璃
    static var isLight: Bool {
        if UserDefaults.standard.object(forKey: key) != nil {
            return UserDefaults.standard.bool(forKey: key)
        }
        // ⭐ 用运行时判断（不用 `#available(iOS 27)` ⇒ 老 SDK 也能编）
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }
    static func setLight(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: key)
    }
}

// MARK: - 玻璃填充 / 描边（手搓版专用）

private struct GlassFill: View {
    var tint: [Color]
    var strength: Double
    /// 白纱层浓度（0 最透）—— 跟系统玻璃一个语义
    var veil: Double = 0
    /// ⭐⭐⭐⭐⭐ **不要 Material**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐⭐⭐
    ///   Material 会对**一直在动的背景**反复重采样（我们背景有 3 个持续动的光球）
    ///   ⇒ 文字输入那一层被反复重建 ⇒ **输入法的「组合中」被打断** ⇒ 字打一半被清掉 ⭐⭐⭐
    ///   ⇒ 放文字输入的玻璃用它：换成一层普通半透明底（少了磨砂，观感几乎一样）⭐⭐⭐
    var noMaterial: Bool = false

    var body: some View {
        ZStack {
            // ⚠️⚠️⚠️ **Material 绝不能出现在文字输入框底下**（2026-12-07 真机：打字会断）⭐⭐⭐
            if noMaterial {
                Rectangle().fill(Color.black.opacity(0.12))
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
            LinearGradient(colors: [.white.opacity(0.26 * strength),
                                    .white.opacity(0.05 * strength),
                                    .black.opacity(0.05 * strength)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: tint, startPoint: .topLeading, endPoint: .bottomTrailing)
            // 白纱在最上层（手搓版没有系统玻璃可采样，只能直接盖）
            Rectangle().fill(Color.white.opacity(veil))
        }
    }
}

private struct GlassRim: View {
    var cornerRadius: CGFloat
    var strength: Double
    /// ⭐⭐⭐ **异形（上窄下宽）** —— 柴阅阅读页底栏的形状 ⇒ 描边要跟外形一致 ⭐⭐⭐
    var unevenTop: CGFloat? = nil
    var unevenBottom: CGFloat? = nil
    /// ⭐⭐⭐⭐⭐ **底边铺到屏底** ⇒ 底角半径 0 ⇒ **没有底边高光线**（不横切内容行）⭐⭐⭐⭐⭐
    var bleedBottom: Bool = false

    // ⚠️ **必须有 `@ViewBuilder`**：下面的 if/else 各支是**不同的具体类型**（两种 Shape）
    //   ⇒ 没有它 ⇒ `some View` 推不出来 ⇒ CI 编译错 ⭐⭐⭐⭐⭐
    @ViewBuilder
    var body: some View {
        // 镜面描边：左上最亮，这是玻璃感的关键一笔
        // ⚠️⚠️ **不能用 `AnyShape`** ⇒ 它只保证 `Shape` ⇒ **没有 `strokeBorder`** ⇒ 编译不过 ⭐⭐⭐
        //   ⇒ 所以这里用 @ViewBuilder **分别画两种形状**（具体类型才有 strokeBorder）⭐⭐⭐
        let gradient = LinearGradient(
            colors: [.white.opacity(0.62 * strength),
                     .white.opacity(0.10 * strength),
                     .white.opacity(0.30 * strength)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        if bleedBottom {
            UnevenRoundedRectangle(
                topLeadingRadius: cornerRadius, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: cornerRadius,
                style: .continuous)
                .strokeBorder(gradient, lineWidth: 1)
        } else if let top = unevenTop, let bottom = unevenBottom {
            UnevenRoundedRectangle(
                topLeadingRadius: top, bottomLeadingRadius: bottom,
                bottomTrailingRadius: bottom, topTrailingRadius: top,
                style: .continuous)
                .strokeBorder(gradient, lineWidth: 1)
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(gradient, lineWidth: 1)
        }
    }
}

/// ⭐⭐⭐⭐⭐ **底边铺到屏底的系统玻璃**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐
///
/// ⚠️ **单独一个 View 的原因**：它比普通玻璃多一个 `.ignoresSafeArea` ⇒ **类型不同**
///   ⇒ 若把它直接塞进 `systemGlass` 的 if/else 链 ⇒ `some View` 推不出来 ⇒ CI 编译错 ⭐⭐⭐⭐⭐
///   ⇒ 包成独立 View 后，两支都是「某个具体 View」⇒ 类型一致 ⭐⭐⭐⭐⭐
private struct BleedBottomGlass<Content: View>: View {
    let content: Content
    let glass: Glass
    let veil: Color
    let cornerRadius: CGFloat

    var body: some View {
        // 底部圆角半径 **0** ⇒ 没有底边高光线 ⇒ 不会横切内容行 ⭐⭐⭐
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: cornerRadius, bottomLeadingRadius: 0,
            bottomTrailingRadius: 0, topTrailingRadius: cornerRadius,
            style: .continuous)
        content.glassEffect(glass, in: shape)
            .background(veil, in: shape)
            .ignoresSafeArea(.container, edges: .bottom)
    }
}

/// ⭐⭐⭐ **内层描边**（镜面细线）—— 单独一个 View，**因为 `AnyShape` 没有 `strokeBorder`** ⭐⭐⭐
private struct GlassInnerStroke: View {
    var cornerRadius: CGFloat
    var unevenTop: CGFloat?
    var unevenBottom: CGFloat?
    var strength: Double
    /// ⭐⭐⭐⭐⭐ **底边铺到屏底** ⇒ 底角半径 0（跟外层 rim 一致）⭐⭐⭐⭐⭐
    var bleedBottom: Bool = false

    // ⚠️ **必须有 `@ViewBuilder`**：if/else 各支是不同具体类型 ⇒ 没有它编不过 ⭐⭐⭐⭐⭐
    @ViewBuilder
    var body: some View {
        let gradient = LinearGradient(
            colors: [.white.opacity(0.10 * strength),
                     .white.opacity(0.04 * strength),
                     .white.opacity(0.08 * strength)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        if bleedBottom {
            UnevenRoundedRectangle(
                topLeadingRadius: max(cornerRadius - 1, 1), bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: max(cornerRadius - 1, 1),
                style: .continuous)
                .strokeBorder(gradient, lineWidth: 1)
        } else if let top = unevenTop, let bottom = unevenBottom {
            UnevenRoundedRectangle(
                topLeadingRadius: max(top - 1, 1), bottomLeadingRadius: max(bottom - 1, 1),
                bottomTrailingRadius: max(bottom - 1, 1), topTrailingRadius: max(top - 1, 1),
                style: .continuous)
                .strokeBorder(gradient, lineWidth: 1)
        } else {
            RoundedRectangle(cornerRadius: max(cornerRadius - 1, 1), style: .continuous)
                .strokeBorder(gradient, lineWidth: 1)
        }
    }
}

// MARK: - 玻璃档位

/// 玻璃的两档观感。**这是 iOS 26 能换的一档。**
///
/// iOS 26 的 `Glass` 只有三个静态成员：`.regular` / `.clear` / `.identity`。
/// `.identity` 是没有效果，等于不用；真正有意义的切换就是 `.regular` ⇄ `.clear`。
///
/// - `.regular`：自带**不透明磨砂底**，而且会**自适应**（自动判断背景明暗、
///   调整 tint 和动态范围来保证上面的字看得清）。正文压在后面也看得清 → 给**阅读器面板**。
/// - `.clear`：**没有磨砂底，也没有自适应**，只有折射和高光，永久通透。
///   Apple 明确说：clear **必须配一层 dimming layer** 才够清晰 → 给**大面积卡片**。
///
/// ⚠️ 用户反馈：「整块玻璃透明度不够」——
///    原因是**所有**表面都用 `.regular`，卡片也用磨砂底 → 一块乳白板子，
///    后面什么都透不出来（`Glass.regular` 的底材才是主因，不是 tint 深浅）。
///    所以不是「把 tint 调小」能解决的，是**档位用错了**。
enum GlassVariant: Equatable {
    /// 默认：磨砂 + 自适应。字最清楚，用在正文后面。
    case regular
    /// 高透明：纯折射 + 高光。透出背景，用在大面积卡片（配白纱层）。
    case clear
}

// MARK: - 修饰器

struct LiquidGlass: ViewModifier {
    /// 玻璃上**白纱层**的浓度（0 = 纯玻璃，0.85 = 乳白）—— environment 注入，用户可调
    @Environment(\.glassTint) private var glassTint
    var cornerRadius: CGFloat = 20
    /// 玻璃里透出的环境色（栖阅那种淡蓝/淡紫）—— 只给手搓版用
    var tint: [Color] = [.white.opacity(0.22), .white.opacity(0.08)]
    var strength: Double = 1.0
    /// 圆形（顶栏返回键那种）
    var isCircle: Bool = false
    /// 档位：`.regular`（磨砂，字清楚）/ `.clear`（通透，透背景）
    var variant: GlassVariant = .regular
    /// 白纱的**下限** —— 有些表面不能太透：
    ///   · 阅读器设置面板是**盖在正文上面**的，白纱太低 → 后面的章节字会透出来跟面板字打架
    ///   · 顶栏胶囊/返回键太小，太透就没轮廓了
    ///   · 大面积卡片不需要下限（它就是想透出底下的插画）
    var minVeil: Double = 0
    /// ⭐⭐⭐⭐⭐ **这一层不许有 Material**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐⭐⭐
    ///   ⇒ 文字输入框（搜索框）所在的玻璃必须传 true ⇒ 手搓版改成普通半透明底
    ///   ⇒ iOS 26 的系统玻璃不受影响（它本来就没有 Material）⭐⭐⭐
    var noMaterial: Bool = false
    /// ⭐⭐⭐⭐⭐ **异形玻璃（上窄 / 下宽）** —— 柴阅的阅读页底栏就是这个形状 ⭐⭐⭐⭐⭐
    ///   （`UnevenRoundedRectangle`：上左右 32 / 下左右 45 ⇒ 视觉上「托住」内容）⭐⭐⭐
    ///   ⇒ 不给就是普通圆角矩形（**老行为不变**）⭐⭐⭐
    var unevenTop: CGFloat? = nil
    var unevenBottom: CGFloat? = nil
    /// ⭐⭐⭐⭐⭐ **玻璃底边【一直铺到物理屏底】**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐
    ///   ⇒ 症状：书源详情面板的玻璃底边（那条高光）**横切在「分享」行中间**，
    ///     下面还漏出【底部安全区】一条深色带 ⇒ 用户原话：「ui 下面那个显示 bug」⭐⭐⭐
    ///   ⇒ 根因（像素实测）：玻璃底边停在屏幕 **95.68%**（= 底部安全区上沿），
    ///     而**柴阅那边是一路铺到屏底**的（实测无此横线）⇒ 差的就是这 34pt ⭐⭐⭐⭐⭐
    ///   ⇒ ⚠️ **光加 `.ignoresSafeArea` 没用**（build351 实锤：亮线位置一模一样）：
    ///     它只改**布局**，玻璃形状仍按被修饰视图的 frame 画 ⇒ 底边原地不动 ⭐⭐⭐⭐⭐
    ///   ⇒ 正解：**玻璃形状自己**改成「底边不收角 + 往下延伸」，
    ///     并让**玻璃背景层** `ignoresSafeArea` ⇒ 底边落到物理屏底 ⇒ 与柴阅一致 ⭐⭐⭐⭐⭐
    var bleedBottom: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        // ⭐⭐⭐ **iOS 27（Beta）默认走轻量玻璃**（系统玻璃在 27 上采样背景太贵 ⇒ 弹出即卡）
        if USE_SYSTEM_GLASS && !GlassMode.isLight {
            if #available(iOS 26.0, *) {
                systemGlass(content)
            } else {
                legacyGlass(content)
            }
        } else {
            legacyGlass(content)
        }
        #else
        legacyGlass(content)
        #endif
    }

    #if compiler(>=6.2)
    /// 系统液态玻璃。
    ///
    /// ⚠️ 系统的 glass 自带折射 / 高光 / 自适应阴影 / 前景文字增强对比度，
    ///    所以这里**不要**再叠 background / clipShape / overlay(描边) —— 叠了反而打架。
    /// ⚠️ 官方明确说：玻璃视图上**不要**用 `.clipShape()`。
    /// ⚠️ 官方最佳实践：glassEffect 放在修饰链**最后**。
    @available(iOS 26.0, *)
    @ViewBuilder
    private func systemGlass(_ content: Content) -> some View {
        // ⚠️ **必须有 `@ViewBuilder`**：下面的 if/else 链各支类型不同（普通玻璃 vs BleedBottomGlass）⭐⭐⭐⭐⭐
        // ⚠️ 这里**不**用 `Glass.tint()` 来控不透明度。
        //
        //    Apple 官方（WWDC25 "Meet Liquid Glass"）说得很清楚：
        //      · tint 是「根据内容亮度生成一系列色调」的**色彩映射**，不是不透明度旋钮
        //      · 系统还会**为了保证可读性自己反向调节 tint 的量**
        //        （"The amount of tint and the dynamic range shift to always
        //          ensure buttons remain legible"）
        //    → 拿 tint 的 alpha 当滑块，系统把设定稀释掉 =「调了跟没调一样」（实测）。
        //
        //    官方给 `.clear` 开的药方是：**配一层 dimming layer**
        //    （"it needs a dimming layer to darken the underlying content"）。
        //    那层白纱是**我们自己画的**，alpha 就是我们说了算 → 滑块才真的有用。
        //
        // 层次（从后到前）：白纱 → 玻璃 → 内容
        //   白纱垫在玻璃**下面** → 玻璃采样到的是「被白纱压过」的背景，
        //   玻璃自己的高光/折射还在，但整体变白变实。
        let g: Glass = variant == .clear ? Glass.clear : Glass.regular
        // ⭐⭐⭐⭐⭐ **白纱下限不许把滑块架空**（2026-12-06 用户：「玻璃通透度不够」）⭐⭐⭐⭐⭐
        //   ⚠️ 原来写死 `max(glassTint, minVeil)` ⇒ 滑块调到 0 时，各处写死的下限
        //     （卡片浅色 0.16 / 胶囊 0.10 / 面板 0.10）照样盖一层白纱 ⇒ **怎么调都不透** ⭐⭐⭐
        //   ⇒ 现在：滑块调低时**下限跟着一起降**（只留 0.02 保住轮廓）⇒ 滑块真的有用 ⭐⭐⭐
        let floor = min(minVeil, max(0.02, glassTint))
        let veil = Color.white.opacity(max(glassTint, floor))
        if isCircle {
            content.glassEffect(g, in: .circle)
                .background(veil, in: Circle())
        } else if bleedBottom {
            // ⭐⭐⭐⭐⭐ **底边铺到物理屏底**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐
            //   ⇒ 底部圆角半径 **0** ⇒ 玻璃**没有底边高光线** ⇒ 不会横切内容行 ⭐⭐⭐
            //   ⇒ 背景层自己 ignoresSafeArea ⇒ 玻璃一路铺到屏底 ⇒ 与柴阅一致 ⭐⭐⭐⭐⭐
            // ⚠️ 这一支必须**单独包一个 View**：它比别的支多一个 `.ignoresSafeArea`
            //   ⇒ 类型不同 ⇒ 直接放进 if/else 链 ⇒ `some View` 推不出来 ⇒ CI 编译错 ⭐⭐⭐⭐⭐
            BleedBottomGlass(content: content, glass: g, veil: veil, cornerRadius: cornerRadius)
        } else if let top = unevenTop, let bottom = unevenBottom {
            // ⭐⭐⭐ 异形玻璃（柴阅底栏的形状）⇒ 系统的 glassEffect 接受任意 Shape ✔
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: top, bottomLeadingRadius: bottom,
                bottomTrailingRadius: bottom, topTrailingRadius: top,
                style: .continuous)
            content.glassEffect(g, in: shape)
                .background(veil, in: shape)
        } else {
            content.glassEffect(g, in: .rect(cornerRadius: cornerRadius))
                .background(veil, in: RoundedRectangle(cornerRadius: cornerRadius,
                                                        style: .circular))
        }
    }
    #endif

    /// 手搓版：四层玻璃感。
    ///
    /// ⚠️ 每一层都拆成独立小 View / 局部 let：
    ///    整条修饰链直接串起来会触发 "unable to type-check in reasonable time"。
    private func legacyGlass(_ content: Content) -> some View {
        // 手搓版没有"档位"这个概念，用**降低白色层**来近似 `.clear`：
        // 磨砂（.ultraThinMaterial）还在，但上面的白渐变和高光压到 45% → 更透。
        let s = variant == .clear ? strength * 0.45 : strength
        // ⭐ 同上：下限跟着滑块走（手搓版也要一致）
        let floor = min(minVeil, max(0.02, glassTint))
        let fill = GlassFill(tint: tint, strength: s, veil: max(glassTint, floor), noMaterial: noMaterial)
        // ⭐⭐⭐ 异形玻璃（柴阅底栏）⇒ 两层都用同一个形状，否则描边会跟外形错位 ⭐⭐⭐
        // ⚠️ `AnyShape` **没有 `strokeBorder`** ⇒ 描边那一层必须用**具体形状**（下面的 GlassInnerStroke）⭐⭐⭐
        let shape: AnyShape
        if bleedBottom {
            // ⭐⭐⭐⭐⭐ **底边铺到物理屏底**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐
            //   ⇒ 底部圆角半径 **0** ⇒ 没有底边高光线 ⇒ 不会横切内容行 ⭐⭐⭐
            shape = AnyShape(UnevenRoundedRectangle(
                topLeadingRadius: cornerRadius, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: cornerRadius,
                style: .continuous))
        } else if let top = unevenTop, let bottom = unevenBottom {
            shape = AnyShape(UnevenRoundedRectangle(
                topLeadingRadius: top, bottomLeadingRadius: bottom,
                bottomTrailingRadius: bottom, topTrailingRadius: top,
                style: .continuous))
        } else {
            shape = AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }

        let withFill = content.background(fill).clipShape(shape)
        let withRim = withFill.overlay(GlassRim(cornerRadius: cornerRadius, strength: s,
                                                unevenTop: unevenTop, unevenBottom: unevenBottom,
                                                bleedBottom: bleedBottom))
        let withInner = withRim.overlay(
            GlassInnerStroke(cornerRadius: cornerRadius,
                             unevenTop: unevenTop, unevenBottom: unevenBottom,
                             strength: s, bleedBottom: bleedBottom)
        ).compositingGroup()
        // ⭐⭐⭐⭐⭐ **底边铺到物理屏底** ⇒ 玻璃一路盖到 home indicator 那条 ⭐⭐⭐⭐⭐
        // ⚠️⚠️⚠️ **绝不能用 if/else 或三元来分支**（`.ignoresSafeArea` 修饰过的类型 ≠ 未修饰的类型
        //   ⇒ `some View` 推不出来 ⇒ CI 编译错「return statements do not have matching underlying types」）⭐⭐⭐⭐⭐
        //   ⇒ 正解：**无条件**加在同一条修饰链上 ⇒ 类型始终一致 ⇒ 且 bleedBottom=false 时
        //     玻璃本来就是全屏尺寸 ⇒ 无条件忽略安全区**不改变观感**（只是允许铺到 home indicator）⭐⭐⭐
        let withShadow = withInner
            .shadow(color: .black.opacity(0.13 * s), radius: 12, x: 0, y: 5)
            .shadow(color: .white.opacity(0.10 * s), radius: 2, x: 0, y: -1)
            .ignoresSafeArea(.container, edges: .bottom)
        return withShadow
    }
}

extension View {
    /// 圆角液态玻璃卡片
    ///
    /// - Parameter variant: `.regular` = 磨砂（字清楚）/ `.clear` = 通透（透背景）
    /// - Parameter bleedBottom: **底边铺到物理屏底**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐
    ///   ⇒ 面板类玻璃（书源详情 / 登录页）用它 ⇒ 玻璃没有底边高光线、不会横切内容行 ⭐⭐⭐
    func liquidGlass(cornerRadius: CGFloat = 20,
                     tint: [Color] = [.white.opacity(0.22), .white.opacity(0.08)],
                     strength: Double = 1.0,
                     variant: GlassVariant = .regular,
                     minVeil: Double = 0.10,
                     bleedBottom: Bool = false,
                     noMaterial: Bool = false) -> some View {
        // ⚠️⚠️⚠️ **参数顺序必须跟 LiquidGlass 的【声明顺序】一致**（2026-12-08 CI 编译错实锤）：
        //   LiquidGlass 里 noMaterial 声明在 bleedBottom **之前** ⇒ 调用也必须 noMaterial 在前
        //   ⇒ 写反了报「argument 'noMaterial' must precede argument 'bleedBottom'」⭐⭐⭐
        modifier(LiquidGlass(cornerRadius: cornerRadius, tint: tint,
                             strength: strength, variant: variant, minVeil: minVeil,
                             noMaterial: noMaterial, bleedBottom: bleedBottom))
    }

    /// 玻璃圆按钮（顶栏那个返回键）
    func glassCircle(tint: [Color] = [.white.opacity(0.26), .white.opacity(0.08)]) -> some View {
        modifier(LiquidGlass(cornerRadius: 999, tint: tint, isCircle: true, minVeil: 0.10))
    }

    /// 玻璃胶囊（栖阅顶栏那种图标组、目录底部的搜索框）
    ///
    /// ⚠️ **不要再在这后面跟一个 `.glassEffectShape(.capsule)`** ——
    ///    `LiquidGlass` 在 iOS 26 内部**自己就走系统 `glassEffect`**，
    ///    再叠一个就是**玻璃套玻璃**：折射叠折射、描边叠描边，
    ///    出来是一坨发灰的糊状物（真机一眼就看出来"怪"）。
    ///    这个修饰符已经把两条路都封了（iOS26 → 系统 `.capsule`，
    ///    17~25 → 手搓 cornerRadius 999），**一个就够**。
    /// ⭐⭐⭐⭐⭐ **异形玻璃（上窄 / 下宽）** —— 柴阅阅读页底栏的形状 ⭐⭐⭐⭐⭐
    ///   （`top` = 上方左右圆角，`bottom` = 下方左右圆角）⭐⭐⭐
    func liquidGlassUneven(top: CGFloat, bottom: CGFloat, strength: Double = 1.15,
                           variant: GlassVariant = .regular, minVeil: Double = 0.10) -> some View {
        modifier(LiquidGlass(cornerRadius: bottom, strength: strength, variant: variant,
                             minVeil: minVeil, unevenTop: top, unevenBottom: bottom))
    }

    func glassCapsule(strength: Double = 1.1,
                      tint: [Color] = [.white.opacity(0.26), .white.opacity(0.08)],
                      noMaterial: Bool = false) -> some View {
        // ⚠️ iOS 26 上必须走 LiquidGlass 修饰器（它内部有 @Environment 能拿到
        //    用户可调的玻璃浓度）；这里直接 glassEffect(.clear) 就**调不动了**。
        // ⚠️⚠️ **放文字输入框的玻璃要传 noMaterial: true**（Material 会打断输入法）⭐⭐⭐
        return AnyView(modifier(LiquidGlass(cornerRadius: 999, tint: tint,
                                           strength: strength, minVeil: 0.10,
                                           noMaterial: noMaterial)))
    }

    /// 只设玻璃的**形状**，不碰别的修饰链。
    ///
    /// iOS 26 → `glassEffect(_:in:)`，形状可以是 `.capsule` / `.circle` /
    /// `.rect(cornerRadius:)`。手搓版按同一形状画。
    ///
    /// ⚠️ 别在 glassEffect 之后再叠 `.clipShape()` / `.background()` ——
    ///    系统玻璃自带高光和描边，叠上去会把折射盖掉，
    ///    效果退化成「半透明白卡片」（这坑 Components.swift 里也标注过）。
    @ViewBuilder
    func glassEffectShape(_ shape: GlassShape) -> some View {
        // 同 glassCapsule：走 LiquidGlass 修饰器，才能吃到用户可调的玻璃浓度。
        switch shape {
        case .capsule:
            modifier(LiquidGlass(cornerRadius: 999, minVeil: 0.10))
        case .circle:
            modifier(LiquidGlass(cornerRadius: 999, isCircle: true, minVeil: 0.10))
        case .rounded(let r):
            modifier(LiquidGlass(cornerRadius: r, minVeil: 0.10))
        }
    }
}

/// 玻璃形状。用自己的 enum 统一两条路，避免在调用点写 `#if`。
enum GlassShape {
    case capsule
    case circle
    case rounded(CGFloat)

    var cornerRadiusFallback: CGFloat {
        switch self {
        case .capsule, .circle: return 999
        case .rounded(let r): return r
        }
    }
}

/// 背景装饰：栖阅每个页面底下都有一层淡淡的插画。
/// 这里用系统符号画一组半透明小图案当点缀，不依赖图片资源。
/// 位置固定（不用随机），每次打开布局一样，视觉更稳。
struct GlassBackdrop: View {
    var symbols: [String] = ["heart.fill", "book.closed.fill", "ticket.fill",
                             "backpack.fill", "envelope.fill", "sparkles"]
    var count: Int = 14

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                ForEach(0..<count, id: \.self) { i in
                    let x = w * (0.06 + 0.42 * CGFloat((i * 7) % 10) / 10.0)
                    let y = h * (0.05 + 0.40 * CGFloat((i * 3) % 10) / 10.0)
                    let s = 14.0 + CGFloat((i * 13) % 5) * 7
                    Image(systemName: symbols[i % symbols.count])
                        .font(.system(size: s))
                        .foregroundStyle(.white.opacity(0.5))
                        .rotationEffect(.degrees(Double((i * 11) % 40) - 20))
                        .position(x: x, y: y)
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}


// MARK: - sheet 手势行为修正（SwiftUI 没暴露，得走 UIKit）

/// 关掉「列表滚到边缘后继续拖 → sheet 自动展开」。
///
/// ## 症状
/// 用户在目录里**上滑**想翻看前面的章节，结果**页面自己变大了** ——
/// 期望是「目录滚动」，实际是「sheet resize」。
///
/// ## 根因
/// `UISheetPresentationController.prefersScrollingExpandsWhenScrolledToEdge`
/// **默认就是 `true`**：滚动内容到边缘后，剩余手势会被 sheet 接管去展开到下一个 detent。
/// SwiftUI 的 `.presentationDetents` **完全没有**暴露这个开关
/// （也没有任何等价修饰符），所以纯 SwiftUI 写不出栖阅那个行为。
///
/// 栖阅能用是因为它有 UIKit 层 / 或者它关了这个属性。
/// 轻阅这里用一个透明 UIViewController 往上找 `sheetPresentationController` 把它设成 false：
/// · 拖列表内容 → 永远是滚列表，滚到顶就 bounce，**页面尺寸不动**
/// · 拖 grabber → 系统 detent 手势不受影响，照样能在 .fraction / .large 之间切
///
/// 这才是「按住横线上滑才变大，目录上滑只滚目录」的正确拆法。
struct NoScrollExpand: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ vc: Host, context: Context) { vc.apply() }

    final class Host: UIViewController {
        // ⚠️ `didMoveToWindow()` 是 **UIView** 的方法，不是 UIViewController 的 ——
        //    写上去编译直接报
        //    "method does not override any method from its superclass"。
        //    VC 这里只能挂 viewWillAppear / viewDidAppear。
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            // sheet 的 presentingViewController 要等 present 完才拿得到，
            // 布局完成后再兜一次（缺哪个时机都可能不生效）。
            apply()
        }

        func apply() {
            guard let sheet = findSheet() else { return }
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        }

        private func findSheet() -> UISheetPresentationController? {
            var v: UIViewController? = self
            while let cur = v {
                if let s = cur.sheetPresentationController { return s }
                v = cur.parent
            }
            // contentViewController 自己的 presenting 链上再找一次
            v = presentingViewController
            while let cur = v {
                if let s = cur.sheetPresentationController { return s }
                v = cur.presentingViewController
            }
            return nil
        }
    }
}
