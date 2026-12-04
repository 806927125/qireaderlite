#if os(iOS)
// ⭐ 水波翻页（2026-12-04 · 用户参考视频里的「水波」）
//
// 做法：旧页、新页各拍一张快照；每一帧现算一张小尺寸的「位移图 + 遮罩」：
//   · 遮罩   —— 波前一侧露出新页，软边过渡（波前位置随高度正弦起伏）
//   · 位移图 —— 波前附近的内容被上下推挤（正弦起伏）⇒ 水波感
// 再用 Core Image 自带的 CIDisplacementDistortion（位移）+ CIBlendWithMask（混合）合成。
// ⚠️ 只用系统自带滤镜、不写自定义 kernel ⇒ 不依赖任何需要赌名字的 kernel API
//
// ⭐⭐⭐ **两条血泪**（build380 真机录屏实测）：
//   ① **整屏 3x 有 380 万像素**，每帧 GPU 回读 + 上传要 50~250ms ⇒ 只画得出 6~7 帧、尾巴还被截掉，
//      用户看到的就是「闪一下」。⇒ **像素压到预算内 + 渲染挪到后台线程**。
//   ② **按墙上时间算进度会把尾巴切掉**（渲染一慢，最后几帧直接跳过）。
//      ⇒ **按帧播**：渲染好一帧显示一帧，慢就慢放，一帧都不丢。
//
// ⚠️ Swift 6 + 默认 MainActor 隔离：后台线程只能碰标了 `nonisolated(unsafe)` 的状态，且全部由 `lock` 保护。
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
    /// 一共几帧（60fps 下 24 帧 ≈ 0.4 秒）；后台线程也读 ⇒ nonisolated(unsafe)
    nonisolated(unsafe) private let frameCount = 24
    /// 渲染像素预算：超过就等比缩小（整屏 3x 约 380 万像素）
    nonisolated(unsafe) private let pixelBudget: Double = 1_500_000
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
            produced += 1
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
        let next = shown + 1
        lock.lock()
        let frame = frames[next]
        frames[next] = nil
        let allDone = producedAll
        if frame != nil { consumed = next }
        lock.unlock()
        guard let frame else {
            // 渲染全做完了却缺这一帧（Core Image 失败），或拖太久 ⇒ 收尾，别把盖层一直留着
            if allDone || display.timestamp - startTime > 2 { finish() }
            return
        }
        shown = next
        show(frame)
        if next >= frameCount - 1 { finish() }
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
        var displacement = [UInt8](repeating: 128, count: mw * mh * 4)
        var mask = [UInt8](repeating: 255, count: mw * mh * 4)
        // 缓入缓出；波前从屏外一侧扫到另一侧屏外
        let eased = progress < 0.5 ? 2 * progress * progress : 1 - pow(-2 * progress + 2, 2) / 2
        let span = w * 1.3
        let front = forward ? -0.15 * w + span * eased : 1.15 * w - span * eased
        let band = w * 0.10
        let sway = w * 0.030
        let waveLength = max(120, h * 0.2)
        let phase = eased * 5
        let push = h * 0.010
        let scale = max(1, h * 0.06)
        for j in 0..<mh {
            let y = (Double(j) + 0.5) * cell
            let edge = front + sway * sin(2 * Double.pi * y / waveLength + phase)
            let ripple = sin(2 * Double.pi * y / (waveLength * 0.8) - phase * 1.7)
            for i in 0..<mw {
                let x = (Double(i) + 0.5) * cell
                let d = (x - edge) / band
                let cover = forward ? 0.5 - d : 0.5 + d
                let value = UInt8(clamping: Int(min(max(cover, 0), 1) * 255))
                let index = (j * mw + i) * 4
                // 遮罩：RGB 与 A 同值 ⇒ 滤镜无论读亮度还是读 alpha 都对
                mask[index] = value
                mask[index + 1] = value
                mask[index + 2] = value
                mask[index + 3] = value
                // 位移图：R 居中（不横移），G 编码上下推挤量
                let dy = push * exp(-d * d * 1.5) * ripple
                displacement[index + 1] = UInt8(clamping: Int((0.5 + dy / scale) * 255))
                displacement[index + 3] = 255
            }
        }
        let mapSize = CGSize(width: mw, height: mh)
        let upscale = CGAffineTransform(scaleX: CGFloat(cell), y: CGFloat(cell))
        let displacementMap = CIImage(bitmapData: Data(displacement), bytesPerRow: mw * 4,
                                     size: mapSize, format: .RGBA8, colorSpace: nil).transformed(by: upscale)
        let maskMap = CIImage(bitmapData: Data(mask), bytesPerRow: mw * 4,
                              size: mapSize, format: .RGBA8, colorSpace: nil).transformed(by: upscale)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = warped(newImage, by: displacementMap, scale: Float(scale))
        blend.backgroundImage = warped(oldImage, by: displacementMap, scale: Float(scale))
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
