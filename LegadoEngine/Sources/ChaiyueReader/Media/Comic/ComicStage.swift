#if os(iOS)
// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/Media/Comic/ComicStage.swift 搬运**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码 ⭐⭐⭐
// 原文件：App/Sources/Media/Comic/ComicStage.swift
//
// ⚠️⚠️ **与上游的 diff**（只有这些，其余一字未改）⭐⭐⭐：
//   ① `import ReaderModels` → `import ChaiyueModels`、`import ReaderServices` → `import ChaiyueReaderServices`
//      （模块改名，与本仓库其它 vendor 文件一致）⭐⭐⭐
//   ② 整文件包进 `#if os(iOS)`（漫画阅读器用满 UIKit ⇒ macOS/Linux 编不到 ⇒ 与本仓库其它 iOS 界面件一致）⭐⭐⭐
//   ③ `MediaKindStyle.swift` 里 `BookMediaKind` 的三个成员升 public（宿主要用「漫画」角标与「开始看漫画」文案）⭐⭐⭐
//   ④ ⭐⭐⭐ **2026-12-12 掉帧续修：滑动中不做 0.22s 交叉淡入**（录屏实测：15.8% 的帧画面没动）⭐⭐⭐
//      柴阅原版**每张新图都淡入 0.22s** ⇒ 滑动中图片不断在到 ⇒ **一直在做动画**
//      ⇒ 每次淡入都要把一张大图光栅化上屏 ⇒ 卡顿 + 「总感觉不顺畅」⭐⭐⭐
//      ⇒ 现在：**滑动中直接贴图（不动画）**，停下来时才淡入（保留柴阅的观感）⭐⭐⭐
//   ⑥ ⭐⭐⭐ **2026-12-21（图片引擎 ①）：`imageView.layer.drawsAsynchronously = true`**（异步合成）⭐⭐⭐
//      ⇒ 条漫的图又大又长 ⇒ 同步光栅化占住主线程 ⇒ 滑动掉帧 ⭐⭐⭐
//   ⑤ ⭐⭐⭐ **2026-12-15 占位明确化**：没图时除了转圈再显示「第 N 页 · 加载中…」，
//      占位底色加深一点 ⇒ 不再像一块和背景同色的空白（真机反馈「中间出现空白」）⭐⭐⭐
//   ⑥ ⭐⭐⭐ **2026-12-15 包内左缘手势可关**（用户：「漫画左滑返回白屏闪一下，返回不了」）⭐⭐⭐
//      包内 edge 装在跟着跟手位移的内容视图上 ⇒ 内容右移后触点离开它自己的左缘判定区 ⇒ 手势被取消
//      ⇒ 宿主接管左缘返回时（`ComicReaderScreen.hostEdgeBack()`）把 `edge.isEnabled` 置 false ⭐⭐⭐
import SwiftUI
import UIKit

extension UIColor {
    static let comicBg = UIColor.dynamic(light: UIColor(hex: 0xF7F4EF), dark: UIColor(hex: 0x0D0E18))
    static let comicHolder = UIColor.dynamic(light: UIColor(hex: 0x14142B, alpha: 0.08), dark: UIColor(white: 1, alpha: 0.07))
    static let comicInk = UIColor.dynamic(light: UIColor(hex: 0x14142B, alpha: 0.42), dark: UIColor(hex: 0xF5F2EC, alpha: 0.42))
}

/// 条漫与翻页的共同基类：左边缘右滑返回、轻点呼出菜单
class ComicStageController: UIViewController, UIGestureRecognizerDelegate {
    let model: ComicModel
    var onCenterTap: (() -> Void)?
    var onEdgeDrag: ((CGFloat) -> Void)?
    /// 结束时的位移与速度；取消时速度为负
    var onEdgeEnd: ((CGFloat, CGFloat) -> Void)?
    let edge = UIScreenEdgePanGestureRecognizer()

    init(model: ComicModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .comicBg
        view.clipsToBounds = true
        edge.edges = .left
        edge.delegate = self
        edge.addTarget(self, action: #selector(handleEdge(_:)))
        view.addGestureRecognizer(edge)
    }

    /// 放大后没贴着左边时左边缘拖动交给内容平移
    var edgeAllowed: Bool { true }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === edge { return edgeAllowed }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }

    func hideMenu() {
        guard model.menuVisible else { return }
        withAnimation(.easeIn(duration: 0.2)) { model.menuVisible = false }
    }

    @objc private func handleEdge(_ recognizer: UIScreenEdgePanGestureRecognizer) {
        // 整个页面跟着手指移动，位移按窗口坐标算才不会抖
        let dx = max(0, recognizer.translation(in: nil).x)
        switch recognizer.state {
        case .began, .changed:
            onEdgeDrag?(dx)
        case .ended:
            onEdgeEnd?(dx, recognizer.velocity(in: nil).x)
        case .cancelled, .failed:
            onEdgeEnd?(dx, -1)
        default:
            break
        }
    }
}

struct ComicStage: UIViewControllerRepresentable {
    let model: ComicModel
    let mode: ComicMode
    /// ⭐⭐⭐ 包内左缘手势开关（2026-12-15）：宿主接管左缘返回时置 false ⇒ 不与宿主边缘手势打架 ⭐⭐⭐
    var edgeEnabled: Bool = true
    let onCenterTap: () -> Void
    let onEdgeDrag: (CGFloat) -> Void
    let onEdgeEnd: (CGFloat, CGFloat) -> Void

    func makeUIViewController(context: Context) -> ComicStageController {
        let controller: ComicStageController = mode == .strip ? ComicStripController(model: model) : ComicPagerController(model: model)
        updateUIViewController(controller, context: context)
        return controller
    }

    func updateUIViewController(_ controller: ComicStageController, context: Context) {
        // ⭐⭐⭐ 在 viewDidLoad 之前落开关 ⇒ 页内 pan 的 require(toFail: edge) 不会挂在一个已禁用的手势上 ⭐⭐⭐
        controller.edge.isEnabled = edgeEnabled
        controller.onCenterTap = onCenterTap
        controller.onEdgeDrag = onEdgeDrag
        controller.onEdgeEnd = onEdgeEnd
    }
}

// MARK: - 格子

/// 一张图：未到时是同比例占位，失败时可点重试
final class ComicTileView: UIView {
    let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retryButton = UIButton(type: .system)
    /// ⭐⭐⭐ **明确占位文案**（2026-12-15）：没图时不再只是一块和背景几乎同色的空白 ⭐⭐⭐
    private let placeholderLabel = UILabel()
    /// ⭐⭐⭐⭐⭐ **失败原因直接显示在格子里**（2026-12-10 · 真机「漫画一直转圈」）⭐⭐⭐⭐⭐
    ///   ⇒ 原来只有一枚重试图标 ⇒ 用户只看到「转圈」不知道出了什么事
    private let messageLabel = UILabel()
    var onRetry: (() -> Void)?
    private(set) var page: ComicPage?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        // ⭐⭐⭐ **异步合成**（2026-12-21 · 图片引擎 ①）：大图上屏不再占主线程 ⭐⭐⭐
        //   ⇒ 条漫的图又大又长 ⇒ 同步光栅化会把主线程占住 ⇒ 滑动掉帧 ⭐⭐⭐
        imageView.layer.drawsAsynchronously = true
        addSubview(imageView)
        spinner.color = .comicInk
        spinner.hidesWhenStopped = true
        addSubview(spinner)
        placeholderLabel.font = .systemFont(ofSize: 12, weight: .medium)
        placeholderLabel.textColor = .comicInk
        placeholderLabel.textAlignment = .center
        placeholderLabel.isHidden = true
        addSubview(placeholderLabel)
        retryButton.setImage(UIImage.icon("arrow.clockwise", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)), for: .normal)
        retryButton.tintColor = .comicInk
        retryButton.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)
        addSubview(retryButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        // 很高的格子里指示放在首屏能看到的位置
        let y = min(bounds.midY, 180)
        spinner.center = CGPoint(x: bounds.midX, y: y)
        placeholderLabel.frame = CGRect(x: 16, y: y + 18, width: bounds.width - 32, height: 20)
        retryButton.frame = CGRect(x: bounds.midX - 30, y: y - 30, width: 60, height: 60)
        let mw = min(bounds.width - 24, 320)
        messageLabel.frame = CGRect(x: (bounds.width - mw) / 2, y: retryButton.frame.maxY + 6, width: mw, height: 52)
    }

    /// ⭐⭐⭐ **滑动中不淡入**（2026-12-12）⇒ 停下来才淡入 ⭐⭐⭐
    ///   ⚠️ 淡入要每帧重新光栅化一张大图 ⇒ 滑动中不断有图到 ⇒ 一直卡 ⭐⭐⭐
    ///   ⭐ 同一张图重复 show（比例先到、解码后再到）直接早退（2026-12-14）⭐⭐
    func show(_ page: ComicPage, image: UIImage?, failed: Bool, message: String = "", animated: Bool = true) {
        if self.page == page, image != nil, imageView.image === image { return }
        let fresh = self.page == page && imageView.image == nil && image != nil
        self.page = page
        if fresh && animated {
            UIView.transition(with: imageView, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.imageView.image = image
            }
        } else {
            imageView.image = image
        }
        backgroundColor = image == nil ? .comicHolder : .clear
        retryButton.isHidden = image != nil || !failed
        let loading = image == nil && !failed
        if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
        if loading {
            placeholderLabel.text = "第 \(page.page + 1) 页 · 加载中…"
            placeholderLabel.isHidden = false
        } else {
            placeholderLabel.isHidden = true
        }
        // ⭐⭐⭐⭐⭐ 失败原因直接写在格子里（原来只有一枚重试图标）
        messageLabel.text = message
        messageLabel.isHidden = image != nil || message.isEmpty
    }
}

/// 相邻章节加载中或加载失败
final class ComicStatusView: UIView {
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let label = UILabel()
    private let button = UIButton(type: .system)
    var onRetry: (() -> Void)?
    /// 状态没变就不重设（布局每帧都会调 show，改 label/开合动画都是浪费）
    private var didShow = false
    private var shown: ComicChapter?

    override init(frame: CGRect) {
        super.init(frame: frame)
        spinner.color = .comicInk
        spinner.hidesWhenStopped = true
        addSubview(spinner)
        label.font = UIFont.systemFont(ofSize: 14)
        label.textColor = .comicInk
        label.numberOfLines = 4
        label.textAlignment = .center
        addSubview(label)
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.baseBackgroundColor = UIColor(Tok.accent)
        config.baseForegroundColor = UIColor(Tok.onAccent)
        config.attributedTitle = AttributedString("重试", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .semibold)]))
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 28, bottom: 10, trailing: 28)
        button.configuration = config
        button.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ state: ComicChapter?) {
        if didShow, Self.same(shown, state) { return }
        didShow = true
        shown = state
        if case .failed(let message) = state {
            spinner.stopAnimating()
            label.text = message
            label.isHidden = false
            button.isHidden = false
        } else {
            spinner.startAnimating()
            label.isHidden = true
            button.isHidden = true
        }
        setNeedsLayout()
    }

    private static func same(_ a: ComicChapter?, _ b: ComicChapter?) -> Bool {
        switch (a, b) {
        case (nil, nil):
            return true
        case (.loading?, .loading?):
            return true
        case (.failed(let x)?, .failed(let y)?):
            return x == y
        case (.ready(let x)?, .ready(let y)?):
            return x == y
        default:
            return false
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        let size = label.sizeThatFits(CGSize(width: bounds.width - 80, height: 200))
        let buttonSize = button.sizeThatFits(.zero)
        let total = size.height + 16 + buttonSize.height
        var y = bounds.midY - total / 2
        label.frame = CGRect(x: 40, y: y, width: bounds.width - 80, height: size.height)
        y += size.height + 16
        button.frame = CGRect(x: bounds.midX - buttonSize.width / 2, y: y, width: buttonSize.width, height: buttonSize.height)
    }
}

#endif  // #if os(iOS)
