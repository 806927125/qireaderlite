import SwiftUI
import UniformTypeIdentifiers

struct SourcesView: View {
    @EnvironmentObject private var store: SourceStore
    @State private var showPaste = false
    @State private var showURLImport = false
    /// ⭐⭐⭐ **书源订阅**（2026-12-16 用户拍板）：远程 JSON 直链，一键/自动同步 ⭐⭐⭐
    @State private var showSubscriptions = false
    @State private var showDiag = false
    /// ⭐⭐⭐ 书源测速（2026-12-16 用户拍板）：全部启用源并发测延迟，红黄绿排序 ⭐⭐⭐
    @State private var showSpeedTest = false
    /// ⭐⭐⭐ 书源健康看板（2026-12-17 用户拍板 · 批6）：持续健康档案，失效源标红/可跳过 ⭐⭐⭐
    @State private var showHealth = false
    /// ⭐⭐⭐⭐⭐ 规则调试器（2026-12-25 用户：「手机端规则调试器也做」）⭐⭐⭐⭐⭐
    @State private var showRuleDebug = false
    /// ⭐⭐⭐⭐⭐ AI 书源生成器（2026-12-25 用户：「ai 书源生成器也做」）⭐⭐⭐⭐⭐
    @State private var showAIGen = false
    /// ⭐⭐⭐⭐⭐ 内置 JS Console / 正则生成器 / 浏览器录制（2026-12-25）⭐⭐⭐⭐⭐
    @State private var showJSConsole = false
    @State private var showRegexTool = false
    @State private var showWebRecorder = false
    /// ⭐⭐⭐ 网页调试器 / 书源模板库 / 广告模式学习（build 1044 · P3-6/7）
    @State private var showWebDebugger = false
    @State private var showTemplates = false
    @State private var showAdLearning = false
    /// ⭐ P4（build 1047）：RSS 订阅 / 书源市场
    @State private var showRSS = false
    @State private var showMarket = false
    @AppStorage(LabsFlags.key("webDebugger")) private var labsWebDebugger = LabsFlags.defaultOn("webDebugger")
    @AppStorage(LabsFlags.key("sourceTemplates")) private var labsTemplates = LabsFlags.defaultOn("sourceTemplates")
    @AppStorage(LabsFlags.key("adLearning")) private var labsAdLearning = LabsFlags.defaultOn("adLearning")
    /// ⭐⭐⭐⭐⭐ 对拍 / 影响面 / 抓包 / 清缓存（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
    @State private var showCompare = false
    @State private var showImpact = false
    @State private var showCaptures = false
    /// ⭐⭐⭐ 扫码导入（2026-12-16 用户拍板 · 批4）：扫另一台手机展示的书源二维码 ⭐⭐⭐
    @State private var showScan = false
    @State private var importError: String?
    @State private var netDiagText: String?
    @State private var netDiagBusy = false
    @State private var filter = ""
    /// ⭐⭐⭐⭐⭐ **要打开【书源详情面板】的书源**（2026-12-01 · 柴阅层级）⭐⭐⭐⭐⭐
    ///   ⇒ 柴阅：**点源行 ⇒ 弹书源详情面板**（搜索/发现开关 · 分组 · 变量设置 · 登录与设置 · 校验）⭐⭐⭐
    ///   ⇒ 轻阅以前：点源行 = **直接切换启用/停用** ⇒ **永远进不去「这个源怎么配」** ⭐⭐⭐
    @State private var detailTarget: BookSource?
    /// 要检测登录状态的书源（长按书源行）
    @State private var probeTarget: BookSource?
    /// ⭐ build 1071：Leaflow 测试模块（SourceFullTestView · 书源长按「测书源…」）
    @State private var testTarget: BookSource?
    /// ⭐⭐⭐ **书源编辑器**（2026-12-18 用户拍板）：长按「编辑书源…」/ 菜单「新建书源」⭐⭐⭐
    @State private var editTarget: BookSource?
    @State private var creatingSource = false

    /// ⭐⭐⭐⭐⭐ **批量选择导出**（2026-12-05 用户：「书源设置里加个批量选中导出功能」）⭐⭐⭐⭐⭐
    ///   ⇒ 选择模式下：点行 = 勾选/取消（不再进详情面板）⇒ 底部出现「全选 / 取消 / 导出 N 个」
    ///   ⇒ 导出走系统分享面板（与单源分享同一条路：优先用导入时留的原始 JSON ⇒ 字段全）⭐⭐⭐
    @State private var selecting = false
    @State private var selectedURLs: Set<String> = []
    @State private var exportURL: URL?
    /// ⭐ build 1087：合并源（选中几个书源 ⇒ 合成一个「合并源」，发现页「平台」下拉切子源）
    @State private var showMergePrompt = false
    @State private var mergeDraftName = ""

    var shown: [BookSource] {
        filter.isEmpty ? store.sources : store.sources.filter {
            $0.name.localizedCaseInsensitiveContains(filter)
                || $0.bookSourceGroup.localizedCaseInsensitiveContains(filter)
        }
    }

    var grouped: [(String, [BookSource])] {
        Dictionary(grouping: shown) { s in
            s.groupPath.first ?? "未分组"
        }.sorted { $0.key < $1.key }
    }

    /// ⭐ build 1081（保留）：分组 + 每组在整张列表里的**起始序号**（跨分组连续错峰用）
    struct GroupedSection: Identifiable {
        let name: String
        let list: [BookSource]
        let start: Int
        var id: String { name }
    }
    var groupedSections: [GroupedSection] {
        var run = 0
        var out: [GroupedSection] = []
        for (name, list) in grouped {
            out.append(GroupedSection(name: name, list: list, start: run))
            run += list.count
        }
        return out
    }

    var body: some View {
        ZStack {
            PageBackdrop()

            VStack(spacing: 0) {
                engineBanner
                listBody
            }
        }
        .navigationTitle("书源 (\(store.enabled.count))")
        .searchable(text: $filter, prompt: "搜书源名 / 分组")
        // ⭐⭐⭐⭐⭐ **书源详情面板**：点源行 ⇒ 弹柴阅那一层（2026-12-01）⭐⭐⭐⭐⭐
        .sheet(item: $detailTarget) { src in
            SourceDetailView(sourceURL: src.bookSourceUrl)
        }
        // 登录状态检测：长按书源行
        .sheet(item: $probeTarget) { src in
            LoginStatusSheet(source: src)
        }
        // ⭐ build 1071：Leaflow 测试模块（开始测试 / 测试结果 / 搜索结果 / 当前正文片段 / 更多菜单）
        .sheet(item: $testTarget) { src in
            SourceFullTestView(source: src).environmentObject(store)
        }
        // ⭐⭐⭐ 书源编辑器（2026-12-18）：app 内改 JSON + 校验 + 保存并测试 ⭐⭐⭐
        .sheet(item: $editTarget) { src in
            SourceEditorView(source: src).environmentObject(store)
        }
        .sheet(isPresented: $creatingSource) {
            SourceEditorView(source: nil).environmentObject(store)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // ⭐⭐⭐ 新建书源（2026-12-18 书源编辑器）：给模板，app 内写规则 ⭐⭐⭐
                    Button { creatingSource = true } label: {
                        Label("新建书源", systemImage: "doc.badge.plus")
                    }
                    Button { showPaste = true } label: {
                        Label("粘贴 JSON 导入", systemImage: "doc.on.clipboard")
                    }
                    Button { pickSourceFiles() } label: {
                        Label("从文件导入", systemImage: "folder")
                    }
                    Button { showURLImport = true } label: {
                        Label("从链接导入", systemImage: "link")
                    }
                    // ⭐⭐⭐ 扫码导入（2026-12-16 · 批4）：相机扫码 + 相册识码兜底 ⭐⭐⭐
                    Button { showScan = true } label: {
                        Label("扫码导入", systemImage: "qrcode.viewfinder")
                    }
                    // ⭐⭐⭐ 书源订阅（2026-12-16）：与「从链接导入」的区别 = 记住这条链接，持续同步 ⭐⭐⭐
                    Button { showSubscriptions = true } label: {
                        Label("书源订阅", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    Divider()
                    // ⭐⭐⭐ 书源测速（2026-12-16）：哪个源快一目了然 ⭐⭐⭐
                    Button { showSpeedTest = true } label: {
                        Label("书源测速", systemImage: "speedometer")
                    }
                    // ⭐⭐⭐ 健康看板（2026-12-17 · 批6）：哪个源还活着（持续档案，与测速互补）⭐⭐⭐
                    Button { showHealth = true } label: {
                        Label("健康看板", systemImage: "heart.text.square")
                    }
                    // ⭐⭐⭐⭐⭐ 规则调试器：改规则时现场跑一条（2026-12-25）⭐⭐⭐⭐⭐
                    Button { showRuleDebug = true } label: {
                        Label("规则调试器", systemImage: "ladybug")
                    }
                    // ⭐⭐⭐⭐⭐ AI 书源生成器：给个网址生成一份书源（2026-12-25）⭐⭐⭐⭐⭐
                    Button { showAIGen = true } label: {
                        Label("AI 书源生成器", systemImage: "wand.and.stars")
                    }
                    Button { showJSConsole = true } label: {
                        Label("JS Console", systemImage: "terminal")
                    }
                    Button { showRegexTool = true } label: {
                        Label("正则生成器", systemImage: "text.magnifyingglass")
                    }
                    Button { showWebRecorder = true } label: {
                        Label("浏览器录制", systemImage: "record.circle")
                    }
                    if labsWebDebugger {
                        Button { showWebDebugger = true } label: {
                            Label("网页调试器", systemImage: "ladybug")
                        }
                    }
                    if labsTemplates {
                        Button { showTemplates = true } label: {
                            Label("书源模板库", systemImage: "square.stack.3d.up")
                        }
                    }
                    if labsAdLearning {
                        Button { showAdLearning = true } label: {
                            Label("广告模式学习", systemImage: "scissors")
                        }
                    }
                    // ⭐ P4（build 1047）：RSS 订阅 + 书源市场
                    Button { showRSS = true } label: {
                        Label("RSS 订阅", systemImage: "dot.radiowaves.left.and.right")
                    }
                    Button { showMarket = true } label: {
                        Label("书源市场", systemImage: "storefront")
                    }
                    Button { showCompare = true } label: {
                        Label("规则对拍", systemImage: "arrow.left.arrow.right")
                    }
                    Button { showImpact = true } label: {
                        Label("影响面预览", systemImage: "scope")
                    }
                    Button { showCaptures = true } label: {
                        Label("抓包快照", systemImage: "camera.viewfinder")
                    }
                    Button {
                        let n = ResponseCache.clear()
                        Toast.show("已清空响应缓存（" + String(n) + " 条）")
                    } label: {
                        Label("清空响应缓存", systemImage: "trash.slash")
                    }
                    Button { showDiag = true } label: {
                        Label("引擎自检", systemImage: "stethoscope")
                    }
                    Button {
                        netDiagBusy = true
                        Task {
                            netDiagText = await EngineLogPanel.shared.probePlainHTTP()
                            netDiagBusy = false
                        }
                    } label: {
                        Label(netDiagBusy ? "检测中…" : "网络自检（明文HTTP）", systemImage: "network")
                    }
                    if !store.sources.isEmpty {
                        Divider()
                        // ⭐⭐⭐ 批量选择导出（2026-12-05）
                        Button {
                            selecting = true
                            selectedURLs = []
                        } label: {
                            Label("批量选择导出", systemImage: "checklist")
                        }
                        Button(role: .destructive) {
                            store.remove(ids: Set(store.sources.map(\.bookSourceUrl)))
                        } label: { Label("清空全部", systemImage: "trash") }
                    }
                } label: { Image(systemName: "plus.circle.fill") }
            }
        }
        // ⭐⭐⭐ 选择模式的底栏（2026-12-05 批量选择导出）
        .safeAreaInset(edge: .bottom) {
            if selecting { selectionBar }
        }
        // ⭐⭐⭐ 导出走系统分享面板
        .sheet(isPresented: Binding(get: { exportURL != nil },
                                    set: { if !$0 { exportURL = nil } })) {
            if let u = exportURL { ShareSheet(items: [u]) }
        }
        .sheet(isPresented: $showPaste) {
            // ⭐⭐⭐ **不限长度的粘贴**（2026-10-27 用户要求：「不带上限」）
            //   ⇒ 但大文本**不能进 UITextView**（CoreText 排版 10 秒 ⇒ watchdog 杀进程）
            //   ⇒ `BigPasteTextEditor`：粘贴走缓冲区（**零排版**）⇒ 只显示前 2000 字，导入用全量 ⭐
            PasteImportView { text in importJSON(text) }
        }
        .sheet(isPresented: $showURLImport) {
            URLImportView { data in importData(data, from: "链接") }
        }
        // ⭐⭐⭐ 扫码导入（2026-12-16 · 批4）：与链接/文件导入同一条路
        .sheet(isPresented: $showScan) {
            SourceScanSheet { data in importData(data, from: "二维码") }
        }
        // ⭐⭐⭐ 书源订阅管理（2026-12-16）
        .sheet(isPresented: $showSubscriptions) {
            SourceSubscriptionsView()
        }
        // ⭐⭐⭐ 书源测速面板（2026-12-16）
        .sheet(isPresented: $showSpeedTest) {
            SourceSpeedTestView().environmentObject(store)
        }
        // ⭐⭐⭐⭐⭐ 规则调试器（2026-12-25）
        .sheet(isPresented: $showRuleDebug) {
            SourceRuleDebugView().environmentObject(store)
        }
        // ⭐⭐⭐⭐⭐ AI 书源生成器（2026-12-25）
        .sheet(isPresented: $showAIGen) {
            AIGenerateSourceView().environmentObject(store)
        }
        // ⭐⭐⭐⭐⭐ 内置 JS Console（2026-12-25）
        .sheet(isPresented: $showJSConsole) {
            JSConsoleView().environmentObject(store)
        }
        // ⭐⭐⭐⭐⭐ 正则生成器（2026-12-25）
        .sheet(isPresented: $showRegexTool) {
            RegexToolView()
        }
        // ⭐⭐⭐⭐⭐ 浏览器录制（2026-12-25）
        .sheet(isPresented: $showWebRecorder) {
            WebRecorderView().environmentObject(store)
        }
        // ⭐⭐⭐ 网页调试器 / 书源模板库 / 广告模式学习（build 1044 · P3-6/7）
        .sheet(isPresented: $showWebDebugger) {
            WebDebuggerView()
        }
        .sheet(isPresented: $showTemplates) {
            SourceTemplateLibraryView().environmentObject(store)
        }
        .sheet(isPresented: $showAdLearning) {
            AdLearningView().environmentObject(store)
        }
        // ⭐ P4（build 1047）：RSS 订阅 / 书源市场
        .sheet(isPresented: $showRSS) {
            RSSScreen()
        }
        .sheet(isPresented: $showMarket) {
            SourceMarketSheet().environmentObject(store)
        }
        // ⭐⭐⭐⭐⭐ 规则对拍 / 影响面 / 抓包快照（2026-12-26）
        .sheet(isPresented: $showCompare) {
            RuleCompareView().environmentObject(store)
        }
        .sheet(isPresented: $showImpact) {
            ImpactPreviewView().environmentObject(store)
        }
        .sheet(isPresented: $showCaptures) {
            CaptureSheet().environmentObject(store)
        }
        // ⭐⭐⭐ 书源健康看板（2026-12-17 · 批6）
        .sheet(isPresented: $showHealth) {
            SourceHealthView().environmentObject(store)
        }
        // ⭐⭐⭐ 进书源页时若距上次检测超过 24 小时 ⇒ 自动跑一轮（checkAll 内部判 stale，可停）⭐⭐⭐
        // ⭐⭐⭐ 定时巡检（build 1044 · P3-9）：开着且到点了就先跑巡检（内部会跑 checkAll(force: true)）；
        //   没开 / 没到点 ⇒ 照旧交给书源健康看板那套 24 小时自动检测
        .onAppear {
            SourcePatrolCenter.shared.runIfDue(store)
            SourceHealthStore.shared.checkAll(store)
        }
        // 引擎自检：改成 sheet（alert 装不下日志，也没有复制按钮）
        .sheet(isPresented: $showDiag) {
            EngineLogSheet()
        }
        .alert("网络自检", isPresented: Binding(
            get: { netDiagText != nil },
            set: { if !$0 { netDiagText = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(netDiagText ?? "")
        }
        .alert("导入失败", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        // ⭐ build 1087：合并源起名（把选中的几个书源合成一个入口）
        .alert("合并为合并源", isPresented: $showMergePrompt) {
            TextField("合并源名字", text: $mergeDraftName)
            Button("合并") { confirmMerge() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("把选中的书源合成一个入口：在「发现」页的「平台」下拉里选子源，搜索 / 详情 / 目录 / 正文都跟着走")
        }
    }

    /// 引擎没就绪就把原因顶到最上面。
    /// 不然「搜不出东西」和「引擎根本没起来」在用户眼里长得一模一样。
    @ViewBuilder
    private var engineBanner: some View {
        if !EngineLogPanel.shared.ready {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(EngineLogPanel.shared.statusText)
                    .font(.caption)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
                Spacer(minLength: 0)
                Button("自检") { showDiag = true }
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
        }
    }

    @ViewBuilder
    private var listBody: some View {
        if !store.isLoaded {
            // 异步加载还没回来：别把「还没读到盘」显示成「还没有书源」
            // ⭐ build 1084：统一骨架屏（书源行样式）
            ScrollView { SkeletonStack(count: 6).padding(.top, 10) }
        } else if store.sources.isEmpty {
            EmptyHint(icon: "slider.horizontal.3",
                      title: "还没有书源",
                      subtitle: "点右上角导入标准书源 JSON，或者从别的 App 分享过来")
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else if shown.isEmpty {
            EmptyHint(icon: "magnifyingglass", title: "没有匹配的书源")
        } else {
            List {
                ForEach(groupedSections) { sec in
                    Section(sec.name) {
                        ForEach(Array(sec.list.enumerated()), id: \.element.id) { i, s in
                            row(s)
                                // ⭐⭐⭐ 卡片入场（淡入 + 原地 pop，错峰瀑布）⭐⭐⭐
                                // ⚠️ build 1081（保留）：序号用【跨分组连续】的 sec.start + i（以前每组从 0 重数 ⇒ 几个分组同一刻弹）
                                //   + alwaysStagger: 掉帧降档（transformOnly）也吃错峰 ⇒ 仍然一个一个弹 ⭐⭐⭐
                                .cardAppear(sec.start + i, alwaysStagger: true)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                        }
                    }
                    .listSectionSeparator(.hidden)
                }
            }
            // List 默认白底，会把 PageBackdrop 完全盖掉 —— 必须透明才看得到底
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
        }
    }

    /// 栖阅截图 2 的列表行：彩色圆角方形图标（首字/emoji）+ 玻璃卡片 + 右侧 chevron
    private func row(_ s: BookSource) -> some View {
        HStack(spacing: 11) {
            // ⭐⭐⭐ 选择模式：左侧给一个勾选圈（2026-12-05 批量选择导出）
            if selecting {
                Image(systemName: selectedURLs.contains(s.bookSourceUrl)
                      ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(selectedURLs.contains(s.bookSourceUrl)
                                     ? Theme.accent : Theme.sub.opacity(0.45))
            }
            SourceBadge(source: s)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if AggregateSource.isAggregate(s.bookSourceUrl) {
                        // ⭐ build 1087：合并源（App 端虚拟聚合源）
                        PillTag(text: "合并", color: Theme.tagPurple)
                    } else {
                        PillTag(text: "本地", color: Theme.tagOrange)
                    }
                }
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.sub.opacity(0.7))
                    Text(s.enabled ? "能用" : "已停用")
                        .font(.system(size: 11))
                        .foregroundStyle(s.enabled ? Theme.sub : Theme.sub.opacity(0.5))
                    if AggregateSource.isAggregate(s.bookSourceUrl) {
                        Text("\((s.mergeChildren ?? []).count) 个子源 · 发现页选「平台」切换")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub.opacity(0.75))
                            .lineLimit(1)
                    } else {
                        Text(hostOf(s))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub.opacity(0.75))
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            // ⚠️⚠️⚠️ **钥匙图标删了**（2026-12-01 用户截图实证）⭐⭐⭐
            //   ⇒ 用户原话：「登录应该先进的是图二这种，然后点登录再试书源登录」⭐⭐⭐
            //   ⇒ 柴阅的层级：**点源行 ⇒ 书源详情面板 ⇒ 点「登录」⇒ 才进书源登录页** ⭐⭐⭐
            //   ⇒ 轻阅以前在列表行上直接给一个钥匙 ⇒ **绕过详情面板** ⇒ 层级跟柴阅不一致 ⭐⭐⭐
            //   ⇒ 现在：登录**只**从详情面板进（面板里那行就叫「登录」）⇒ 与柴阅逐字一致 ⭐⭐⭐
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub.opacity(0.55))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .glassCard(cornerRadius: 16)
        .contentShape(Rectangle())
        // ⭐⭐⭐⭐⭐ **点源行 ⇒ 弹【书源详情面板】**（柴阅层级 · 2026-12-01）⭐⭐⭐⭐⭐
        //   ⇒ 以前这里是「切换启用/停用」⇒ 用户永远进不去「这个源怎么配」⭐⭐⭐
        //   ⇒ 快速启用/停用挪到**左滑手势**（右边还是删除）⭐⭐⭐
        .onTapGesture {
            // ⭐⭐⭐ 选择模式下点行 = 勾选/取消；平时才是进详情面板
            if selecting {
                if selectedURLs.contains(s.bookSourceUrl) {
                    selectedURLs.remove(s.bookSourceUrl)
                } else {
                    selectedURLs.insert(s.bookSourceUrl)
                }
            } else {
                detailTarget = s
            }
        }
        .swipeActions(edge: .leading) {
            // ⭐⭐ 左滑 = 启用/停用（点行不再干这个 ⇒ 免得与详情面板打架）⭐⭐
            Button {
                store.setEnabled(!s.enabled, for: s.bookSourceUrl)
            } label: {
                Label(s.enabled ? "停用" : "启用",
                      systemImage: s.enabled ? "pause.circle" : "play.circle")
            }
            .tint(Theme.accent)
        }
        .swipeActions {
            Button(role: .destructive) {
                store.remove(ids: [s.bookSourceUrl])
            } label: { Label("删除", systemImage: "trash") }
        }
        // 长按 → 登录 / 检测登录状态
        //
        // ⚠️ 「登录到底成没成功」以前只能靠猜：站方只用 toast 报结果，弹一下就没了。
        //    这里给一个**能出结论**的入口（服务器说了算），不用去点钥匙再猜。
        .contextMenu {
            // ⭐ build 1087：合并源没有真规则/登录 ⇒ 隐藏 检测登录 / 测书源 / 编辑 三项（只留启停）
            if !AggregateSource.isAggregate(s.bookSourceUrl) {
                if let lu = s.loginUrl, !lu.isEmpty {
                    // ⚠️ **「登录…」入口删了**（2026-12-01）⇒ 登录**只**从【书源详情面板】进⭐⭐⭐
                    //   ⇒ 柴阅层级：点源行 ⇒ 详情面板 ⇒ 点「登录」⭐⭐⭐
                    //   ⇒ 长按这里只留**诊断**（检测登录状态）—— 它不绕层级 ⭐⭐⭐
                    Button {
                        probeTarget = s
                    } label: { Label("检测登录状态", systemImage: "checkmark.shield") }
                }
                // ⭐ build 1071：唯一的测书源入口 = Leaflow 测试模块（SourceFullTestView，原版 UI）
                Button {
                    testTarget = s
                } label: { Label("测书源…", systemImage: "testtube.2") }
                // ⭐⭐⭐ 编辑书源（2026-12-18 书源编辑器）：app 内改 JSON，不用再导出→电脑改→再导入 ⭐⭐⭐
                Button {
                    editTarget = s
                } label: { Label("编辑书源…", systemImage: "pencil") }
            }
            Button {
                store.setEnabled(!s.enabled, for: s.bookSourceUrl)
            } label: {
                Label(s.enabled ? "停用" : "启用",
                      systemImage: s.enabled ? "pause.circle" : "play.circle")
            }
        }
    }

    private func hostOf(_ s: BookSource) -> String {
        URL(string: s.bookSourceUrl)?.host ?? s.bookSourceUrl
    }

    // MARK: - ⭐⭐⭐⭐⭐ 批量选择导出（2026-12-05）

    /// 选择模式下的底栏：全选 / 取消 / 导出 N 个
    private var selectionBar: some View {
        HStack(spacing: 10) {
            Button {
                if selectedURLs.count == shown.count {
                    selectedURLs = []
                } else {
                    selectedURLs = Set(shown.map(\.bookSourceUrl))
                }
            } label: {
                Text(selectedURLs.count == shown.count && !shown.isEmpty ? "取消全选" : "全选")
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.plain)
            .glassCapsule()

            Button {
                selecting = false
                selectedURLs = []
            } label: {
                Text("取消")
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.plain)
            .glassCapsule()

            // ⭐ build 1087：合并为「合并源」（选 ≥2 个普通书源 ⇒ 发现页出现「平台」下拉切换子源）
            Button {
                mergeSelected()
            } label: {
                Text("合并")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.plain)
            .glassCapsule()
            .disabled(selectedURLs.count < 2)
            .opacity(selectedURLs.count < 2 ? 0.45 : 1)

            Button {
                exportSelected()
            } label: {
                Text("导出 \(selectedURLs.count) 个")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(selectedURLs.isEmpty)
            .opacity(selectedURLs.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// ⭐ build 1087：把选中的普通书源合成为一个「合并源」（弹框起名）
    private func mergeSelected() {
        let picked = store.sources.filter {
            selectedURLs.contains($0.bookSourceUrl) && !AggregateSource.isAggregate($0.bookSourceUrl)
        }
        guard picked.count >= 2 else {
            Toast.show("至少选 2 个普通书源（合并源不能再当子源）")
            return
        }
        mergeDraftName = AggregateSource.defaultName(picked.map { $0.name })
        showMergePrompt = true
    }

    private func confirmMerge() {
        let urls = store.sources.filter {
            selectedURLs.contains($0.bookSourceUrl) && !AggregateSource.isAggregate($0.bookSourceUrl)
        }.map { $0.bookSourceUrl }
        guard let agg = store.addAggregate(name: mergeDraftName, childURLs: urls) else {
            Toast.show("合并失败：至少需要 2 个可用的普通书源")
            return
        }
        selecting = false
        selectedURLs = []
        Toast.show("已合并为「\(agg.bookSourceName)」—— 发现页选它，用「平台」切换子源")
    }

    /// ⭐⭐⭐ 把选中的书源导出成一个 JSON 数组文件 ⇒ 交给系统分享面板
    private func exportSelected() {
        let picked = store.sources.filter { selectedURLs.contains($0.bookSourceUrl) }
        guard !picked.isEmpty else {
            Toast.show("先勾几个书源")
            return
        }
        // ⚠️ 优先用**导入时留的原始 JSON**（字段全 ⇒ 对方导入不丢东西）；
        //   没有原档的源退回编码器（只有标准字段）⭐⭐⭐
        var raws: [Any] = []
        for s in picked {
            if let raw = SourceRawArchive.raw(for: s.bookSourceUrl) { raws.append(raw) }
        }
        let data: Data
        if raws.count == picked.count,
           let d = try? JSONSerialization.data(withJSONObject: raws,
                                              options: [.prettyPrinted, .sortedKeys]) {
            data = d
        } else if let d = try? AppEncoder.encode(picked) {
            data = d
        } else {
            Toast.show("导出失败：这些源序列化不出来")
            return
        }
        let name = "轻阅书源-\(picked.count)个.json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            exportURL = url
        } catch {
            Toast.show("导出失败：\(error.localizedDescription)")
        }
    }

    /// ⭐⭐⭐⭐⭐ **从文件导入书源**（2026-12-06 用户：「点了没反应」）⭐⭐⭐⭐⭐
    ///   ⇒ 走 UIKit 的 UIDocumentPickerViewController（SwiftUI 的 .fileImporter 在真机 iPhone 上
    ///     「选择器弹得出来，但点文件没反应、回调不触发」—— 见 Core/FilePicker.swift 顶部的记录）⭐⭐⭐
    private func pickSourceFiles() {
        // ⚠️ 必须写 `onPick:` 标签 —— `onCancel` 是最后一个参数，尾随闭包会绑到它上面去
        FilePicker.present(types: [.json, .text, .data], allowsMultiple: true, onPick: { urls in
            urls.forEach { load($0) }
        })
    }

    /// ⭐⭐⭐ 走共享的导入器（和「从别的 App 打开文件」同一条路 ⇒ 行为一致、错误提示一致）
    private func load(_ url: URL) {
        do {
            let st = try SourceFileImport.importFile(url, into: store)
            // ⭐⭐⭐ **说清「新增/更新/未变」**（旧版只报「新增个数」⇒ 更新时显示 0 ⇒ 用户以为没导进去）⭐⭐⭐
            Toast.show("导入完成：\(st.summary)")
        } catch {
            importError = error.localizedDescription
        }
    }

    /// 文件和链接共用这一条，失败提示带上来源好排查
    // ⚠️ 参数名不能叫 `where` —— Swift 保留字，会报
    //    "Expected expression in list of expressions"（字面看不懂：以为在写 where 子句）
    private func importJSON(_ text: String) {
        do {
            // ⭐⭐⭐ **`archive: false`** ⇒ 先比后存（判「有没有变化」）⭐⭐⭐
            let parsed = try BookSourceParser.parse(Data(text.utf8), archive: false)
            let st = store.importSources(parsed.list, raws: parsed.raws)
            Toast.show("导入完成：\(st.summary)")
        } catch {
            importError = error.localizedDescription
        }
    }
    private func importData(_ data: Data, from source: String) {
        do {
            // ⭐⭐⭐ **`archive: false`** ⇒ 先比后存（判「有没有变化」）⭐⭐⭐
            let parsed = try BookSourceParser.parse(data, archive: false)
            let st = store.importSources(parsed.list, raws: parsed.raws)
            Toast.show("从\(source)导入完成：\(st.summary)")
        } catch {
            importError = error.localizedDescription
        }
    }

}

/// 从链接拉书源 JSON。
/// 为什么加这个：iOS 的文件导入要在 Files App 里翻，沙盒/iSH 下载的文件经常找不到；
/// 粘贴又得手打 1MB。给个 URL 最省事，也跟别的阅读 App 的习惯一致。
struct URLImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var busy = false
    @State private var err: String?
    let onImport: (Data) -> Void

    private var trimmed: String {
        urlText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func go() async {
        guard let u = URL(string: trimmed), u.scheme != nil else { err = "地址不对"; return }
        busy = true; defer { busy = false }
        var req = URLRequest(url: u)
        req.timeoutInterval = 60
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                err = "HTTP \(http.statusCode)"; return
            }
            // GitHub 的 /blob/ 路径返回的是 HTML 页面，不是 JSON
            if let text = String(data: data, encoding: .utf8),
               text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                err = "拿到的是网页不是 JSON。GitHub 要用 raw.githubusercontent.com 域名"
                return
            }
            onImport(data)
            dismiss()
        } catch {
            err = error.localizedDescription
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextField("https://…/xxx.json", text: $urlText, axis: .vertical)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(11)
                    .background(Theme.sub.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10))
                Text("贴书源 JSON 的直链，一次导入全部。GitHub 用 raw.githubusercontent.com 那条地址。")
                    .font(.caption).foregroundStyle(Theme.sub)
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("链接导入书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "拉取中…" : "导入") {
                        Task { await go() }
                    }
                    .disabled(busy || trimmed.isEmpty)
                }
            }
            .alert("导入失败", isPresented: Binding(
                get: { err != nil }, set: { if !$0 { err = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(err ?? "") }
        }
    }
}

struct PasteImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    /// ⭐⭐⭐ 超长提示（真机崩溃日志：粘 158KB ⇒ CoreText 排 10 秒 ⇒ watchdog 杀进程）
    @State private var pasteHint = ""
    let onImport: (String) -> Void


    var body: some View {
        NavigationStack {
            VStack {
                // ⭐⭐⭐ **不限长度**（2026-10-27 用户要求：「不带上限」）
                //   ⇒ 但**大文本不能进 UITextView**（会 CoreText 排 10 秒 ⇒ watchdog 杀进程）
                //   ⇒ `BigPasteTextEditor`：粘贴走缓冲区（**零排版**）⇒ 编辑器只显示前 2000 字
                //   ⇒ 导入时用**全量** ⇒ 大书源照样能导 ⭐⭐⭐
                BigPasteTextEditor(text: $text) { count in
                    pasteHint = "已粘贴 \(count) 字符（显示前 2000 字，导入用全部内容）"
                }
                    .padding(8)
                    .background(Theme.sub.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    .padding()
                if !pasteHint.isEmpty {
                    Text(pasteHint)
                        .font(.caption).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 16)
                }
                Text("把书源 JSON 整段粘进来，支持单个对象、数组，或多个对象拼在一起。\n⭐ 不限长度：整段内容会原样保留，导入时按全部内容解析（编辑器里只显示前 2000 字，避免大文本排版卡死）。")
                    .font(.caption).foregroundStyle(Theme.sub)
                    .padding(.bottom, 8)
            }
            .navigationTitle("粘贴书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        onImport(text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
