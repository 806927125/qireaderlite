import SwiftUI
import AVFoundation
import MediaPlayer
import Combine

/// ⭐⭐⭐⭐⭐ **书源听书（音频书源）播放页**（build 1084 · 用户 2027-01-01 点单「做个听书源的那个播放页面」）⭐⭐⭐⭐⭐
///
/// 和书源视频播放页（SourceVideoScreen）同一套取链：
///   SourceService.content → VideoURLResolver.parse（认 .mp3/.m4a/.aac、/audio/ 这些地址）→ AVPlayer
/// 差别是界面按「听」做：封面 + 进度条（可拖） + 倍速 + 睡眠定时 + 选集 + 锁屏 / 耳机控制。
///
/// ⚠️ 后台播放两件套：Info.plist `UIBackgroundModes` 加 `audio` + AVAudioSession `.playback`
/// ⚠️ 锁屏控制：MPNowPlayingInfoCenter（歌名 + 进度） + MPRemoteCommandCenter（播放/暂停/上一集/下一集）
/// ⚠️ 取链失败同视频页：抛错 / 空 / 解不出地址 都重试 5 次（站方约四成失败率）
struct SourceAudioScreen: View {
    let book: Book
    let chapters: [Chapter]
    let start: Chapter
    var origin: CGRect? = nil

    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var player = AVPlayer()
    @State private var index = 0
    @State private var loading = true
    @State private var errorText = ""
    @State private var titleText = ""
    @State private var didStart = false
    /// 提前解析好的下一集正文（下标 → 正文原文）
    @State private var prefetched: [Int: String] = [:]
    @State private var retryHint = ""
    @State private var lastPlayURL = ""
    /// 播失败自动重取一次（地址带时效 ⇒ 重取换新地址）
    @State private var autoRetryLeft = 1
    @State private var itemObserver: NSKeyValueObservation?
    @State private var timeObserver: Any?
    /// 当前播放位置 / 总时长（秒）
    @State private var position: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = false
    /// 倍速档位（0.75 / 1.0 / 1.25 / 1.5 / 2.0）
    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]
    @State private var rateIndex = 1
    /// 睡眠定时（分钟，0 = 关）
    @State private var sleepMinutes = 0
    @State private var sleepDeadline: Date?
    @State private var showEpisodes = false

    /// 正章（卷 / 分组不算一集）
    private var episodes: [Chapter] { chapters.filter { !$0.isVolume } }
    private var rateValue: Double { rates[min(max(rateIndex, 0), rates.count - 1)] }
    private var rateText: String {
        rateValue == 1.0 ? "1×" : String(format: "%g×", rateValue)
    }
    private var currentTitle: String {
        if !titleText.isEmpty { return titleText }
        if episodes.indices.contains(index) { return episodes[index].title }
        return book.name
    }

    var body: some View {
        ZStack {
            PageBackdrop()

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 6)

                Spacer(minLength: 0)

                coverArea

                Spacer(minLength: 0)

                progressArea
                    .padding(.horizontal, 22)

                transportRow
                    .padding(.top, 14)

                optionRow
                    .padding(.top, 12)
                    .padding(.bottom, 24)
            }

            if loading {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.1)
                    if !retryHint.isEmpty {
                        Text(retryHint)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .padding(16)
                .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if !errorText.isEmpty { errorOverlay }
        }
        .sheet(isPresented: $showEpisodes) { episodeSheet }
        .onAppear {
            guard !didStart else { return }
            didStart = true
            index = max(0, episodes.firstIndex(of: start) ?? 0)
            configureAudioSession()
            addTimeObserver()
            setupRemoteCommands()
            Task { await play(index) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let it = note.object as? AVPlayerItem, it === player.currentItem else { return }
            Task { await play(index + 1) }
        }
        .onDisappear {
            itemObserver?.invalidate()
            itemObserver = nil
            if let t = timeObserver { player.removeTimeObserver(t); timeObserver = nil }
            saveProgress()
            player.pause()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
        // ⭐ 睡眠定时：到点自动暂停
        .task(id: sleepDeadline) {
            guard let d = sleepDeadline else { return }
            let secs = d.timeIntervalSinceNow
            if secs > 0 { try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000)) }
            if Task.isCancelled { return }
            if let d2 = sleepDeadline, d2 <= Date() {
                player.pause()
                isPlaying = false
                sleepMinutes = 0
                sleepDeadline = nil
                updateNowPlaying()
            }
        }
    }

    // MARK: - 播放

    /// 保存进度（本集 + 章内位置 = 毫秒）
    private func saveProgress() {
        guard episodes.indices.contains(index) else { return }
        let ep = episodes[index]
        let ratio = duration > 0 ? min(max(position / duration, 0), 1) : 0
        library.saveProgress(bookID: book.id, chapterIndex: index, ratio: ratio,
                             chapterTitle: ep.title, chapterPos: Int(position * 1000), chapterURL: ep.url)
    }

    @MainActor
    private func play(_ i: Int, fresh: Bool = false, allowAutoRetry: Bool = true) async {
        guard episodes.indices.contains(i) else { return }
        if didStart { saveProgress() }
        let ep = episodes[i]
        index = i
        loading = true
        errorText = ""
        retryHint = ""
        position = 0
        duration = 0
        isPlaying = false
        if allowAutoRetry { autoRetryLeft = 1 }
        player.pause()
        itemObserver?.invalidate()
        itemObserver = nil

        guard let source = sources.source(id: book.origin) else {
            loading = false
            errorText = "找不到这本书对应的书源了（可能导入时覆盖过）"
            return
        }

        // ⭐ 取链：把「抛错」也当一次失败来重试（站方短剧/听书接口约四成失败率）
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
                ? "这一集没拿到可播放的音频地址（站方这次没给，点「重试」再来一次）"
                : failText
            return
        }
        if !parsed.title.isEmpty { titleText = parsed.title } else { titleText = ep.title }
        guard let url = URL(string: parsed.urlString) else {
            loading = false
            errorText = "音频地址解析失败：" + parsed.urlString
            return
        }
        lastPlayURL = parsed.urlString
        var options: [String: Any] = [:]
        if !parsed.headers.isEmpty {
            // ⚠️ 必须用字面量（新 SDK 里 AVURLAssetHTTPHeaderFieldsKey 常量已被移除）
            options["AVURLAssetHTTPHeaderFieldsKey"] = parsed.headers
        }
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
        itemObserver = item.observe(\.status, options: [.new]) { it, _ in
            switch it.status {
            case .readyToPlay:
                Task { @MainActor in
                    guard player.currentItem === it else { return }
                    loading = false
                    let d = it.duration.seconds
                    if d.isFinite && d > 0 { duration = d }
                    player.defaultRate = Float(rateValue)
                    player.play()
                    isPlaying = true
                    updateNowPlaying()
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
        library.saveProgress(bookID: book.id, chapterIndex: i, ratio: 0,
                             chapterTitle: ep.title, chapterPos: 0, chapterURL: ep.url)
        prefetch(i + 1)
        updateNowPlaying()
    }

    /// 取这一集的可播地址 —— 抛错 / 空 / 解不出 都重试 5 次（每次隔 0.8s）
    @MainActor
    private func fetchPlayable(source: BookSource, ep: Chapter) async -> (parsed: VideoURLResolver.Parsed?, message: String) {
        let attempts = 5
        var lastMessage = ""
        for attempt in 0..<attempts {
            retryHint = attempt == 0 ? "" : "站方这次没给，正在重试（\(attempt + 1)/\(attempts)）…"
            do {
                let dto = try await SourceService.shared.content(source: source, chapter: ep, book: book)
                if !dto.title.isEmpty { titleText = dto.title }
                switch VideoURLResolver.decide(dto.content) {
                case .playable:
                    if let p = VideoURLResolver.parse(dto.content) {
                        retryHint = ""
                        return (p, "")
                    }
                    lastMessage = "这一集没拿到可播放的音频地址（站方这次没给）"
                case .stop(let reason):
                    retryHint = ""
                    return (nil, reason)
                case .retry(let reason):
                    lastMessage = reason.isEmpty ? "这一集没拿到可播放的音频地址（站方这次没给）" : reason
                }
            } catch {
                lastMessage = "这一集没拿到可播放的音频地址（站方这次没给）"
                EngineLogPanel.shared.appendLog(
                    "[听书] \(ep.title) 取地址失败（第 \(attempt + 1) 次）：\(SourceService.errorText(error).prefix(80))")
            }
            if attempt + 1 < attempts {
                try? await Task.sleep(for: .milliseconds(800))
            }
        }
        retryHint = ""
        return (nil, lastMessage + "—— 已重试 \(attempts) 次，点「重试」或「下一集」")
    }

    /// 播放失败 ⇒ 自动重取一次（换新地址）；再失败才报错
    @MainActor
    private func handlePlaybackFailed(_ reason: String) async {
        if autoRetryLeft > 0 {
            autoRetryLeft -= 1
            Task { await play(index, fresh: true, allowAutoRetry: false) }
            return
        }
        loading = false
        isPlaying = false
        errorText = "音频加载失败（\(reason)）—— 地址可能过期或线路不稳，点「重试」再来一次"
    }

    /// 静默预取下一集地址（只存能解析出可播地址的；站方约四成失败 ⇒ 重试 3 次）
    @MainActor
    private func prefetch(_ i: Int) {
        guard episodes.indices.contains(i), prefetched[i] == nil else { return }
        let ep = episodes[i]
        guard let source = sources.source(id: book.origin) else { return }
        Task { @MainActor in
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

    // MARK: - 音频会话 / 锁屏

    private func configureAudioSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func addTimeObserver() {
        guard timeObserver == nil else { return }
        let obs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                 queue: .main) { t in
            let cur = t.seconds
            Task { @MainActor in
                if cur.isFinite { position = max(0, cur) }
                if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
                updateNowPlaying()
            }
        }
        timeObserver = obs
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = currentTitle
        info[MPMediaItemPropertyArtist] = book.author.isEmpty ? book.name : book.author
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? rateValue : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.removeTarget(nil)
        cc.pauseCommand.removeTarget(nil)
        cc.togglePlayPauseCommand.removeTarget(nil)
        cc.nextTrackCommand.removeTarget(nil)
        cc.previousTrackCommand.removeTarget(nil)
        cc.playCommand.addTarget { _ in
            Task { @MainActor in
                player.defaultRate = Float(rateValue)
                player.play()
                isPlaying = true
                updateNowPlaying()
            }
            return .success
        }
        cc.pauseCommand.addTarget { _ in
            Task { @MainActor in
                player.pause()
                isPlaying = false
                updateNowPlaying()
            }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { _ in
            Task { @MainActor in togglePlay() }
            return .success
        }
        cc.nextTrackCommand.addTarget { _ in
            Task { @MainActor in
                if episodes.indices.contains(index + 1) { await play(index + 1) }
            }
            return .success
        }
        cc.previousTrackCommand.addTarget { _ in
            Task { @MainActor in
                if episodes.indices.contains(index - 1) { await play(index - 1) }
            }
            return .success
        }
    }

    // MARK: - 交互

    private func togglePlay() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else if player.currentItem == nil {
            Task { await play(index, fresh: true) }
            return
        } else {
            player.defaultRate = Float(rateValue)
            player.play()
            isPlaying = true
        }
        updateNowPlaying()
    }

    private func seek(to seconds: Double) {
        let v = min(max(seconds, 0), max(duration, 0))
        position = v
        player.seek(to: CMTime(seconds: v, preferredTimescale: 600))
        updateNowPlaying()
    }

    private func cycleRate() {
        rateIndex = (rateIndex + 1) % rates.count
        player.defaultRate = Float(rateValue)
        if isPlaying { player.rate = Float(rateValue) }
        updateNowPlaying()
    }

    private func setSleep(_ minutes: Int) {
        sleepMinutes = minutes
        sleepDeadline = minutes > 0 ? Date().addingTimeInterval(Double(minutes * 60)) : nil
    }

    private func fmt(_ seconds: Double) -> String {
        let s = Int(max(0, seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - 界面

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 40, height: 40)
                    .glassCard(cornerRadius: 999)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(currentTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("听书 · \(book.name)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(1)
            }
            Spacer()
            Button { showEpisodes = true } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 40, height: 40)
                    .glassCard(cornerRadius: 999)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    private var coverArea: some View {
        VStack(spacing: 16) {
            Group {
                if !book.cleanCover.isEmpty, let u = URL(string: book.cleanCover) {
                    AsyncImage(url: u) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(Terminal.glass2)
                    }
                } else {
                    Rectangle()
                        .fill(Terminal.glass2)
                        .overlay {
                            Image(systemName: "headphones")
                                .font(.system(size: 46, weight: .semibold))
                                .foregroundStyle(Theme.sub)
                        }
                }
            }
            .frame(width: 216, height: 216)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 18, y: 10)

            Text(episodes.indices.contains(index) ? episodes[index].title : book.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
    }

    private var progressArea: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { min(max(position, 0), max(duration, 0.1)) },
                                  set: { seek(to: $0) }),
                   in: 0...max(duration, 0.1))
                .tint(Theme.accent)
                .disabled(duration <= 0)
            HStack {
                Text(fmt(position))
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.sub)
                Spacer()
                Text(duration > 0 ? fmt(duration) : "--:--")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.sub)
            }
        }
    }

    private var transportRow: some View {
        HStack(spacing: 34) {
            Button {
                Task { if episodes.indices.contains(index - 1) { await play(index - 1) } }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.ink.opacity(index > 0 ? 0.9 : 0.28))
                    .frame(width: 54, height: 54)
            }
            .buttonStyle(.plain)
            .disabled(index <= 0)

            Button { togglePlay() } label: {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)

            Button {
                Task { if episodes.indices.contains(index + 1) { await play(index + 1) } }
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.ink.opacity(index + 1 < episodes.count ? 0.9 : 0.28))
                    .frame(width: 54, height: 54)
            }
            .buttonStyle(.plain)
            .disabled(index + 1 >= episodes.count)
        }
    }

    private var optionRow: some View {
        HStack(spacing: 10) {
            Button { cycleRate() } label: {
                Label("倍速 \(rateText)", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .glassCard(cornerRadius: 999)
            }
            .buttonStyle(.plain)

            Menu {
                Button("关闭") { setSleep(0) }
                Button("15 分钟") { setSleep(15) }
                Button("30 分钟") { setSleep(30) }
                Button("60 分钟") { setSleep(60) }
            } label: {
                Label(sleepMinutes > 0 ? "睡眠 \(sleepMinutes) 分钟" : "睡眠定时", systemImage: "moon.zzz")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .glassCard(cornerRadius: 999)
            }
        }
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
                            Image(systemName: "waveform").foregroundStyle(.tint)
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
