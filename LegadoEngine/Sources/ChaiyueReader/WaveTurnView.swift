#if os(iOS)
// ⭐ 水波翻页（2026-12-04 · 照用户给的参考视频逐帧量出来重做）
//
// 参考视频实测（60fps 逐帧拆 + 像素级比对 + 字符块匹配）：
//   ① **方向**：前进时新页从**右边**被揭开，波前**从右往左**扫（旧页在左、新页在右）
//   ② **时长**：一次约 1.1~1.35 秒（不是我之前以为的 0.4 秒）
//   ③ **波前轨迹**：前 82% 匀速走完大半程，最后 18% 加速扫完
//   ④ **位移**：波前两侧的内容都被**吸向波前**——旧页内容右移（最多约 5% 屏宽）、
//      新页内容左移（最多约 3.3% 屏宽），离波前越远越弱（约 30% 屏宽内衰减到 0）
//   ⑤ **波前形状**：整体是「中间往左鼓」的一道弧，再叠一点小起伏
//   ⑥ **落定**：最后 14% 位移幅度收到 0 ⇒ 末帧就是新页原图
//   ⑦ 旧页在波前左侧**纹丝不动**（块匹配位移 = 0），新页在波前右侧远端也原位
//
// 做法：旧页、新页各一张快照；每帧现算三张小尺寸图（1/8）——
//   · 遮罩       —— 波前一侧露出新页，软边过渡
//   · 旧页位移图 —— 内容被吸向波前（R 横向、G 纵向）
//   · 新页位移图 —— 同上，方向相反
// 再用 Core Image 自带的 CIDisplacementDistortion（位移）+ CIBlendWithMask（混合）合成。
// ⚠️ 只用系统自带滤镜、不写自定义 kernel ⇒ 不依赖任何需要赌名字的 kernel API
//
// ⭐⭐⭐ **两条血泪**（build380 真机录屏实测）：
//   ① 整屏 3x 有 380 万像素，每帧 GPU 回读 + 上传要 50~250ms ⇒ 像素压到预算内 + 渲染挪到后台线程
//   ② 按墙上时间算进度会把尾巴切掉 ⇒ 帧号 = max(已显示 + 1, min(时间目标, 已渲染))：
//      渲染快就按时间播满 1.2 秒；渲染慢就播已经渲染出来的最新一帧（尾巴不丢，只是变疏）
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

final class WaveTurnView: UIView {
    // ── 后台线程也要碰的：标 nonisolated(unsafe)，由 lock 保护 ──
    nonisolated(unsafe) private let oldImage: CIImage
    nonisolated(unsafe) private let newImage: CIImage
    nonisolated(unsafe) private let forward: Bool
    nonisolated(unsafe) private let context = CIContext()
    nonisolated(unsafe) private let lock = NSLock()
    nonisolated(unsafe) private var frames: [Int: CGImage] = [:]
    nonisolated(unsafe) private var produced = 0
    nonisolated(unsafe) private var consumed = 0
    nonisolated(unsafe) private var cancelled = false
    nonisolated(unsafe) private var producedAll = false

    // ── 只在主线程碰的 ──
    /// 一共几帧：目标时长 1.2 秒（参考视频实测 1.1~1.35 秒）⇒ 40 帧
    nonisolated(unsafe) private let frameCount = 40
    nonisolated(unsafe) private let duration: Double = 1.2
    /// 渲染像素预算：超过就等比缩小（整屏 3x 约 380 万像素，每帧回读要几十毫秒）
    nonisolated(unsafe) private let pixelBudget: Double = 1_400_000
    private let imageView = UIImageView()
    private let renderQueue = DispatchQueue(label: "wave.turn.render", qos: .userInteractive)
    private var link: CADisplayLink?
    private var shown = 0
    private var done = false
    private var startTime: CFTimeInterval = 0
    var onFinish: (() -> Void)?

    init(frame: CGRect, old: CIImage, new: CIImage, forward: Bool) {
        // 两个图同尺寸，按同一比例缩到预算内（观感与分辨率无关：带宽、起伏、推挤都按图宽高算）
        let pixels = Double(old.extent.width) * Double(old.extent.height)
        let scale = pixels > pixelBudget ? (pixelBudget / pixels).squareRoot() : 1
        let transform = CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale))
        oldImage = old.transformed(by: transform)
        newImage = new.transformed(by: transform)
        self.forward = forward
        super.init(frame: frame)
        isOpaque = true
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleToFill
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // ⚠️ 不写 deinit：Swift 6 下 deinit 是 nonisolated，碰不了 CADisplayLink / 渲染队列这些非 Sendable 的隔离属性；
    //    而且 CADisplayLink 强引用 target ⇒ 视图在 link 存活期间根本不会析构 ⇒ 失效只靠 finish() / cancel()

    func start() {
        if let first = makeFrame(0) {
            lock.lock()
            frames[0] = first
            lock.unlock()
            show(first)
        }
        let display = CADisplayLink(target: self, selector: #selector(step(_:)))
        display.add(to: .main, forMode: .common)
        link = display
        renderQueue.async { [weak self] in self?.produce() }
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

    /// 后台按顺序把每一帧都渲染出来，排队等主线程显示
    nonisolated private func produce() {
        for index in 1..<frameCount {
            if isCancelled() { return }
            guard let frame = makeFrame(Double(index) / Double(frameCount - 1)) else { continue }
            lock.lock()
            frames[index] = frame
            produced = index
            // 已经显示过的帧立刻扔掉，别把内存堆起来
            if consumed > 0 { frames = frames.filter { $0.key > consumed } }
            lock.unlock()
            // 别跑太前面：最多领先 6 帧
            while !isCancelled() && ahead() > 6 {
                Thread.sleep(forTimeInterval: 0.003)
            }
        }
        lock.lock()
        producedAll = true
        lock.unlock()
    }

    @objc private func step(_ display: CADisplayLink) {
        guard !done else { return }
        if startTime == 0 { startTime = display.timestamp }
        let elapsed = display.timestamp - startTime
        // 按时间算应该播到第几帧；渲染跟不上时最多跳到「已经渲染出来」的那一帧
        // ⇒ 渲染快：按时间播满 duration；渲染慢：播最新一帧，尾巴不丢，只是变疏
        let want = min(frameCount - 1, Int(elapsed / (duration / Double(frameCount))))
        let next = max(shown + 1, min(want, producedIndex()))
        lock.lock()
        let frame = frames[next]
        frames[next] = nil
        if frame != nil {
            consumed = next
            frames = frames.filter { $0.key > next }
        }
        let allDone = producedAll
        lock.unlock()
        guard let frame else {
            // 渲染全做完了却缺这一帧（Core Image 失败），或拖太久 ⇒ 收尾，别把盖层一直留着
            if allDone || elapsed > 3 { finish() }
            return
        }
        shown = next
        show(frame)
        if next >= frameCount - 1 { finish() }
    }

    /// 已经渲染出来的最高帧号（后台线程在写 ⇒ 加锁读）
    private func producedIndex() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return produced
    }

    private func show(_ frame: CGImage) {
        imageView.layer.contents = frame
    }

    private func finish() {
        guard !done else { return }
        done = true
        cancel()
        onFinish?()
    }

    nonisolated private func ahead() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return produced - consumed
    }

    nonisolated private func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    nonisolated private func makeFrame(_ progress: Double) -> CGImage? {
        let extent = oldImage.extent
        let w = Double(extent.width)
        let h = Double(extent.height)
        guard w > 1, h > 1 else { return nil }
        let cell = 8.0
        let mw = max(2, Int((w / cell).rounded(.up)))
        let mh = max(2, Int((h / cell).rounded(.up)))
        // 位移图的 scale：最大位移约 5% 宽 ⇒ scale 取 12% 宽，8 位图才够细（否则一格 5px 会抖）
        let scale = max(1, w * 0.12)
        // ⚠️ smoothstep 必须写成 makeFrame 里的**局部闭包**：这个 target 开了 `-default-isolation MainActor`，
        //    放在文件作用域的函数会被默认隔离成 @MainActor ⇒ 后台线程（非 isolated）调用它编译不过
        let waveSmoothstep: (Double) -> Double = { t in
            let x = min(max(t, 0), 1)
            return x * x * (3 - 2 * x)
        }

        // ── 波前中心（按图宽归一）──
        // 前 82% 匀速走完大半程，最后 18% 加速扫完（参考视频实测）
        let rush = max(0, (progress - 0.82) / 0.18)
        let center = forward
            ? 0.92 - 0.54 * progress - 0.55 * rush * rush
            : 0.08 + 0.54 * progress + 0.55 * rush * rush
        // 落定：最后 14% 位移幅度收到 0 ⇒ 末帧就是新页原图
        let settle = 1 - waveSmoothstep((progress - 0.86) / 0.14)
        // 波前形状：中间往左鼓的一道弧（鼓点随时间往上走）+ 一点小起伏
        let bulge = 1.0 - 0.8 * progress
        let band = 0.06
        let ramp = 0.30
        let plat = 0.03
        let pullOld = 0.050 * settle
        let pullNew = 0.033 * settle
        let pushDown = 0.006 * settle
        // 前进时新页在波前右侧；后退时在左侧
        let sgn = forward ? 1.0 : -1.0

        var mapOld = [UInt8](repeating: 128, count: mw * mh * 4)
        var mapNew = [UInt8](repeating: 128, count: mw * mh * 4)
        var mask = [UInt8](repeating: 255, count: mw * mh * 4)
        for j in 0..<mh {
            let y = (Double(j) + 0.5) * cell
            let wave = -0.06 * cos(2 * Double.pi * (y / h - bulge))
                + 0.012 * sin(2 * Double.pi * 2.5 * y / h + 2 * Double.pi * 1.5 * progress)
            let front = (center + wave) * w
            for i in 0..<mw {
                let x = (Double(i) + 0.5) * cell
                let u = (x - front) / w
                let index = (j * mw + i) * 4
                // 遮罩：波前一侧露出新页（RGB 与 A 同值 ⇒ 滤镜无论读亮度还是读 alpha 都对）
                let cover = waveSmoothstep(sgn * u / band + 0.5)
                let value = UInt8(clamping: Int(cover * 255))
                mask[index] = value
                mask[index + 1] = value
                mask[index + 2] = value
                mask[index + 3] = value
                // 位移：两侧内容都被吸向波前，离波前越远越弱
                let nearOld = waveSmoothstep(1 - (max(-sgn * u, 0) - plat) / ramp)
                let nearNew = waveSmoothstep(1 - (max(sgn * u, 0) - plat) / ramp)
                // 位移图：R 横向、G 纵向；(通道 - 0.5) * scale = 位移量（源位置 - 屏幕位置）
                let shiftOld = -sgn * pullOld * w * nearOld
                let shiftNew = sgn * pullNew * w * nearNew
                let dropOld = -pushDown * h * nearOld
                let dropNew = -pushDown * h * nearNew
                mapOld[index] = UInt8(clamping: Int((0.5 + shiftOld / scale) * 255))
                mapOld[index + 1] = UInt8(clamping: Int((0.5 + dropOld / scale) * 255))
                mapOld[index + 3] = 255
                mapNew[index] = UInt8(clamping: Int((0.5 + shiftNew / scale) * 255))
                mapNew[index + 1] = UInt8(clamping: Int((0.5 + dropNew / scale) * 255))
                mapNew[index + 3] = 255
            }
        }
        let mapSize = CGSize(width: mw, height: mh)
        let upscale = CGAffineTransform(scaleX: CGFloat(cell), y: CGFloat(cell))
        let oldMap = CIImage(bitmapData: Data(mapOld), bytesPerRow: mw * 4,
                             size: mapSize, format: .RGBA8, colorSpace: nil).transformed(by: upscale)
        let newMap = CIImage(bitmapData: Data(mapNew), bytesPerRow: mw * 4,
                             size: mapSize, format: .RGBA8, colorSpace: nil).transformed(by: upscale)
        let maskMap = CIImage(bitmapData: Data(mask), bytesPerRow: mw * 4,
                              size: mapSize, format: .RGBA8, colorSpace: nil).transformed(by: upscale)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = warped(newImage, by: newMap, scale: Float(scale))
        blend.backgroundImage = warped(oldImage, by: oldMap, scale: Float(scale))
        blend.maskImage = maskMap
        guard let output = blend.outputImage?.cropped(to: extent) else { return nil }
        return context.createCGImage(output, from: extent)
    }

    nonisolated private func warped(_ image: CIImage, by map: CIImage, scale: Float) -> CIImage {
        let filter = CIFilter.displacementDistortion()
        filter.inputImage = image
        filter.displacementImage = map
        filter.scale = scale
        return filter.outputImage ?? image
    }
}
#endif  // #if os(iOS)
