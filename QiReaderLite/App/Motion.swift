import SwiftUI
import UIKit
import Observation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **动效工具箱**（2026-12-06 用户：「往 app 里多加一些动画效果」· 强度「明显」）⭐⭐⭐⭐⭐
//
//  ⚠️⚠️⚠️ **铁律：动画不许把性能吃回来**
//    build407 刚把背景光球改成「光栅化一次、之后只动图层」。
//    ⇒ 这里所有动效只用 **不透明度 / 位移 / 缩放 / numericText** 这几样
//      —— 全是图层变换，**不重光栅** ⇒ 滑动不会因此掉帧 ⭐⭐⭐
//    ⇒ **不许**在动效里用 .blur / 逐帧重画大面积内容。
//
//  ⚠️ **统一走一个入口**（通则，不是到处各写各的）：
//    · Motion.spring()      一条弹性曲线走全 App
//    · Motion.stagger(i)    错峰
//    · Motion.reduceMotion  系统开了「减弱动态效果」⇒ 全部关掉（无障碍默认，不是砍效果）
// ══════════════════════════════════════════════════════════════════

enum Motion {
    /// 系统「减弱动态效果」开了 ⇒ 全部动效关掉（无障碍）
    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// ⭐⭐⭐ 明显风格的弹性曲线（response 0.42 / damping 0.62 ⇒ 看得见回弹）
    static func spring(_ response: Double = 0.42, _ damping: Double = 0.62) -> Animation {
        // ⚠️⚠️⚠️ **两条都踩过 CI 的编译错**（build408 实证，沙盒的 swiftc -parse 查不出类型错）⭐⭐⭐
        //   ① `Animation.default` 是**静态属性**（类型就是 Animation），不是函数
        //      ⇒ `.default(duration:)` / `Animation.default(duration:)` 都报
        //        `cannot call value of non-function type 'Animation'` ⇒ 换成 timingCurve ⭐⭐⭐
        //   ② 这个静态方法**自己也叫 spring** ⇒ 隐式成员 `.spring(...)` 会先撞上自己
        //      ⇒ 必须写全 `Animation.spring` ⭐⭐⭐
        reduceMotion ? Animation.timingCurve(0.4, 0, 0.6, 1, duration: 0.01)
                     : Animation.spring(response: response, dampingFraction: damping)
    }

    /// 错峰延迟：第 i 个晚 i * step 秒。
    /// ⚠️ **必须封顶**：列表一长，后面那些会「等半天」才出现 ⇒ 比不动画还糟 ⭐⭐⭐
    static func stagger(_ index: Int, step: Double = 0.045, cap: Int = 14) -> Double {
        guard !reduceMotion else { return 0 }
        return Double(min(max(index, 0), cap)) * step
    }

    /// 入场用的那条（带错峰）
    static func enter(_ index: Int) -> Animation {
        spring().delay(stagger(index))
    }
}

// MARK: - ① 列表卡片入场（淡入 + 上浮 + 轻微放大）

/// 卡片入场：出现时淡入 + 从下面浮上来 + 稍微放大到位。
///
/// ⚠️ **只做一次**（@State 记住已经进过场）⇒ 滚回去不会反复重播 ⭐⭐⭐
/// ⚠️ 全部是图层变换（opacity / offset / scaleEffect）⇒ 不重光栅 ⭐⭐⭐
///
/// ⭐⭐⭐⭐⭐ **每一张卡片都要有入场动画**（2026-12-15 用户：「别把我动画去了啊」）⭐⭐⭐⭐⭐
///   ⇒ 曾试过「深处（index ≥ 10）的卡片不播入场」来省滚动开销 ⇒ **用户不要** ⇒ 已回退 ⭐⭐⭐
///   ⇒ 滚动卡顿改从**背景**下手：光球漂移降到 20fps 驱动（TerminalBackdrop）
///     ⇒ 动画观感不变，玻璃卡片逐帧重采样背景的开销降为 1/3 ⭐⭐⭐
/// ⚠️⚠️⚠️ **2026-12-16 用户：「发现页有些书出现没有动画是直接出来的」** ⇒ 两个根因一起修 ⭐⭐⭐
///   ① List 会**预渲染屏外的行** ⇒ onAppear 在屏外就触发 ⇒ 入场动画在屏外播完
///      ⇒ 滚到时卡片「直接出来」。改用 onScrollVisibilityChange：**真进屏才播** ⭐⭐⭐
///   ② 滚动布局的同一事务里 withAnimation 会被吞（BlockAppear/tabBump 同款先例）
///      ⇒ 隔一帧（asyncAfter 0.02）再动 ⭐⭐⭐
///   · 刚挂进视图树的（born < 0.6s，首屏）⇒ 保留 Motion.enter(index) 错峰瀑布；
///     滚进来的老行 ⇒ 无延迟立即播（再等错峰就又是「顿一下才出来」）
///   · immediate = true：调用点**不在滚动容器里**（骨架卡那处 VStack）
///     ⇒ onScrollVisibilityChange 永不触发 ⇒ 必须走 onAppear ⭐⭐⭐
/// ⚠️⚠️ **2026-12-24 用户：「发现页弹出动画…卡片先出现再往上弹一下，这样不对，应该直接弹出来，
///   不应该在中间卡一下」** ⇒ 入场改成【原地 pop】：**去掉上浮 offset**（淡入/缩放照旧）+ transformOnly 档
///   不吃错峰延迟（那一档没有淡入遮着 ⇒ 等延迟 = 先在下面出现、卡一下、再弹）⭐⭐⭐
private struct CardAppear: ViewModifier {
    let index: Int
    let rise: CGFloat
    let startScale: CGFloat
    let immediate: Bool
    /// ⭐ build 1081：**哪怕掉帧降档（transformOnly）也吃错峰**（书源列表要「一个一个弹出来」）
    ///   默认 false ⇒ 其它页面维持 build973 的「transformOnly 不吃错峰」（避免「先出现再弹」）⭐
    let alwaysStagger: Bool
    @State private var shown = false
    @State private var born = Date()
    /// ⭐⭐⭐ 2B：探针实测掉帧 ⇒ transformOnly 档（去 opacity 少一层离屏合成组；
    ///   位移/缩放照播 —— I1：不是砍动画）；full 档逐字不变
    @State private var transformOnly = false

    func body(content: Content) -> some View {
        if transformOnly {
            // transformOnly：不挂 opacity ⇒ 淡入没了
            // ⚠️⚠️⚠️ **2026-12-24 用户：「卡片先出现再往上弹一下，这样不对，应该直接弹出来，
            //   不应该在中间卡一下」** ⭐⭐⭐
            //   ⇒ 这一档**没有淡入遮住起始帧** ⇒ 卡片在做动画之前就已经是可见的
            //     ⇒ **绝不能再上浮**（offset 26pt 的位移 = 先在下面出现、再往上弹）
            //   ⇒ 只留**原地 pop**：scaleEffect startScale → 1（play() 里这一档也不吃错峰延迟）
            triggers(content
                .scaleEffect(shown ? 1 : startScale))
        } else {
            // full 档：淡入 + 原地 pop（同样不再上浮 —— 用户 2026-12-24「往上弹一下这样不对」）
            triggers(content
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : startScale))
        }
    }

    /// 两条触发通道（滚动容器真进屏 / 非滚动容器 onAppear）——两个档位共用
    private func triggers<V: View>(_ v: V) -> some View {
        v
            .onScrollVisibilityChange(threshold: 0.2) { visible in
                guard visible, !immediate else { return }
                play()
            }
            .onAppear {
                guard immediate else { return }
                play()
            }
    }

    private func play() {
        guard !shown else { return }
        // 首屏（刚出生）保留错峰瀑布；滚进来的卡不再等错峰 ⇒ 进屏立刻播
        let fresh = Date().timeIntervalSince(born) < 0.6
        let anim = fresh ? Motion.enter(index) : Motion.spring()
        // ⭐⭐⭐ MotionEngine 统一决策（build944）：默认输入 ⇒ full ⇒ 曲线/时序与旧版逐字一致；
        //   instant（无障碍 / 极端掉帧+发热）⇒ 直接就位（引擎里必打日志）⭐⭐⭐
        let decision = MotionEngine.play(kind: .cardEnter, animation: anim)
        // 2B：每次 play 实时判定；独立开关关掉 ⇒ 永远走 full 旧路径
        transformOnly = decision.tier == .transformOnly && MotionEngine.flags.cardTransformOnly
        // ⭐⭐⭐ **2026-12-24：transformOnly 档不吃错峰延迟** ⭐⭐⭐
        //   那一档没有淡入遮罩 ⇒ 卡片在被 delay 的这段时间里「已经出现」（略小/偏下）
        //   ⇒ 看起来就是「先出现 → 卡一下 → 再弹」⇒ 这一档无延迟一步 pop
        // ⭐ build 1081：alwaysStagger（书源列表）⇒ 降档也吃错峰，仍然一个一个弹；
        //   其它页面维持默认（transformOnly 不吃错峰，避免「先出现再弹」）⭐
        let playAnim = (transformOnly && !alwaysStagger) ? Motion.spring() : anim
        // ⚠️ 必须隔一帧再动：滚动布局同一事务里 withAnimation 会被吞（同 BlockAppear/tabBump）⭐⭐⭐
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            guard !shown else { return }
            if decision.tier == .instant {
                shown = true
            } else {
                withAnimation(playAnim) { shown = true }
            }
        }
    }
}

extension View {
    /// 列表卡片入场动画（第 index 个会错峰；传 0 就是不带错峰）
    /// - Parameters:
    ///   - rise: 从下面多少 pt 浮上来（默认 26；主角卡片给 40 更明显）
    ///   - startScale: 起始缩放（默认 0.94；主角卡片给 0.90）
    ///   - immediate: 不在滚动容器里（普通 VStack 等）时传 true ⇒ 走 onAppear 立即播
    func cardAppear(_ index: Int = 0, rise: CGFloat = 26, startScale: CGFloat = 0.94, immediate: Bool = false,
                    alwaysStagger: Bool = false) -> some View {
        modifier(CardAppear(index: index, rise: rise, startScale: startScale, immediate: immediate,
                            alwaysStagger: alwaysStagger))
    }
}

// MARK: - ①b 整块入场（列表从骨架 / 空态切过来时，整块淡入上浮）

/// 整块内容入场。
///
/// ⚠️ **为什么光靠行级 cardAppear 不够**（2026-12-06 用户：「书源进去，书本出来的动画呢」）：
///   · `List` 里行级 `onAppear` 在「整块刚被插进来」的那一帧里时序很不可靠
///   · **换分类时同 id 的行 @State 还留着** ⇒ 动画只播一次，再切分类就没了 ⭐⭐⭐
///   ⇒ 所以再套一层容器级入场，并且**用 token 驱动重播**（换书源/换分类 ⇒ 重来一遍）⭐⭐⭐
private struct BlockAppear: ViewModifier {
    let token: String
    @State private var shown = false
    /// CA 路径播放令牌（>0 ⇒ 挂宿主探针；变了 ⇒ 重播）
    @State private var caToken = 0
    /// CA 路径是否带淡入（transformOnly 档只位移）
    @State private var caFade = true

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .background {
                if caToken > 0 {
                    // ⭐⭐⭐ CA 路径：探针找到宿主层 ⇒ 先挂动画（fromValue 起点）再同一轮就位 ⇒ 不闪
                    CAHostProbe(kind: .blockEnter) { layer in
                        MotionBackendCoreAnimation.blockEnter(layer, rise: 18, fade: caFade)
                        shown = true
                    } fallback: {
                        swiftUIPlay()
                    }
                    .id(caToken)
                }
            }
            .onAppear { play() }
            .onChange(of: token) { _, _ in play() }
    }

    private func play() {
        guard !Motion.reduceMotion else { shown = true; return }
        let decision = MotionEngine.play(kind: .blockEnter, animation: Motion.spring(0.5, 0.72))
        if decision.tier == .instant { shown = true; return }
        if decision.backend == .coreAnimation {
            caFade = decision.tier == .full
            shown = false
            caToken += 1
            return
        }
        swiftUIPlay()
    }

    /// SwiftUI 旧路径（逐字保留；CA 宿主找不到也走这里）
    private func swiftUIPlay() {
        shown = false
        // ⚠️ 必须隔一帧再动：同一轮里「先设 false 再 withAnimation 设 true」SwiftUI 只看最后那个值
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            withAnimation(Motion.spring(0.5, 0.72)) { shown = true }
        }
    }
}

extension View {
    /// 整块入场（token 变了就重播；不要把「加载更多」那种会频繁变的值放进去）
    func blockAppear(_ token: String) -> some View {
        modifier(BlockAppear(token: token))
    }
}

// MARK: - ② 标签切换：选中的那一页「弹」一下

/// 标签切到这一页时，内容从 0.35 透明度 + 0.965 缩放弹回来。
///
/// ⚠️ **不能一直挂在低透明度上**：opacity < 1 的大视图会被合成到一个离屏组里
///   ⇒ 一直有成本。所以用 entering 这个状态，只在过渡的那零点几秒里为 true，
///   弹完就回到 1 / 1 ⭐⭐⭐
private struct TabBump: ViewModifier {
    let active: Bool
    @State private var entering = false
    /// CA 路径播放令牌（>0 ⇒ 挂宿主探针；变了 ⇒ 重播）
    @State private var caToken = 0
    /// CA 路径是否带淡入（transformOnly 档只缩放）
    @State private var caFade = true

    func body(content: Content) -> some View {
        content
            .opacity(entering ? 0.5 : 1)
            // ⚠️⚠️⚠️ **必须往上放大，绝不能往下缩**（2026-12-06 真机：「过程中四周都是白色」）⭐⭐⭐
            //   原来写的是 `entering ? 0.965 : 1` ⇒ 缩到 96.5% ⇒ **四周露出 3.5% 的缝**
            //   ⇒ 露出 TabView 的底（系统白）⇒ 一圈白边；再叠 0.35 透明度 ⇒ 整屏发白 ⭐⭐⭐
            //   改成**从 1.03 收到 1.0**：内容溢出屏幕边缘（被裁掉一点）⇒ **永远不会露底** ⭐⭐⭐
            .scaleEffect(entering ? 1.03 : 1)
            .background {
                if caToken > 0 {
                    // ⭐⭐⭐ CA 路径：内容本就停在终态 ⇒ 探针找到宿主层直接挂 1.03→1 的弹簧
                    CAHostProbe(kind: .tabBump) { layer in
                        MotionBackendCoreAnimation.tabBump(layer, fade: caFade)
                    } fallback: {
                        swiftUIBump()
                    }
                    .id(caToken)
                }
            }
            .onChange(of: active) { _, now in
                guard now, !Motion.reduceMotion else { return }
                let decision = MotionEngine.play(kind: .tabBump, animation: Motion.spring(0.55, 0.8))
                if decision.tier == .instant { return }
                if decision.backend == .coreAnimation {
                    caFade = decision.tier == .full
                    caToken += 1
                    return
                }
                swiftUIBump()
            }
    }

    /// SwiftUI 旧路径（逐字保留；CA 宿主找不到也走这里）
    private func swiftUIBump() {
        entering = true
        // ⚠️ 必须隔一帧再动：同一轮里「先设 false 再 withAnimation 设 true」
        //   SwiftUI 只会看到最后那个值 ⇒ 压根不会动
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            // ⚠️ 曲线调软（原来 0.45 / 0.62 太弹 ⇒ 用户：「太生硬」）⭐
            withAnimation(Motion.spring(0.55, 0.8)) { entering = false }
        }
    }
}

extension View {
    /// 标签切换时弹一下（active = 这一页当前被选中）
    func tabBump(active: Bool) -> some View {
        modifier(TabBump(active: active))
    }
}

// MARK: - ③ 微交互：按压回弹

/// 按压回弹（明显风格）：按下缩小 + 变淡，松手弹回来。
/// ⚠️ 全是图层变换，不重光栅。
struct Pressable: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        let decision = MotionEngine.play(kind: .press, animation: Motion.spring(0.28, 0.55))
        return configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(decision.tier == .instant ? nil : Motion.spring(0.28, 0.55), value: configuration.isPressed)
    }
}

extension View {
    /// 图标弹一下（置顶 / 切换这类「点一下要有反馈」的地方）
    /// - Note: value 变了才弹；不变不弹（不白耗）
    @ViewBuilder
    func iconBounce(_ value: some Equatable) -> some View {
        if MotionEngine.play(kind: .symbolBounce, animation: nil).tier == .instant {
            self
        } else {
            symbolEffect(.bounce, value: value)
        }
    }
}

// MARK: - ④ 数字滚动 + 加载占位

/// 数字滚动：数值变化时数字上下翻滚（iOS 17+ 的 numericText）
struct RollingNumber: View {
    let value: Int
    var font: Font = .system(size: 15, weight: .semibold)
    var color: Color = Theme.ink

    var body: some View {
        let decision = MotionEngine.play(kind: .rollingNumber, animation: Motion.spring(0.35, 0.7))
        return Text("\(value)")
            .font(font)
            .foregroundStyle(color)
            .contentTransition(.numericText(value: Double(value)))
            .animation(decision.tier == .instant ? nil : Motion.spring(0.35, 0.7), value: value)
    }
}

/// 加载占位块：一条高光横着扫过去。
///
/// ⚠️ **只动位移**（图层变换）⇒ 不重光栅；用 repeatForever 一直扫。
struct ShimmerBlock: View {
    var height: CGFloat = 14
    var radius: CGFloat = 7
    @State private var phase: CGFloat = -1

    var body: some View {
        let decision = MotionEngine.play(kind: .shimmer,
                                         animation: Animation.linear(duration: 1.15).repeatForever(autoreverses: false))
        return GeometryReader { geo in
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            shape
                .fill(Theme.sub.opacity(0.14))
                .overlay {
                    if decision.backend == .coreAnimation {
                        // ⭐⭐⭐ CA：gradient layer 扫光交 render server ⇒ 主线程零逐帧开销
                        CAShimmerView()
                    } else {
                        LinearGradient(colors: [.clear, .white.opacity(0.34), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: max(8, geo.size.width * 0.55))
                            .offset(x: phase * geo.size.width * 1.5)
                    }
                }
                .clipShape(shape)
        }
        .frame(height: height)
        .onAppear {
            guard !Motion.reduceMotion else { return }
            // CA 路径已在 body 里跑（render server 驱动）；instant 直接就位 ⇒ 都不动 SwiftUI 状态
            guard decision.backend != .coreAnimation, decision.tier != .instant else { return }
            // ⚠️ 写全 `Animation.linear`（同上：隐式成员查找容易被同名声明劫持）⭐
            withAnimation(Animation.linear(duration: 1.15).repeatForever(autoreverses: false)) {
                phase = 1
            }
        }
    }
}

/// 一张「正在加载」的卡片骨架（几块高光条）
struct SkeletonCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ShimmerBlock(height: 46, radius: 12)
                .frame(width: 46)
            VStack(alignment: .leading, spacing: 8) {
                ShimmerBlock(height: 15)
                    .frame(maxWidth: 170)
                ShimmerBlock(height: 11)
                    .frame(maxWidth: 110)
                ShimmerBlock(height: 11)
                    .frame(maxWidth: 210)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }
}

// MARK: - ⑤ 滚动闸门（2026-12-16 用户：「动画性能和动画效果给我全部拉满」）

/// ⭐⭐⭐⭐⭐ **滚动闸门**：手指在滚 ⇒ 背景光球/星屑暂停；松手 ⇒ 无缝续播 ⭐⭐⭐⭐⭐
///
/// 为什么这样能「效果和性能同时拉满」：
///   · 空闲时：光球用 TimelineView **满帧率**驱动（ProMotion 上 120fps）⇒ 漂移丝滑到顶
///   · 滚动时：帧预算本来就紧张，而背景每变一帧，压在上面的**每张玻璃卡片**都要重采样
///     ⇒ 滚动那一两秒把背景冻结（16s 慢漂移，停 1s 肉眼无感）⇒ 帧预算全留给卡片入场/滚动
///   · 松手后：TerminalBackdrop 用 driftOffset 补掉暂停的时长 ⇒ 相位**连续**，不会跳一下
///
/// ⚠️ 用**计数**不用布尔：书架/发现/榜单可能同时在视图树里（TabView 缓存页），
///   一个页面滚完另一个还在滚 ⇒ 布尔会被先停的那个提前解锁 ⭐⭐⭐
/// ⚠️ 只在主线程读写（onScrollPhaseChange / body 都在主线程）⭐⭐⭐
@Observable
final class ScrollGate {
    static let shared = ScrollGate()
    private init() {}
    /// 当前正在滚动（交互/减速/回弹）的滚动容器数量
    var depth = 0
}

/// 把滚动容器的「滚动阶段」接进 ScrollGate。
/// ⚠️ onDisappear 必须解除计数：页面在滚动中途被切走（换 tab / push）⇒
///   不解除的话 depth 永远 > 0 ⇒ 背景永远冻住 ⇒ 动画就真没了 ⭐⭐⭐
private struct MotionScrollGate: ViewModifier {
    @State private var engaged = false

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, phase in
                let active = phase != .idle
                guard active != engaged else { return }
                engaged = active
                MotionEngine.scrollGate(active: active)
            }
            // ⚠️ 这里的减计数**必须逐字留在本文件**（motion-max 门禁锚点钉在这段闭包上）
            .onDisappear {
                guard engaged else { return }
                engaged = false
                ScrollGate.shared.depth -= 1
            }
    }
}

extension View {
    /// 滚动时冻结背景动画（松手无缝续播）—— 主要滚动容器都接上
    func motionScrollGate() -> some View {
        modifier(MotionScrollGate())
    }
}

extension MotionEngine {
    /// ⭐⭐⭐ 滚动闸门转发（build944）：计数实现**留在本文件**——
    ///   motion-max 门禁把「按 active 加减 depth」那行钉在 Motion.swift 上，
    ///   所以转发函数住这里，MotionScrollGate 经引擎进来，ScrollGate 本身不重写 ⭐⭐⭐
    static func scrollGate(active: Bool) {
        ScrollGate.shared.depth += active ? 1 : -1
    }
}
