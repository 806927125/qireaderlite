import SwiftUI

// ⭐⭐⭐⭐⭐ **书源测速**（2026-12-16 用户拍板：「书源测速」）⭐⭐⭐⭐⭐
//
//   · 对所有【启用中】的书源并发测速（同时最多 4 个，免得挤爆站方/本机）⭐⭐⭐
//   · 计时口径：发现分类（exploreKinds）响应耗时；没有发现页的源回落搜索「都市」⭐⭐⭐
//   · 结果按延迟升序排：绿 <1.5s / 黄 <4s / 红 ≥4s 或失败（失败排最后）⭐⭐⭐
//   · 与「测书源…」（单源全链路诊断）互补：这个管「哪个源快」，那个管「这个源哪步断」⭐⭐⭐
struct SourceSpeedTestView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    struct SpeedResult {
        var ms: Int?
        var error: String?
        var done: Bool { ms != nil || error != nil }
    }

    @State private var results: [String: SpeedResult] = [:]
    @State private var running = false
    @State private var task: Task<Void, Never>?

    private var sources: [BookSource] { store.enabled }

    /// 排序：测完且成功的按延迟升序 → 失败的 → 还没测完的
    private var ordered: [BookSource] {
        sources.sorted { a, b in
            let ra = results[a.bookSourceUrl]
            let rb = results[b.bookSourceUrl]
            func rank(_ r: SpeedResult?) -> (Int, Int) {
                guard let r, r.done else { return (2, 0) }
                if let ms = r.ms { return (0, ms) }
                return (1, 0)
            }
            return rank(ra) < rank(rb)
        }
    }

    private var doneCount: Int {
        sources.filter { results[$0.bookSourceUrl]?.done == true }.count
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summaryRow
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(Array(ordered.enumerated()), id: \.element.bookSourceUrl) { i, s in
                    row(s)
                        .cardAppear(i)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(PageBackdrop())
            .navigationTitle("书源测速")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        task?.cancel()
                        dismiss()
                    }
                }
            }
        }
        .onDisappear { task?.cancel() }
    }

    private var summaryRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(running ? "测速中 \(doneCount)/\(sources.count)" : "共 \(sources.count) 个启用书源")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("绿 <1.5s · 黄 <4s · 红 ≥4s/失败")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer(minLength: 8)
            Button {
                if running {
                    task?.cancel()
                    running = false
                } else {
                    start()
                }
            } label: {
                Text(running ? "停止" : (doneCount > 0 ? "重新测速" : "开始测速"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(running ? Color.red.opacity(0.75) : Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(sources.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 16)
    }

    private func row(_ s: BookSource) -> some View {
        let r = results[s.bookSourceUrl]
        return HStack(spacing: 11) {
            SourceBadge(source: s)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(r?.error ?? (URL(string: s.bookSourceUrl)?.host ?? s.bookSourceUrl))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub.opacity(0.75))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            latencyBadge(r)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .glassCard(cornerRadius: 16)
    }

    @ViewBuilder
    private func latencyBadge(_ r: SpeedResult?) -> some View {
        if let r, let ms = r.ms {
            Text(ms < 1000 ? "\(ms)ms" : String(format: "%.2fs", Double(ms) / 1000))
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(color(ms: ms))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(color(ms: ms).opacity(0.14), in: Capsule())
        } else if let r, r.error != nil {
            Text("失败")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.red.opacity(0.14), in: Capsule())
        } else if running {
            ProgressView().controlSize(.small)
        } else {
            Text("—")
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub.opacity(0.5))
        }
    }

    private func color(ms: Int) -> Color {
        ms < 1500 ? .green : (ms < 4000 ? .orange : .red)
    }

    private func start() {
        results = [:]
        running = true
        let targets = sources
        let service = SourceService.shared
        // ⭐⭐⭐ 后台任务中心（build 1038 · P3-1）：测速登记成看板任务 ⭐⭐⭐
        let names = Dictionary(uniqueKeysWithValues: targets.map { ($0.bookSourceUrl, $0.bookSourceName) })
        let taskID = BackgroundTaskCenter.shared.enqueue(kind: .speedTest, title: "书源测速",
                                                         detail: "共 \(targets.count) 个启用书源", total: targets.count)
        BackgroundTaskCenter.shared.start(taskID)
        task = Task { @MainActor in
            var done = 0
            var fastest: (name: String, ms: Int)?
            var failed = 0
            // 滑动窗口并发：同时最多 4 个
            await withTaskGroup(of: (String, SpeedResult).self) { group in
                var pending = targets.makeIterator()
                for _ in 0..<4 {
                    guard let s = pending.next() else { break }
                    group.addTask { (s.bookSourceUrl, await Self.measure(s, service: service)) }
                }
                while let (url, result) = await group.next() {
                    if Task.isCancelled { break }
                    results[url] = result
                    done += 1
                    // 看板进度：每测完一个 +1
                    BackgroundTaskCenter.shared.progress(taskID, done: done)
                    if let ms = result.ms {
                        if fastest == nil || ms < fastest!.ms { fastest = (names[url] ?? url, ms) }
                    } else {
                        failed += 1
                    }
                    if let s = pending.next() {
                        group.addTask { (s.bookSourceUrl, await Self.measure(s, service: service)) }
                    }
                }
            }
            // 看板收尾：取消 / 完成（带摘要）
            if Task.isCancelled {
                BackgroundTaskCenter.shared.cancel(taskID)
            } else if let f = fastest {
                BackgroundTaskCenter.shared.finish(taskID, ok: true,
                                                   message: "最快：\(f.name.isEmpty ? "（未命名）" : f.name) \(f.ms)ms" + (failed > 0 ? " · \(failed) 个失败" : ""))
            } else {
                BackgroundTaskCenter.shared.finish(taskID, ok: failed > 0, message: "\(failed) 个源都失败了（网络或站方问题）")
            }
            running = false
        }
    }

    /// 单源测速：发现分类优先，没有发现页回落搜索；两条都挂才算失败
    private static func measure(_ s: BookSource, service: SourceService) async -> SpeedResult {
        let t0 = Date()
        do {
            let kinds = try await service.exploreKinds(source: s)
            if !kinds.kinds.isEmpty {
                return SpeedResult(ms: Int(Date().timeIntervalSince(t0) * 1000))
            }
        } catch {
            // 发现页挂了 ⇒ 再给搜索一次机会（很多源只有搜索）
        }
        let t1 = Date()
        do {
            let books = try await service.search(source: s, keyword: "都市", page: 1)
            if !books.isEmpty {
                return SpeedResult(ms: Int(Date().timeIntervalSince(t1) * 1000))
            }
            return SpeedResult(error: "发现/搜索都没返回内容")
        } catch {
            var msg = String(describing: error)
            if let nl = msg.range(of: "\n") { msg = String(msg[msg.startIndex..<nl.lowerBound]) }
            return SpeedResult(error: String(msg.prefix(60)))
        }
    }
}