#if os(iOS)
// ⭐ 水波翻页（2026-12-04 重做：CPU 逐像素渲染 + 跟手）
//
// build382 真机录屏（60fps 逐帧）量出来的结论：
//   ① 波前方向、弧形波前、软边都对：前进时新页从右揭开、波前从右往左扫
//   ② **位移完全没生效** —— 旧页在波前左侧任何距离（70/130/200/300px）的块匹配位移都是 0，
//      也就是 `CIDisplacementDistortion` 在真机上根本没产生位移 ⇒ 画面只剩一道「软边擦除」，没有波纹
//   ③ 动画实际只跑了约 0.65 秒（设计是 1.2 秒）
//
// 这次：
//   · **位移改成 CPU 逐像素做**，不再依赖任何 Core Image 滤镜 ⇒ 行为完全可控、可复现
//   · 波前两侧内容被吸向波前 + 一道跟着波前走的纵向正弦 ⇒ 文字和页脚进度条都会真的「荡」起来
//   · 波前处压一道很淡的暗线，像水面的波峰
//   · **跟手**：拖动时波前跟着手指走，松手才补完或退回；点按才是整段播放
//
// ⚠️ 渲染全部走 CPU：两张快照先光栅化成 RGBA8，每帧按「波前距离表」逐像素取样。
//    1/8 分辨率的位移图 + 8 位量化会让位移糊成 0（build382 就是这么丢的），这里按像素算，没有这个问题。
import UIKit

final class WaveTurnView: UIView {
    // ── 输入：旧页 / 新页光栅化成的 RGBA8 ──
    nonisolated(unsafe) private let width: Int
    nonisolated(unsafe) private let height: Int
    nonisolated(unsafe) private let bytesPerRow: Int
    nonisolated(unsafe) private let oldPixels: UnsafeMutablePointer<UInt8>
    nonisolated(unsafe) private let newPixels: UnsafeMutablePointer<UInt8>
    nonisolated(unsafe) private let outPixels: UnsafeMutablePointer<UInt8>
    nonisolated(unsafe) private let frontRow: UnsafeMutablePointer<Int32>
    nonisolated(unsafe) private let tabCover: UnsafeMutablePointer<Int32>
    nonisolated(unsafe) private let tabDxOld: UnsafeMutablePointer<Int32>
    nonisolated(unsafe) private let tabDxNew: UnsafeMutablePointer<Int32>
    nonisolated(unsafe) private let tabDy: UnsafeMutablePointer<Int32>
    nonisolated(unsafe) private let tabShade: UnsafeMutablePointer<Int32>
    nonisolated(unsafe) private let tabCount: Int
    nonisolated(unsafe) private let tabZone: Int
    nonisolated(unsafe) private let colorSpace = CGColorSpaceCreateDeviceRGB()
    nonisolated(unsafe) private let bitmapRaw = CGImageAlphaInfo.premultipliedLast.rawValue
    nonisolated(unsafe) private let forward: Bool

    /// 波前起点 / 终点（按图宽归一）。前进：新页从右揭开，波前从右往左扫；后退反过来
    nonisolated(unsafe) private let startFront: Double
    nonisolated(unsafe) private let endFront: Double
    /// 整段播放时长（参考视频实测 1.1~1.35 秒）
    nonisolated(unsafe) private let fullDuration: Double = 1.2

    // ── 渲染线程（后台队列 + 最新优先）──
    nonisolated(unsafe) private let renderQueue = DispatchQueue(label: "wave.turn.render", qos: .userInteractive)
    nonisolated(unsafe) private let lock = NSLock()
    nonisolated(unsafe) private var wanted: Double = .nan
    nonisolated(unsafe) private var rendered: Double = .nan
    nonisolated(unsafe) private var rendering = false
    nonisolated(unsafe) private var cancelled = false
    nonisolated(unsafe) private var latest: CGImage?

    // ── 只在主线程碰的 ──
    private let imageView = UIImageView()
    private var link: CADisplayLink?
    private var front: Double
    private var settling = false
    private var settleFrom = 0.0
    private var settleTo = 0.0
    private var settleStart: CFTimeInterval = 0
    private var settleDuration = 0.0
    private var pendingFinish = false
    private var pendingSince: CFTimeInterval = 0
    private var done = false
    /// 这一趟最后是「翻过去」还是「退回来」：点按 = 翻；拖动中被打断 = 退回；松手才定
    private var commitIntent = true
    var onFinish: ((Bool) -> Void)?

    init(frame: CGRect, old: UIImage, new: UIImage, forward: Bool) {
        // 按位图像素算预算（UIImage.size 是点，不是像素）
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
        // ⭐⭐⭐ **不要预填**（2026-12-06 用户：「有时候滑动会卡顿」· 水波动画照旧，不砍）⭐⭐⭐
        //   init 在**主线程**跑，而 1.4M 像素 × 3 个缓冲区 ≈ **16.8MB 的 memset**
        //   ⇒ 每次翻页起手都白掉 1~3 帧 ⭐⭐⭐
        //   为什么可以不填：
        //     · old / new：rasterize 会把整块画满（拿不到位图才走 fill 兜底）
        //     · out：makeFrame 每帧把整块写满（逐像素循环覆盖 h × w × 4 字节）
        oldPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)
        newPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)
        outPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)
        frontRow = UnsafeMutablePointer<Int32>.allocate(capacity: h)
        frontRow.initialize(repeating: 0, count: h)
        let zone = max(2, Int(Double(w) * 0.26))
        tabZone = zone
        tabCount = zone * 2 + 1
        tabCover = UnsafeMutablePointer<Int32>.allocate(capacity: tabCount)
        tabDxOld = UnsafeMutablePointer<Int32>.allocate(capacity: tabCount)
        tabDxNew = UnsafeMutablePointer<Int32>.allocate(capacity: tabCount)
        tabDy = UnsafeMutablePointer<Int32>.allocate(capacity: tabCount)
        tabShade = UnsafeMutablePointer<Int32>.allocate(capacity: tabCount)
        tabCover.initialize(repeating: 0, count: tabCount)
        tabDxOld.initialize(repeating: 0, count: tabCount)
        tabDxNew.initialize(repeating: 0, count: tabCount)
        tabDy.initialize(repeating: 0, count: tabCount)
        tabShade.initialize(repeating: 256, count: tabCount)
        self.forward = forward
        startFront = forward ? 1.0 : 0.0
        endFront = forward ? -0.22 : 1.22
        front = forward ? 1.0 : 0.0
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
        frontRow.deallocate()
        tabCover.deallocate()
        tabDxOld.deallocate()
        tabDxNew.deallocate()
        tabDy.deallocate()
        tabShade.deallocate()
    }

    /// 兜底填白：**只有**「拿不到位图 / 建不出 context」才走这里
    /// （正常路径整块会被 draw 画满，所以 init 里不用预填 ⇒ 省掉主线程 16.8MB memset）⭐⭐⭐
    private func fill(_ buffer: UnsafeMutablePointer<UInt8>) {
        buffer.initialize(repeating: 255, count: bytesPerRow * height)
    }

    private func rasterize(_ image: CGImage?, into buffer: UnsafeMutablePointer<UInt8>) {
        guard let image else { fill(buffer); return }
        guard let ctx = CGContext(data: buffer, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapRaw) else {
            fill(buffer)
            return
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    // MARK: - 对外

    /// 逐帧驱动：点按、拖动、松手三条路都要有它
    /// ⚠️ build383 真机录屏抓到的大坑：拖动路径原来**从来不建 CADisplayLink**，
    ///    于是松手后的「补完/退回」没人推进 ⇒ 水波盖层永远留在屏幕上，底下的页面却一直在换
    private func ensureLink() {
        guard !done, link == nil else { return }
        let display = CADisplayLink(target: self, selector: #selector(step(_:)))
        display.add(to: .main, forMode: .common)
        link = display
    }

    /// 点按翻页：整段播放（先同步把第一帧摆上，免得底下那页闪一下）
    func start() {
        guard !done else { return }
        commitIntent = true
        front = startFront
        if let first = makeFrame(front) { imageView.layer.contents = first }
        lock.lock()
        rendered = front
        lock.unlock()
        ensureLink()
        beginSettle(to: endFront, duration: fullDuration)
    }

    /// 跟手：把波前放到手指所在的横向位置（按图宽归一，0...1）
    func drag(to front: Double) {
        guard !done else { return }
        ensureLink()
        settling = false
        pendingFinish = false
        commitIntent = false
        self.front = min(max(front, 0), 1)
        request(self.front)
        showLatest()
    }

    /// 松手：commit 就补完，否则退回起点
    func release(commit: Bool) {
        guard !done, !settling else { return }
        ensureLink()
        commitIntent = commit
        let target = commit ? endFront : startFront
        beginSettle(to: target, duration: settleTime(to: target))
    }

    /// 立刻收尾（连点翻页或换翻页方式时用）
    func finishNow() { finish() }

    /// 直接撤掉，不回调
    func cancel() {
        link?.invalidate()
        link = nil
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    // MARK: - 进度

    private func settleTime(to target: Double) -> Double {
        let span = abs(endFront - startFront)
        let remaining = span > 0 ? abs(target - front) / span : 1
        return max(0.2, min(fullDuration, remaining * fullDuration))
    }

    private func beginSettle(to target: Double, duration: Double) {
        settling = true
        settleFrom = front
        settleTo = target
        settleDuration = max(0.05, duration)
        settleStart = CACurrentMediaTime()
    }

    @objc private func step(_ display: CADisplayLink) {
        guard !done else { return }
        if settling {
            let t = min(1, max(0, (CACurrentMediaTime() - settleStart) / settleDuration))
            // 缓出：松手后要接得住手指的余速
            let eased = 1 - pow(1 - t, 2.2)
            front = settleFrom + (settleTo - settleFrom) * eased
            if t >= 1 {
                front = settleTo
                settling = false
                pendingFinish = true
                pendingSince = CACurrentMediaTime()
            }
        }
        request(front)
        showLatest()
        // 末帧渲染出来就收尾；万一渲染线程卡住，半秒后也照样收尾，别把盖层一直留着
        if pendingFinish, hasRendered(front) || CACurrentMediaTime() - pendingSince > 0.5 { finish() }
    }

    private func hasRendered(_ front: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return rendered == front
    }

    private func request(_ front: Double) {
        lock.lock()
        wanted = front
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

    /// 最新优先：只画「现在最想要的那一帧」，中间落后的直接跳过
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

    nonisolated private func makeFrame(_ front: Double) -> CGImage? {
        let w = width
        let h = height
        let dir = forward ? 1.0 : -1.0
        let sgn = dir
        let span = endFront - startFront
        let travel = span == 0 ? 0 : min(max((front - startFront) / span, 0), 1)
        // ⚠️ smoothstep 必须写成 makeFrame 里的局部闭包：这个 target 开了 `-default-isolation MainActor`，
        //    文件作用域的函数会被默认隔离成 @MainActor ⇒ 后台线程（非 isolated）调用它编译不过
        let smooth: (Double) -> Double = { t in
            let x = min(max(t, 0), 1)
            return x * x * (3 - 2 * x)
        }
        // 位移幅度：快到终点时收到 0 ⇒ 末帧就是新页原图
        let amp = smooth(dir * (front - endFront) / 0.35)
        let bulge = 1.0 - 0.8 * travel
        let phase = 2 * Double.pi * 1.5 * travel

        // ── 波前形状：中间往左鼓的一道弧（鼓点随时间往上走）+ 一点小起伏 ──
        for y in 0..<h {
            let v = (Double(y) + 0.5) / Double(h)
            let wave = -0.07 * cos(2 * Double.pi * (v - bulge))
                + 0.022 * sin(2 * Double.pi * 2.5 * v + phase)
            frontRow[y] = Int32(((front + wave) * Double(w)).rounded())
        }

        // ── 距离表：只跟「离波前多远」有关，一帧算一次 ──
        let zone = tabZone
        let count = tabCount
        let band = 0.08
        let plat = 0.03
        let ramp = 0.24
        let pullOld = 0.075
        let pullNew = 0.050
        let ripHeight = 0.010
        let rippleLen = 0.22
        let ripEnv = 0.20
        // 波前那道暗线：build386 真机截图量出来 shadeEnv = 0.06 时整条压暗带 16.7% 屏宽（太宽），
        // 收到 0.010 ⇒ 约 2.9% 屏宽的一条细线（去掉它就没有任何压暗，剩下全是位移和水波）
        let shadeAmp = 0.05
        let shadeEnv = 0.010
        for i in 0..<count {
            let u = Double(i - zone) / Double(w)
            let cover = smooth(sgn * u / band + 0.5)
            let nearOld = smooth(1 - (max(-sgn * u, 0) - plat) / ramp)
            let nearNew = smooth(1 - (max(sgn * u, 0) - plat) / ramp)
            tabCover[i] = Int32(min(max(cover * 255, 0), 255))
            tabDxOld[i] = Int32((-sgn * pullOld * Double(w) * nearOld * amp).rounded())
            tabDxNew[i] = Int32((sgn * pullNew * Double(w) * nearNew * amp).rounded())
            // 纵向水波：只在波前附近，随波前一起走
            let env = exp(-(u / ripEnv) * (u / ripEnv))
            let dy = amp * ripHeight * Double(h) * env * sin(2 * Double.pi * u / rippleLen - phase)
            tabDy[i] = Int32(dy.rounded())
            let shade = 1 - shadeAmp * amp * exp(-(u / shadeEnv) * (u / shadeEnv))
            tabShade[i] = Int32(min(max(shade * 256, 0), 256))
        }

        // ── 逐像素 ──
        let out = outPixels
        let old = oldPixels
        let nw = newPixels
        let rowBytes = bytesPerRow
        let last = count - 1
        let maxX = w - 1
        let maxY = h - 1
        for y in 0..<h {
            let fy = Int(frontRow[y])
            var p = out + y * rowBytes
            for x in 0..<w {
                var idx = x - fy + zone
                if idx < 0 { idx = 0 } else if idx > last { idx = last }
                let c = Int(tabCover[idx])
                let s = Int(tabShade[idx])
                var sy = y + Int(tabDy[idx])
                if sy < 0 { sy = 0 } else if sy > maxY { sy = maxY }
                var ox = x + Int(tabDxOld[idx])
                if ox < 0 { ox = 0 } else if ox > maxX { ox = maxX }
                let po = old + (sy * w + ox) * 4
                if c <= 0 {
                    if s == 256 {
                        p[0] = po[0]; p[1] = po[1]; p[2] = po[2]
                    } else {
                        p[0] = UInt8((Int(po[0]) * s) >> 8)
                        p[1] = UInt8((Int(po[1]) * s) >> 8)
                        p[2] = UInt8((Int(po[2]) * s) >> 8)
                    }
                } else {
                    var nx = x + Int(tabDxNew[idx])
                    if nx < 0 { nx = 0 } else if nx > maxX { nx = maxX }
                    let pn = nw + (sy * w + nx) * 4
                    if c >= 255 {
                        if s == 256 {
                            p[0] = pn[0]; p[1] = pn[1]; p[2] = pn[2]
                        } else {
                            p[0] = UInt8((Int(pn[0]) * s) >> 8)
                            p[1] = UInt8((Int(pn[1]) * s) >> 8)
                            p[2] = UInt8((Int(pn[2]) * s) >> 8)
                        }
                    } else {
                        let k = 255 - c
                        p[0] = UInt8((Int(po[0]) * k + Int(pn[0]) * c) / 255)
                        p[1] = UInt8((Int(po[1]) * k + Int(pn[1]) * c) / 255)
                        p[2] = UInt8((Int(po[2]) * k + Int(pn[2]) * c) / 255)
                    }
                }
                p[3] = 255
                p += 4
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
