import SwiftUI
import UIKit

/// **测书源** —— 单独挑一个书源，跑完整链路，看它能不能用、断在哪一步。
///
/// ⭐ 对齐栖阅的 `SourceFullTestView`（用户给的截图）：
///   · 顶部「开始测试」+ 源名 + 地址
///   · 「测试结果：通过 4 · 失败 0 · 耗时…」
///   · **五个阶段**（搜索 / 发现 / 详情 / 目录 / 正文）各带 ✅/❌ + 摘要 + **分步计时**
///   · 失败原因 = **引擎原话**（不截断、不自己归类 / 不脑补提示 —— 用户：「引擎给啥就显示啥」）
///   · 五份源码（搜索/发现/详情/目录/正文）—— 这里是**书源的规则原文**
///   · 诊断时间线（引擎日志按步骤分组）
///   · 「复制测试报告」
///
/// 编排逻辑在 `Core/SourceTestRunner.swift`（纯 Foundation ⇒ 沙盒能真编真跑）。
struct SourceTestView: View {
    let source: BookSource
    @Environment(\.dismiss) private var dismiss
    /// AI 修源写回 / 刷新用（书源仓）
    @EnvironmentObject private var store: SourceStore

    /// 实时取书源（AI 写回后 store 里那份已更新 ⇒ 页面跟着用新的）
    private var current: BookSource { store.source(id: source.bookSourceUrl) ?? source }

    @State private var report: SourceTestReport?
    @State private var running = false
    @State private var copied = false
    /// 展开的源码段
    @State private var showCode: String?
    /// ⭐⭐⭐ **AI 修源面板**（2026-12-24 用户：「修源应该在这个书源里」）
    @State private var aiFix = false
    /// ⭐⭐⭐⭐⭐ 固定用例回归 / 历史快照（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
    @State private var showCases = false
    @State private var showSnapshots = false
    /// ⭐ 一键导出诊断包（2026-12-26「全做」P0）
    @State private var showDiagBundle = false
    /// ⭐ **本源本轮测试的日志快照**（2026-12-25 用户：「给 ai 的信息只给当前书源的诊断记录，不要给其他的」）
    ///   测书源前 `clearLogs()` ⇒ 跑完后的 recentLogs 全是本源这一轮的 ⇒ 拍下来给 AI（不带磁盘日志 / 别的源）
    @State private var testLogs: [String] = []
    /// ⭐ 静态检测结果（规则缺失 / jsLib 语法 / @js 语法）—— 2026-12-25 用户：「书源检测…jsLib 里也要算进去」
    @State private var staticIssues: [SourceStaticIssue] = []
    // ⭐⭐⭐⭐⭐ **诊断（build 1064 · 2026-12-30 · 搬 Leaflow 的诊断）**：页源码 / JS 控制台 / 系统日志 / 诊断时间线
    @State private var pageSheet: DiagPageSource.Item?
    @State private var showSystemLog = false
    @State private var showJSConsole = false
    @State private var showTimeline = false
    @State private var clearVarsConfirm = false

    private var logs: [String] { EngineLogPanel.shared.recentLogs }
    private var groups: [EngineLogTimeline.Group] { EngineLogTimeline.groups(logs) }
    private var timings: [(step: String, ms: Int)] { EngineLogTimeline.timings(logs) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    headCard
                    staticCard
                    if let r = report { resultCard(r) }
                    codeCard
                    if !groups.isEmpty { timelineCard }
                }
                .padding(14)
            }
            .navigationTitle("测书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        UIPasteboard.general.string = report?.reportText()
                            ?? EngineLogPanel.shared.fullLogText()
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制报告",
                              systemImage: copied ? "checkmark" : "doc.on.clipboard")
                    }
                    .disabled(report == nil)
                }
                // ⭐⭐⭐ **AI 修源**（2026-12-24 用户：「修源应该在这个书源里」）：**本源**规则 + 测试结果 + 日志 → AI 诊断
                //   ⚠️ 就是这个源自己的面板 ⇒ 输入开头写着源名/地址 ⇒ AI 知道在修哪个源 ⭐⭐⭐
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        aiFix = true
                    } label: {
                        Label("AI 修源", systemImage: "wand.and.stars")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // ⭐ 「测试完日志要清空」—— 手动一键清
                    Button {
                        EngineLogPanel.shared.clearLogs()
                    } label: {
                        Label("清空日志", systemImage: "trash")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // ── 五份**页源码**（原始响应）── 对齐 Leaflow 诊断菜单（没采到的阶段置灰）
                        ForEach(DiagPageSource.all) { item in
                            Button { pageSheet = item } label: {
                                Label(item.title, systemImage: "doc.text.magnifyingglass")
                            }
                            .disabled(SourcePageCapture.page(item.kind) == nil)
                        }
                        Divider()
                        Button { showJSConsole = true } label: {
                            Label("JS控制台 (\(JSConsoleLog.count()))", systemImage: "terminal")
                        }
                        Button { showSystemLog = true } label: {
                            Label("系统日志 (\(logs.count))", systemImage: "list.bullet.rectangle")
                        }
                        Button { showTimeline = true } label: {
                            Label("诊断时间线 (\(groups.count) 步 / \(logs.count) 条)", systemImage: "chart.bar.doc.horizontal")
                        }
                        Divider()
                        Button {
                            UIPasteboard.general.string = report?.reportText()
                                ?? EngineLogPanel.shared.fullLogText()
                            copied = true
                        } label: {
                            Label("复制测试报告", systemImage: "doc.on.doc")
                        }
                        .disabled(report == nil)
                        Button { resetTest() } label: {
                            Label("重置测试", systemImage: "arrow.counterclockwise")
                        }
                        Button(role: .destructive) { clearVarsConfirm = true } label: {
                            Label("清除配置变量", systemImage: "xmark.circle")
                        }
                        Divider()
                        Button { showCases = true } label: {
                            Label("固定用例回归", systemImage: "checklist")
                        }
                        Button { showSnapshots = true } label: {
                            Label("历史快照", systemImage: "clock.arrow.circlepath")
                        }
                        Button { showDiagBundle = true } label: {
                            Label("导出诊断包", systemImage: "square.and.arrow.up.on.square")
                        }
                    } label: {
                        Label("更多", systemImage: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
            // ⭐⭐⭐ **AI 修源面板**（2026-12-24）：输入 = 本源名称/地址 + 测试结果 + 五段规则 + 诊断日志
            .sheet(isPresented: $aiFix) {
                AIFixSheet(source: current, report: report, logs: testLogs, onApplied: {
                    report = nil
                    // 写回后重算静态检测（规则变了）
                    staticIssues = SourceStaticCheck.check(store.source(id: source.bookSourceUrl) ?? source)
                })
                    .environmentObject(store)
            }
            .sheet(isPresented: $showCases) {
                SourceTestCaseSheet(source: current)
            }
            .sheet(isPresented: $showSnapshots) {
                SourceSnapshotSheet(source: current).environmentObject(store)
            }
            .sheet(isPresented: $showDiagBundle) {
                DiagBundleView(source: current, report: report, logs: testLogs, issues: staticIssues)
            }
            // ⭐ build 1064（搬 Leaflow 的诊断）：页源码 / 系统日志 / JS 控制台 / 诊断时间线
            .sheet(item: $pageSheet) { item in
                PageSourceSheet(kind: item.kind, title: item.title)
            }
            .sheet(isPresented: $showSystemLog) {
                SystemLogSheet(lines: logs)
            }
            .sheet(isPresented: $showJSConsole) {
                JSConsoleSheet(lines: JSConsoleLog.all())
            }
            .sheet(isPresented: $showTimeline) {
                DiagTimelineSheet(logs: logs)
            }
            .alert("清除配置变量", isPresented: $clearVarsConfirm) {
                Button("清除", role: .destructive) {
                    SourceVariables.clear(for: current.bookSourceUrl)
                    EngineBackend.dropSession(for: current.bookSourceUrl)
                    resetTest()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("清掉这个书源的变量（书源变量 / 站方变量 / 登录信息）？清完要重新登录或解锁就得重来。")
            }
            .task { staticIssues = SourceStaticCheck.check(current) }
        }
    }

    // MARK: - 头部

    private var headCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(current.name)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(current.bookSourceUrl)
                .font(.caption2.monospaced())
                .foregroundStyle(Theme.sub)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text("类型：\(Self.typeTitle(current.bookSourceType))　分组：\(current.bookSourceGroup.isEmpty ? "无" : current.bookSourceGroup)")
                .font(.caption2)
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    Task { await run() }
                } label: {
                    Label(running ? "测试中…" : (report == nil ? "开始测试" : "重新测试"),
                          systemImage: "play.circle")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(running)
                if running {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }
            // ⭐⭐⭐⭐⭐ **App build 号**（2026-11-19 真机反复踩的坑）
            //
            // ⚠️⚠️ **为什么必须放在【这个面板】**（不是只放引擎日志面板）：
            //   用户反馈故障时**只看这个面板**（测书源的截图）⇒ 看不到 build 号 ⇒
            //   ⇒ 我按 build298 分析、真机却是 build297 ⇒ **整轮排查白做** ⭐⭐⭐
            //   ⇒ 这个面板就是「用户报障的第一现场」⇒ build 号必须在这里 ⭐⭐⭐
            HStack(alignment: .top, spacing: 6) {
                Text("版本")
                    .font(.caption2)
                    .foregroundStyle(Theme.sub)
                    .frame(width: 56, alignment: .leading)
                Text(AppPaths.appVersionLine)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
            }
            // ⭐⭐⭐ **当前引擎后端**（一眼看出跑的是老的还是新的）
            //
            // ⚠️⚠️ **三件事必须分开说**（2026-10-23 用户实测踩出来的）：
            //   只写一行「老 JS 引擎」⇒ 用户以为**开关被关了**
            //   ⇒ 实际是「新引擎开着，但这次失败回退了」⇒ **处理方式完全相反**⭐
            //   ⇒ 所以：开关状态 / 当前服务 / 失败原因 ⇒ 各占一行
            VStack(alignment: .leading, spacing: 2) {
                ForEach(EngineBackend.statusLines(), id: \.label) { line in
                    HStack(alignment: .top, spacing: 6) {
                        Text(line.label)
                            .font(.caption2)
                            .foregroundStyle(Theme.sub)
                            .frame(width: 56, alignment: .leading)
                        Text(line.value)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(line.isError ? .red : Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("跑链路：发现 → 详情 → 目录 → 正文。每步单独计时，某步挂了也照样往下测 ⇒ 一次就知道哪些能用。")
                .font(.caption2)
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: - 静态检测（规则缺失 / jsLib 语法 / @js 语法）

    private var staticCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("静态检测（规则 + jsLib + 脚本语法）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(staticIssues.isEmpty ? "通过" : "\(staticIssues.count) 项")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(staticIssues.isEmpty ? .green : .orange)
            }
            if staticIssues.isEmpty {
                Text("没发现问题（规则齐全；jsLib / @js 脚本语法 OK）")
                    .font(.caption2)
                    .foregroundStyle(Theme.sub)
            } else {
                ForEach(staticIssues.indices, id: \.self) { i in
                    Text("· [\(staticIssues[i].whereKey)] \(staticIssues[i].message)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: - 测试结果

    private func resultCard(_ r: SourceTestReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("测试结果")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(r.headLine)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(r.failed == 0 ? .green : .orange)
                    .fontWeight(.semibold)
            }
            ForEach(r.stages) { s in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: s.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(s.ok ? .green : .red)
                        .font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(s.kind.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Text(EngineLogTimeline.fmtMS(s.ms))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(s.ms >= 3000 ? .orange : Theme.sub)
                        }
                        Text(s.ok ? s.summary : s.error)
                            .font(.caption2)
                            .foregroundStyle(s.ok ? Theme.sub : .red)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        // ⭐ 「怎么改」一句话（2026-12-25 用户：「你这样的发现谁知道怎么改啊」）
                        if !s.ok, let hint = SourceFixHint.suggestion(for: s.error) {
                            Text(hint)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.accent)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: - 五份源码（书源规则原文）

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("书源规则")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            ForEach(Self.codeKeys, id: \.key) { item in
                let text = sourceJSON(item.key)
                VStack(alignment: .leading, spacing: 3) {
                    Button {
                        showCode = (showCode == item.key) ? nil : item.key
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showCode == item.key ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                            Text(item.title)
                                .font(.caption.weight(.medium))
                            if text.isEmpty {
                                Text("（空）").font(.caption2).foregroundStyle(Theme.sub)
                            }
                            Spacer()
                        }
                        .foregroundStyle(Theme.ink)
                    }
                    if showCode == item.key {
                        Text(text.isEmpty ? "（这条规则是空的）" : text)
                            .font(.caption2.monospaced())
                            .foregroundStyle(Theme.sub)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    /// 一个可展开的「源码」段
    ///
    /// ⚠️ **必须用 struct，不能用 tuple** —— Swift 的 key path（`\.key`）
    ///    **不能指向 tuple 元素** ⇒ 用 tuple 会编译失败。
    private struct CodeItem: Identifiable {
        let key: String
        let title: String
        var id: String { key }
    }

    private static let codeKeys: [CodeItem] = [
        CodeItem(key: "ruleSearch", title: "搜索页规则"),
        CodeItem(key: "ruleExplore", title: "发现页规则"),
        CodeItem(key: "ruleBookInfo", title: "详情页规则"),
        CodeItem(key: "ruleToc", title: "目录页规则"),
        CodeItem(key: "ruleContent", title: "正文页规则"),
    ]

    /// 从书源 JSON 里取出某个规则的原文
    private func sourceJSON(_ key: String) -> String {
        Self.ruleJSON(current, key)
    }

    /// 从【任意】书源 JSON 里取出某个规则的原文（静态版：AI 修源的输入也用它）
    private static func ruleJSON(_ source: BookSource, _ key: String) -> String {
        guard let d = try? AppEncoder.encode(source),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let sub = obj[key],
              JSONSerialization.isValidJSONObject(sub),
              let data = try? JSONSerialization.data(withJSONObject: sub,
                                                     options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }

    // MARK: - 诊断时间线

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("诊断时间线（\(groups.count) 步 / \(logs.count) 条）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            if !timings.isEmpty {
                // ⚠️ 同上：enumerated() 出来是 tuple ⇒ key path 用不了 ⇒ 走 indices
                let recent = Array(timings.reversed().prefix(6))
                ForEach(recent.indices, id: \.self) { i in
                    HStack {
                        Text(recent[i].step)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 48, alignment: .leading)
                        Text(EngineLogTimeline.fmtMS(recent[i].ms))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(recent[i].ms >= 3000 ? .orange : Theme.sub)
                        Spacer()
                    }
                }
                Divider()
            }
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(g.id)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text("\(g.lines.count) 条")
                            .font(.caption2)
                            .foregroundStyle(Theme.sub)
                        if g.errors > 0 {
                            Text("⚠️ \(g.errors)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                        Spacer()
                    }
                    ForEach(g.lines.suffix(8), id: \.self) { line in
                        Text(line)
                            .font(.caption2.monospaced())
                            .foregroundStyle(EngineLogTimeline.isError(line) ? .red : Theme.sub)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: - AI 修源（【改造·新增】2026-12-24 用户：「修源应该在这个书源里」）

    /// ⭐⭐⭐ **AI 修源的输入 = 完整诊断（全部发，不截断）**（2026-12-24 用户：「把诊断全部内容丢给 ai」）
    ///   ① 本源名称/地址/类型/分组  ② 规则：**按环节分开**（scope 给了 ⇒ 只带这一环的规则 + header；nil ⇒ 完整书源 JSON）
    ///   ③ 完整测试报告 reportText()  ④ **全部**引擎诊断日志 fullLogText()
    ///   ⭐ 2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」⇒ scope = AIFixScope?（nil = 全部）
    @MainActor
    static func aiFixInput(source: BookSource, report: SourceTestReport?, scope: AIFixScope?, logs: [String]) -> String {
        var lines: [String] = []
        lines.append("======== 书源 ========")
        lines.append("名称：\(source.name)")
        lines.append("地址：\(source.bookSourceUrl)")
        lines.append("类型：\(source.bookSourceType)")
        if !source.bookSourceGroup.isEmpty { lines.append("分组：\(source.bookSourceGroup)") }
        lines.append("")
        if let scope {
            lines.append("======== 本次要修的环节 ========")
            lines.append("\(scope.title)（\(scope.ruleKey)）—— 只修这一环；公共字段（header 等）确有问题也可改")
            lines.append("")
            lines.append("======== 本环节规则原文（\(scope.ruleTitle)）========")
            lines.append(scopeJSON(source: source, scope: scope))
        } else {
            lines.append("======== 本次要修的环节 ========")
            lines.append("全部（整个书源都能修）")
            lines.append("")
            lines.append("======== 书源完整 JSON（要修的就是这份）========")
            if let raw = SourceRawArchive.raw(for: source.bookSourceUrl),
               JSONSerialization.isValidJSONObject(raw),
               let d = try? JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted, .sortedKeys]),
               let s = String(data: d, encoding: .utf8) {
                lines.append(s)
            } else if let d = try? AppEncoder.encode(source), let s = String(data: d, encoding: .utf8) {
                lines.append(s)
            } else {
                lines.append("（拿不到这个书源的 JSON）")
            }
        }
        lines.append("")
        lines.append("======== 测试结果 ========")
        if let report {
            // ⚠️ 用 stageText()（只有环节 + 摘要），**不用 reportText**：它末尾拼了全局 fullLogText（含别的源 / 磁盘日志）
            lines.append(report.stageText())
        } else {
            lines.append("（这个源还没跑过测试）")
        }
        // ⭐ 静态检测（2026-12-25 用户：「书源检测…jsLib 里也要算进去」）—— 不联网就能看出的问题也发给 AI
        lines.append("")
        lines.append("======== 静态检测（规则缺失 / jsLib 语法 / @js 脚本语法）========")
        let issues = SourceStaticCheck.check(source)
        if issues.isEmpty {
            lines.append("（没发现问题）")
        } else {
            for it in issues { lines.append("· [\(it.whereKey)] \(it.message)") }
        }
        // ⭐ 这个书源之前的修改记录（2026-12-25 用户：「把修改记录加上，不然修改好几次同样的规则在来回改」）
        let hist = SourceFixHistory.promptText(for: source.bookSourceUrl)
        if !hist.isEmpty {
            lines.append("")
            lines.append(hist)
        }
        // ⭐ 本源当前的引擎规则库条目（远端 + 本机 AI 写的）：AI 修源判断引擎缺 API 时在这里补 pre/post
        let compatInfo = SourceCompatLocalStore.promptText(forURL: source.bookSourceUrl)
        if !compatInfo.isEmpty {
            lines.append("")
            lines.append("======== 本源当前的引擎规则库条目（远端 + 本机 AI）========")
            lines.append(compatInfo)
        }
        lines.append("")
        lines.append("======== 本源诊断日志（只有这个书源、这一轮测试）========")
        lines.append(logs.isEmpty ? "（还没有本源日志——先在测书源页点「开始测试」）" : logs.joined(separator: "\n"))
        return lines.joined(separator: "\n")
    }

    /// 书源类型（0 文本 / 1 图片 / 2 音频 / 3 视频）
    static func typeTitle(_ t: Int) -> String {
        switch t {
        case 1: return "图片"
        case 2: return "音频"
        case 3: return "视频"
        default: return "文本"
        }
    }

    /// 只取这个环节要修的字段：规则原文 + header（搜索再带 searchUrl、发现带 exploreUrl）
    ///   ⇒ 「分开修」时输入更小、AI 更聚焦（2026-12-25 用户：「把搜索，详情，目录，正文，发现，这些分开来」）
    private static func scopeJSON(source: BookSource, scope: AIFixScope) -> String {
        let raw: [String: Any]
        if let archived = SourceRawArchive.raw(for: source.bookSourceUrl) {
            raw = archived
        } else if let d = try? AppEncoder.encode(source),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            raw = o
        } else {
            return "（拿不到这个书源的 JSON）"
        }
        var pick: [String: Any] = [:]
        if let r = raw[scope.ruleKey], !(r is NSNull) { pick[scope.ruleKey] = r } else { pick[scope.ruleKey] = [:] }
        if let h = raw["header"], !(h is NSNull) { pick["header"] = h }
        switch scope {
        case .search:
            if let u = raw["searchUrl"], !(u is NSNull) { pick["searchUrl"] = u }
        case .explore:
            if let u = raw["exploreUrl"], !(u is NSNull) { pick["exploreUrl"] = u }
        default:
            break
        }
        guard JSONSerialization.isValidJSONObject(pick),
              let d = try? JSONSerialization.data(withJSONObject: pick, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: d, encoding: .utf8) else { return "（拼不出这一环的 JSON）" }
        return s
    }

    // MARK: - 诊断动作（build 1064 · 搬 Leaflow 的诊断菜单）

    /// 「重置测试」：清掉本轮测试结果 + 日志 + 页源码 + JS 控制台，回到初始态
    @MainActor
    private func resetTest() {
        report = nil
        testLogs = []
        copied = false
        staticIssues = SourceStaticCheck.check(current)
        SourcePageCapture.clear()
        JSConsoleLog.clear()
        EngineLogPanel.shared.clearLogs()
    }

    // MARK: - 跑

    /// ⚠️ 标 `@MainActor`：`SourceService` 是 `@MainActor` class，
    ///    `SourceTestRunner.run` 的默认参数 `service: .shared` 要在
    ///    MainActor 上求值 ⇒ 显式标上更稳（CI 踩过 actor 隔离的坑）
    @MainActor
    private func run() async {
        running = true
        report = nil
        // ⚠️ **开始测试前先清空日志** ⇒ 报告里只有**本次**的日志，
        //    不会混着上一次跑剩下的（用户要「测试完日志要清空」）
        staticIssues = SourceStaticCheck.check(current)
        EngineLogPanel.shared.clearLogs()
        // ⭐ build 1064：页源码 / JS 控制台也只留**本轮**的（对齐 Leaflow 诊断：每次测试重来）
        SourcePageCapture.clear()
        JSConsoleLog.clear()
        let r = await SourceTestRunner.run(current)
        // 等一下把日志缓冲刷进 recentLogs，然后**只拍这一轮**（=本源的诊断记录）
        try? await Task.sleep(nanoseconds: 150_000_000)
        testLogs = EngineLogPanel.shared.recentLogs
        report = r
        running = false
    }
}
