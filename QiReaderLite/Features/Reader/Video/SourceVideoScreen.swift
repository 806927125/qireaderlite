import SwiftUI
import AVFoundation
import AVKit
import Combine

/// **书源视频播放页**（2026-12-21 · 视频源播放）
///
/// ⚠️ 为什么不走柴阅：柴阅只搬了**漫画**媒体页（`Media/Comic`），短剧页没搬过来
///   ⇒ 宿主自建一个薄播放页：目录 → 点集 → `SourceService.content` → 解析地址 → AVPlayer。
/// ⚠️ 播放器形态**照红果那套**（`HongguoSeriesView`）：`VideoPlayer(player:)` + `AVPlayer`
///   + 播完自动下一集 + 提前解析下一集地址（红果是整集下载 + CENC 解密；书源视频直接流播）。
struct SourceVideoScreen: View {
    let book: Book
    let chapters: [Chapter]
    let start: Chapter
    /// 开书动画起点（与文字/漫画阅读器同款参数；本播放页暂不做封面转场）
    var origin: CGRect? = nil

    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var player = AVPlayer()
    @State private var index = 0
    @State private var loading = true
    @State private var errorText = ""
    @State private var titleText = ""
    @State private var showEpisodes = false
    @State private var didStart = false
    /// 提前解析好的下一集正文（下标 → 正文原文）
    @State private var prefetched: [Int: String] = [:]

    /// 正章（卷 / 分组不算一集）
    private var episodes: [Chapter] { chapters.filter { !$0.isVolume } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: player)
                .ignoresSafeArea()
            if loading {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.2)
            }
            if !errorText.isEmpty {
                errorOverlay
            }
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { bottomBar }
        .sheet(isPresented: $showEpisodes) { episodeSheet }
        .preferredColorScheme(.dark)
        .onAppear {
            guard !didStart else { return }
            didStart = true
            index = max(0, episodes.firstIndex(of: start) ?? 0)
            Task { await play(index) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { _ in
            Task { await play(index + 1) }
        }
        .onDisappear { player.pause() }
    }

    // MARK: - 播放

    @MainActor
    private func play(_ i: Int) async {
        guard episodes.indices.contains(i) else { return }
        let ep = episodes[i]
        index = i
        loading = true
        errorText = ""
        player.pause()

        guard let source = sources.source(id: book.origin) else {
            loading = false
            errorText = "找不到这本书对应的书源了（可能导入时覆盖过）"
            return
        }

        do {
            let raw: String
            if let cached = prefetched[i] {
                raw = cached
                prefetched[i] = nil
            } else {
                let dto = try await SourceService.shared.content(source: source, chapter: ep, book: book)
                raw = dto.content
                titleText = dto.title.isEmpty ? ep.title : dto.title
            }

            guard let parsed = VideoURLResolver.parse(raw) else {
                loading = false
                errorText = "这一集没解析出可播放的视频地址（站方给的不是 URL / JSON）"
                return
            }
            if !parsed.title.isEmpty { titleText = parsed.title }

            let requestRaw = parsed.headerJSON.map { parsed.urlString + "," + $0 } ?? parsed.urlString
            guard let req = AnalyzeUrl.request(requestRaw), let url = req.url else {
                loading = false
                errorText = "视频地址解析失败：" + parsed.urlString
                return
            }
            var options: [String: Any] = [:]
            if let fields = req.allHTTPHeaderFields, !fields.isEmpty {
                // ⚠️⚠️ **必须用字面量**（CI build950 实证）：新 SDK 里常量
                //   `AVURLAssetHTTPHeaderFieldsKey` **已被移除** ⇒ 直接写常量编译不过 ⭐⭐⭐
                //   ⇒ 与柴阅 `SourcePresenter.swift:35` 同款写法 ⭐⭐⭐
                options["AVURLAssetHTTPHeaderFieldsKey"] = fields
            }
            player.replaceCurrentItem(with: AVPlayerItem(asset: AVURLAsset(url: url, options: options)))
            player.play()
            loading = false

            library.saveProgress(bookID: book.id, chapterIndex: i, ratio: 0,
                                 chapterTitle: ep.title, chapterPos: 0, chapterURL: ep.url)
            prefetch(i + 1)
        } catch {
            loading = false
            errorText = "取这一集失败：" + error.localizedDescription
        }
    }

    /// 提前解析下一集的正文（红果那边是整集下载；书源视频流播 ⇒ 只需提前拿地址）
    @MainActor
    private func prefetch(_ i: Int) {
        guard episodes.indices.contains(i), prefetched[i] == nil else { return }
        let ep = episodes[i]
        guard let source = sources.source(id: book.origin) else { return }
        Task { @MainActor in
            if let dto = try? await SourceService.shared.content(source: source, chapter: ep, book: book) {
                prefetched[i] = dto.content
            }
        }
    }

    // MARK: - 界面

    private var currentTitle: String {
        if !titleText.isEmpty { return titleText }
        if episodes.indices.contains(index) { return episodes[index].title }
        return book.name
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.35), in: Circle())
            }
            Text(currentTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        HStack(spacing: 16) {
            Button { Task { await play(index - 1) } } label: {
                Label("上一集", systemImage: "backward.fill")
            }
            .disabled(index <= 0)
            Spacer()
            Button { showEpisodes = true } label: {
                Label("选集", systemImage: "list.bullet")
            }
            Spacer()
            Button { Task { await play(index + 1) } } label: {
                Label("下一集", systemImage: "forward.fill")
            }
            .disabled(index + 1 >= episodes.count)
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.black.opacity(0.35))
    }

    private var errorOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34))
                .foregroundStyle(.white)
            Text(errorText)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Button("重试") { Task { await play(index) } }
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 24)
    }

    private var episodeSheet: some View {
        NavigationStack {
            List(Array(episodes.enumerated()), id: \.offset) { i, ep in
                Button {
                    showEpisodes = false
                    Task { await play(i) }
                } label: {
                    HStack {
                        Text(ep.title).lineLimit(1)
                        Spacer()
                        if i == index {
                            Image(systemName: "play.fill").foregroundStyle(.tint)
                        }
                    }
                }
            }
            .navigationTitle("选集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showEpisodes = false }
                }
            }
        }
    }
}
