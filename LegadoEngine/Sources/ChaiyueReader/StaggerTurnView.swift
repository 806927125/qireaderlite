#if os(iOS)
// ⭐ 「错位」翻页（2026-12-05 · 照用户给的参考页「横条水波版」逐行搬）
//
// 参考页 `https://4mmm1akxu4j0h.doubao.link/app/app_17kb0r6py4v` 的做法：
//   · 整页切成 **18 条横带**，每条带里叠着「旧页」「新页」两层
//   · 每条带有**自己的延迟** `s`（前进自上而下、后退自下而上，再叠每条的正弦抖动）
//     ⇒ 各带错开起跑 = 「错位」
//   · 每条带里：旧层横着漂走并淡出（`1 - lp*1.55`），新层从另一侧漂进来并淡入（`(lp-0.15)*1.45`）
//   · 再加一道**自上而下扫过的水光**（`sin(πp)` 的不透明度 + 纵向渐变）
//
// 参数照参考页：18 带 / 最大横漂 ≈ 屏宽 33%（参考页 142px ÷ 432px）/ 点按 720ms /
// 松手补完 240+170(1-p) ms、取消 230+130p ms。
//
// ⚠️ 渲染全走 CPU（和 `WaveTurnView` 同一套理由：不依赖任何可能静默失效的 Core Image 滤镜）。
import UIKit

final class StaggerTurnView: UIView {
    /// 横带条数（参考页 N_BANDS）
    nonisolated(unsafe) private let bandCount = 18
    /// 每条横带的延迟（0…0.6），init 里按方向算好
    nonisolated(unsafe) private let delays: [Double]

    // ── 输入：旧页 / 新页光栅化成的 RGBA8 ──
    nonisolated(unsafe) private let width: Int
    nonisolated(unsafe) private let height: Int
    nonisolated(unsafe) private let bytesPerRow: Int
    nonisolated(unsafe) private let oldPixels: UnsafeMutablePointer<UInt8>
    nonisolated(unsafe) private let newPixels: UnsafeMutablePointer<UInt8>
    nonisolated(unsafe) private let outPixels: UnsafeMutablePointer<UInt8>
    nonisolated(unsafe) private let colorSpace = CGColorSpaceCreateDeviceRGB()
    nonisolated(unsafe) private let bitmapRaw = CGImageAlphaInfo.premultipliedLast.rawValue
    nonisolated(unsafe) private let forward: Bool

    // ── 渲染线程（后台队列 + 最新优先）──
    nonisolated(unsafe) private let renderQueue = DispatchQueue(label: "stagger.turn.render", qos: .userInteractive)
    nonisolated(unsafe) private let lock = NSLock()
    nonisolated(unsafe) private var wanted: Double = .nan
    nonisolated(unsafe) private var rendered: Double = .nan
    nonisolated(unsafe) private var rendering = false
    nonisolated(unsafe) private var cancelled = false
    nonisolated(unsafe) private var latest: CGImage?

    // ── 只在主线程碰的 ──
    private let imageView = UIImageView()
    private var link: CADisplayLink?
    /// 当前进度 0…1（0 = 还是旧页，1 = 已经是新页）
    private var progress: Double = 0
    private var settling = false
    private var settleFrom = 0.0
    private var settleTo = 0.0
    private var settleStart: CFTimeInterval = 0
    private var settleDuration = 0.0
    /// 补完用 ease-out cubic，取消用 ease-out quad（照参考页）
    private var settleCubic = true
    private var pendingFinish = false
    private var pendingSince: CFTimeInterval = 0
    private var done = false
    private var commitIntent = true
    var onFinish: ((Bool) -> Void)?

    init(frame: CGRect, old: UIImage, new: UIImage, forward: Bool) {
        let pw = Double(old.cgImage?.width ?? Int(old.size.width))
        let ph = Double(old.cgImage?.height ?? Int(old.size.height))
        let pixels = pw * ph
        let budget = 1_400_000.0
        let scale = pixels > budget ? (budget / pixels).squareRoot() : 1
        let w = max(2, Int((pw * scale).rounded()))
        let h = max(2, Int((ph * scale).rounded()))
        let row = w * 4
        width = w
        height = h
        bytesPerRow = row
        oldPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)
        newPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)
        outPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)
        oldPixels.initialize(repeating: 255, count: row * h)
        newPixels.initialize(repeating: 255, count: row * h)
        outPixels.initialize(repeating: 255, count: row * h)
        self.forward = forward
        // 每条带的延迟：前进自上而下、后退自下而上 + 两条正弦抖动（参考页逐字）
        var ds: [Double] = []
        ds.reserveCapacity(18)
        for i in 0..<18 {
            let t = Double(i) / 17.0
            let y = forward ? t : 1 - t
            var s = 0.03 + y * 0.34 + sin(Double(i) * 1.33) * 0.12 + sin(y * 6.2) * 0.05
            s = min(max(s, 0), 0.6)
            ds.append(s)
        }
        delays = ds
        super.init(frame: frame)
        isOpaque = true
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleToFill
        imageView.isUserInteractionEnabled = false
        addSubview(imageView)
        rasterize(old.cgImage, into: oldPixels)
        rasterize(new.cgImage, into: newPixels)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        // 渲染线程只有在跑的时候才强引用 self（闭包里是 weak），所以走到这里一定没有帧在画
        oldPixels.deallocate()
        newPixels.deallocate()
        outPixels.deallocate()
    }

    private func rasterize(_ image: CGImage?, into buffer: UnsafeMutablePointer<UInt8>) {
        guard let image else { return }
        guard let ctx = CGContext(data: buffer, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapRaw) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: - 对外

    /// 逐帧驱动：点按、拖动、松手三条路都要有它
    /// ⚠️ 水波那版踩过：拖动路径不建 CADisplayLink ⇒ 盖层永远留在屏幕上
    private func ensureLink() {
        guard !done, link == nil else { return }
        let display = CADisplayLink(target: self, selector: #selector(step(_:)))
        display.add(to: .main, forMode: .common)
        link = display
    }

    /// 点按翻页：整段播放（参考页 720ms，ease-in-out）
    func start() {
        guard !done else { return }
        commitIntent = true
        progress = 0
        if let first = makeFrame(0) { imageView.layer.contents = first }
        lock.lock()
        rendered = 0
        lock.unlock()
        ensureLink()
        beginSettle(to: 1, duration: 0.72, cubic: false)
    }

    /// 跟手：把进度放到手指拖过的那一段（0…1，1 = 拖满屏宽的 52%）
    func drag(to progress: Double) {
        guard !done else { return }
        ensureLink()
        settling = false
        pendingFinish = false
        commitIntent = false
        self.progress = min(max(progress, 0), 1)
        request(self.progress)
        showLatest()
    }

    /// 松手：commit 补完，否则退回
    func release(commit: Bool) {
        guard !done, !settling else { return }
        ensureLink()
        commitIntent = commit
        if commit {
            beginSettle(to: 1, duration: 0.24 + 0.17 * (1 - progress), cubic: true)
        } else {
            beginSettle(to: 0, duration: 0.23 + 0.13 * progress, cubic: false)
        }
    }

    func finishNow() { finish() }

    func cancel() {
        link?.invalidate()
        link = nil
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    // MARK: - 进度

    private func beginSettle(to target: Double, duration: Double, cubic: Bool) {
        settling = true
        settleFrom = progress
        settleTo = target
        settleDuration = max(0.05, duration)
        settleCubic = cubic
        settleStart = CACurrentMediaTime()
    }

    @objc private func step(_ display: CADisplayLink) {
        guard !done else { return }
        if settling {
            let q = min(1, max(0, (CACurrentMediaTime() - settleStart) / settleDuration))
            let eased: Double
            if settleCubic {
                eased = 1 - pow(1 - q, 3)
            } else if settleTo >= 1 {
                // 点按整段：ease-in-out quad（参考页 autoFlip）
                eased = q < 0.5 ? 2 * q * q : 1 - pow(-2 * q + 2, 2) / 2
            } else {
                eased = 1 - pow(1 - q, 2)
            }
            progress = settleFrom + (settleTo - settleFrom) * eased
            if q >= 1 {
                progress = settleTo
                settling = false
                pendingFinish = true
                pendingSince = CACurrentMediaTime()
            }
        }
        request(progress)
        showLatest()
        if pendingFinish, hasRendered(progress) || CACurrentMediaTime() - pendingSince > 0.5 { finish() }
    }

    private func hasRendered(_ progress: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return rendered == progress
    }

    private func request(_ progress: Double) {
        lock.lock()
        wanted = progress
        let start = !rendering
        if start { rendering = true }
        lock.unlock()
        guard start else { return }
        renderQueue.async { [weak self] in self?.renderLoop() }
    }

    private func showLatest() {
        lock.lock()
        let image = latest
        latest = nil
        lock.unlock()
        if let image { imageView.layer.contents = image }
    }

    private func finish() {
        guard !done else { return }
        done = true
        link?.invalidate()
        link = nil
        lock.lock()
        cancelled = true
        lock.unlock()
        onFinish?(commitIntent)
    }

    // MARK: - 渲染（后台线程）

    nonisolated private func renderLoop() {
        while true {
            lock.lock()
            if cancelled {
                rendering = false
                lock.unlock()
                return
            }
            let target = wanted
            if target == rendered {
                rendering = false
                lock.unlock()
                return
            }
            lock.unlock()
            guard let image = makeFrame(target) else {
                lock.lock()
                rendered = target
                lock.unlock()
                continue
            }
            lock.lock()
            latest = image
            rendered = target
            lock.unlock()
        }
    }

    /// 水光渐变的不透明度（照参考页 `.sheen` 的 180deg 渐变：0%→0 / 17%→.16 / 26%→.30 / 35%→.12 / 48%→0）
    private static func sheenAlpha(_ u: Double) -> Double {
        if u <= 0 || u >= 0.48 { return 0 }
        if u < 0.17 { return 0.16 * (u / 0.17) }
        if u < 0.26 { return 0.16 + (0.30 - 0.16) * ((u - 0.17) / 0.09) }
        if u < 0.35 { return 0.30 + (0.12 - 0.30) * ((u - 0.26) / 0.09) }
        return 0.12 * (1 - (u - 0.35) / 0.13)
    }

    nonisolated private func makeFrame(_ progress: Double) -> CGImage? {
        let w = width
        let h = height
        let dir = forward ? 1.0 : -1.0
        let p = min(max(progress, 0), 1)
        // 最大横漂：参考页 142px ÷ 432px 屏宽 ≈ 0.33
        let maxX = 0.33 * Double(w)
        let bandH = Double(h) / Double(bandCount)
        // 水光：整体不透明度 sin(πp)·0.85；盒子 inset:-20% 0（高 1.4H），translateY((-32+64p)·DIR %)
        let sheenA = sin(Double.pi * p) * 0.85
        let sheenTop = -0.2 * Double(h) + ((-32 + 64 * p) / 100) * 1.4 * Double(h) * dir
        let sheenH = 1.4 * Double(h)

        let out = outPixels
        let old = oldPixels
        let nw = newPixels
        let rowBytes = bytesPerRow
        let last = w - 1

        for i in 0..<bandCount {
            let s = delays[i]
            let lp = min(max((p - s) / max(1 - s, 0.0001), 0), 1)
            let e = lp * lp * (3 - 2 * lp)
            // 旧层往 -dir 漂走、新层从 +dir 漂进来（参考页的 translateX）
            let shiftOld = Int((maxX * dir * e).rounded())
            let shiftNew = Int((maxX * dir * (1 - e)).rounded())
            let aOld = max(0, 1 - lp * 1.55)
            let aNew = min(max((lp - 0.15) * 1.45, 0), 1)
            let y0 = Int((Double(i) * bandH).rounded())
            let y1 = i == bandCount - 1 ? h : min(h, Int((Double(i + 1) * bandH).rounded()))
            if y0 >= y1 { continue }
            for y in y0..<y1 {
                // 纸色：旧页最左一列（两层都透明时露出来的就是它）
                let bg = old + (y * w + 1) * 4
                let b0 = Double(bg[0]), b1 = Double(bg[1]), b2 = Double(bg[2])
                let sa = StaggerTurnView.sheenAlpha((Double(y) - sheenTop) / sheenH) * sheenA
                var p = out + y * rowBytes
                for x in 0..<w {
                    var r = b0, g = b1, b = b2
                    // 旧层：屏幕 x 处取 old 的 x + shiftOld；越界 = 该层透明
                    let ox = x + shiftOld
                    if aOld > 0 {
                        if ox >= 0 && ox <= last {
                            let o = old + (y * w + ox) * 4
                            r = r * (1 - aOld) + Double(o[0]) * aOld
                            g = g * (1 - aOld) + Double(o[1]) * aOld
                            b = b * (1 - aOld) + Double(o[2]) * aOld
                        }
                        // ⚠️ 漂出画面 = 这一层**透明**（参考页里那层是透明底的文字层）
                        //    ⇒ 什么都不画，露出纸色。**不能**乘 (1 - a)：那是把它当成半透明，
                        //    会把纸色一起压暗 ⇒ 两侧出现灰带（build391 真机录屏抓到的 bug）
                    }
                    // 新层：屏幕 x 处取 new 的 x - shiftNew
                    let nx = x - shiftNew
                    if aNew > 0 {
                        if nx >= 0 && nx <= last {
                            let n = nw + (y * w + nx) * 4
                            r = r * (1 - aNew) + Double(n[0]) * aNew
                            g = g * (1 - aNew) + Double(n[1]) * aNew
                            b = b * (1 - aNew) + Double(n[2]) * aNew
                        }
                        // ⚠️ 同上：漂出画面就是透明，不改底色
                    }
                    // 水光：soft-light 的近似 —— 往白里提一点
                    if sa > 0 {
                        r += (255 - r) * sa * 0.6
                        g += (255 - g) * sa * 0.6
                        b += (255 - b) * sa * 0.6
                    }
                    p[0] = UInt8(clamping: Int(r))
                    p[1] = UInt8(clamping: Int(g))
                    p[2] = UInt8(clamping: Int(b))
                    p[3] = 255
                    p += 4
                }
            }
        }

        let data = Data(bytes: out, count: rowBytes * h)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                       space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: bitmapRaw),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
#endif  // #if os(iOS)
