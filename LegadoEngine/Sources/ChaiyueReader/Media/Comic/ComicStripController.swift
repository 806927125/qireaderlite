#if os(iOS)
// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/Media/Comic/ComicStripController.swift 搬运**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码 ⭐⭐⭐
// 原文件：App/Sources/Media/Comic/ComicStripController.swift
//
// ⚠️⚠️ **与上游的 diff**（只有这些，其余一字未改）⭐⭐⭐：
//   ① `import ReaderModels` → `import ChaiyueModels`、`import ReaderServices` → `import ChaiyueReaderServices`
//      （模块改名，与本仓库其它 vendor 文件一致）⭐⭐⭐
//   ② 整文件包进 `#if os(iOS)`（漫画阅读器用满 UIKit ⇒ macOS/Linux 编不到 ⇒ 与本仓库其它 iOS 界面件一致）⭐⭐⭐
//   ③ `MediaKindStyle.swift` 里 `BookMediaKind` 的三个成员升 public（宿主要用「漫画」角标与「开始看漫画」文案）⭐⭐⭐
//   ⑧ ⭐⭐⭐ **2026-12-22 观测引擎 ③：三个热点函数加【性能采样】**（`layoutTiles` / `applyDirtyHeights` / `prefetch`）⭐⭐⭐
//      ⇒ 条漫在 vendor 包里 ⇒ **不能引用宿主的 ObsBus** ⇒ 走 `ComicPerfHooks`（本包新增的单向钩子）⭐⭐⭐
//      ⇒ 宿主在 App 启动时接上 ⇒ 转发进跨域观测时间线 ⇒ **函数级热点可见** ⭐⭐⭐
//      ⇒ 不改任何行为（只多一次 systemUptime 取值）⭐⭐⭐
//      ⇒ 打点用 `ComicPerfHooks.emit`（见本包新增的 ComicPerfHooks.swift）⭐⭐⭐
//   ④ ⭐⭐⭐ **2026-12-12 掉帧修复（两处，只动主线程重活，不改行为）** ⭐⭐⭐：
//      · **比例到手不再整条 `reload()`**：以前每张图的比例一到就可能触发一次**全量重排**
//        （`buildRows` + `measure` + `applySize` + 锚点回写 + `layoutTiles`）⇒ 滑动中图一直在到
//        ⇒ 一帧里可能多次全量重排 ⇒ **contentSize 在手指底下变 ⇒ 掉帧** ⭐⭐⭐
//        ⇒ 现在：**标脏 + 合并到下一次 runloop + 增量**（不重建 `rows`；脏行在视口上方才回写锚点）⭐⭐⭐
//      · **预取按可见窗口去重**：以前 `scrollViewDidScroll` **每帧**都重建 3 个数组 + O(n) 逐项比
//        ⇒ 现在：可见行范围没变就**直接跳过**（120Hz 下每帧几百次分配是纯浪费）⭐⭐⭐
//   ⑤ ⭐⭐⭐ **2026-12-14 滑动优化**（用户确认的方案，5 条）⭐⭐⭐：
//      · 滑动中（isTracking/isDecelerating）**不应用高度变化**：脏高度攒到 endDragging/endDecelerating
//        一次性应用 + 锚点补偿；页图比例持久化（ComicImageStore/ChapterStore）⇒ 重开不用 4:3 占位
//      · 预取：滑动中只看 3 页、静止 12 页；可见页 .userInitiated / look-ahead .utility；
//        want 时 cancel 并移出不在新列表的 tasks（token 防止旧任务覆盖新任务）
//      · 单图上限 24MP → 10MP；高宽比 ≥ 4 的超长图解码串行（ComicLongImageGate，最多 1 路）
//      · 接章只追加尾部行（rows/tops/heights + applySize），不再整表 reload
//      · layoutTiles 缓存行范围（没变不重跑）、缓冲 1.0~1.5 屏、status 仅状态/尺寸变化时更新、
//        ComicTileView.show 同一性早退
//   ⑥ ⭐⭐⭐ **2026-12-15 空白修复**（真机：「中间出现空白，然后才加载出来」）⭐⭐⭐
//      · 上一轮滑动中把**所有**脏高度都攒到手势结束 ⇒ 预取/滑入的页比例早就知道了、图也解码好了，
//        行高却还是 4:3 占位 ⇒ `.scaleAspectFit` 把图居中、上下留出大段底色（和背景同色）
//        ⇒ 现在滑动中只延后**锚点以上**（已滑过、看不见）的高度变化；锚点及以下立刻应用
//      · 滑动中 `scrollViewDidScroll` 顺手把重新进入锚点以下范围的脏高度应用掉
//      · 占位格加「第 N 页 · 加载中…」文案 + 加深占位底色 ⇒ 没图时是明确占位，不再像一块空白
//   ⑦ ⭐⭐⭐ **2026-12-15 滑动再提速**（用户：「滑动还是不顺畅」，三条主线程减负）⭐⭐⭐
//      · `scrollViewDidScroll` 只在**往回滑**（offset 变小）时才补脏高度：往下滑时延后行
//        都在锚点上方、不会回到视口 ⇒ 滑动热路径上少跑一次 applyDirtyHeights；
//        锚点以下的新脏行仍由 scheduleHeightUpdate 的 runloop 合并通道即时应用（不影响 ⑥）
//      · 页 → 行号改用 `rowIndexByPage` 字典（buildRows 重建 / appendChapter 追加）
//        ⇒ applyDirtyHeights / seek 不再逐页 `rows.firstIndex(of:)` O(n) 线性扫
//      · tops 只从**最小变更行**起做后缀重算（前面的行 tops 没变，不白算）
//   ⑧ ⭐⭐⭐ **2026-12-15 左缘返回交给宿主**：包内 edge 禁用时不再挂 `pan.require(toFail: edge)`
//      （宿主把边缘手势装在不动的祖先视图上 ⇒ 不被跟手位移取消；详见 ComicStage diff ⑥）⭐⭐⭐
//   ⑨ ⭐⭐⭐ **2026-12-15 加载期滑动卡顿修复**（用户：「条漫滑动还是卡，加载完了就不卡」）⭐⭐⭐
//      卡顿只出现在【图还在到】的窗口 ⇒ 源头是每张图到手时的主线程动作，不是滚动热路径本身：
//      · 条漫格子**永不**做 0.22s 交叉淡入：crossDissolve 要把一张 ~10MP 的格子离屏快照再合成，
//        每张图到一次就卡一下；加载完没有新图 ⇒ 不卡（与用户观察完全对上）⇒ 直接贴图 ⭐⭐⭐
//      · 滑动中的高度应用**限流到 ≥120ms 一次**：以前每张图到的下一个 runloop 就
//        applySize + 重排格子 ⇒ 加载期一秒几十次 contentSize 改写 ⇒ 一顿一顿 ⭐⭐⭐
//      · 高度真的变了才重排格子（framesDirty），不再把 lastLayoutRange 作废 ⇒
//        范围没变且高度没变的普通滚动帧一次格子循环都不跑 ⭐⭐⭐
//      · 滑动中预取的「往回看」窗口 2 → 6 行：行刚滑出小窗口就取消在途下载 ⇒
//        加载期下载不断被取消重来 ⇒ 图迟迟不到、回调不断 ⇒ 卡顿窗口被拉长 ⭐⭐⭐
import UIKit

/// 条漫：所有已取到的章节首尾相接排成一条，只为视口附近的图创建视图；整条一起缩放
final class ComicStripController: ComicStageController, UIScrollViewDelegate {
    private enum Row: Hashable {
        case image(ComicPage)
        /// 相邻章节加载中或失败
        case status(Int)
    }

    private let scroll = UIScrollView()
    private let canvas = UIView()
    private var rows: [Row] = []
    /// ⭐⭐⭐ **页 → 行号**（2026-12-15）：applyDirtyHeights/seek 不再逐页 O(n) 扫 rows ⭐⭐⭐
    private var rowIndexByPage: [ComicPage: Int] = [:]
    private var tops: [CGFloat] = []
    private var heights: [CGFloat] = []
    private var total: CGFloat = 0
    private var lower = 0
    private var upper = 0
    private var tiles: [ComicPage: ComicTileView] = [:]
    private var statuses: [Int: ComicStatusView] = [:]
    private var spare: [ComicTileView] = []
    private var width: CGFloat = 0
    private var restored = false
    private var pendingReload = false
    private var lastOffset: CGFloat = 0
    /// ⭐⭐⭐ **比例刚到手的页**（等合并重排）⭐⭐⭐
    private var dirtyPages: Set<ComicPage> = []
    private var heightUpdateScheduled = false
    /// ⭐⭐⭐ **上次预取时的可见行范围**（没变就不重建队列）⭐⭐⭐
    private var lastPrefetchRange: (first: Int, last: Int)?
    /// ⭐⭐⭐ **上次 tile 布局的行范围**（范围没变就不重跑 layoutTiles）⭐⭐⭐
    private var lastLayoutRange: (first: Int, last: Int)?
    /// ⭐⭐⭐ **高度真的变过**（2026-12-15 diff ⑨）：只有这时才值得重排格子；
    ///   普通滚动帧范围没变 + 高度没变 ⇒ 一次格子循环都不跑 ⭐⭐⭐
    private var framesDirty = false
    /// ⭐⭐⭐ **滑动中高度应用的限流时钟**（2026-12-15 diff ⑨）：≥120ms 才应用一次 ⭐⭐⭐
    private var lastHeightApply: TimeInterval = 0
    /// ⭐⭐⭐ **用户正在滑吗**（滑动中不做淡入 / 不做重动画）⭐⭐⭐
    private var isScrolling: Bool { scroll.isTracking || scroll.isDecelerating }
    private let doubleTap = UITapGestureRecognizer()

    private static let statusHeight: CGFloat = 220
    private static let placeholderAspect: CGFloat = 4.0 / 3.0

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.delegate = self
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 3
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.scrollsToTop = false
        scroll.addSubview(canvas)
        view.addSubview(scroll)
        // ⭐⭐⭐ 包内 edge 被宿主接管关掉时不挂失败依赖（2026-12-15）：别让页内 pan 等一个禁用的手势 ⭐⭐⭐
        if edge.isEnabled { scroll.panGestureRecognizer.require(toFail: edge) }

        doubleTap.numberOfTapsRequired = 2
        doubleTap.addTarget(self, action: #selector(handleDoubleTap(_:)))
        doubleTap.delegate = self
        scroll.addGestureRecognizer(doubleTap)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.require(toFail: doubleTap)
        tap.delegate = self
        scroll.addGestureRecognizer(tap)

        lower = model.current.chapter
        upper = lower
        model.onChapterChange = { [weak self] chapter in self?.chapterChanged(chapter) }
        model.images.onUpdate = { [weak self] page in self?.imageUpdated(page) }
        model.onSeek = { [weak self] page in self?.seek(page) }
    }

    override var edgeAllowed: Bool {
        scroll.zoomScale <= 1.01 || scroll.contentOffset.x <= 1
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0, view.bounds.width != width else { return }
        width = view.bounds.width
        model.images.pixelWidth = width * view.traitCollection.displayScale
        reload()
        if !restored {
            restored = true
            seek(model.current)
        }
    }

    // MARK: - 版面

    private func buildRows() {
        var list: [Row] = []
        if let previous = model.neighbor(lower, -1), model.chapters[previous] != nil, model.sources(previous) == nil {
            list.append(.status(previous))
        }
        for chapter in lower...upper {
            guard let sources = model.sources(chapter) else { continue }
            list += sources.indices.map { .image(ComicPage(chapter: chapter, page: $0)) }
        }
        if let next = model.neighbor(upper, 1), model.chapters[next] != nil, model.sources(next) == nil {
            list.append(.status(next))
        }
        rows = list
        rowIndexByPage = [:]
        for (i, row) in list.enumerated() {
            if case .image(let page) = row { rowIndexByPage[page] = i }
        }
    }

    private func measure() {
        tops = []
        heights = []
        var y: CGFloat = 0
        for row in rows {
            let height: CGFloat
            switch row {
            case .image(let page): height = (width * (model.images.aspect(page) ?? Self.placeholderAspect)).rounded()
            case .status: height = Self.statusHeight
            }
            tops.append(y)
            heights.append(height)
            y += height
        }
        total = y
    }

    private func applySize() {
        let zoom = scroll.zoomScale
        canvas.bounds = CGRect(x: 0, y: 0, width: width, height: total)
        canvas.center = CGPoint(x: width * zoom / 2, y: total * zoom / 2)
        scroll.contentSize = CGSize(width: width * zoom, height: total * zoom)
    }

    private var viewTop: CGFloat { scroll.contentOffset.y / scroll.zoomScale }
    private var viewHeight: CGFloat { scroll.bounds.height / scroll.zoomScale }

    /// 行数变化或图片尺寸更新后重排，视口顶端那张图在屏幕上的位置保持不动
    private func reload() {
        guard width > 0 else { return }
        if scroll.isZooming || scroll.isZoomBouncing {
            pendingReload = true
            return
        }
        pendingReload = false
        lastPrefetchRange = nil   // ⭐ 行集合变了 ⇒ 预取的「可见范围」缓存作废 ⭐⭐⭐
        lastLayoutRange = nil
        dirtyPages.removeAll()    // 刚按最新比例重排过 ⇒ 旧的脏高度不用再应用
        let anchor = captureAnchor()
        buildRows()
        measure()
        applySize()
        if let anchor, let index = rows.firstIndex(of: anchor.row) {
            let y = tops[index] + anchor.fraction * heights[index] - anchor.gap
            setOffset(y * scroll.zoomScale)
        }
        layoutTiles()
    }

    private func captureAnchor() -> (row: Row, fraction: CGFloat, gap: CGFloat)? {
        guard !rows.isEmpty, let index = rowIndex(at: viewTop) else { return nil }
        if case .image = rows[index] {
            return (rows[index], (viewTop - tops[index]) / max(heights[index], 1), 0)
        }
        guard let next = rows[index...].firstIndex(where: { if case .image = $0 { true } else { false } }) else { return nil }
        return (rows[next], 0, tops[next] - viewTop)
    }

    private func setOffset(_ y: CGFloat) {
        var y = y
        if !scroll.isTracking {
            y = min(y, max(0, scroll.contentSize.height - scroll.bounds.height))
            y = max(0, y)
        }
        scroll.contentOffset.y = y
        lastOffset = y
    }

    private func rowIndex(at y: CGFloat) -> Int? {
        guard !rows.isEmpty else { return nil }
        var low = 0, high = rows.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if tops[mid] <= y { low = mid } else { high = mid - 1 }
        }
        return low
    }

    // MARK: - 可见格子

    private func layoutTiles() {
        // ⭐⭐⭐ **性能采样**（2026-12-22 · 观测引擎 ③）：布局格子是滑动期最重的活 ⭐⭐⭐
        let __t0 = ProcessInfo.processInfo.systemUptime
        defer { ComicPerfHooks.emit("layoutTiles", ms: (ProcessInfo.processInfo.systemUptime - __t0) * 1000) }
        guard let first = rowIndex(at: viewTop - viewHeight) else {
            lastLayoutRange = nil
            framesDirty = false
            tiles.values.forEach(recycle)
            tiles.removeAll()
            statuses.values.forEach { $0.removeFromSuperview() }
            statuses.removeAll()
            return
        }
        // 缓冲扩到 1.0~1.5 屏：手指滑得快时下一张图已经在屏外备好
        let bottom = viewTop + viewHeight * 2.5
        var end = first
        while end < rows.count, tops[end] < bottom { end += 1 }
        // ⭐⭐⭐ **范围没变且高度没变就不重跑**（2026-12-15 diff ⑨ 加 framesDirty）：
        //   帧只依赖 tops/heights ⇒ 两者都没动时逐行重设是纯浪费 ⭐⭐⭐
        if let last = lastLayoutRange, last.first == first, last.last == end, !framesDirty { return }
        framesDirty = false
        lastLayoutRange = (first, end)
        var index = first
        var keepPages: Set<ComicPage> = []
        var keepStatus: Set<Int> = []
        while index < end {
            let frame = CGRect(x: 0, y: tops[index], width: width, height: heights[index])
            switch rows[index] {
            case .image(let page):
                keepPages.insert(page)
                let tile = tiles[page] ?? dequeue(page)
                if tile.frame != frame { tile.frame = frame }
            case .status(let chapter):
                keepStatus.insert(chapter)
                let status = statuses[chapter] ?? makeStatus(chapter)
                if status.frame != frame { status.frame = frame }
                status.show(model.chapters[chapter])
            }
            index += 1
        }
        for (page, tile) in tiles where !keepPages.contains(page) {
            recycle(tile)
            tiles[page] = nil
        }
        for (chapter, status) in statuses where !keepStatus.contains(chapter) {
            status.removeFromSuperview()
            statuses[chapter] = nil
        }
    }

    private func dequeue(_ page: ComicPage) -> ComicTileView {
        let tile = spare.popLast() ?? ComicTileView()
        tile.onRetry = { [weak self] in
            guard let self, let src = model.source(page) else { return }
            model.images.retry(page, src: src)
        }
        // ⚠️ 条漫**永不淡入**（2026-12-15 diff ⑨）：crossDissolve 要离屏快照一张 ~10MP 的格子，
        //   每张图到一次就卡一下（加载期才卡、加载完不卡的根源）⇒ 直接贴图 ⭐⭐⭐
        tile.show(page, image: model.images.image(page), failed: model.images.failed(page),
                  message: model.images.failureMessage(page), animated: false)
        canvas.addSubview(tile)
        tiles[page] = tile
        return tile
    }

    private func recycle(_ tile: ComicTileView) {
        tile.removeFromSuperview()
        tile.imageView.image = nil
        if spare.count < 12 { spare.append(tile) }
    }

    private func makeStatus(_ chapter: Int) -> ComicStatusView {
        let status = ComicStatusView()
        status.onRetry = { [weak self] in self?.model.retry(chapter) }
        canvas.addSubview(status)
        statuses[chapter] = status
        return status
    }

    // MARK: - 变化

    private func chapterChanged(_ chapter: Int) {
        if model.sources(chapter) != nil {
            if chapter == model.neighbor(upper, 1) {
                // ⭐⭐⭐ **接章不整表 reload**（2026-12-14）：只把新章的行追加到尾部
                //   ⇒ 行号/锚点/底部 status 行都保留 ⇒ 手指底下不会重排整条 ⭐⭐⭐
                if appendChapter(chapter) {
                    prefetch(force: true)
                    return
                }
                upper = chapter
            } else if chapter == model.neighbor(lower, -1) {
                lower = chapter
            } else {
                return
            }
        } else if chapter != model.neighbor(upper, 1), chapter != model.neighbor(lower, -1) {
            return
        }
        reload()
        prefetch(force: true)
    }

    /// 新章接在尾部：拿掉该章的 status 行，追加图片行与新的 status 行，只量新增行
    private func appendChapter(_ chapter: Int) -> Bool {
        guard width > 0, !rows.isEmpty, !scroll.isZooming, !scroll.isZoomBouncing,
              let sources = model.sources(chapter), !sources.isEmpty else { return false }
        // 只有「尾部确实接在这章之前」才允许追加（防止行序错位）
        switch rows.last {
        case .status(let waiting)?:
            guard waiting == chapter else { return false }
        case .image(let last)?:
            guard last.chapter == upper else { return false }
        case nil:
            return false
        }
        if case .status(chapter)? = rows.last {
            rows.removeLast()
            tops.removeLast()
            heights.removeLast()
            total -= Self.statusHeight
        }
        var newRows: [Row] = sources.indices.map { .image(ComicPage(chapter: chapter, page: $0)) }
        if let next = model.neighbor(chapter, 1), model.chapters[next] != nil, model.sources(next) == nil {
            newRows.append(.status(next))
        }
        var y = total
        var newTops: [CGFloat] = []
        var newHeights: [CGFloat] = []
        newTops.reserveCapacity(newRows.count)
        newHeights.reserveCapacity(newRows.count)
        for row in newRows {
            let height: CGFloat
            switch row {
            case .image(let page): height = (width * (model.images.aspect(page) ?? Self.placeholderAspect)).rounded()
            case .status: height = Self.statusHeight
            }
            newTops.append(y)
            newHeights.append(height)
            y += height
        }
        let base = rows.count
        rows += newRows
        for (offset, row) in newRows.enumerated() {
            if case .image(let page) = row { rowIndexByPage[page] = base + offset }
        }
        tops += newTops
        heights += newHeights
        total = y
        upper = chapter
        lastPrefetchRange = nil
        lastLayoutRange = nil
        applySize()
        layoutTiles()
        return true
    }

    private func imageUpdated(_ page: ComicPage) {
        // ⚠️ 以前这里先 `rows.firstIndex(of:)`（O(n) 线性扫）才拿得到行号 ⇒ 现在只在真要重排时才查 ⭐⭐⭐
        // ⚠️ 同上：条漫永不淡入（2026-12-15 diff ⑨）⇒ 图到手直接贴，不做离屏快照 ⭐⭐⭐
        tiles[page]?.show(page, image: model.images.image(page), failed: model.images.failed(page),
                          message: model.images.failureMessage(page), animated: false)
        // ⭐⭐⭐ 比例可能变了 ⇒ **只标脏**（同一帧里到多少张图都只重排一次）⭐⭐⭐
        // ⚠️ 仍然安排合并调度：滑动中 applyDirtyHeights 会早退（脏高度留着），
        //   但轻点没拖动（isTracking 一闪而过、不会触发 endDragging）也能在下一次 runloop 应用 ⭐⭐⭐
        dirtyPages.insert(page)
        scheduleHeightUpdate()
    }

    /// ⭐⭐⭐ **合并到下一次 runloop** ⇒ 一帧里到 N 张图只做一次版面更新 ⭐⭐⭐
    private func scheduleHeightUpdate() {
        guard !heightUpdateScheduled else { return }
        heightUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.heightUpdateScheduled = false
            self.applyDirtyHeights()
        }
    }

    /// ⭐⭐⭐ **增量**把标脏页的新高度并进版面 ⭐⭐⭐
    ///   ⚠️ 不重建 `rows`（行数没变）⇒ 省掉每张图一次 `buildRows` + 全量 `measure` 的数组分配
    ///   ⚠️ 锚点照旧用 `captureAnchor`/`setOffset` ⇒ 画面不跳（脏行在视口上方时才真的需要它）⭐⭐⭐
    ///   ⭐⭐⭐ **滑动中只延后锚点以上**（2026-12-15）：`anchor` 以上的行已经滑出视口，
    ///   改它们的高度会顶动整个视口 ⇒ 攒到手势结束补偿；锚点及以下的行（正在滑入/预取的页）
    ///   必须立刻应用 ⇒ 否则比例早就到手、图也解码好了，行高却还是 4:3 占位
    ///   ⇒ `.scaleAspectFit` 把图居中 ⇒ 页与页之间露出大段和背景同色的空白（真机反馈）⭐⭐⭐
    private func applyDirtyHeights(force: Bool = false) {
        guard !dirtyPages.isEmpty, width > 0, !rows.isEmpty else { dirtyPages.removeAll(); return }
        // ⭐⭐⭐ **性能采样**（2026-12-22 · 观测引擎 ③）：改行高会触发重排 ⇒ 要看它多贵 ⭐⭐⭐
        let __t0 = ProcessInfo.processInfo.systemUptime
        defer { ComicPerfHooks.emit("applyDirtyHeights", ms: (ProcessInfo.processInfo.systemUptime - __t0) * 1000) }
        let scrolling = isScrolling && !force
        // ⭐⭐⭐ **滑动中限流**（2026-12-15 diff ⑨）：加载期图不断到 ⇒ 以前每个 runloop 都
        //   applySize + 重排格子 ⇒ 一秒几十次 contentSize 改写 ⇒ 一顿一顿；
        //   现在 ≥120ms 才应用一次（脏页留着，settle/seek 仍会 force 全量应用）⭐⭐⭐
        if scrolling {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastHeightApply >= 0.12 else { return }
            lastHeightApply = now
        }
        let anchor = captureAnchor()
        let anchorIndex = anchor.flatMap { rows.firstIndex(of: $0.row) }
        var deferred: Set<ComicPage> = []
        var updates: [(index: Int, height: CGFloat)] = []
        for page in dirtyPages {
            guard let i = rowIndexByPage[page] else { continue }
            if scrolling, let anchorIndex, i < anchorIndex {
                deferred.insert(page)
                continue
            }
            let h = (width * (model.images.aspect(page) ?? Self.placeholderAspect)).rounded()
            guard abs(h - heights[i]) > 0.5 else { continue }
            updates.append((i, h))
        }
        dirtyPages = deferred
        guard !updates.isEmpty else { return }
        let indices = updates.map(\.index)
        for u in updates { heights[u.index] = u.height }
        // ⭐⭐⭐ tops 只从最小变更行起做后缀重算（2026-12-15）：前面的行 tops 没变，不白算 ⭐⭐⭐
        let firstChanged = indices.min() ?? 0
        var y: CGFloat = firstChanged > 0 ? tops[firstChanged - 1] + heights[firstChanged - 1] : 0
        for i in firstChanged..<rows.count { tops[i] = y; y += heights[i] }
        total = y
        applySize()
        // ⭐⭐⭐ 高度真的变了 ⇒ 标脏让 layoutTiles 重排格子（2026-12-15 diff ⑨）；
        //   不再作废 lastLayoutRange ⇒ 范围没变的普通滚动帧仍然一次循环都不跑 ⭐⭐⭐
        framesDirty = true
        // ⚠️ 只有脏行在**视口上方**时偏移才需要回写（否则画面会跳）；下面的行变化不影响当前视口 ⭐⭐⭐
        if !scrolling, let anchor, let anchorIndex = rows.firstIndex(of: anchor.row),
           indices.contains(where: { $0 < anchorIndex }) {
            let target = tops[anchorIndex] + anchor.fraction * heights[anchorIndex] - anchor.gap
            setOffset(target * scroll.zoomScale)
        }
        layoutTiles()
    }

    func seek(_ page: ComicPage) {
        if !dirtyPages.isEmpty { applyDirtyHeights(force: true) }
        guard (lower...upper).contains(page.chapter), let index = rowIndexByPage[page] else {
            model.jump(chapter: page.chapter, page: page.page)
            return
        }
        // 先停住惯性，否则跳转后还会继续滑走
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        setOffset(tops[index] * scroll.zoomScale)
        lastLayoutRange = nil
        layoutTiles()
        report()
    }

    // MARK: - 当前位置、预取与接章

    private func report() {
        guard let index = rowIndex(at: viewTop + 1) else { return }
        var target = index
        // 拉到底时最后一张算作当前
        if scroll.contentOffset.y >= scroll.contentSize.height - scroll.bounds.height - 2,
           let last = rows.lastIndex(where: { if case .image = $0 { true } else { false } }) {
            target = last
        }
        if case .image(let page) = rows[target] {
            model.didView(page)
        } else if let next = rows[target...].first(where: { if case .image = $0 { true } else { false } }), case .image(let page) = next {
            model.didView(page)
        }
        prefetch()
    }

    private func prefetch(force: Bool = false) {
        guard let first = rowIndex(at: viewTop) else { return }
        // ⭐⭐⭐ **可见行范围没变 ⇒ 直接跳过**（2026-12-12 掉帧修复）⭐⭐⭐
        //   以前 `scrollViewDidScroll` **每帧**都重建 3 个数组 + `want` 里 O(n) 逐项比
        //   ⇒ 120Hz 下每帧几百次分配是纯浪费 ⇒ 范围没变就什么都不做 ⭐⭐⭐
        let lastVisible = rowIndex(at: viewTop + viewHeight) ?? first
        if !force, let last = lastPrefetchRange, last.first == first, last.last == lastVisible { return }
        // ⭐⭐⭐ **性能采样**（2026-12-22 · 观测引擎 ③）：只测「真干了活」的这次（早退那次不测 ⇒ 不刷屏）⭐⭐⭐
        let __t0 = ProcessInfo.processInfo.systemUptime
        defer { ComicPerfHooks.emit("prefetch", ms: (ProcessInfo.processInfo.systemUptime - __t0) * 1000,
                                    detail: "rows " + String(first) + "-" + String(lastVisible)) }
        lastPrefetchRange = (first, lastVisible)
        let bottom = viewTop + viewHeight
        var visible: [Int] = []
        var index = first
        while index < rows.count, tops[index] < bottom {
            visible.append(index)
            index += 1
        }
        var order = visible
        var ahead = 0
        // ⭐⭐⭐ **向前看多远**（2026-12-08 用户：「漫画滑动一顿一顿的」）⭐⭐⭐
        //   ⇒ 静止时看 12 页：版面比例与图片都更早到位
        //   ⇒ **滑动中只留 3 页**（2026-12-14）：少排队、少占解码与内存，停下来立刻恢复满额
        //   ⚠️ **并发的下载数不变（还是 3 张）** ⇒ 不给站方加压力，只是队列排得更远 ⭐⭐⭐
        let aheadLimit = isScrolling ? 3 : 12
        while index < rows.count, ahead < aheadLimit {
            if case .image = rows[index] { order.append(index); ahead += 1 }
            index += 1
        }
        // ⭐⭐⭐ **往回看的窗口**（2026-12-15 diff ⑨）：滑动中 2 → 6 行。
        //   窗口太小时行刚滑出视口就被 want() 判为 stale ⇒ 在途下载被取消重来 ⇒
        //   加载期图迟迟不到、回调不断 ⇒ 卡顿窗口被拉长；留 6 行让下载跑完 ⭐⭐⭐
        let behind = isScrolling ? 6 : 2
        order += (max(0, first - behind)..<first).reversed()
        var hot = 0
        for i in visible {
            if case .image = rows[i] { hot += 1 }
        }
        let list: [(ComicPage, String)] = order.compactMap { i in
            guard case .image(let page) = rows[i], let src = model.source(page) else { return nil }
            return (page, src)
        }
        // 可见页用 .userInitiated，看出去的页用 .utility ⇒ 手指下的图优先
        model.images.want(list, hotCount: hot)
    }

    /// 手势结束：把滑动中攒下的高度一次性应用（带锚点补偿），并恢复满额预取
    private func settle() {
        if !dirtyPages.isEmpty { applyDirtyHeights(force: true) }
        prefetch(force: true)
    }

    private func extendIfNeeded() {
        let top = viewTop
        if total - (top + viewHeight) < viewHeight * 1.5, let next = model.neighbor(upper, 1) {
            model.request(next)
        }
        // 往上滑才去取上一章，打开时停在章首不额外消耗正文额度
        let movingUp = scroll.contentOffset.y < lastOffset && (scroll.isTracking || scroll.isDecelerating)
        if movingUp, top < viewHeight, let previous = model.neighbor(lower, -1) {
            model.request(previous)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard restored else { return }
        // 往回滑时，之前攒在锚点以上的脏行会重新进入视口范围 ⇒ 先补上高度再排格子
        // ⭐⭐⭐ 只在往回滑（offset 变小）时才补（2026-12-15）：往下滑时延后行都在锚点上方、
        //   不会回到视口 ⇒ 滑动热路径上少跑一次 applyDirtyHeights；
        //   锚点以下的新脏行仍由 scheduleHeightUpdate 的 runloop 合并通道即时应用 ⭐⭐⭐
        if !dirtyPages.isEmpty, scrollView.contentOffset.y < lastOffset { applyDirtyHeights() }
        layoutTiles()
        extendIfNeeded()
        lastOffset = scrollView.contentOffset.y
        report()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        hideMenu()
        // 开始滑 ⇒ 立刻把预取窗口从 12 页收窄到 3 页（不等可见范围变化）
        prefetch(force: true)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settle() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        settle()
    }

    // MARK: - 缩放

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        layoutTiles()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if pendingReload { reload() }
        prefetch(force: true)
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        if scroll.zoomScale > 1.01 {
            scroll.setZoomScale(1, animated: true)
            return
        }
        let point = recognizer.location(in: canvas)
        let size = CGSize(width: scroll.bounds.width / 2, height: scroll.bounds.height / 2)
        scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    @objc private func handleTap() {
        onCenterTap?()
    }
}

#endif  // #if os(iOS)
