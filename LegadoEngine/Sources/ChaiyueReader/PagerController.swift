#if os(iOS)
// ⭐⭐⭐⭐⭐ **平台条件编译补丁**（2026-11-25 · 柴阅阅读器整包 vendor · 子任务 A「编译闭环」）
//
// ⚠️ **为什么需要**：阅读器界面用满 UIKit（`UIScreen` / `UIApplication` / `UIImpactFeedbackGenerator` …）
//   ⇒ **iOS-only** ⇒ Linux 沙盒编不到 SwiftUI/UIKit ⇒ 若不隔离，**整个包的 Linux 编译门禁全废** ⭐⭐⭐
//   ⇒ 用 `#if canImport(UIKit)` 包裹：**Apple 平台功能完全不变**，Linux 上跳过这段界面代码 ⭐⭐⭐
//   ⇒ 与上游的 diff（**2026-12-13 更新**：不止那两行了 ⇒ 去掉下面这些才能回到柴阅原样）⭐⭐⭐
//   ① **恢复进度时的三处竞态**（用户「重进书本回到退出时的页」· 数据侧本就正确，是视图在打架）⭐⭐⭐
//      · `needsReload` + `reloadIfPending()`：`reload()` 撞上 `busy` 不再**直接丢**
//        （丢了 ⇒ SwiftUI 那边 version 已更新 ⇒ 永远不再触发 reload ⇒ 界面停在占位的第 0 页）⭐⭐⭐
//      · `wasTurning`：仿真 pageCurl 对**非动画**的 `setViewControllers` 也会补发
//        `didFinishAnimating(completed: true)` ⇒ 那个「摆第 0 页占位」的伪回调若晚于进度恢复到达
//        ⇒ `didShow(第 0 页)` 把刚恢复的页码打回 0 ⇒ 「章对了、页没了」⭐⭐⭐
//        ⇒ 现在只认「真的在翻页」（回调前 busy 为真）才 didShow ⭐⭐⭐
//   ② 各出口（翻页完成 / 水波 / 仿真 / 拖拽结束）都补一次 `reloadIfPending()`⭐⭐⭐
import ChaiyueReaderKit
import CoreImage
import SwiftUI
import UIKit

/// 承载一页的控制器（UIPageViewController 需要）
final class PageController: UIViewController {
    let pageView = PageView()
    var pointer: PagePointer { pageView.pointer ?? PagePointer(chapter: 0, page: 0) }

    override func loadView() {
        view = pageView
    }
}

/// 分页翻页：仿真（系统卷页）、平移（横向滚动）、覆盖（当前页滑走露出下一页）、无动画
final class PagerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    let model: ReaderModel
    private(set) var style: PageTurnStyle
    var onCenterTap: (() -> Void)?

    private var pageVC: UIPageViewController?
    private var topPage = PageView()
    private var bottomPage = PageView()
    private var shadow = CAGradientLayer()
    private var pan: UIPanGestureRecognizer?
    private var dragTarget: (pointer: PagePointer, forward: Bool)?
    private var busy = false
    /// 翻页进行中收到的重建请求：等这次翻完再补上，别把恢复进度的那一次重建丢掉
    private var needsReload = false
    private var animator: UIViewPropertyAnimator?
    /// 首页往前、末页往后拖：没有目标页，只做橡皮筋
    private var rubberBanding = false
    private lazy var selection = TextSelection(model: model)
    private weak var waveView: WaveTurnView?
    private weak var staggerView: StaggerTurnView?
    /// 错位拖动：当前进度（0…1，1 = 拖满屏宽的 52%）
    private var staggerProgress = 0.0
    /// 水波拖动：方向与当前波前（按图宽归一）
    private var waveForward = true
    private var waveFront = 1.0

    init(model: ReaderModel, style: PageTurnStyle) {
        self.model = model
        self.style = style
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.commitVisible = nil
        view.clipsToBounds = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.4
        press.delegate = self
        view.addGestureRecognizer(press)
        selection.onActiveChange = { [weak self] active in
            guard let self, let pageVC else { return }
            // 选字期间停用系统翻页手势，拖动选择手柄不会翻页
            pageVC.dataSource = active ? nil : self
        }
        build()
        #if DEBUG
        debugSelect()
        #endif
    }

    // MARK: - 构建

    func setStyle(_ newStyle: PageTurnStyle) {
        guard newStyle != style else { return }
        style = newStyle
        build()
    }

    private func build() {
        settleAnimation()
        selection.end()
        pageVC?.willMove(toParent: nil)
        pageVC?.view.removeFromSuperview()
        pageVC?.removeFromParent()
        pageVC = nil
        topPage.removeFromSuperview()
        bottomPage.removeFromSuperview()
        if let pan { view.removeGestureRecognizer(pan) }
        pan = nil
        waveView?.cancel()
        waveView?.removeFromSuperview()
        waveView = nil
        staggerView?.cancel()
        staggerView?.removeFromSuperview()
        staggerView = nil
        busy = false
        needsReload = false
        dragTarget = nil
        rubberBanding = false

        switch style {
        case .curl:
            let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal, options: nil)
            controller.isDoubleSided = false
            controller.dataSource = self
            controller.delegate = self
            addChild(controller)
            controller.view.frame = view.bounds
            controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(controller.view)
            controller.didMove(toParent: self)
            for recognizer in controller.gestureRecognizers where recognizer is UITapGestureRecognizer {
                recognizer.isEnabled = false
            }
            pageVC = controller
            controller.setViewControllers([makePage(model.pointer)], direction: .forward, animated: false)
        case .slide, .scroll, .none, .vertical, .wave, .stagger:
            for page in [bottomPage, topPage] {
                page.frame = view.bounds
                page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                page.onRetry = { [weak self] chapter in self?.model.retry(chapter) }
                view.addSubview(page)
            }
            shadow.colors = [UIColor.black.withAlphaComponent(0.2).cgColor, UIColor.black.withAlphaComponent(0.06).cgColor,
                             UIColor.clear.cgColor]
            shadow.locations = [0, 0.35, 1]
            shadow.startPoint = CGPoint(x: 0, y: 0.5)
            shadow.endPoint = CGPoint(x: 1, y: 0.5)
            shadow.opacity = 0
            topPage.layer.addSublayer(shadow)
            topPage.configure(model.pointer, model: model)
            bottomPage.isHidden = true
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
            pan = recognizer
        }
    }

    private func makePage(_ pointer: PagePointer) -> PageController {
        let controller = PageController()
        controller.loadViewIfNeeded()
        controller.pageView.onRetry = { [weak self] chapter in self?.model.retry(chapter) }
        controller.pageView.configure(pointer, model: model)
        return controller
    }

    /// 排版或主题变化后重建当前页
    func reload() {
        settleAnimation()
        // ⭐⭐⭐ **翻页动画进行中不能直接重建，但也不能丢**（2026-12-13 「重进回到第一页」）：
        //   恢复进度的那次 version 递增若正好撞上 busy ⇒ 以前直接 return ⇒ SwiftUI 那边
        //   coordinator.version 已更新 ⇒ **永远不会再触发 reload** ⇒ 界面停在占位的第 0 页 ⭐⭐⭐
        //   ⇒ 记下来，等 busy 落下的每个出口补一次 rebuild ⭐⭐⭐
        if busy {
            needsReload = true
            return
        }
        needsReload = false
        selection.end()
        if let pageVC {
            pageVC.setViewControllers([makePage(model.pointer)], direction: .forward, animated: false)
        } else {
            topPage.frame = view.bounds
            topPage.configure(model.pointer, model: model)
            bottomPage.isHidden = true
        }
    }

    /// busy 落下后补上欠着的重建（恢复进度 / 排版变化）
    private func reloadIfPending() {
        guard needsReload else { return }
        needsReload = false
        reload()
    }

    // MARK: - 点按

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        if selection.isActive {
            selection.end()
            return
        }
        if !model.menuVisible, !busy, performTapTarget(recognizer) { return }
        let x = recognizer.location(in: view).x
        let width = view.bounds.width
        // ⭐⭐⭐ 【改造】点击区域自定义（2026-12-17）：左/中/右各按设置的动作分发；
        //   菜单在场时任何点按都收菜单（原行为）；「两侧都翻页」开着 ⇒ 左右强制下一页 ⭐⭐⭐
        if model.menuVisible {
            onCenterTap?()
            return
        }
        let action: TapZoneAction
        if x < width / 3 {
            action = model.settings.tapToTurnBothSides ? .next : model.settings.tapLeft
        } else if x < width * 2 / 3 {
            action = model.settings.tapCenter
        } else {
            action = model.settings.tapToTurnBothSides ? .next : model.settings.tapRight
        }
        switch action {
        case .menu: onCenterTap?()
        case .previous: turn(forward: false)
        case .next: turn(forward: true)
        case .none: break
        }
    }

    /// 点在段评气泡或带点按脚本的图片上时执行它
    private func performTapTarget(_ recognizer: UITapGestureRecognizer) -> Bool {
        let page = pageVC.flatMap { ($0.viewControllers?.first as? PageController)?.pageView } ?? topPage
        guard let pointer = page.pointer, let metrics = model.metrics,
              case .text(let layout, var index) = model.content(pointer) else { return false }
        var location = recognizer.location(in: page)
        // ⭐⭐⭐ 【改造】横屏双页：点在右栏 ⇒ 坐标平移回左栏框、目标页 +1 ⭐⭐⭐
        if model.dualActive, location.x > metrics.textFrame.maxX + metrics.columnGap / 2 {
            location.x -= metrics.textFrame.width + metrics.columnGap
            index += 1
        }
        guard index < layout.pageCount else { return false }
        let point = CGPoint(x: location.x - metrics.textFrame.minX, y: location.y - metrics.textFrame.minY)
        guard let target = layout.tapTarget(at: point, page: index) else { return false }
        model.perform(target, chapter: layout.chapterIndex)
        return true
    }

    @objc private func handlePress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        beginSelection { recognizer.location(in: $0) }
    }

    private func beginSelection(at location: (UIView) -> CGPoint) {
        guard !model.menuVisible, !busy, let metrics = model.metrics else { return }
        let page = pageVC.flatMap { ($0.viewControllers?.first as? PageController)?.pageView } ?? topPage
        guard var pointer = page.pointer else { return }
        var frame = metrics.textFrame
        let point = location(page)
        // ⭐⭐⭐ 【改造】横屏双页：长按右栏 ⇒ 选字框平移到右栏、选的是下一页 ⭐⭐⭐
        if model.dualActive, point.x > frame.maxX + metrics.columnGap / 2 {
            frame = frame.offsetBy(dx: frame.width + metrics.columnGap, dy: 0)
            pointer.page += 1
        }
        guard selection.begin(in: page, frame: frame, pointer: pointer, at: point) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    #if DEBUG
    /// `-selectAt x,y`：正文排好后在该点模拟长按
    private func debugSelect(attempt: Int = 0) {
        guard let raw = DebugLaunch.flag("selectAt"), attempt < 90 else { return }
        let parts = raw.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            if attempt >= 3, topPage.pointer != nil, model.layout(model.pointer.chapter) != nil {
                beginSelection { _ in CGPoint(x: parts[0], y: parts[1]) }
            }
            if !selection.isActive { debugSelect(attempt: attempt + 1) }
        }
    }
    #endif

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let textView = selection.textView, let touched = touch.view, touched.isDescendant(of: textView) { return false }
        return !(touch.view is UIControl)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === pan {
            guard !model.menuVisible, !selection.isActive, let pan else { return false }
            // 按手指已挪动的方向判断；慢慢拖时瞬时速度接近 0，按速度判断会让手势失败、页面不动
            let moved = pan.translation(in: view)
            if abs(moved.x) + abs(moved.y) > 1 { return abs(moved.x) > abs(moved.y) * 0.8 }
            let velocity = pan.velocity(in: view)
            return abs(velocity.x) >= abs(velocity.y)
        }
        return true
    }

    // MARK: - 翻页

    func refreshSpoken() {
        let pages = pageVC.map { ($0.viewControllers ?? []).compactMap { ($0 as? PageController)?.pageView } } ?? [topPage, bottomPage]
        pages.forEach { $0.refreshSpoken(model: model) }
    }

    func turn(forward: Bool) {
        // 连点时上一页的动画直接收尾，不吞掉这次点按
        settleAnimation()
        guard !busy else { return }
        selection.end()
        let current = model.pointer
        guard let target = forward ? model.next(after: current) : model.previous(before: current) else {
            bounce(forward: forward)
            return
        }
        if let pageVC {
            busy = true
            pageVC.setViewControllers([makePage(target)], direction: forward ? .forward : .reverse, animated: true) { [weak self] _ in
                guard let self else { return }
                busy = false
                model.didShow(target)
                reloadIfPending()
            }
            return
        }
        if style == .wave {
            runWave(target: target, forward: forward)
            return
        }
        if style == .stagger {
            runStagger(target: target, forward: forward)
            return
        }
        if style == .none {
            topPage.configure(target, model: model)
            model.didShow(target)
            return
        }
        prepareSlide(target, forward: forward)
        updateShadow(progress: 0.5)
        finishSlide(complete: true, velocity: 0)
    }

    private func bounce(forward: Bool) {
        guard pageVC == nil, !busy, style != .none else { return }
        let dx: CGFloat = forward ? -14 : 14
        UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.topPage.transform = CGAffineTransform(translationX: dx, y: 0)
        } completion: { _ in
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0,
                           options: .allowUserInteraction) {
                self.topPage.transform = .identity
            }
        }
    }

    // MARK: - UIPageViewController

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard !model.menuVisible, let page = viewController as? PageController,
              let target = model.previous(before: page.pointer) else { return nil }
        return makePage(target)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard !model.menuVisible, let page = viewController as? PageController,
              let target = model.next(after: page.pointer) else { return nil }
        return makePage(target)
    }

    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
        busy = true
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        // ⭐⭐⭐ **只认「真的在翻页」时收到的完成回调**（2026-12-13 「重进回到第一页」）：
        //   仿真（pageCurl）的 UIPageViewController 对**非动画的 setViewControllers** 也会
        //   补发一次 didFinishAnimating(completed: true) ⇒ 打开书本时那次「摆占位第 0 页」
        //   的回调若晚于进度恢复（resolvePending 已把 pendingOffset 消费掉）到达 ⇒
        //   didShow(第 0 页) 把刚恢复的页码打回 0 ⇒ **章对了、页没了** ⭐⭐⭐
        //   ⇒ 手势翻页会先经 willTransitionTo 置 busy ⇒ 用「回调前 busy 是否为真」区分：
        //     真翻页 ⇒ 照常 didShow；初始摆放的伪回调 ⇒ 忽略（程序化翻页有自己的 completion）⭐⭐⭐
        let wasTurning = busy
        busy = false
        if completed, wasTurning, let page = pageViewController.viewControllers?.first as? PageController {
            model.didShow(page.pointer)
        }
        reloadIfPending()
    }

    // MARK: - 水波

    /// 水波：新旧两页各拍一张快照，交给 WaveTurnView 做「波前推挤 + 纵向水波」
    @discardableResult
    private func makeWave(target: PagePointer, forward: Bool) -> WaveTurnView? {
        busy = true
        selection.end()
        topPage.transform = .identity
        bottomPage.transform = .identity
        bottomPage.configure(target, model: model)
        bottomPage.isHidden = false
        view.layoutIfNeeded()
        let old = snapshot(topPage)
        let new = snapshot(bottomPage)
        bottomPage.isHidden = true
        let wave = WaveTurnView(frame: view.bounds, old: old, new: new, forward: forward)
        wave.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wave.onFinish = { [weak self, weak wave] committed in
            guard let self else { return }
            wave?.removeFromSuperview()
            waveView = nil
            // 拖回起点就是取消：页码不能动
            if committed {
                topPage.configure(target, model: model)
                model.didShow(target)
            }
            busy = false
            reloadIfPending()
        }
        view.addSubview(wave)
        waveView = wave
        waveForward = forward
        waveFront = forward ? 1 : 0
        return wave
    }

    /// 点按翻页：整段播放
    private func runWave(target: PagePointer, forward: Bool) {
        makeWave(target: target, forward: forward)?.start()
    }

    // MARK: - 错位（横条水波）

    /// 错位：新旧两页各拍一张快照，交给 StaggerTurnView（18 条横带各自错开起跑）
    @discardableResult
    private func makeStagger(target: PagePointer, forward: Bool) -> StaggerTurnView? {
        busy = true
        selection.end()
        topPage.transform = .identity
        bottomPage.transform = .identity
        bottomPage.configure(target, model: model)
        bottomPage.isHidden = false
        view.layoutIfNeeded()
        let old = snapshot(topPage)
        let new = snapshot(bottomPage)
        bottomPage.isHidden = true
        let turn = StaggerTurnView(frame: view.bounds, old: old, new: new, forward: forward)
        turn.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        turn.onFinish = { [weak self, weak turn] committed in
            guard let self else { return }
            turn?.removeFromSuperview()
            staggerView = nil
            if committed {
                topPage.configure(target, model: model)
                model.didShow(target)
            }
            busy = false
            reloadIfPending()
        }
        view.addSubview(turn)
        staggerView = turn
        staggerProgress = 0
        return turn
    }

    private func runStagger(target: PagePointer, forward: Bool) {
        makeStagger(target: target, forward: forward)?.start()
    }

    /// 错位拖动：手指拖过屏宽的 52% 算满（参考页 FULL_PX）
    private func staggerDragProgress(_ dx: CGFloat) -> Double {
        let width = max(1, view.bounds.width)
        let dist = max(0, abs(dx) - 5)
        return min(1, Double(dist / (width * 0.52)))
    }

    /// 拖动时波前跟着手指走：起点在屏边，按手指的位移推
    private func waveDragFront(_ dx: CGFloat) -> Double {
        let width = max(1, view.bounds.width)
        let base = waveForward ? 1.0 : 0.0
        return min(max(base + Double(dx / width), 0), 1)
    }

    private func snapshot(_ page: PageView) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = min(format.scale, 2)
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: page.bounds, format: format)
        return renderer.image { _ in page.drawHierarchy(in: page.bounds, afterScreenUpdates: true) }
    }

    // MARK: - 覆盖、平移与无动画

    /// 覆盖只动上层；平移时下层紧贴在上层右侧一起走
    private func position(_ x: CGFloat) {
        topPage.transform = CGAffineTransform(translationX: x, y: 0)
        if style == .scroll {
            bottomPage.transform = CGAffineTransform(translationX: x + view.bounds.width, y: 0)
        }
    }

    private func prepareSlide(_ target: PagePointer, forward: Bool) {
        busy = true
        dragTarget = (target, forward)
        let width = view.bounds.width
        if forward {
            bottomPage.configure(target, model: model)
            bottomPage.isHidden = false
            view.sendSubviewToBack(bottomPage)
            position(0)
        } else {
            // 上一页从左侧盖回来：交换上下层
            swap(&topPage, &bottomPage)
            topPage.configure(target, model: model)
            topPage.isHidden = false
            bottomPage.isHidden = false
            view.bringSubviewToFront(topPage)
            topPage.layer.addSublayer(shadow)
            position(-width)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadow.frame = CGRect(x: width, y: 0, width: 28, height: view.bounds.height)
        shadow.opacity = 0
        CATransaction.commit()
    }

    /// 阴影随拖动渐显，刚起手时不会突然冒出一条黑边
    private func updateShadow(progress: CGFloat) {
        guard style == .slide else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadow.opacity = Float(min(1, progress * 8) * (1 - progress * 0.4))
        CATransaction.commit()
    }

    /// 越界拖动的阻力：拖得越远越拉不动，最多走出屏宽的两成
    private func rubberBand(_ dx: CGFloat) -> CGFloat {
        let limit = view.bounds.width * 0.2
        let pulled = (1 - 1 / (abs(dx) * 0.55 / limit + 1)) * limit
        return dx < 0 ? -pulled : pulled
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let width = view.bounds.width
        let dx = recognizer.translation(in: view).x
        switch recognizer.state {
        case .began:
            settleAnimation()
            guard !busy else { return }
            if style == .wave {
                // 水波跟手：先摆好两张快照，波前跟着手指走，松手才决定补完还是退回
                let forward = dx != 0 ? dx < 0 : recognizer.velocity(in: view).x < 0
                guard let target = forward ? model.next(after: model.pointer) : model.previous(before: model.pointer) else { return }
                makeWave(target: target, forward: forward)
                return
            }
            if style == .stagger {
                let forward = dx != 0 ? dx < 0 : recognizer.velocity(in: view).x < 0
                guard let target = forward ? model.next(after: model.pointer) : model.previous(before: model.pointer) else { return }
                makeStagger(target: target, forward: forward)
                return
            }
            // 方向看手指实际挪动的方向，起手瞬间的速度抖一下不会翻错
            let forward = dx != 0 ? dx < 0 : recognizer.velocity(in: view).x < 0
            guard let target = forward ? model.next(after: model.pointer) : model.previous(before: model.pointer) else {
                dragTarget = nil
                rubberBanding = style != .none
                return
            }
            prepareSlide(target, forward: forward)
        case .changed:
            if style == .wave {
                waveFront = waveDragFront(dx)
                waveView?.drag(to: waveFront)
                return
            }
            if style == .stagger {
                staggerProgress = staggerDragProgress(dx)
                staggerView?.drag(to: staggerProgress)
                return
            }
            if rubberBanding {
                topPage.transform = CGAffineTransform(translationX: rubberBand(dx), y: 0)
                return
            }
            guard let dragTarget, style != .none else { return }
            if dragTarget.forward {
                position(min(0, dx))
                updateShadow(progress: max(0, -dx) / width)
            } else {
                position(-width + max(0, dx))
                updateShadow(progress: max(0, dx) / width)
            }
        case .ended, .cancelled, .failed:
            if style == .stagger {
                guard let staggerView else { return }
                let v = recognizer.velocity(in: view).x
                let toward = abs(v)
                // 参考页 COMMIT_P = 0.32：拖过三成二或甩一下就翻过去
                staggerView.release(commit: staggerProgress > 0.32 || toward > 240)
                return
            }
            if style == .wave {
                guard let waveView else { return }
                let width = max(1, view.bounds.width)
                let toward = waveForward ? -recognizer.velocity(in: view).x : recognizer.velocity(in: view).x
                let done = waveForward ? 1 - waveFront : waveFront
                waveView.release(commit: toward > 240 || done + max(0, toward) * 0.2 / width > 0.4)
                return
            }
            if rubberBanding {
                rubberBanding = false
                let spring = UIViewPropertyAnimator(duration: 0.5, dampingRatio: 0.78) { self.topPage.transform = .identity }
                spring.startAnimation()
                return
            }
            guard let dragTarget else { return }
            let velocity = recognizer.velocity(in: view).x
            let toward = dragTarget.forward ? -velocity : velocity
            let progress = max(0, dragTarget.forward ? -dx : dx) / width
            let complete: Bool
            if recognizer.state != .ended || toward < -150 {
                complete = false
            } else if style == .none {
                complete = progress > 0.1 || toward > 250
            } else {
                // 按松手速度推算页面会停在哪：轻轻一扫就翻，慢拖过四成也翻，往回甩才取消
                complete = toward > 240 || progress + max(0, toward) * 0.2 / width > 0.4
            }
            finishSlide(complete: complete, velocity: velocity)
        default:
            break
        }
    }

    /// 正在收尾的翻页动画立即走完
    private func settleAnimation() {
        waveView?.finishNow()
        staggerView?.finishNow()
        guard let animator, animator.state == .active else { return }
        animator.stopAnimation(false)
        animator.finishAnimation(at: .end)
    }

    private func finishSlide(complete: Bool, velocity: CGFloat) {
        guard let dragTarget else {
            busy = false
            return
        }
        let width = view.bounds.width
        let forward = dragTarget.forward
        let finalX: CGFloat = forward ? (complete ? -width : 0) : (complete ? 0 : -width)
        let done = { [weak self] in
            guard let self else { return }
            if complete {
                if forward {
                    swap(&topPage, &bottomPage)
                    view.bringSubviewToFront(topPage)
                }
                topPage.layer.addSublayer(shadow)
                model.didShow(dragTarget.pointer)
            } else if !forward {
                swap(&topPage, &bottomPage)
                view.bringSubviewToFront(topPage)
                topPage.layer.addSublayer(shadow)
            }
            topPage.transform = .identity
            bottomPage.transform = .identity
            bottomPage.isHidden = true
            shadow.opacity = 0
            self.dragTarget = nil
            busy = false
            reloadIfPending()
        }
        if style == .none {
            done()
            return
        }
        let distance = finalX - topPage.transform.tx
        guard abs(distance) > 0.5 else {
            done()
            return
        }
        // 松手时的速度接进弹簧：甩得快就滑得快；点按翻页没有初速，用更短的时长
        let relative = min(max(velocity / distance, 0), 12)
        let duration = velocity == 0 ? 0.3 : 0.34 + 0.1 * min(1, abs(distance) / width)
        let animator = UIViewPropertyAnimator(duration: duration, timingParameters: UISpringTimingParameters(
            dampingRatio: 1, initialVelocity: CGVector(dx: relative, dy: 0)))
        animator.addAnimations { self.position(finalX) }
        animator.addCompletion { [weak self] _ in
            self?.animator = nil
            done()
        }
        self.animator = animator
        animator.startAnimation()
    }
}

/// SwiftUI 包装
struct PagerView: UIViewControllerRepresentable {
    let model: ReaderModel
    let style: PageTurnStyle
    let version: Int
    let onCenterTap: () -> Void

    func makeUIViewController(context: Context) -> PagerController {
        let controller = PagerController(model: model, style: style)
        controller.onCenterTap = onCenterTap
        model.onTurnRequest = { [weak controller] forward in controller?.turn(forward: forward) }
        model.onSpokenChange = { [weak controller] in controller?.refreshSpoken() }
        context.coordinator.version = version
        return controller
    }

    func updateUIViewController(_ controller: PagerController, context: Context) {
        controller.onCenterTap = onCenterTap
        // ⭐⭐⭐ 【改造·修复】每次刷新都重接翻页钩子（2026-12-16 真机「自动/音量键翻页不奏效」）⭐⭐⭐
        //   网页主题拆毁时 WebReaderEngine.detach 会把 model.onTurnRequest 置 nil；
        //   若它晚于原生 PagerView 的 make 执行 ⇒ 钩子被清掉 ⇒ 自动/音量键（都走 onTurnRequest）失灵，
        //   而手点翻页走 handleTap→turn 不受影响 ⇒ 正是「手点能翻、自动/音量翻不动」⭐⭐⭐
        //   ⇒ 原生视图每次 update 都把钩子接回来（幂等、[weak controller] 无泄漏）⭐⭐⭐
        model.onTurnRequest = { [weak controller] forward in controller?.turn(forward: forward) }
        model.onSpokenChange = { [weak controller] in controller?.refreshSpoken() }
        if controller.style != style {
            controller.setStyle(style)
            context.coordinator.version = version
        } else if context.coordinator.version != version {
            context.coordinator.version = version
            controller.reload()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var version = 0
    }
}
#endif  // #if os(iOS)
