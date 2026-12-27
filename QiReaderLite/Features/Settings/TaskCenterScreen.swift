import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐ 后台任务中心（build 1038 · 2026-12-26「全做」清单 P3 第 1 项）⭐⭐⭐
//
// 一块统一看板：谁在跑、跑到哪、能不能停/重来
//   · 看板状态机在 Core/BackgroundTaskBoard.swift（纯 Foundation ⇒ 沙盒门禁真跑）
//   · 这文件：落盘仓（ObservableObject → Documents/background_tasks.json）+ 任务中心页
//   · 「离线下载」不复制状态：直接读引擎的 CacheDownloadManager.tasks（真身在引擎里）
//   · 「书源测速」登记进看板（SourceSpeedTestView 里 enqueue / progress / finish）
//
// ⚠️ 命名纪律：本文件 import ChaiyueReader ⇒ 宿主模型一律 QiBook / QiChapter（这里用不到）

final class BackgroundTaskCenter: ObservableObject {
    static let shared = BackgroundTaskCenter()

    /// 给界面看的一份（= board.tasks 的镜像）
    @Published private(set) var tasks: [BackgroundTask] = []
    private var board = BackgroundTaskBoard()
    private let fileURL: URL

    init(fileURL: URL = AppPaths.documents.appendingPathComponent("background_tasks.json")) {
        self.fileURL = fileURL
        board = BackgroundTaskBoard.decode((try? Data(contentsOf: fileURL)) ?? Data())
        tasks = board.tasks
    }

    /// 还没结束的（排队 / 跑着 / 暂停）
    var activeCount: Int { board.activeCount }

    @discardableResult
    func enqueue(kind: BackgroundTaskKind, title: String, detail: String = "", total: Int = 0) -> String {
        let id = board.enqueue(kind: kind, title: title, detail: detail, total: total)
        publish()
        return id
    }

    func start(_ id: String) { if board.start(id: id) { publish() } }
    func progress(_ id: String, done: Int) { if board.progress(id: id, done: done) { publish() } }
    func finish(_ id: String, ok: Bool = true, message: String = "") {
        if board.finish(id: id, ok: ok, message: message) { publish() }
    }
    func pause(_ id: String) { if board.pause(id: id) { publish() } }
    func resume(_ id: String) { if board.resume(id: id) { publish() } }
    func cancel(_ id: String) { if board.cancel(id: id) { publish() } }
    func retry(_ id: String) { if board.retry(id: id) { publish() } }
    func remove(_ id: String) { if board.remove(id: id) { publish() } }
    func clearFinished() {
        _ = board.clearFinished()
        publish()
    }

    private func publish() {
        tasks = board.tasks
        try? board.encoded().write(to: fileURL, options: .atomic)
    }
}

/// 任务中心页：离线下载（引擎真身）+ 看板任务（测速等）
struct TaskCenterScreen: View {
    @ObservedObject private var center = BackgroundTaskCenter.shared
    /// @Observable 的 manager 直接读会自动刷新（照 OfflineSheet 的写法）
    private let offline = OfflineCenter.shared

    var body: some View {
        SettingsScreenScaffold(title: "后台任务", subtitle: "离线下载 + 书源测速这些长任务都在这里看 / 停 / 重来") {
            downloadsCard
            boardCard
            Text("离线下载由引擎队列负责（同时最多 4 个请求）；测速这类一次性任务走看板，按加入顺序排队。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 离线下载（引擎 CacheDownloadManager）

    @ViewBuilder private var downloadsCard: some View {
        let tasks = offline.manager.tasks
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("离线下载（\(tasks.count)）")
            if tasks.isEmpty {
                emptyRow("还没有离线下载任务（去书籍详情 → 离线下载里加）")
            } else {
                ForEach(tasks) { task in
                    downloadRow(task)
                    divider
                }
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func downloadRow(_ task: CacheTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.tagBlue)
                Text(task.bookName.isEmpty ? "（未命名）" : task.bookName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(downloadStateText(task))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            if task.state == .downloading || task.state == .waiting || task.state == .paused {
                ProgressView(value: task.fractionCompleted)
                    .tint(Theme.accent)
            }
            if task.chapterCount > 0 {
                Text("已缓存 \(task.cachedCount) / \(task.chapterCount) 章" + (task.failedCount > 0 ? " · 失败 \(task.failedCount) 章" : ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            HStack(spacing: 8) {
                switch task.state {
                case .downloading, .waiting:
                    Button("暂停") { offline.manager.pause(task.bookUrl) }.buttonStyle(.bordered)
                case .paused:
                    Button("继续") { offline.manager.resume(task.bookUrl) }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                case .finished:
                    if task.failedCount > 0 {
                        Button("重试失败章") { offline.manager.retryFailed(task.bookUrl) }
                            .buttonStyle(.borderedProminent).tint(Theme.accent)
                    }
                case .failed:
                    Button("重试失败章") { offline.manager.retryFailed(task.bookUrl) }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                }
                Button("移除", role: .destructive) { offline.manager.remove(task.bookUrl) }.buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 10)
    }

    private func downloadStateText(_ task: CacheTask) -> String {
        switch task.state {
        case .waiting: return "排队中"
        case .downloading: return "下载中 \(Int(task.fractionCompleted * 100))%"
        case .paused: return "已暂停"
        case .finished: return task.failedCount > 0 ? "完成（\(task.failedCount) 章失败）" : "已完成"
        case .failed(let why): return "失败：\(why.prefix(30))"
        }
    }

    // MARK: - 看板任务

    @ViewBuilder private var boardCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("看板任务（\(center.tasks.count)）")
            if center.tasks.isEmpty {
                emptyRow("还没有任务（书源测速这类一次性任务会登记到这里）")
            } else {
                ForEach(center.tasks) { task in
                    boardRow(task)
                    divider
                }
                Button("清空已结束的任务") { center.clearFinished() }
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(center.tasks.allSatisfy { $0.state.isActive })
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func boardRow(_ task: BackgroundTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: task.kind.icon)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.tagPurple)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if !task.detail.isEmpty {
                        Text(task.detail)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                Text(task.state.title)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            if task.state == .running, task.total > 0 {
                ProgressView(value: task.fraction).tint(Theme.accent)
                Text(task.progressText)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            if !task.message.isEmpty {
                Text(task.message)
                    .font(.system(size: 12))
                    .foregroundStyle(task.state == .failed ? .orange : Theme.sub)
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                if task.state == .running {
                    Button("暂停") { center.pause(task.id) }.buttonStyle(.bordered)
                    Button("取消", role: .destructive) { center.cancel(task.id) }.buttonStyle(.bordered)
                } else if task.state == .paused {
                    Button("继续") { center.resume(task.id) }.buttonStyle(.borderedProminent).tint(Theme.accent)
                    Button("取消", role: .destructive) { center.cancel(task.id) }.buttonStyle(.bordered)
                } else if task.state == .queued {
                    Button("取消", role: .destructive) { center.cancel(task.id) }.buttonStyle(.bordered)
                } else {
                    if task.canRetry {
                        Button("重来") { center.retry(task.id) }.buttonStyle(.borderedProminent).tint(Theme.accent)
                    }
                    Button("移除", role: .destructive) { center.remove(task.id) }.buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - 小零件

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.sub)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.sub)
            .padding(.vertical, 12)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}
