import SwiftUI
import UIKit

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **开屏动画**（2026-12-06 · 照豆包那份原型做）⭐⭐⭐⭐⭐
//
//  原型：https://4mmm1akxu4j0h.doubao.link/app/app_17kefcrpubr
//  配色：青瓷（默认）/ 晨曦 / 暮色 —— 见 SplashPalette.swift
//  时间线：8 段逐字照搬 —— 见 SplashTimeline.swift
//
//  ⚠️⚠️⚠️ **驱动方式：TimelineView(.animation) 每帧给 t，元素状态全由纯函数算** ⭐⭐⭐
//    不用 withAnimation —— 它只在两个端点之间插值修饰符，中间关键帧会全丢
//    （水波「先扬后抑」那三段 opacity 就是这么没的）。详见 SplashTimeline.swift 顶部。
//
//  ⚠️ **尺寸单位照原型的 cqw / cqh**（容器宽/高的 1%）⇒ 换机型等比缩放。
// ══════════════════════════════════════════════════════════════════

/// 原型的 cqw / cqh
struct SplashMetrics {
    let w: CGFloat
    let h: CGFloat
    var cqw: CGFloat { w / 100 }
    var cqh: CGFloat { h / 100 }
}

/// 书页线稿的一笔（照原型的 SVG path，viewBox 0 0 48 40）
struct BookStroke: Shape {
    let index: Int
    var trim: Double

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 48, sy = rect.height / 40
        func pt(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(x) * sx, y: rect.minY + CGFloat(y) * sy)
        }
        var p = Path()
        switch index {
        case 0:   // l1 左页
            p.move(to: pt(24, 9))
            p.addCurve(to: pt(5, 5), control1: pt(19, 5.5), control2: pt(12, 4.5))
            p.addLine(to: pt(5, 30))
            p.addCurve(to: pt(24, 34), control1: pt(12, 29.4), control2: pt(19, 30.4))
        case 1:   // l2 右页
            p.move(to: pt(24, 9))
            p.addCurve(to: pt(43, 5), control1: pt(29, 5.5), control2: pt(36, 4.5))
            p.addLine(to: pt(43, 30))
            p.addCurve(to: pt(24, 34), control1: pt(36, 29.4), control2: pt(29, 30.4))
        case 2:   // l3 书脊
            p.move(to: pt(24, 9))
            p.addLine(to: pt(24, 34))
        default:  // l4 那一小道页眉
            p.move(to: pt(10, 11.5))
            p.addCurve(to: pt(22.5, 13.5), control1: pt(15, 11), control2: pt(20, 12))
        }
        return p.trimmedPath(from: 0, to: min(max(trim, 0), 1))
    }
}

/// 纸纹（原型用 SVG feTurbulence；这里生成一张固定种子的灰度噪声，multiply 叠上去）
enum SplashGrain {
    static let image: UIImage? = make()

    private static func make() -> UIImage? {
        let side = 360
        let row = side * 4
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }
        let ptr = raw.bindMemory(to: UInt8.self, capacity: row * side)
        var seed: UInt64 = 0x9E3779B97F4A7C15
        for i in 0..<(side * side) {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            // 0.72 ~ 1.0 的灰度：multiply 叠上去只是「纸的颗粒」，别压太黑
            let v = UInt8(184 + Int(seed % 72))
            let o = i * 4
            ptr[o] = v; ptr[o + 1] = v; ptr[o + 2] = v; ptr[o + 3] = 255
        }
        return ctx.makeImage().map { UIImage(cgImage: $0) }
    }
}

// MARK: - 主体

struct SplashScreen: View {
    let palette: SplashPalette
    /// 播完 / 被跳过 / 减弱动态效果开着 ⇒ 交给宿主把这一层撤掉
    var onFinish: () -> Void

    @State private var start: Date?
    @State private var leaving = false
    /// 卡片实测高度（扫光高度 + 上浮位移要用；首帧为 0 ⇒ 那时卡片本来 opacity 0）
    @State private var cardHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let m = SplashMetrics(w: geo.size.width, h: geo.size.height)
            TimelineView(.animation) { tl in
                let t = start.map { max(0, tl.date.timeIntervalSince($0)) } ?? 0
                stage(m, t)
            }
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .animation(.easeOut(duration: 0.32), value: leaving)
        .contentShape(Rectangle())
        .onTapGesture { finish(fade: true) }
        .onAppear {
            guard start == nil else { return }
            // ⭐ 减弱动态效果开着 ⇒ 不播（无障碍）。启动屏本来就已经是纸色，直接进首页
            guard !Motion.reduceMotion else { finish(fade: false); return }
            start = Date()
        }
        .task {
            try? await Task.sleep(for: .seconds(SplashTimeline.total))
            finish(fade: true)
        }
    }

    private func finish(fade: Bool) {
        guard !leaving else { return }
        if fade {
            leaving = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { onFinish() }
        } else {
            onFinish()
        }
    }

    // MARK: - 舞台

    @ViewBuilder
    private func stage(_ m: SplashMetrics, _ t: Double) -> some View {
        ZStack {
            // 底：与静态启动屏（LaunchBackground）同色 ⇒ 系统启动屏 → 这里 交接处不跳色
            Color.splash(0xF5FAF0)
            background(m, t)
            ripples(m, t)
            card(m, t)
            loadbar(m, t)
            // 纸白转场：淡到纸色，再由外层整体淡出接首页
            Color.splash(palette.veil)
                .opacity(SplashTimeline.veil(t))
        }
        .frame(width: m.w, height: m.h)
    }

    // MARK: - 背景（渐变 + 两团光斑 + 呼吸光 + 纸纹）

    @ViewBuilder
    private func background(_ m: SplashMetrics, _ t: Double) -> some View {
        ZStack {
            // ① 纵向渐变（原型 170deg）
            LinearGradient(colors: [Color.splash(palette.bg1),
                                    Color.splash(palette.bg2),
                                    Color.splash(palette.bg3)],
                           startPoint: UnitPoint(x: 0.41, y: 0),
                           endPoint: UnitPoint(x: 0.59, y: 1))
            // ② 两团光斑（径向渐变，**不用 blur** —— 本身就很软，blur 只会每帧重光栅）
            glow(m, cx: 0.50, cy: 0.32, wFrac: 0.72, hFrac: 0.52,
                 hex: palette.glowA, alpha: 0.40, stop: 0.72)
            glow(m, cx: 0.16, cy: 0.82, wFrac: 0.64, hFrac: 0.44,
                 hex: palette.glowB, alpha: 0.34, stop: 0.74)
            // ③ 呼吸光（6.5s 往复）
            // ⚠️⚠️⚠️ **必须放进 overlay**（2026-12-06 真机：进度条/波纹位置不对的第二个同源坑）⭐⭐⭐
            //   这团光是 1.48 倍屏宽的圆（故意溢出屏幕）⇒ 直接当 ZStack 子视图会把**背景层撑宽**
            //   ⇒ .frame(width: m.w) 只「报告」尺寸、**不会阻止子视图把 ZStack 撑大**
            //   ⇒ ZStack 仍比屏幕宽 ⇒ 被外层 frame 居中裁回 ⇒ 坐标原点左移 ⇒ .position 全错位 ⭐⭐⭐
            //   ⇒ overlay 不参与父视图的布局尺寸 ⇒ 背景层保持 m.w × m.h ⭐⭐⭐
            let b = SplashTimeline.breath(t)
            Color.clear
                .frame(width: m.w, height: m.h)
                .overlay {
                    Circle()
                        .fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: m.w * 0.74))
                        .frame(width: m.w * 1.48, height: m.w * 1.48)
                        .scaleEffect(b.scale)
                        .opacity(b.opacity)
                }
                .clipped()
            // ④ 纸纹
            // ⚠️⚠️⚠️ **scaledToFill 必须配 frame + clipped**（2026-12-06 真机：「进度条和波纹位置不对」）⭐⭐⭐
            //   360×360 的图在 393×852 里 scaledToFill ⇒ 布局尺寸被撑到 **852 宽**
            //   ⇒ 整个舞台 ZStack 变成 852 宽，再被外层 .frame(width: m.w) 居中裁回
            //   ⇒ **舞台坐标原点左移半个溢出量（≈ −229pt）**
            //   ⇒ 所有 .position(x: m.w * 0.5) 的元素（进度条 / 三圈水波 / 两团光斑）全跑到屏幕左侧外 ⭐⭐⭐
            //   （卡片是「撑满后居中」⇒ 歪打正着看着是对的，所以只有它没暴露问题）
            //   ⇒ 这就是 build404 那个「scaledToFill 溢出吃掉布局尺寸」的同一类坑
            if let g = SplashGrain.image {
                Image(uiImage: g)
                    .resizable()
                    .scaledToFill()
                    .frame(width: m.w, height: m.h)
                    .clipped()
                    .blendMode(.multiply)
                    .opacity(palette.grain)
            }
        }
        // ⚠️ 呼吸光是 1.48 倍屏宽的圆（故意溢出）⇒ 背景层自己也必须钉死 frame，
        //   否则它会把外层 ZStack 撑宽 ⇒ 同样的坐标原点偏移 ⭐⭐⭐
        .frame(width: m.w, height: m.h)
    }

    private func glow(_ m: SplashMetrics, cx: Double, cy: Double, wFrac: Double, hFrac: Double,
                      hex: UInt32, alpha: Double, stop: Double) -> some View {
        let fw = m.w * wFrac, fh = m.h * hFrac
        return Ellipse()
            .fill(RadialGradient(colors: [Color.splash(hex, alpha), Color.splash(hex, 0)],
                                 center: .center, startRadius: 0,
                                 endRadius: max(fw, fh) * 0.5 * stop))
            .frame(width: fw, height: fh)
            .position(x: m.w * cx, y: m.h * cy)
    }

    // MARK: - 水波三圈

    @ViewBuilder
    private func ripples(_ m: SplashMetrics, _ t: Double) -> some View {
        let d = m.cqw * 44
        ForEach(0..<3, id: \.self) { i in
            let s = SplashTimeline.ripple(t, i)
            Circle()
                .stroke(Color.splash(palette.accentRGB), lineWidth: 1)
                .frame(width: d, height: d)
                .shadow(color: Color.splash(palette.accentRGB, 0.25), radius: 12)
                .scaleEffect(s.scale)
                .opacity(s.opacity)
                .position(x: m.w * 0.5, y: m.h * 0.38)
        }
    }

    // MARK: - 玻璃卡片

    @ViewBuilder
    private func card(_ m: SplashMetrics, _ t: Double) -> some View {
        let c = SplashTimeline.card(t)
        let cardW = m.cqw * 78
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        let sh = SplashTimeline.sheen(t)

        VStack(spacing: 0) {
            orb(m, t)
                .padding(.bottom, m.cqw * 5.6)
            title(m, t)
            tag(m, t)
                .padding(.top, m.cqw * 4)
            rule(m, t)
                .padding(.top, m.cqw * 5.4)
        }
        .padding(.top, m.cqw * 9)
        .padding(.horizontal, m.cqw * 6)
        .padding(.bottom, m.cqw * 7)
        .frame(width: cardW)
        .background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                LinearGradient(colors: [Color.white.opacity(palette.glassAlphaTop),
                                        Color.white.opacity(palette.glassAlphaMid),
                                        Color.white.opacity(palette.glassAlphaBottom)],
                               startPoint: UnitPoint(x: 0.2, y: 0),
                               endPoint: UnitPoint(x: 0.8, y: 1))
            }
        }
        .overlay {
            // 玻璃扫光：18° 斜向高光横切一次（要跟着卡片一起被裁）
            LinearGradient(colors: [.clear, .white.opacity(0.55), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: cardW * 0.6, height: max(cardHeight, 1) * 2.2)
                .rotationEffect(.degrees(18))
                .offset(x: (sh.xFrac + 0.3) * cardW)
                .opacity(sh.opacity)
        }
        .overlay {
            shape.stroke(Color.white.opacity(palette.glassBorderAlpha), lineWidth: 1)
        }
        .clipShape(shape)
        .shadow(color: Color.splash(palette.shadowRGB, palette.shadowAlpha), radius: 30, x: 0, y: 26)
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { cardHeight = g.size.height }
                    .onChange(of: g.size.height) { _, new in cardHeight = new }
            }
        }
        .scaleEffect(c.scale)
        .offset(y: c.offsetFrac * cardHeight)
        .blur(radius: c.blur)
        .opacity(c.opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)   // 居中（原型是 left:50% top:50% + translate(-50%,-50%)）
    }

    // MARK: - 玻璃球 + 书页线稿

    private func orb(_ m: SplashMetrics, _ t: Double) -> some View {
        let o = SplashTimeline.orb(t)
        let d = m.cqw * 30
        let bookW = d * 0.62
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.92), .white.opacity(0.42), .white.opacity(0.16)],
                                     center: UnitPoint(x: 0.32, y: 0.26),
                                     startRadius: 0, endRadius: d * 0.6))
            ForEach(0..<4, id: \.self) { i in
                BookStroke(index: i, trim: SplashTimeline.bookTrim(t, i))
                    .stroke(bookGradient,
                            style: StrokeStyle(lineWidth: 2.4 * bookW / 48,
                                               lineCap: .round, lineJoin: .round))
                    .frame(width: bookW, height: bookW * 40 / 48)
            }
        }
        .frame(width: d, height: d)
        .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1))
        .shadow(color: Color.splash(palette.accentRGB, 0.55), radius: 13, x: 0, y: 12)
        .scaleEffect(o.scale)
        .opacity(o.opacity)
    }

    /// 书页描线的渐变（**照搬原型**：写死的橙→绿，不跟配色走）
    private var bookGradient: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color.splash(0xF7A96B), location: 0),
            .init(color: Color.splash(0xE0703F), location: 0.55),
            .init(color: Color.splash(0x3E9078), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - 标题 / 副标 / 分隔线

    private func title(_ m: SplashMetrics, _ t: Double) -> some View {
        let fontSize = m.cqw * 17
        let chars: [String] = ["轻", "阅"]
        return HStack(spacing: m.cqw * 1.2) {
            ForEach(Array(chars.enumerated()), id: \.offset) { i, ch in
                let s = SplashTimeline.titleChar(t, i)
                Text(ch)
                    .font(.system(size: fontSize, weight: .bold, design: .serif))
                    .foregroundStyle(Color.splash(palette.text))
                    .shadow(color: Color.splash(palette.accentRGB, 0.28), radius: 11, x: 0, y: 2)
                    .scaleEffect(s.scale)
                    .offset(y: s.offsetFrac * fontSize)
                    .blur(radius: s.blur)
                    .opacity(s.opacity)
            }
        }
    }

    private func tag(_ m: SplashMetrics, _ t: Double) -> some View {
        let s = SplashTimeline.tag(t)
        let fontSize = m.cqw * 3.9
        let gap = s.trackingEm * fontSize
        let chars = Array("一页一世界")
        return HStack(spacing: gap) {
            ForEach(Array(chars.enumerated()), id: \.offset) { _, ch in
                Text(String(ch))
                    .font(.system(size: fontSize, weight: .regular))
                    .foregroundStyle(Color.splash(palette.text, palette.subAlpha))
            }
        }
        // 原型用 text-indent 顶掉末字后面的字距，让整行居中；这里用等量 leading padding 等价
        .padding(.leading, gap)
        .blur(radius: s.blur)
        .opacity(s.opacity)
    }

    private func rule(_ m: SplashMetrics, _ t: Double) -> some View {
        let s = SplashTimeline.rule(t)
        let contentW = m.cqw * 78 - m.cqw * 12
        return LinearGradient(colors: [.clear, Color.splash(palette.accent), .clear],
                              startPoint: .leading, endPoint: .trailing)
            .frame(width: max(contentW * s.widthFrac, 0), height: 1)
            .opacity(s.opacity)
    }

    // MARK: - 底部进度条

    private func loadbar(_ m: SplashMetrics, _ t: Double) -> some View {
        let s = SplashTimeline.bar(t)
        let bw = m.cqw * 34
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.35))
            Capsule()
                .fill(LinearGradient(colors: [Color.splash(palette.accent2), Color.splash(palette.accent)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: max(bw * s.fill, 0))
                .shadow(color: Color.splash(palette.accentRGB, 0.7), radius: 7)
        }
        .frame(width: bw, height: 3)
        .clipShape(Capsule())
        .opacity(s.opacity)
        .position(x: m.w * 0.5, y: m.h - m.cqh * 9)
    }
}
