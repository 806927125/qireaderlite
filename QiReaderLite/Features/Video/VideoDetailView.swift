import SwiftUI

// ⭐⭐⭐ 影视详情 + 选集播放（build 1027）⭐⭐⭐
//
// 详情 = 模块的 detail(sourceId)：{ drama, chapters }
// 点一集 → 模块的 resolveMedia(task) → DirectVideoPlayerView（AVPlayer，带 Referer）
// 多线路（variants）⇒ 弹一个列表让用户选（同一集不同线路/清晰度）
struct VideoDetailView: View {
    let sourceId: String
    let rawId: String
    let title: String
    let cover: String

    @State private var detail: VideoDetail?
    @State private var loading = true
    @State private var errorText = ""
    /// 正在解析地址的那一集（非 nil ⇒ 盖一层转圈）
    @State private var resolving: VideoChapter?
    @State private var playError = ""
    @State private var playing: PlayItem?
    @State private var choices: VariantChoice?
    /// ⭐⭐⭐ 影视登录（build 1041）：播放失败说要会员/登录 ⇒ 弹「去登录」⭐⭐⭐
    @State private var showLogin = false
    /// ⭐⭐⭐ **选完线路要等 sheet 关掉再弹播放器**（build 1031）⭐⭐⭐
    ///   ⚠️ 在 sheet 里的按钮那一下里同时 `choices = nil` + `playing = item`
    ///     ⇒ sheet 还在收起来 + fullScreenCover 要弹 ⇒ SwiftUI 只办一件事 ⇒ **播放器弹不出来** ⭐
    ///   ⇒ 先存 `pendingStart`，在 `.sheet(item:onDismiss:)` 的 onDismiss 里再弹
    @State private var pendingStart: PlayItem?

    private let episodeColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)

    private var dramaId: String { detail?.drama.id ?? "\(sourceId):\(rawId)" }

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let detail {
                        if detail.chapters.isEmpty {
                            Text("这个来源没给出可播的选集")
                                .font(.subheadline)
                                .foregroundStyle(Theme.sub)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        } else {
                            Text("选集（\(detail.chapters.count)）")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            LazyVGrid(columns: episodeColumns, spacing: 8) {
                                ForEach(detail.chapters, id: \.id) { chapter in
                                    episodeCell(chapter)
                                }
                            }
                            .blockAppear(dramaId)
                        }
                    }
                    if loading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(16)
                    } else if !errorText.isEmpty {
                        VStack(spacing: 12) {
                            ErrorHint(message: errorText)
                                .frame(minHeight: 160)
                            Button {
                                Task { await load() }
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

            if let resolving {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在解析「\(resolving.title)」…")
                            .font(.footnote)
                            .foregroundStyle(.white)
                    }
                    .padding(18)
                    .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .navigationTitle(detail?.drama.title ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .alert("播放失败", isPresented: Binding(
            get: { !playError.isEmpty },
            set: { if !$0 { playError = "" } })) {
            // ⭐ 需要会员/登录 ⇒ 直接给「去登录」入口（build 1041）
            if playError.contains("会员") || playError.contains("登录") {
                Button("去登录") {
                    playError = ""
                    showLogin = true
                }
            }
            Button("知道了", role: .cancel) {}
        } message: {
            Text(playError)
        }
        .sheet(isPresented: $showLogin) {
            let module = VideoSourceService.shared.module(sourceId)
            VideoLoginSheet(moduleId: sourceId, name: module?.name ?? "来源",
                            loginURL: VideoLogin.loginURL(baseUrl: module?.baseUrl ?? "")) { changed in
                if changed > 0 { Toast.show("登录态已保存 · 再点一次这一集") }
            }
        }
        .fullScreenCover(item: $playing) { item in
            DirectVideoPlayerView(url: item.url, headers: item.headers, title: item.title) {
                playing = nil
            }
        }
        .sheet(item: $choices, onDismiss: {
            guard let pending = pendingStart else { return }
            pendingStart = nil
            playing = pending
        }) { choice in
            variantSheet(choice)
        }
        .task {
            guard detail == nil else { return }
            await load()
        }
    }

    // MARK: - 头图

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            CoverImage(url: detail?.drama.cover ?? cover, width: 96, height: 136)
            VStack(alignment: .leading, spacing: 6) {
                Text(detail?.drama.title ?? title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
                if let drama = detail?.drama {
                    let tags = ([drama.categoryName] + drama.tags + [drama.remark])
                        .filter { !$0.isEmpty }
                    if !tags.isEmpty {
                        Text(tags.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(Theme.sub)
                            .lineLimit(2)
                    }
                    if !drama.desc.isEmpty {
                        Text(drama.desc)
                            .font(.footnote)
                            .foregroundStyle(Theme.sub)
                            .lineLimit(6)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - 选集

    private func episodeCell(_ chapter: VideoChapter) -> some View {
        Button {
            Task { await play(chapter) }
        } label: {
            Text(chapter.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    // MARK: - 数据

    private func load() async {
        loading = true
        errorText = ""
        do {
            detail = try await VideoSourceService.shared.detail(sourceId: sourceId, rawId: rawId)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }

    private func play(_ chapter: VideoChapter) async {
        guard resolving == nil else { return }
        resolving = chapter
        defer { resolving = nil }
        do {
            guard let media = try await VideoSourceService.shared.media(sourceId: sourceId,
                                                                     dramaId: dramaId,
                                                                     chapterId: chapter.id,
                                                                     chapterExtras: chapter.extras) else {
                throw VideoSourceError.message("这个来源没给出可播地址（线路可能失效了）")
            }
            // 多线路 ⇒ 让用户选；单线路 ⇒ 直接播
            if media.variants.count > 1 {
                choices = VariantChoice(chapterTitle: chapter.title, variants: media.variants, fallback: media)
            } else {
                start(media.url, referer: media.referer, userAgent: media.userAgent, title: chapter.title)
            }
        } catch {
            playError = error.localizedDescription
        }
    }

    private func start(_ urlString: String, referer: String, userAgent: String, title: String) {
        guard let item = makePlayItem(urlString, referer: referer, userAgent: userAgent, title: title) else {
            playError = "播放地址无效"
            return
        }
        playing = item
    }

    private func makePlayItem(_ urlString: String, referer: String, userAgent: String, title: String) -> PlayItem? {
        guard let url = URL(string: urlString) else { return nil }
        var headers: [String: String] = [:]
        if !referer.isEmpty { headers["Referer"] = referer }
        if !userAgent.isEmpty { headers["User-Agent"] = userAgent }
        return PlayItem(url: url, headers: headers, title: title)
    }

    private func variantSheet(_ choice: VariantChoice) -> some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(choice.variants, id: \.id) { variant in
                        Button {
                            let referer = variant.referer.isEmpty ? choice.fallback.referer : variant.referer
                            let ua = variant.userAgent.isEmpty ? choice.fallback.userAgent : variant.userAgent
                            pendingStart = makePlayItem(variant.url, referer: referer, userAgent: ua,
                                                        title: choice.chapterTitle)
                            choices = nil
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "rectangle.3.group")
                                    .foregroundStyle(Theme.accent)
                                Text(variant.label)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                                Image(systemName: "play.circle.fill")
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 46)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1))
                        }
                        .buttonStyle(Pressable())
                    }
                }
                .padding(16)
            }
            .background(PageBackdrop())
            .navigationTitle("选线路 · \(choice.chapterTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { choices = nil }
                }
            }
        }
    }
}

private struct PlayItem: Identifiable {
    let id = UUID()
    let url: URL
    let headers: [String: String]
    let title: String
}

private struct VariantChoice: Identifiable {
    let id = UUID()
    let chapterTitle: String
    let variants: [VideoVariant]
    let fallback: VideoMedia
}
