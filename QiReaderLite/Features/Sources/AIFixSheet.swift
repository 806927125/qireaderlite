import SwiftUI

// ⭐⭐⭐⭐⭐ **「AI 修源」**（2026-12-24 用户：「自动把规则给改好」「诊断全部内容丢给 ai」；2026-12-25：「把搜索，详情，目录，正文，发现，这些分开来」）⭐⭐⭐⭐⭐
//
//  链路：**对应书源的「测书源」页**（SourceTestView）工具栏「AI 修源」按钮 → 弹本面板
//        → 顶部 chips 选**环节**：全部 / 搜索 / 发现 / 详情 / 目录 / 正文（默认选中本次测试失败的那一环）
//        → ⚠️ 进来**不自动跑**：点「开始分析」才发请求（2026-12-25 用户：「修源应该加个开始按钮，别一进去就开始」）
//        → 输入由 `SourceTestView.aiFixInput(source:report:scope:)` 生成（**不截断**）：
//            · 分环节：该环节的规则原文 + header（搜索再带 searchUrl、发现带 exploreUrl）+ 完整测试报告 + 全部日志
//            · 全部：完整书源 JSON + 完整测试报告 + 全部日志
//        → `AIClient.ask(messages: AIClient.fixMessages(log: input), timeout: 180)`（DeepSeek，OpenAI 兼容）
//        → AI 按约定回一个 JSON（reason + changes[path,value]）→ `AISourceFix.parsePlan` → 列出将改的字段
//        → 点「应用修改（写入书源）」→ `AISourceFix.applyToRaw`（全有或全无）→ `BookSourceParser.parse` → `store.importSources` **写回书源**
//  ⚠️ 关着 AI / 没 key 时也会弹本面板，只给引导和去设置页的话（不发明请求）⭐⭐⭐
//  ⚠️ 写回的是**这个源**（source.bookSourceUrl 定位）；**书源 JSON 的任何字段都能改**（含 bookSourceUrl —— 改了会删旧 key）⭐⭐⭐

struct AIFixSheet: View {
    let source: BookSource
    let report: SourceTestReport?
    /// ⭐ 本源本轮测试的日志快照（**只有这个书源**的；不带磁盘日志 / 别的源）
    let logs: [String]
    /// 写回成功后的回调（测书源页用来清掉旧报告，提示重新测试）
    var onApplied: (() -> Void)? = nil

    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss
    /// 修哪一环（nil = 全部）
    @State private var scope: AIFixScope?
    /// 本次发给 AI 的输入（跑的时候现拍）
    @State private var inputText = ""
    /// 是否已经点过「开始分析」（2026-12-25 用户：「修源应该加个开始按钮，别一进去就开始」）
    @State private var started = false
    @State private var loading = false
    @State private var answer: String?
    @State private var errorText: String?
    @State private var plan: AIFixPlan?
    @State private var applied = false
    @State private var applyError: String?
    /// 修改记录（面板上展示 + 写回后刷新）
    @State private var records: [AIFixRecord] = []
    /// ⭐⭐⭐⭐⭐ 多轮对话：本源之前聊了几轮（2026-12-25 用户：「多轮对话式 ai 修源」）
    @State private var convTurns = 0
    /// ⭐ AI 调工具的轨迹（build 1051）：每一轮每一个工具一行
    @State private var toolTrace: [AIToolTrace] = []
    /// ⭐ 允许 AI 调用 App 里的工具（规则调试器 / 抓页面 / JS Console / 正则预览 / 规则对拍 / 体检档案）
    @AppStorage("ai.tools.enabled") private var toolsEnabled = true

    init(source: BookSource, report: SourceTestReport?, logs: [String], onApplied: (() -> Void)? = nil) {
        self.source = source
        self.report = report
        self.logs = logs
        self.onApplied = onApplied
        // 默认 = 本次测试失败的那一环（没有失败 / 没测过 ⇒ 全部）
        _scope = State(initialValue: AIFixSheet.failedScope(report))
    }

    /// 测试报告里第一个失败的阶段 → 对应环节（没有 ⇒ nil = 全部）
    static func failedScope(_ report: SourceTestReport?) -> AIFixScope? {
        guard let report else { return nil }
        for st in report.stages where !st.ok {
            switch st.kind {
            case .search: return .search
            case .discover: return .explore
            case .detail: return .detail
            case .toc: return .toc
            case .content: return .content
            }
        }
        return nil
    }

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("AI 修源", systemImage: "wand.and.stars")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }

                    // ⭐ 按环节分开修（2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            scopeChip(nil, "全部")
                            ForEach(AIFixScope.allCases) { s in
                                scopeChip(s, s.title)
                            }
                        }
                    }

                    Text("《\(source.name)》· 范围：\(scope?.title ?? "全部")" + (started ? " · 输入 \(inputText.count) 字（诊断不截断）" : ""))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    // ⭐⭐⭐⭐⭐ 多轮对话：带上之前几轮的修改结果一起给 AI（2026-12-25）
                    if convTurns > 0 {
                        HStack(spacing: 8) {
                            Label("已带入 \(convTurns) 轮历史对话", systemImage: "bubble.left.and.bubble.right")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.sub)
                            Spacer()
                            Button("清空对话") {
                                AIFixConversationStore.clear(for: source.bookSourceUrl)
                                convTurns = 0
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        }
                    }

                    // ⭐ 工具调用轨迹（build 1051）：AI 真的调了哪些工具、拿到什么
                    if !toolTrace.isEmpty {
                        toolTraceView
                    }

                    // ⭐ 修改记录（避免同一规则反复来回改）
                    if !records.isEmpty {
                        historyView
                    }

                    if !started {
                        // ⭐ 2026-12-25 用户：「修源应该加个开始按钮，别一进去就开始」
                        VStack(alignment: .leading, spacing: 8) {
                            Text("点「开始分析」后会把本源的规则 + 测试结果 + 源日志（+ 修改记录）发给 AI；开着工具时 AI 会自己多轮调用工具查证（最多 \(AISourceTools.maxRounds) 轮），进度在下面实时显示，请耐心等它查完。")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.sub)
                                .fixedSize(horizontal: false, vertical: true)
                            // ⭐ 工具调用开关（build 1051）：让它能调规则调试器 / 抓页面 / JS Console / 正则 / 对拍…
                            Toggle(isOn: $toolsEnabled) {
                                Label("允许 AI 调用工具（规则调试器 / 抓页面 / JS / 正则 / 对拍 · 可多轮，最多 \(AISourceTools.maxRounds) 轮）", systemImage: "wrench.and.screwdriver")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.ink)
                            }
                            .tint(Theme.accent)
                            Button {
                                Task { await run() }
                            } label: {
                                Label("开始分析", systemImage: "play.circle")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                        }
                        .padding(.top, 4)
                    } else if loading {
                        ProgressView()
                            .tint(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                        Text(toolsEnabled ? "正在分析（可调用工具自查 · \(AIConfig.model)）…" : "正在分析并生成修改（\(AIConfig.model)）…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity)
                    } else if let plan {
                        planView(plan)
                    } else if let answer {
                        Text("AI 没按约定格式回（解析不出可自动应用的修改）。原文：")
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                        Text(answer)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = answer
                            Toast.show("已复制")
                        } label: {
                            Label("复制原文", systemImage: "doc.on.doc")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    } else if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                            .padding(.top, 4)
                        Text("没配好的话：去「设置 → AI」里打开开关、填 API Key（只存 Keychain）。\n诊断内容较多时 AI 要算一会儿（开着工具时它会多轮调用工具查证）；也可以换个范围小一点的环节再试。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                        // ⭐ 「请求超时」时不用关掉重开：原地再试一次（2026-12-25 用户真机：「网络失败：请求超时」）
                        Button {
                            Task { await run() }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
                .padding(16)
            }
        }
        .task {
            records = SourceFixHistory.records(for: source.bookSourceUrl)
            // 进来就载入本源历史对话轮数（多轮对话式 AI 修源）
            convTurns = AIFixConversationStore.turnCount(for: source.bookSourceUrl)
        }
    }

    // MARK: - 环节 chip

    private func scopeChip(_ s: AIFixScope?, _ title: String) -> some View {
        let on = scope == s
        return Button {
            guard scope != s else { return }
            scope = s
            // 换范围 ⇒ 回到「待开始」：不自动开跑，等用户点「开始分析」（2026-12-25 用户：「别一进去就开始」）
            started = false
            loading = false
            answer = nil
            plan = nil
            errorText = nil
            applied = false
            applyError = nil
        } label: {
            Text(title)
                .font(.system(size: 13, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? .white : Theme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(on ? Theme.accent : Terminal.glass2, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 修改记录

    private var historyView: some View {
        let recent = Array(records.suffix(5))
        return VStack(alignment: .leading, spacing: 4) {
            Text("修改记录（\(records.count) 条，最近 \(recent.count) 条）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            ForEach(recent.indices, id: \.self) { i in
                let r = recent[i]
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Self.timeText(r.time)) · \(r.scope.isEmpty ? "全部" : r.scope)" + (r.reason.isEmpty ? "" : " · \(r.reason.prefix(60))"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.ink)
                    ForEach(r.changes.indices, id: \.self) { j in
                        let c = r.changes[j]
                        Text("\(c.path)：\(c.old.prefix(60)) ⇒ \(c.new.prefix(60))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Terminal.glass2, in: .rect(cornerRadius: 8))
            }
        }
    }

    private static func timeText(_ t: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    // MARK: - 方案视图

    @ViewBuilder
    private func planView(_ plan: AIFixPlan) -> some View {
        if !plan.reason.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("诊断")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                Text(plan.reason)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            }
        }

        if plan.changes.isEmpty && !plan.hasCompat {
            Text("AI 没给出可自动应用的修改。")
                .font(.system(size: 13))
                .foregroundStyle(.orange)
            if !plan.note.isEmpty {
                Text(plan.note)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            if let answer {
                Text(answer)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .textSelection(.enabled)
            }
        } else {
            if !plan.changes.isEmpty {
                Text("将修改 \(plan.changes.count) 处规则")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                ForEach(plan.changes.indices, id: \.self) { i in
                    let ch = plan.changes[i]
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ch.path)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.accent)
                        Text(preview(ch.value))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                }
            }
            if plan.hasCompat {
                Text("将写入引擎规则库（本源兼容脚本：pre 在书源 jsLib 之前 / post 在 jsLib 之后执行）")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                if !plan.compatPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    compatPreview("pre", plan.compatPre)
                }
                if !plan.compatPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    compatPreview("post", plan.compatPost)
                }
            }

            if applied {
                Label("已应用修改，关掉本页后点「重新测试」验证", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.green)
            } else {
                Button {
                    applyPlan(plan)
                } label: {
                    Label(plan.hasCompat ? (plan.changes.isEmpty ? "应用修改（写入引擎规则库）" : "应用修改（写入书源 + 引擎规则库）") : "应用修改（写入书源）", systemImage: "square.and.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
            if let applyError {
                Text(applyError)
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
            }
            if !plan.note.isEmpty {
                Text(plan.note)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
        }
    }

    /// 引擎规则库脚本预览（pre / post）
    private func compatPreview(_ tag: String, _ script: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("compat.\(tag)")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.accent)
            Text(script.count > 600 ? String(script.prefix(600)) + "…（\(script.count) 字）" : script)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
    }

    /// 新值预览（字符串直接看；数组/对象转成 JSON 文本；太长只显示前 300 字）
    private func preview(_ value: Any) -> String {
        if let s = value as? String {
            return s.count > 300 ? String(s.prefix(300)) + "…（\(s.count) 字）" : s
        }
        if JSONSerialization.isValidJSONObject(value),
           let d = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
           let t = String(data: d, encoding: .utf8) {
            return t.count > 300 ? String(t.prefix(300)) + "…" : t
        }
        return String(describing: value)
    }

    // MARK: - 应用修改（写回书源）

    private func applyPlan(_ plan: AIFixPlan) {
        applyError = nil
        var wroteSource = false
        var wroteCompat = false

        // ── ① 书源字段修改（changes）──
        if !plan.changes.isEmpty {
            // 基准 = 这个源的**原始 JSON 存档**（保留模型不认识的字段）；没有存档就用模型编码
            var base: [String: Any]
            if let raw = SourceRawArchive.raw(for: source.bookSourceUrl) {
                base = raw
            } else if let d = try? AppEncoder.encode(source),
                      let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                base = obj
            } else {
                applyError = "读不到这个源当前的 JSON，没法改"
                return
            }
            // 修改记录：应用前先取每个 path 的旧值（旧值 → 新值 都要记下来）
            let oldValues: [String] = plan.changes.map { ch in
                AISourceFix.displayText(AISourceFix.value(at: ch.path, in: base))
            }
            switch AISourceFix.applyToRaw(plan, raw: base) {
            case .failure(let e):
                applyError = e.errorDescription ?? "应用失败"
                return
            case .success(let patched):
                do {
                    // ⭐⭐⭐⭐⭐ 自动快照：AI 改之前先存一版（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
                    SourceSnapshotStore.push(for: source.bookSourceUrl, raw: base, reason: "AI 修源前：\(plan.reason.prefix(40))")
                    let data = try JSONSerialization.data(withJSONObject: patched)
                    let parsed = try BookSourceParser.parse(data, archive: false)
                    guard parsed.list.count == 1, let updated = parsed.list.first else {
                        applyError = "改完解析出来的书源不是 1 个（\(parsed.list.count)）"
                        return
                    }
                    store.importSources(parsed.list, raws: parsed.raws)
                    // ⭐ 如果连 bookSourceUrl 都改了（现在全部字段都能改）⇒ 旧 key 那条要删，不然一个源变两条
                    if updated.bookSourceUrl != source.bookSourceUrl {
                        store.remove(ids: [source.bookSourceUrl])
                    }
                    var recs: [AIFixRecord.Change] = []
                    for (i, ch) in plan.changes.enumerated() {
                        recs.append(AIFixRecord.Change(path: ch.path,
                                                       old: AISourceFix.clipRecord(oldValues[i]),
                                                       new: AISourceFix.clipRecord(AISourceFix.displayText(ch.value))))
                    }
                    SourceFixHistory.append(AIFixRecord(time: Date().timeIntervalSince1970,
                                                        scope: scope?.title ?? "全部",
                                                        reason: plan.reason,
                                                        changes: recs), for: source.bookSourceUrl)
                    records = SourceFixHistory.records(for: source.bookSourceUrl)
                    wroteSource = true
                    engineLog("[AI 修源] 已写回书源《\(updated.name)》· \(plan.changes.count) 处")
                } catch {
                    applyError = error.localizedDescription
                    return
                }
            }
        }

        // ── ② 引擎规则库（compat pre/post）：AI 判定引擎缺 JS/API 时写这里，不改书源 jsLib ──
        if plan.hasCompat {
            let oldEntry = SourceCompatLocalStore.localEntry(forURL: source.bookSourceUrl)
            _ = SourceCompatCenter.shared.applyLocalCompat(url: source.bookSourceUrl,
                                                           pre: plan.compatPre,
                                                           post: plan.compatPost,
                                                           note: plan.reason)
            var recs: [AIFixRecord.Change] = []
            if !plan.compatPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                recs.append(AIFixRecord.Change(path: "compat.pre",
                                               old: AISourceFix.clipRecord(oldEntry?.pre ?? ""),
                                               new: AISourceFix.clipRecord(plan.compatPre)))
            }
            if !plan.compatPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                recs.append(AIFixRecord.Change(path: "compat.post",
                                               old: AISourceFix.clipRecord(oldEntry?.post ?? ""),
                                               new: AISourceFix.clipRecord(plan.compatPost)))
            }
            if !recs.isEmpty {
                SourceFixHistory.append(AIFixRecord(time: Date().timeIntervalSince1970,
                                                    scope: scope?.title ?? "全部",
                                                    reason: plan.reason,
                                                    changes: recs), for: source.bookSourceUrl)
                records = SourceFixHistory.records(for: source.bookSourceUrl)
            }
            wroteCompat = true
            engineLog("[AI 修源] 已写入本机引擎规则库《\(source.name)》· pre \(plan.compatPre.count) 字 / post \(plan.compatPost.count) 字")
        }

        guard wroteSource || wroteCompat else {
            applyError = "没有可应用的修改"
            return
        }
        applied = true
        var parts: [String] = []
        if wroteSource { parts.append("书源 \(plan.changes.count) 处") }
        if wroteCompat { parts.append("引擎规则库") }
        Toast.show("已应用：" + parts.joined(separator: " + "))
        onApplied?()
    }

    // MARK: - 工具轨迹（build 1051）

    private var toolTraceView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("AI 调用了工具（\(toolTrace.count) 次 · 最多 \(AISourceTools.maxRounds) 轮）", systemImage: "wrench.and.screwdriver")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            ForEach(toolTrace) { t in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: t.done ? "checkmark.circle.fill" : "hourglass")
                            .font(.system(size: 11))
                            .foregroundStyle(t.done ? Theme.accent : Theme.sub)
                        Text("第 \(t.round) 轮 · " + t.args)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                    }
                    Text(t.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(2)
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.sub.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(10)
        .glassCard(cornerRadius: 14, strong: true)
    }

    // MARK: - 跑

    private func run() async {
        records = SourceFixHistory.records(for: source.bookSourceUrl)
        started = true
        loading = true
        errorText = nil
        answer = nil
        plan = nil
        applied = false
        applyError = nil
        // 输入现拍：按当前选的环节（全部 / 搜索 / 发现 / 详情 / 目录 / 正文）
        inputText = SourceTestView.aiFixInput(source: source, report: report, scope: scope, logs: logs)
        if inputText.isEmpty {
            loading = false
            errorText = "没有可分析的诊断内容"
            return
        }
        toolTrace = []
        do {
            // ⭐⭐⭐⭐⭐ 多轮对话：带上本源之前几轮（user 诊断 + assistant 原文）
            let hist = AIFixConversationStore.load(for: source.bookSourceUrl)
            let r: String
            if toolsEnabled {
                // ⭐ AI 调工具（build 1051）：模型可以多轮调 App 里的工具（规则调试器 / 抓页面 / JS / 正则 / 对拍…）
                r = try await AISourceFixAgent.run(source: source, input: inputText, history: hist) { traces in
                    toolTrace = traces
                }
            } else {
                // ⚠️ 全量诊断 prompt 很大 ⇒ 给 180s（默认 90s 真机会「请求超时」）⭐⭐⭐
                r = try await AIClient.ask(messages: AIClient.fixMessages(log: inputText, history: hist), timeout: 180)
            }
            answer = r
            plan = AISourceFix.parsePlan(r)
            // 解析成功才记入对话（模型胡言乱语不污染历史）
            if plan != nil {
                convTurns = AIFixConversationStore.append(for: source.bookSourceUrl, user: inputText, assistant: r)
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
