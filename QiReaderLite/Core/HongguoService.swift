import Foundation
import Openhongguo

/// ⭐⭐⭐ **红果短剧客户端封装**（2026-12-19 用户：「这个是红果的接口，你看下能接入吗，可以的话在导航栏再开一栏」）⭐⭐⭐
///
/// 目录（推荐/搜索/详情/分集）= openhongguo SDK（SPM 远程包，钉 0.4.1）：
///   · 匿名设备免登录：首次请求时 SDK 自动注册一台匿名设备，档案存
///     Application Support/openhongguo/anonymous.json（不参与 iCloud/iTunes 备份）
///   · 设备被拒时 SDK 自动换设备（deviceResets 默认 2）
///
/// ⚠️ **播放不走 SDK**（2026-12-19 用户：「给我替换成 zfdang/hongguo-open-player 吧，
///   现在这个点击播放提示匿名额度不够」）：SDK 0.4.1 的 resolvePlayback 对匿名设备
///   一律空响应（ANONYMOUS_LIMITED，沙盒 CLI 实测换新设备也救不回）⇒ 播放改走
///   HongguoAppSource（App 通道取址 + CENC 整集解密，见 HongguoPlayback.swift）。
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

    /// ⭐⭐⭐ **筛选面板**（官方「筛选」页的维度行：体裁/主题/设定/背景/推荐/受众/时间）⭐⭐⭐
    ///   genre 空 = 全部体裁；选了体裁 ⇒ 维度行随体裁变（SDK shortFilterPanel）
    func filterPanel(genre: String = "") async throws -> [FilterRow] {
        try await ensureClient().shortFilterPanel(genre)
    }

    /// ⭐⭐⭐ **按筛选条件列短剧**（selections：行 key → 选中值；cursor 续页）⭐⭐⭐
    ///   返回形状与 discover/search 一致（Page）⇒ 列表页的去重/游标/代数守卫原样复用
    func filterList(selections: [String: [String]], cursor: String? = nil) async throws -> Page<SeriesSummary> {
        let p = try await ensureClient().shortFilter(ShortFilterQuery(selections: selections, cursor: cursor))
        return Page(items: p.items, cursor: p.cursor, hasMore: p.hasMore)
    }

    /// 一部剧的详情
    func series(_ id: String) async throws -> Series {
        try await ensureClient().getSeries(id)
    }

    /// 分集列表，cursor 续页
    func episodes(_ id: String, cursor: String? = nil) async throws -> Page<Episode> {
        try await ensureClient().listEpisodes(id, options: EpisodeOptions(cursor: cursor))
    }

    /// SDK 错误 → 用户看得懂的中文提示（按哨兵错误码分流，不解析 message 字符串）
    static func message(_ error: Error) -> String {
        if let e = error as? HGPlaybackError { return e.message }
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
        if error is HGMP4Error { return "视频解密失败，请重试" }
        return error.localizedDescription
    }
}