import Foundation

/// ⭐⭐⭐⭐⭐ **阅读形态的手动选择**（2026-12-03 · 用户「把类型这里改成选择小说或者漫画」；
///   2026-12-31 · 用户「详情页这里加个视频的选项」⇒ 加第四档 `视频`）⭐⭐⭐⭐⭐
///
/// ## 五档语义
/// - `auto`：**跟站方判定走**（视频 / 漫画 / 音频 / 文字）⇒ 默认档 ⇒ 行为与改动前**完全一致**
/// - `text`：强制走**小说阅读器**
/// - `comic`：强制走**漫画阅读器**
/// - `video`：强制走**短剧影视播放页**（`SourceVideoScreen`）
/// - `audio`：强制走**听书播放页**（`SourceAudioScreen`）—— build 1089 用户：「类型这里的听书呢」
///
/// ## 为什么单独一个文件
/// - **只依赖 Foundation** ⇒ Linux 沙盒 `swiftc` 能编能跑 ⇒ 门禁**真跑**真值表（3 秒反馈）⭐⭐⭐
/// - App 侧（`BookDetailView`）与门禁**共用同一份** ⇒ 永不漂 ⭐⭐⭐
///
/// ## ⚠ **只本次**
/// - 这是「本次详情页」的临时选择 ⇒ **不落盘**（不许进 UserDefaults / 书库记录）
/// - 退出详情页 ⇒ 自动回到「自动」⇒ 下次还是跟站方判定一致
enum ReadForm: String, Sendable, Equatable {
    case text, comic, video, audio
}

enum ReadModeChoice: String, CaseIterable, Sendable {
    case auto, text, comic, video, audio

    /// 控件上的字（两字 ⇒ 窄格子里也放得下）
    var label: String {
        switch self {
        case .auto: return "自动"
        case .text: return "小说"
        case .comic: return "漫画"
        case .video: return "视频"
        case .audio: return "听书"
        }
    }

    /// ⭐⭐⭐⭐⭐ **手动选择盖过站方判定**（只有 `auto` 才是「跟站方走」）
    /// - Parameters:
    ///   - detectedVideo: 站方/自动判定出来的形态（是不是视频）
    ///   - detectedComic: 站方/自动判定出来的形态（是不是漫画）
    ///   - detectedAudio: 站方/自动判定出来的形态（是不是音频/听书）—— build 1089
    /// - Returns: 真正生效的形态
    func effective(detectedVideo: Bool, detectedComic: Bool, detectedAudio: Bool = false) -> ReadForm {
        switch self {
        case .auto:
            if detectedVideo { return .video }
            if detectedComic { return .comic }
            return detectedAudio ? .audio : .text
        case .text: return .text
        case .comic: return .comic
        case .video: return .video
        case .audio: return .audio
        }
    }
}
