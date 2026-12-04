#if os(iOS)
// ⭐ 水波翻页（2026-12-04 · 用户参考视频里的「水波」）
//
// 做法：旧页、新页各拍一张快照；每一帧现算一张小尺寸的「位移图 + 遮罩」：
//   · 遮罩   —— 波前一侧露出新页，软边过渡（波前位置随高度正弦起伏）
//   · 位移图 —— 波前附近的内容被上下推挤（正弦起伏）⇒ 水波感
// 再用 Core Image 自带的 CIDisplacementDistortion（位移）+ CIBlendWithMask（混合）合成。
// ⚠️ 只用系统自带滤镜、不写自定义 kernel ⇒ 不依赖任何需要赌名字的 kernel API
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

final class WaveTurnView: UIView {
    private let oldImage: CIImage
    private let newImage: CIImage
    private let forward: Bool
    private let duration: CFTimeInterval = 0.38
    private let context = CIContext()
    private let imageView = UIImageView()
    private var link: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var done = false
    var onFinish: (() -> Void)?

    init(frame: CGRect, old: CIImage, new: CIImage, forward: Bool) {
        oldImage = old
        newImage = new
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

    // ⚠️ 不写 deinit：Swift 6 下 deinit 是 nonisolated，碰不了 CADisplayLink 这种非 Sendable 的隔离属性；
    //    而且 CADisplayLink 强引用 target ⇒ 视图在 link 存活期间根本不会析构 ⇒ 失效只靠 finish() / cancel()
    func start() {
        render(progress: 0)
        let display = CADisplayLink(target: self, selector: #selector(step(_:)))
        display.add(to: .main, forMode: .common)
        link = display
    }

    /// 立刻收尾（连点翻页或换翻页方式时用）
    func finishNow() { finish() }

    /// 直接撤掉，不回调
    func cancel() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ display: CADisplayLink) {
        if startTime == 0 { startTime = display.timestamp }
        let progress = min(1, max(0, (display.timestamp - startTime) / duration))
        render(progress: progress)
        if progress >= 1 { finish() }
    }

    private func finish() {
        guard !done else { return }
        done = true
        cancel()
        onFinish?()
    }

    private func render(progress: Double) {
        let extent = oldImage.extent
        let w = Double(extent.width)
        let h = Double(extent.height)
        guard w > 1, h > 1 else { return }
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
        guard let output = blend.outputImage?.cropped(to: extent),
              let cg = context.createCGImage(output, from: extent) else { return }
        imageView.image = UIImage(cgImage: cg)
    }

    private func warped(_ image: CIImage, by map: CIImage, scale: Float) -> CIImage {
        let filter = CIFilter.displacementDistortion()
        filter.inputImage = image
        filter.displacementImage = map
        filter.scale = scale
        return filter.outputImage ?? image
    }
}
#endif  // #if os(iOS)
