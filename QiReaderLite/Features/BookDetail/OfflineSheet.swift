import SwiftUI
import LegadoEngine
import ChaiyueReader
import UniformTypeIdentifiers

// ⭐⭐⭐⭐⭐ **离线下载 / 缓存管理面板**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 本书：已缓存 X / N 章 + 缓存占用；「离线下载整本」入队（引擎 CacheDownloadManager 跑）
//   · 进度：排队中 / 下载中（进度条 + 已缓存章数）/ 暂停 / 继续 / 移除任务 / 重试失败章
//   · 缓存管理：清理本书缓存 / 清空全部缓存（显示占用）
//   ⚠️ 本文件 import ChaiyueReader（要用引擎的 CacheTask / CacheDownloadManager 类型）
//      ⇒ 宿主模型一律写 `QiBook` / `QiChapter` / `QiBookSource`（避免和柴阅同名类型撞）⭐⭐⭐
struct OfflineSheet: View {
    let book: QiBook
    let chapters: [QiChapter]
    let source: QiBookSource?

    @Environment(\.dismiss) private var dismiss
    @State private var cached = 0
    @State private var total = 0
    @State private var bookSize: Int64 = 0
    @State private var allSize: Int64 = 0
    @State private var busy = false
    @State private var note = ""
    /// 离线镜像（2026-12-26「全做」P2）：导出的文件 + 系统分享面板
    @State private var mirrorURL: URL?
    @State private var showShare = false

    /// @Observable 的 manager 直接读就会自动刷新（不用 @State 包）
    private let center = OfflineCenter.shared
    private var bookUrl: String { book.cleanBookUrl }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard
                        taskCard
                        manageCard
                        mirrorCard
                        if !note.isEmpty {
                            Text(note).font(.system(size: 12)).foregroundStyle(.orange)
                        }
                        Text("离线下载把每章正文抓下来存到本地（与阅读器同一条正文链路）；已缓存的章会跳过，失败章会自动重试 2 次。")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }
            }
            .navigationTitle("离线下载")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .task { refresh() }
            .onChange(of: center.manager.tasks) { _, _ in refresh() }
            .sheet(isPresented: $showShare) {
                if let u = mirrorURL {
                    ShareSheet(items: [u])
                }
            }
        }
    }

    // MARK: 离线镜像快照（2026-12-26「全做」P2）

    private var mirrorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("离线镜像快照")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("把已缓存的正文打包成一个 JSON 文件：换设备 / 重装后导入，离线内容立刻回来（按章节标题对齐）。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    exportTapped()
                } label: {
                    Label("导出离线镜像（\(cached) 章）", systemImage: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(cached == 0)
                Button {
                    importTapped()
                } label: {
                    Label("导入离线镜像", systemImage: "square.and.arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    private func exportTapped() {
        guard let u = center.exportMirror(book: book, chapters: chapters) else {
            note = "还没有缓存的章节可以导出（先离线下载几章）"
            return
        }
        mirrorURL = u
        showShare = true
    }

    private func importTapped() {
        FilePicker.present(types: [.json], allowsMultiple: false, onPick: { urls in
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                note = "读不了这个文件"
                return
            }
            if let res = center.importMirror(data: data, book: book, chapters: chapters) {
                note = "已导入 \(res.imported) 章离线正文" + (res.skipped > 0 ? "（跳过 \(res.skipped) 章：对不上当前目录）" : "")
                Toast.show("离线镜像导入完成：\(res.imported) 章")
                refresh()
            } else {
                note = "这个文件不是离线镜像（格式 / 版本不对）"
            }
        })
    }

    // MARK: 头

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("《\(book.name)》").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("已缓存 \(cached) / \(total) 章 · 本书缓存 \(BookTextSearch.humanSize(bookSize))")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: 任务区

    @ViewBuilder private var taskCard: some View {
        if let task = center.manager.task(for: bookUrl) {
            taskBody(task)
        } else {
            startCard
        }
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if total == 0 {
                Text("目录还没加载完，等目录出来再下载").font(.system(size: 12)).foregroundStyle(Theme.sub)
            } else {
                Button {
                    Task { await start() }
                } label: {
                    Label(busy ? "准备中…" : (cached >= total ? "全部已缓存（重新检查）" : "离线下载整本（\(total - cached) 章待缓存）"),
                          systemImage: "arrow.down.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(busy || source == nil)
                if source == nil {
                    Text("找不到这本书的书源，没法下载").font(.system(size: 11)).foregroundStyle(.orange)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    @ViewBuilder private func taskBody(_ task: CacheTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch task.state {
            case .waiting:
                Text("排队中…").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                ProgressView().tint(Theme.accent)
                taskButtons(task, running: true)
            case .downloading:
                Text("下载中… \(Int(task.fractionCompleted * 100))%").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                ProgressView(value: task.fractionCompleted).tint(Theme.accent)
                Text("已缓存 \(task.cachedCount) / \(task.chapterCount) 章" + (task.failedCount > 0 ? " · 失败 \(task.failedCount) 章" : ""))
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                taskButtons(task, running: true)
            case .paused:
                Text("已暂停").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("已缓存 \(task.cachedCount) / \(task.chapterCount) 章").font(.system(size: 12)).foregroundStyle(Theme.sub)
                taskButtons(task, running: false)
            case .finished:
                Text(task.failedCount > 0 ? "下载完成（\(task.failedCount) 章失败）" : "已完成：\(task.cachedCount) 章全部缓存")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("已缓存 \(task.cachedCount) / \(task.chapterCount) 章").font(.system(size: 12)).foregroundStyle(Theme.sub)
                HStack(spacing: 10) {
                    if task.failedCount > 0 {
                        Button("重试失败章") { center.manager.retryFailed(bookUrl) }.buttonStyle(.borderedProminent).tint(Theme.accent)
                    }
                    Button("移除任务", role: .destructive) { center.manager.remove(bookUrl) }.buttonStyle(.bordered)
                }
            case .failed(let why):
                Text("下载失败").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
                Text(why).font(.system(size: 12)).foregroundStyle(Theme.sub).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("重新开始") { Task { await start() } }.buttonStyle(.borderedProminent).tint(Theme.accent)
                    Button("移除任务", role: .destructive) { center.manager.remove(bookUrl) }.buttonStyle(.bordered)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    private func taskButtons(_ task: CacheTask, running: Bool) -> some View {
        HStack(spacing: 10) {
            if running {
                Button("暂停") { center.manager.pause(bookUrl) }.buttonStyle(.bordered)
            } else {
                Button("继续") { center.manager.resume(bookUrl) }.buttonStyle(.borderedProminent).tint(Theme.accent)
            }
            Button("移除任务", role: .destructive) { center.manager.remove(bookUrl) }.buttonStyle(.bordered)
            Spacer()
        }
    }

    // MARK: 缓存管理

    private var manageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("缓存管理").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            HStack {
                Text("本书缓存：\(BookTextSearch.humanSize(bookSize))")
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                Spacer()
                Button("清理本书缓存", role: .destructive) {
                    center.clearBookCache(bookUrl: bookUrl)
                    note = "已清空本书缓存（合并章正文下次进详情页 / 开书会自动补）"
                    refresh()
                }
                .buttonStyle(.bordered)
                .disabled(bookSize == 0)
            }
            HStack {
                Text("全部书籍缓存：\(BookTextSearch.humanSize(allSize))")
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                Spacer()
                Button("清空全部缓存", role: .destructive) {
                    center.clearAllCache()
                    note = "已清空全部缓存"
                    refresh()
                }
                .buttonStyle(.bordered)
                .disabled(allSize == 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: 数据

    private func refresh() {
        let st = center.cachedStats(chapters: chapters, bookUrl: bookUrl)
        cached = st.cached
        total = st.total
        bookSize = center.bookCacheSize(bookUrl: bookUrl)
        allSize = center.totalCacheSize
    }

    private func start() async {
        guard let source else {
            note = "找不到这本书的书源（可能导入时覆盖过）"
            return
        }
        busy = true
        defer { busy = false }
        // ⚠️ 合并章正文先补齐（合成 url 喂给书源规则会抓失败）⇒ 补齐后引擎看到「已缓存」会直接跳过
        if ChapterMergeBuilder.hasMerged(chapters) {
            _ = await ChapterMergeBuilder.materialize(chapters: chapters, book: book, source: source)
        }
        let ok = center.enqueue(book: book, chapters: chapters, source: source)
        if !ok { note = "这本书不需要离线下载（本地书直接读文件）" }
        refresh()
    }
}
