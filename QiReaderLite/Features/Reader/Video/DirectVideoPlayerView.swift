import SwiftUI
import AVFoundation
import AVKit
import Combine

/// **直接播一个视频地址**（站方 `java.openVideoPlayer` ⇒ 2026-12-21）
///
/// ⚠️⚠️⚠️ **为什么有它**（真机：UAA / 禁漫 点视频直接跳系统 Safari）⭐⭐⭐⭐⭐
///   宿主原来的 `presentVideoPlayer` 是 `UIApplication.shared.open(u)` ⇒ 把地址甩给系统浏览器
///   ⇒ 站方本来有 try/catch 兜底到 `java.startBrowser`（宿主内置浏览器），但 openVideoPlayer **不抛错**
///   ⇒ 兜底永不触发 ⇒ **必跳 Safari** ⭐⭐⭐
/// ⇒ 现在：**App 内播**（AVPlayer：m3u8 / mp4 都行，站方请求头也带上 ⇒ CDN 防盗链不失效）⭐⭐⭐
///   ⇒ 播不了（多半是网页而不是直链）⇒ 提示 + 「用浏览器打开」（**内置**浏览器，不是系统 Safari）⭐⭐⭐
struct DirectVideoPlayerView: View {
    let url: URL
    let headers: [String: String]
    var title: String = "视频"
    /// 关闭回调（由宿主 present 时给：dismiss 掉那个 UIHostingController）
    var onClose: () -> Void = {}

    @State private var player = AVPlayer()
    @State private var failed = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: player)
                .ignoresSafeArea()
            if !failed.isEmpty {
                errorPanel
            }
        }
        .overlay(alignment: .top) { topBar }
        .preferredColorScheme(.dark)
        .onAppear { play() }
        .onDisappear { player.pause() }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
            failed = "这个地址播不了（多半是网页而不是视频直链，或还缺别的鉴权）"
        }
    }

    private func play() {
        var options: [String: Any] = [:]
        // ⚠️ 必须用**字面量**（CI build950 实证）：新 SDK 里常量已被移除 ⇒ 写常量编译不过
        if !headers.isEmpty { options["AVURLAssetHTTPHeaderFieldsKey"] = headers }
        player.replaceCurrentItem(with: AVPlayerItem(asset: AVURLAsset(url: url, options: options)))
        player.play()
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(9)
                    .background(.black.opacity(0.35), in: Circle())
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var errorPanel: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30))
                .foregroundStyle(.white)
            Text(failed)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Button("用内置浏览器打开") {
                BrowserPresenter.shared.present(url: url.absoluteString, title: title, headers: headers,
                                               onFinish: { _, _, _ in })
            }
            .buttonStyle(.borderedProminent)
            Button("关闭") { onClose() }
                .font(.system(size: 14))
                .foregroundStyle(.white)
        }
        .padding(24)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 24)
    }
}
