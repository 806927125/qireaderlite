import SwiftUI
import AVKit
import Openhongguo

/// ⭐⭐⭐ **红果短剧详情 + 选集播放**（2026-12-19 导航栏新栏的第二级）⭐⭐⭐
///
/// 详情与第一页分集**并行拉**（书并行的老经验：首屏别串行等两个请求）。
/// 点一集 → App 通道取址（HongguoAppSource）→ 整集下载 + CENC 解密 → AVPlayer 播文件；
/// 播完自动下一集，开播后预取下一集（续集不等下载）。
///
/// ⚠️ 播放约束（2026-12-19 换通道实证）：
///   · SDK resolvePlayback 匿名一律空响应 ⇒ 播放走 App 通道（zfdang 同款）
///   · episode.playable == false ⇒ 服务端禁播，点了直接提示，不发解析请求
///   · 流地址带签名会过期 ⇒ 每次点播重新取址；解密后的文件按集缓存（只留最近 4 集）
struct HongguoSeriesView: View {
    let seriesId: String

    @State private var series: Series?
    @State private var episodes: [Episode] = []
    @State private var cursor = ""
    @State private var hasMore = false
    @State private var loading = false
    @State private var errorText = ""
    @State private var loaded = false
    /// 正在解析播放地址的那一集（非 nil ⇒ 盖加载层）
    @State private var resolving: Episode?
    @State private var playError = ""
    @State private var showPlayer = false
    @State private var playingNumber = 0
    @State private var player = AVPlayer()

    private let episodeColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !episodes.isEmpty {
                        Text("选集")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        LazyVGrid(columns: episodeColumns, spacing: 8) {
                            ForEach(episodes, id: \.id) { ep in
                                episodeCell(ep)
                                    .onAppear {
                                        if ep.id == episodes.last?.id {
                                            Task { await loadMoreEpisodes() }
                                        }
                                    }
                            }
                        }
                        .blockAppear(seriesId)
                    }
                    if loading {
                        ProgressView().frame(maxWidth: .infinity).padding(12)
                    } else if !errorText.isEmpty {
                        VStack(spacing: 12) {
                            ErrorHint(message: errorText)
                            Button {
                                Task { await loadInitial() }
                            } label: {
                                Label("重试", systemImage: "arrow.clockwise")
                                    .padding(.horizontal, 18).padding(.vertical, 8)
                            }
                            .glassCapsule()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(16)
            }
            .motionScrollGate()

            if let ep = resolving {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("缓冲第\(ep.number)集…")
                            .font(.footnote)
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(20)
                    .glassCard(cornerRadius: 18)
                }
            }
        }
        .navigationTitle(series?.title ?? "短剧")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !loaded else { return }
            loaded = true
            await loadInitial()
        }
        .sheet(isPresented: $showPlayer) { playerSheet }
        .alert("无法播放", isPresented: Binding(
            get: { !playError.isEmpty },
            set: { if !$0 { playError = "" } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(playError)
        }
        // 播完一集自动续下一集（还在已加载的分集范围内才续）
        // ⚠️ iOS 26 SDK：旧全局名 AVPlayerItemDidPlayToEndTimeNotification 已改名（CI build936 实证）
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { _ in
            playNext()
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            CoverImage(url: series?.coverUrl ?? "", width: 108, height: 150)
            VStack(alignment: .leading, spacing: 8) {
                Text(series?.title ?? "加载中…")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                if let s = series {
                    HStack(spacing: 6) {
                        if s.episodeCount > 0 {
                            PillTag(text: s.rightText.isEmpty ? "共\(s.episodeCount)集" : s.rightText,
                                    color: Theme.tagPink)
                        }
                        if !s.category.isEmpty {
                            PillTag(text: s.category, color: Theme.tagPurple)
                        }
                    }
                    if !s.description.isEmpty {
                        Text(s.description)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(4)
                            .lineSpacing(2)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }

    private func episodeCell(_ ep: Episode) -> some View {
        Button { play(ep) } label: {
            Text("\(ep.number)")
                .font(.system(size: 15, weight: ep.number == playingNumber ? .bold : .regular))
                .foregroundStyle(ep.number == playingNumber ? Theme.accent
                                 : (ep.playable ? Theme.ink : Theme.sub.opacity(0.4)))
                .frame(maxWidth: .infinity, minHeight: 44)
                .glassCard(cornerRadius: 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
    }

    private var playerSheet: some View {
        NavigationStack {
            VideoPlayer(player: player)
                .ignoresSafeArea()
                .navigationTitle("第\(playingNumber)集")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("关闭") { closePlayer() }
                    }
                }
                .onDisappear { player.pause() }
        }
    }

    /// 详情 + 第一页分集并行拉；重试不清已出的内容
    private func loadInitial() async {
        guard !loading else { return }
        loading = true
        errorText = ""
        do {
            async let s = HongguoService.shared.series(seriesId)
            async let e = HongguoService.shared.episodes(seriesId)
            let (detail, page) = try await (s, e)
            series = detail
            var seen = Set(episodes.map(\.id))
            episodes.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
            cursor = page.cursor
            hasMore = page.hasMore
        } catch {
            errorText = HongguoService.message(error)
        }
        loading = false
    }

    private func loadMoreEpisodes() async {
        guard hasMore, !loading, !cursor.isEmpty else { return }
        loading = true
        do {
            let page = try await HongguoService.shared.episodes(seriesId, cursor: cursor)
            var seen = Set(episodes.map(\.id))
            episodes.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
            cursor = page.cursor
            hasMore = page.hasMore
        } catch {
            // 续页失败不抹已出的选集；下一集触发点还会再试
            errorText = ""
        }
        loading = false
    }

    private func play(_ ep: Episode) {
        guard resolving == nil else { return }
        guard ep.playable else {
            playError = "该集暂不可播放"
            return
        }
        resolving = ep
        Task {
            defer { resolving = nil }
            do {
                // App 通道：取址 → 整集下载 → CENC 解密 → 缓存文件（命中缓存直接播）
                let fileURL = try await HongguoAppSource.shared.prepare(ep.id)
                playingNumber = ep.number
                player.replaceCurrentItem(with: AVPlayerItem(url: fileURL))
                player.play()
                showPlayer = true
                prefetchNext(after: ep)
            } catch {
                playError = HongguoService.message(error)
            }
        }
    }

    /// 开播后预取下一集（续集秒开；失败不吭声，真点播时还会再试）
    private func prefetchNext(after ep: Episode) {
        guard let idx = episodes.firstIndex(where: { $0.id == ep.id }),
              idx + 1 < episodes.count else { return }
        let next = episodes[idx + 1]
        guard next.playable, HGEpisodeCache.cached(next.id) == nil else { return }
        Task { _ = try? await HongguoAppSource.shared.prepare(next.id) }
    }

    private func playNext() {
        guard showPlayer,
              let idx = episodes.firstIndex(where: { $0.number == playingNumber }),
              idx + 1 < episodes.count else { return }
        play(episodes[idx + 1])
    }

    private func closePlayer() {
        player.pause()
        showPlayer = false
    }
}