import Foundation
import Openhongguo

/// ⭐⭐⭐ **红果短剧客户端封装**（2026-12-19 用户：「这个是红果的接口，你看下能接入吗，可以的话在导航栏再开一栏」）⭐⭐⭐
///
/// 接入方式 = openhongguo SDK（SPM 远程包，钉 0.4.1）：
///   · 匿名设备免登录：首次请求时 SDK 自动注册一台匿名设备，档案存
///     Application Support/openhongguo/anonymous.json（不参与 iCloud/iTunes 备份）
///   · 签名走 SDK 内置实现（Go core，随包编进 xcframework）⇒ 不需要自建签名服务
///   · 设备被拒 / 播放空结果时 SDK 自动换设备（deviceResets 默认 2）
///
/// ⚠️ 播放约束：加密分集是 cenc-aes-ctr（AVPlayer 不能直接播）⇒ 选流只取**未加密**的；
///   全加密 ⇒ 明确提示「受 DRM 保护」，不硬塞给播放器黑屏。
@MainActor
final class HongguoService {
    static let shared = HongguoService()

    /// 懒创建 + 复用：create 会读设备档案，别每次请求都建一个
    private var client: OpenhongguoClient?

    private func ensureClient() throws -> OpenhongguoClient {
        if let c = client { return c }
        let c = try OpenhongguoClient.create()
        client = c
        return c
    }

    /// 推荐流（书城「推荐」频道），cursor 续页
    func discover(cursor: String? = nil) async throws -> Page<SeriesSummary> {
        try await ensureClient().discover(DiscoverOptions(cursor: cursor))
    }

    /// 搜索短剧（「剧集」tab ⇒ 结果就是剧，不混用户/讨论）
    func search(_ query: String, cursor: String? = nil) async throws -> Page<SeriesSummary> {
        try await ensureClient().search(query, options: SearchOptions(cursor: cursor, tab: "剧集"))
    }

    /// 一部剧的详情
    func series(_ id: String) async throws -> Series {
        try await ensureClient().getSeries(id)
    }

    /// 分集列表，cursor 续页
    func episodes(_ id: String, cursor: String? = nil) async throws -> Page<Episode> {
        try await ensureClient().listEpisodes(id, options: EpisodeOptions(cursor: cursor))
    }

    /// 一集的播放模型（含流地址）
    func playback(_ episodeId: String) async throws -> PlaybackResult {
        try await ensureClient().resolvePlayback(episodeId)
    }

    /// ⭐⭐⭐ 选流：只取**未加密**的非 DASH 流（AVPlayer 播不了 cenc-aes-ctr，
    ///   DASH 是音视频分离的 ⇒ 单 AVPlayerItem 播不出声）；分辨率高者优先，同分辨率比码率。
    /// ⚠️ 返回类型必须写 Openhongguo.Stream：Foundation 也有 Stream ⇒ 裸名歧义（CI build936 实证）
    static func bestStream(_ playback: Playback) -> Openhongguo.Stream? {
        let usable = playback.streams.filter { !$0.protected && !$0.dash && !$0.url.isEmpty }
        return usable.max { a, b in
            (a.height, a.bitrate) < (b.height, b.bitrate)
        }
    }

    /// SDK 错误 → 用户看得懂的中文提示（按哨兵错误码分流，不解析 message 字符串）
    static func message(_ error: Error) -> String {
        if let e = error as? OpenhongguoError {
            switch e.code {
            case .rateLimited: return "请求太频繁，稍后再试"
            case .anonymousLimited: return "匿名额度受限，稍后再试"
            case .deviceRejected: return "设备被拒，稍后再试"
            case .drmProtected: return "该内容受 DRM 保护，无法播放"
            case .contentUnavailable, .albumUnavailable: return "内容已下架或不可用"
            case .transport: return "网络不给力，检查网络后重试"
            default: return e.message.isEmpty ? "加载失败，请重试" : e.message
            }
        }
        return error.localizedDescription
    }
}