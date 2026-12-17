import SwiftUI

/// 搜索页：与发现页/书源页**同一套玻璃设计**（2026-12-10 用户：「搜索页面的 ui 没适配」）
///
/// ⭐⭐⭐⭐⭐ **结构照抄发现页（DiscoverView）** ⭐⭐⭐⭐⭐
///   · `PageBackdrop()` 壁纸打底
///   · **只有一个 ScrollView**，搜索框是它的第一项 ⇒ 搜索框**只渲染一处**
///     （发现页踩过的坑：两处各放一份 ⇒ 打字时 TextField 被销毁重建 ⇒ 键盘被关、字被清空）
///   · 放输入框的玻璃必须 `noMaterial: true`（Material 会打断输入法组合）
///   · 左右留白加在**内容**上，不加在 ScrollView 上 ⇒ 滚动条贴屏幕边缘
///   · 结果用 `LazyVStack` + 玻璃卡片（`BookRow` 自带 `glassCard`）
///     ⇒ 不用 `List` 了（以前得靠 `listRowBackground(Color.clear)` 硬压玻璃卡片）
///   · 书源选择做成**带文字的玻璃胶囊**（不再是裸图标）
///
/// ⚠️ **搜索逻辑一字未动**：并发搜全部书源、`BookDedup` 去重、按书源顺序排序、错误文案都原样保留。
struct SearchView: View {
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore

    @State private var keyword = ""
    @State private var sourceId: String?
    @State private var results: [Book] = []
    @State private var busy = false
    @State private var searched = false
    @State private var statusText = ""
    /// ⭐⭐⭐ **全源搜索进度**（2026-12-16 真机「搜索全部书源死机闪退」）：已完成/总数 ⭐⭐⭐
    @State private var searchDone = 0
    @State private var searchTotal = 0
    /// 点书籍卡片进详情。用 Button + navigationDestination(item:) 而不是 NavigationLink，
    /// 因为 List 行里的 NavigationLink 会被 SwiftUI 自动加上行尾的 ">" 箭头，
    /// 栖阅的书籍卡片没有箭头，iOS 26/27 上外面套 HStack 也压不住。
    @State private var pickedBook: Book?
    /// ⭐⭐⭐ **搜索历史**（2026-12-16 用户拍板）：最近 12 条，点击即搜、可清空 ⭐⭐⭐
    @State private var history: [String] = []
    private let historyKey = "search.history"
    /// ⭐⭐⭐ **猜你喜欢**（2026-12-16 用户拍板 · 批4）：按最近读过的作者推荐 ⭐⭐⭐
    @State private var guessBooks: [Book] = []
    @State private var guessBusy = false
    @State private var guessTried = false
    /// ⭐⭐⭐ 页面进出的放大转场（2026-12-06 用户：「页面进出动画也要有」）⭐⭐⭐
    @Namespace private var zoomNS

    var body: some View {
        ZStack {
            PageBackdrop()

            // ⚠️ 这里【不加】.padding(.horizontal) ⇒ 滚动条贴屏幕边缘（发现页的教训）
            ScrollView {
                searchBar
                content
            }
        }
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { history = UserDefaults.standard.stringArray(forKey: historyKey) ?? [] }
        // ⭐ 猜你喜欢：进页只算一次（失败/空结果不反复打引擎）
        .task { await loadGuess(force: false) }
        .onSubmit(of: .search) { Task { await run() } }
        .navigationDestination(item: $pickedBook) { b in
            BookDetailView(book: b)
                .pageZoomDestination(b.id, in: zoomNS)
        }
    }

    // MARK: - 搜索栏

    private var searchBar: some View {
        VStack(spacing: 10) {
            searchField
            HStack(spacing: 10) {
                sourceCapsule
                Spacer(minLength: 0)
                searchButton
            }
            .padding(.horizontal, 14)
            progressLine
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    /// ⭐⭐⭐⭐⭐ **大搜索框**（玻璃胶囊，**不许带 Material**）⭐⭐⭐⭐⭐
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(Theme.sub)
            TextField("书名或作者", text: $keyword)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !keyword.isEmpty {
                Button {
                    keyword = ""
                    results = []
                    searched = false
                    statusText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.sub.opacity(0.6))
                }
                .buttonStyle(Pressable())
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        // ⭐⭐⭐⭐⭐ **无 Material 版**（发现页同款：Material 会跟着动画背景重采样 ⇒ 打断输入法组合）⭐⭐⭐⭐⭐
        .glassCapsule(noMaterial: true)
        .padding(.horizontal, 14)
    }

    /// ⭐⭐⭐⭐⭐ **书源选择：带文字的玻璃胶囊**（原来是裸图标 ⇒ 跟别的页不像）⭐⭐⭐⭐⭐
    private var sourceCapsule: some View {
        Menu {
            Button("全部书源") { sourceId = nil }
            ForEach(sources.enabled) { s in
                Button {
                    sourceId = s.bookSourceUrl
                } label: {
                    if sourceId == s.bookSourceUrl {
                        Label(s.name, systemImage: "checkmark")
                    } else {
                        Text(s.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(currentSourceName)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .glassCapsule()
        }
    }

    /// 当前选中的书源名（没选 = 全部书源）
    private var currentSourceName: String {
        guard let id = sourceId, let s = sources.source(id: id) else { return "全部书源" }
        return s.name
    }

    /// 搜索按钮（回车也能搜 ⇒ 这个只是给习惯点按钮的人）
    private var searchButton: some View {
        Button {
            Task { await run() }
        } label: {
            HStack(spacing: 5) {
                if busy {
                    ProgressView().scaleEffect(0.55).frame(width: 13, height: 13)
                } else {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold))
                }
                Text("搜索").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .glassCapsule()
        }
        .buttonStyle(Pressable())
        .disabled(busy || keyword.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    /// 已有结果时的「还在搜」提示（**不遮挡结果**）
    @ViewBuilder
    private var progressLine: some View {
        if busy, !results.isEmpty {
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.5).frame(width: 12, height: 12)
                Text(searchProgressText).font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
    }

    /// 搜索进度文案（全源时带 x/y，让用户知道没卡死）
    private var searchProgressText: String {
        searchTotal > 1 ? "搜索中…（\(searchDone)/\(searchTotal) 个书源）" : "搜索中…"
    }

    // MARK: - 内容

    /// ⚠️ 左右留白加在**内容**上（不加在 ScrollView 上 ⇒ 滚动条贴边）
    @ViewBuilder
    private var content: some View {
        if busy && results.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text(searchProgressText).font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
        } else if !statusText.isEmpty && results.isEmpty {
            ErrorHint(message: statusText)
                .padding(.horizontal, 14)
                .padding(.top, 40)
        } else if !searched {
            VStack(spacing: 18) {
                // ⭐⭐⭐ 搜索历史（2026-12-16 用户拍板）：点击即搜 ⭐⭐⭐
                if !history.isEmpty {
                    historyPanel
                }
                // ⭐⭐⭐ 猜你喜欢（2026-12-16 用户拍板 · 批4）：按最近读过的作者推荐 ⭐⭐⭐
                if guessBusy || !guessBooks.isEmpty {
                    guessPanel
                }
                EmptyHint(icon: "magnifyingglass", title: "搜点什么",
                          subtitle: "单个书源搜得快；选「全部书源」会并发搜所有启用的源并去重")
            }
            .padding(.top, 40)
        } else if results.isEmpty {
            EmptyHint(icon: "questionmark.folder", title: "没搜到书",
                      subtitle: "换个关键词，或者换个书源试试")
                .padding(.top, 40)
        } else {
            // ⭐⭐⭐⭐⭐ **聚合搜索按书源分组**（2026-12-16 用户拍板：「全局聚合搜索」）⭐⭐⭐⭐⭐
            //   选「全部书源」⇒ 结果按书源分节（源名 + 本数）；单源搜索保持平铺 ⭐⭐⭐
            //   去重仍是全局的（BookDedup.unique）⇒ 同一本书不会在两个源里重复出现 ⭐⭐⭐
            LazyVStack(spacing: 12) {
                let unique = BookDedup.unique(results)
                if sourceId == nil {
                    ForEach(resultSections(unique)) { sec in
                        sectionHeader(sec)
                        ForEach(Array(sec.books.enumerated()), id: \.element.id) { i, b in
                            resultRow(b, index: i)
                        }
                    }
                } else {
                    ForEach(Array(unique.enumerated()), id: \.element.id) { i, b in
                        resultRow(b, index: i)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
    }

    /// 结果行（两种布局共用 ⇒ 转场/入场动画只写一处）
    private func resultRow(_ b: Book, index i: Int) -> some View {
        Button { pickedBook = b } label: { BookRow(book: b) }
            .buttonStyle(.plain)
            .pageZoomSource(b.id, in: zoomNS)
            // ⭐ 卡片逐个入场（发现页同一套动效，不新增语言）
            .cardAppear(i)
    }

    // MARK: - 按书源分组（全部书源时）

    private struct ResultSection: Identifiable {
        let id: String        // 书源 origin（唯一；用源名做 id 会撞车闪退）
        let name: String
        let books: [Book]
    }

    /// 按「结果里首次出现的顺序」分节（results 已按书源顺序排好 ⇒ 节序稳定不跳）
    private func resultSections(_ books: [Book]) -> [ResultSection] {
        var order: [String] = []
        var byOrigin: [String: [Book]] = [:]
        for b in books {
            if byOrigin[b.origin] == nil { order.append(b.origin) }
            byOrigin[b.origin, default: []].append(b)
        }
        return order.map { origin in
            let list = byOrigin[origin] ?? []
            let name = sources.source(id: origin)?.name
                ?? list.first(where: { !$0.sourceName.isEmpty })?.sourceName
                ?? "未知书源"
            return ResultSection(id: origin, name: name, books: list)
        }
    }

    private func sectionHeader(_ sec: ResultSection) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Text(sec.name)
                .font(.system(size: 15, weight: .semibold, design: .serif))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Text("\(sec.books.count) 本")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    // MARK: - 搜索历史（2026-12-16 用户拍板）

    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索历史")
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button {
                    history = []
                    UserDefaults.standard.set(history, forKey: historyKey)
                } label: {
                    Label("清空", systemImage: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                }
                .buttonStyle(Pressable())
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(history, id: \.self) { h in
                    Button {
                        keyword = h
                        Task { await run() }
                    } label: {
                        Text(h)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .glassCapsule()
                    }
                    .buttonStyle(Pressable())
                }
            }
        }
        .padding(.horizontal, 14)
    }

    // MARK: - ⭐⭐⭐ 猜你喜欢（2026-12-16 用户拍板 · 批4）

    /// 推荐面板：最近读过的作者 → 同源搜书 → 剔书架已有（GuessYouLike.suggest）
    private var guessPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("猜你喜欢", systemImage: "sparkles")
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if guessBusy {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Button {
                        Task { await loadGuess(force: true) }
                    } label: {
                        Label("换一批", systemImage: "arrow.clockwise")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                    .buttonStyle(Pressable())
                }
            }
            Text("根据你最近读过的作者推荐")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            LazyVStack(spacing: 12) {
                ForEach(Array(guessBooks.enumerated()), id: \.element.id) { i, b in
                    Button { pickedBook = b } label: { BookRow(book: b) }
                        .buttonStyle(.plain)
                        .pageZoomSource(b.id, in: zoomNS)
                        // ⭐ 卡片逐个入场（与结果行同一套动效）
                        .cardAppear(i)
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private func loadGuess(force: Bool) async {
        guard !guessBusy, force || !guessTried else { return }
        guessBusy = true
        guessTried = true
        guessBooks = await GuessYouLike.suggest(library: library, sources: sources)
        guessBusy = false
    }

    // MARK: - 搜索

    private func run() async {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        // ⭐⭐⭐ 记搜索历史：去重置顶、最多 12 条、立刻落盘 ⭐⭐⭐
        history.removeAll { $0 == kw }
        history.insert(kw, at: 0)
        history = Array(history.prefix(12))
        UserDefaults.standard.set(history, forKey: historyKey)
        busy = true
        statusText = ""
        let all = sourceId.flatMap { id in sources.source(id: id).map { [$0] } } ?? sources.enabled
        // ⭐⭐⭐ 健康看板联动（2026-12-17 · 批6）：全源搜索跳过失效源（连败≥3 次）⭐⭐⭐
        //   只对「全部书源」生效 —— 用户手动点名一个源时照搜（跳过是省时间，不是剥夺选择）⭐⭐⭐
        let health = SourceHealthStore.shared
        let targets = (sourceId == nil && health.skipDead)
            ? all.filter { !health.isDead($0.bookSourceUrl) }
            : all
        guard !targets.isEmpty else {
            busy = false; searched = true
            statusText = all.isEmpty
                ? "没有启用的书源，先去「书源」页导入一个"
                : "启用的书源都被标记为失效了：去「书源 → 健康看板」重新检测，或关掉「搜索跳过失效源」"
            return
        }
        // ⭐⭐⭐⭐⭐ **并发上限 3：滑动窗口**（2026-12-16 真机「搜索全部书源死机闪退」根修）⭐⭐⭐⭐⭐
        //   以前是**每个源一个 Task 全量并发**：引擎 invoke 是**全同步**的
        //   （URLSession + 信号量把线程阻塞在 DispatchQueue.global 上）
        //   ⇒ 几百个源 = 几百条被阻塞的线程 + 几百份 JSC 会话同时开工
        //   ⇒ GCD 线程爆炸 + 内存/CPU 打满 ⇒ 主线程饿死 ⇒ 看门狗/热保护杀 App（死机闪退）⭐⭐⭐
        //   ⇒ 改成**最多 3 个在跑**，完成一个补一个（与一键换源 searchAll 同一套已验证窗口）⭐⭐⭐
        //   ⭐ 结果**边搜边上屏** + 进度 x/y ⇒ 慢源排队时用户也看得到动静，不像死了 ⭐⭐⭐
        var collected: [Book] = []
        var firstError: String?
        // 以当前书源列表顺序排列，结果稳定不跳
        // 不能用 Dictionary(uniqueKeysWithValues:) —— 遇到重复 key 会直接崩
        var order: [String: Int] = [:]
        for (i, t) in targets.enumerated() where order[t.bookSourceUrl] == nil {
            order[t.bookSourceUrl] = i
        }
        func publish() {
            results = BookDedup.merge(collected).sorted {
                (order[$0.origin] ?? 999) < (order[$1.origin] ?? 999)
            }
        }
        searchDone = 0
        searchTotal = targets.count
        searched = true
        var pending = targets.makeIterator()
        await withTaskGroup(of: (String, Result<[Book], Error>).self) { group in
            func addNext() -> Bool {
                guard let s = pending.next() else { return false }
                group.addTask {
                    // Result{...} 的初始化器收的是**同步**闭包，里面不能 await。
                    // 所以先 await 拿到值，再包成 Result。
                    do {
                        let list = try await SourceService.shared.search(source: s, keyword: kw, page: 1)
                        return (s.bookSourceUrl, .success(list))
                    } catch {
                        return (s.bookSourceUrl, .failure(error))
                    }
                }
                return true
            }
            // 窗口上限 3：先放 3 个，之后每完成一个补一个
            for _ in 0..<3 { if !addNext() { break } }
            while let r = await group.next() {
                _ = addNext()
                // ⭐⭐⭐ 被动健康记录（2026-12-17 · 批6）：每搜完一个源记一笔 ⇒ 档案越用越准 ⭐⭐⭐
                let (url, result) = r
                switch result {
                case .success(let list):
                    collected.append(contentsOf: list)
                    health.record(url, ok: true, store: sources)
                case .failure(let e):
                    if firstError == nil { firstError = e.localizedDescription }
                    health.record(url, ok: false, store: sources)
                }
                searchDone += 1
                publish()
            }
        }
        publish()
        busy = false
        if results.isEmpty {
            statusText = firstError ?? "所有书源都没搜到结果"
        } else {
            statusText = ""
            Toast.show("\(results.count) 条结果")
        }
    }
}
