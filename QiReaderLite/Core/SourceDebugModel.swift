import Foundation
import Observation

// ⭐⭐⭐⭐⭐ 移植自 Leaflow（github.com/xekleey/Leaflow）`ReadMain/Views/Source/SourceDebugViewModel.swift`（build 1065）
//   · SourceDebugViewModel（输入 → 调试 → 实时日志 + 阶段源码 + 发现分类 + 登录）
//   ⚠️ 适配点：Leaflow 的 `LegadoWebBookClient.debugSource`（JVM 引擎）⇒ 我们的 `SourceDebugRunner`（Swift 引擎）

@MainActor
@Observable
final class SourceDebugViewModel {
    let source: BookSource

    var inputKey: String
    var isRunning = false
    var lastRunSucceeded: Bool?
    var totalElapsedMs: Int64 = 0
    var logs: [DebugLogEntry] = []
    var stageSources: [DebugStageSource: String] = [:]

    var exploreKinds: [SourceService.KindDTO] = []
    var isLoadingExploreKinds = false
    var exploreKindsError: String?

    private var debugTask: Task<Void, Never>?
    private var exploreKindsTask: Task<Void, Never>?
    private var activeRunId: UUID?
    private var nextLogId = 0

    init(source: BookSource) {
        self.source = source
        self.inputKey = Self.defaultKeyword(for: source)
    }

    static func defaultKeyword(for source: BookSource) -> String {
        // Leaflow 读 ruleSearch.checkKeyWord / checkKeyWord；轻阅的书源模型没有这个字段 ⇒ 固定「我的」
        return "我的"
    }

    var hasExploreUrl: Bool {
        !((source.exploreUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var hasLoginConfig: Bool {
        let hasUrl = !((source.loginUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let hasUi = !((source.loginUi ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        return hasUrl || hasUi
    }

    func startDebug(key overrideKey: String? = nil) {
        let trimmed = (overrideKey ?? inputKey).trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = trimmed.isEmpty ? Self.defaultKeyword(for: source) : trimmed
        inputKey = effectiveKey

        cancelDebug()
        logs.removeAll(keepingCapacity: true)
        stageSources.removeAll(keepingCapacity: true)
        lastRunSucceeded = nil
        totalElapsedMs = 0
        nextLogId = 0
        isRunning = true

        let runId = UUID()
        activeRunId = runId
        let capturedSource = source
        let onEvent: @Sendable (DebugSourceEvent) -> Void = { [weak self] event in
            Task { @MainActor in
                self?.handleEvent(event, runId: runId)
            }
        }

        debugTask = Task { [weak self] in
            do {
                let summary = try await SourceDebugRunner.run(source: capturedSource, key: effectiveKey, onEvent: onEvent)
                guard let self, self.activeRunId == runId else { return }
                self.totalElapsedMs = summary.elapsedMs
                if self.lastRunSucceeded == nil {
                    self.lastRunSucceeded = summary.ok
                }
                self.isRunning = false
                self.debugTask = nil
            } catch is CancellationError {
                guard let self, self.activeRunId == runId else { return }
                self.appendLocalMessage("已取消调试", state: -1)
                self.isRunning = false
                self.debugTask = nil
            } catch {
                guard let self, self.activeRunId == runId else { return }
                self.appendLocalMessage(error.localizedDescription, state: -1)
                self.lastRunSucceeded = false
                self.isRunning = false
                self.debugTask = nil
            }
        }
    }

    func cancelDebug() {
        debugTask?.cancel()
        debugTask = nil
        exploreKindsTask?.cancel()
        exploreKindsTask = nil
        isLoadingExploreKinds = false
        activeRunId = nil
        isRunning = false
    }

    func clearLogs() {
        guard !isRunning else { return }
        logs.removeAll()
        stageSources.removeAll()
        lastRunSucceeded = nil
        totalElapsedMs = 0
    }

    func applyPrefix(_ prefix: String) {
        var current = inputKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.hasPrefix("++") || current.hasPrefix("--") {
            current = String(current.dropFirst(2))
        }
        inputKey = prefix + current
    }

    func loadExploreKindsIfNeeded(force: Bool = false) {
        guard hasExploreUrl else { return }
        guard force || exploreKinds.isEmpty, !isLoadingExploreKinds else { return }

        exploreKindsTask?.cancel()
        isLoadingExploreKinds = true
        exploreKindsError = nil
        let capturedSource = source

        exploreKindsTask = Task { [weak self] in
            let outcome = try? await SourceService.shared.exploreKinds(source: capturedSource, force: force)
            guard let self, !Task.isCancelled else { return }
            self.exploreKinds = (outcome?.kinds ?? []).filter { kind in
                !kind.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            self.exploreKindsError = outcome?.error
            self.isLoadingExploreKinds = false
            self.exploreKindsTask = nil
        }
    }

    func formattedLogsForCopy() -> String {
        logs.map(\.displayLine).joined(separator: "\n")
    }

    private func handleEvent(_ event: DebugSourceEvent, runId: UUID) {
        guard activeRunId == runId else { return }
        totalElapsedMs = max(totalElapsedMs, event.elapsedMs)
        if let stage = DebugStageSource(rawValue: event.state) {
            stageSources[stage] = event.msg
            return
        }
        nextLogId += 1
        logs.append(DebugLogEntry(
            id: nextLogId,
            state: event.state,
            elapsedMs: event.elapsedMs,
            showTime: event.showTime,
            msg: event.msg
        ))
        if event.state == 1000 {
            lastRunSucceeded = true
        } else if event.state == -1 {
            lastRunSucceeded = false
        }
    }

    private func appendLocalMessage(_ msg: String, state: Int) {
        nextLogId += 1
        logs.append(DebugLogEntry(
            id: nextLogId,
            state: state,
            elapsedMs: totalElapsedMs,
            showTime: true,
            msg: msg
        ))
    }
}
