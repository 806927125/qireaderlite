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
    /// ⭐ build 1076：播失败自动**重取一次**（短剧链接带时效 ⇒ 重取换新地址）
    @State private var autoRetryLeft = 1
    /// ⭐ build 1076：AVPlayerItem.status 的监听（播不了要能看见原因，别只有黑屏）
    @State private var itemObserver: NSKeyValueObservation?
    /// ⭐ build 1077：重取期间的提示（「站方这次没给，正在重试（2/5）…」）
    @State private var retryHint = ""
    /// ⭐ build 1077：这一集当前的直链（播失败时探它：站方 415 bytevc2 这类要原话说给用户）
    @State private var lastPlayURL = ""

    /// 正章（卷 / 分组不算一集）
    private var episodes: [Chapter] { chapters.filter { !$0.isVolume } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: player)
                .ignoresSafeArea()
            if loading {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.2)
                    if !retryHint.isEmpty {
                        Text(retryHint)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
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
        // ⭐ build 1076：**播失败要接住**（地址过期 403 / 线路不稳）⇒ 自动重取一次；再失败给原因 + 重试
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)) { note in
            guard let it = note.object as? AVPlayerItem, it === player.currentItem else { return }
            Task { @MainActor in await handlePlaybackFailed(it.error?.localizedDescription ?? "线路不稳") }
        }
        .onDisappear {
            itemObserver?.invalidate()
            itemObserver = nil
            player.pause()
        }
    }

    // MARK: - 播放

    @MainActor
    private func play(_ i: Int, fresh: Bool = false, allowAutoRetry: Bool = true) async {
        guard episodes.indices.contains(i) else { return }
        let ep = episodes[i]
        index = i
        loading = true
        errorText = ""
        retryHint = ""
        if allowAutoRetry { autoRetryLeft = 1 }
        player.pause()
        itemObserver?.invalidate()
        itemObserver = nil

        guard let source = sources.source(id: book.origin) else {
            loading = false
            errorText = "找不到这本书对应的书源了（可能导入时覆盖过）"
            return
        }

        // ⭐ build 1077：重试要把「抛错」也算一次失败（站方短剧「获取内容失败」⇒ content 空 ⇒ 引擎判不可信**直接抛**）
        var parsed: VideoURLResolver.Parsed?
        var failText = ""
        if !fresh, let cached = prefetched[i] {
            prefetched[i] = nil
            parsed = VideoURLResolver.parse(cached)
        }
        if parsed == nil {
            let r = await fetchPlayable(source: source, ep: ep)
            parsed = r.parsed
            failText = r.message
        }

        guard let parsed = parsed else {
            loading = false
            retryHint = ""
            errorText = failText.isEmpty
                ? "这一集没拿到可播放的视频地址（站方这次没给，点「重试」再来一次）"
                : failText
            return
        }
        if !parsed.title.isEmpty { titleText = parsed.title }

        // ⚠️ 头**从解析器拿**（2026-12-21）：站方可能用逗号以外的分隔符（黄果用 😧）
        //   ⇒ 不能再靠 AnalyzeUrl 只认逗号 ⇒ 统一由 VideoURLResolver 拆 ⭐⭐⭐
        guard let url = URL(string: parsed.urlString) else {
            loading = false
            errorText = "视频地址解析失败：" + parsed.urlString
            return
        }
        lastPlayURL = parsed.urlString
        var options: [String: Any] = [:]
        if !parsed.headers.isEmpty {
            // ⚠️⚠️ **必须用字面量**（CI build950 实证）：新 SDK 里常量
            //   `AVURLAssetHTTPHeaderFieldsKey` **已被移除** ⇒ 直接写常量编译不过 ⭐⭐⭐
            options["AVURLAssetHTTPHeaderFieldsKey"] = parsed.headers
        }
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
        // ⭐ build 1076：**听一下 item 的状态** —— readyToPlay 才撤转圈；failed 走「自动重取 / 报原因」
        //   （以前 replaceCurrentItem 后立刻 loading=false ⇒ 地址过期/403 时只有黑屏，看不出发生了什么）
        itemObserver = item.observe(\.status, options: [.new]) { it, _ in
            switch it.status {
            case .readyToPlay:
                Task { @MainActor in
                    guard player.currentItem === it else { return }
                    loading = false
                }
            case .failed:
                let why = it.error?.localizedDescription ?? "线路不稳"
                Task { @MainActor in
                    guard player.currentItem === it else { return }
                    await handlePlaybackFailed(why)
                }
            default:
                break
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()

        library.saveProgress(bookID: book.id, chapterIndex: i, ratio: 0,
                             chapterTitle: ep.title, chapterPos: 0, chapterURL: ep.url)
        prefetch(i + 1)
    }

    /// ⭐ build 1077：取这一集的可播地址 —— **把「抛错」也当一次失败来重试**
    ///
    /// 实测（2026-12-30 沙盒直连站方 v2/v4/v7/v8/v9/v10 备用域）：
    ///   · 站方短剧 `/content` 约 **四成** 会回「获取内容失败: 获取短视频内容失败」，每次耗时 4–7 秒
    ///   · 它回的 `content` 是**空的** ⇒ SourceService 的 isTrustworthy 判「正文结果不可信」⇒ **抛错**
    ///   · 1076 的 3 次重试包在 try 里 ⇒ 抛错直接跳 catch ⇒ **一次都没重试**（用户：「第一集总是失败」）
    /// ⇒ 现在：抛错 / 空 / 解不出地址 都算一次失败，**重试 5 次（每次隔 0.8s）**；
    ///   站方明确拒绝（免登录上限 / SVIP 专享 / 打赏解锁）⇒ 立刻停（重试没意义），把站方原话摆出来。
    @MainActor
    private func fetchPlayable(source: BookSource, ep: Chapter) async -> (parsed: VideoURLResolver.Parsed?, message: String) {
        let attempts = 5
        var lastMessage = ""
        for attempt in 0..<attempts {
            retryHint = attempt == 0 ? "" : "站方这次没给，正在重试（\(attempt + 1)/\(attempts)）…"
            do {
                let dto = try await SourceService.shared.content(source: source, chapter: ep, book: book)
                titleText = dto.title.isEmpty ? ep.title : dto.title
                switch VideoURLResolver.decide(dto.content) {
                case .playable:
                    if let p = VideoURLResolver.parse(dto.content) {
                        retryHint = ""
                        return (p, "")
                    }
                    lastMessage = "这一集没拿到可播放的视频地址（站方这次没给）"
                case .stop(let reason):
                    retryHint = ""
                    return (nil, reason)
                case .retry(let reason):
                    lastMessage = reason.isEmpty
                        ? "这一集没拿到可播放的视频地址（站方这次没给）"
                        : reason
                }
            } catch {
                // ⭐ 最常见的一条：站方「获取内容失败: 获取短视频内容失败」⇒ content 空 ⇒ 引擎判不可信抛错
                lastMessage = "这一集没拿到可播放的视频地址（站方这次没给）"
                EngineLogPanel.shared.appendLog(
                    "[短剧] \(ep.title) 取地址失败（第 \(attempt + 1) 次）：\(SourceService.errorText(error).prefix(80))")
            }
            if attempt + 1 < attempts {
                try? await Task.sleep(for: .milliseconds(800))
            }
        }
        retryHint = ""
        return (nil, lastMessage + "—— 已重试 \(attempts) 次，点「重试」或「下一集」")
    }

    /// ⭐ build 1076/1077：播放失败 ⇒ 先探直链（站方 415 bytevc2 这种明说播不了的就别重试了），
    ///   不是硬拒绝就**自动重取一次**（短剧链接带时效 ⇒ 重取换新地址）；再失败才报错
    @MainActor
    private func handlePlaybackFailed(_ reason: String) async {
        if let p = await probeVideo(lastPlayURL) {
            let v = VideoURLResolver.interpretProbe(status: p.status, body: p.body)
            if v.unsupported {
                loading = false
                retryHint = ""
                errorText = v.message
                return
            }
        }
        if autoRetryLeft > 0 {
            autoRetryLeft -= 1
            Task { await play(index, fresh: true, allowAutoRetry: false) }
            return
        }
        loading = false
        errorText = "视频加载失败（\(reason)）—— 地址可能过期或线路不稳，点「重试」再来一次"
    }

    /// 播失败时用 Range 探一下直链：415/403 时站方会在报文里写原因（如 bytevc2 编码不支持）
    private func probeVideo(_ urlString: String) async -> (status: Int, body: String)? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        req.timeoutInterval = 8
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse else { return nil }
        let body = String(data: data.prefix(600), encoding: .utf8) ?? ""
        return (http.statusCode, body)
    }

    /// 提前解析下一集的正文（红果那边是整集下载；书源视频流播 ⇒ 只需提前拿地址）
    @MainActor
    private func prefetch(_ i: Int) {
        guard episodes.indices.contains(i), prefetched[i] == nil else { return }
        let ep = episodes[i]
        guard let source = sources.source(id: book.origin) else { return }
        Task { @MainActor in
            // ⭐ build 1076/1077：只预取「能解析出可播地址」的（站方这次没给 ⇒ 不占坑）；站方约四成失败 ⇒ 静默重试 3 次
            for attempt in 0..<3 {
                if let dto = try? await SourceService.shared.content(source: source, chapter: ep, book: book),
                   VideoURLResolver.parse(dto.content) != nil {
                    prefetched[i] = dto.content
                    return
                }
                if attempt < 2 { try? await Task.sleep(for: .milliseconds(800)) }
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
            HStack(spacing: 12) {
                Button("重试") { Task { await play(index, fresh: true) } }
                    .buttonStyle(.borderedProminent)
                // ⭐ build 1077：这一集站方就是播不了（如 415 bytevc2 编码）⇒ 一键看下一集，别卡在第一集
                if index + 1 < episodes.count {
                    Button("下一集") { Task { await play(index + 1) } }
                        .buttonStyle(.bordered)
                }
            }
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
