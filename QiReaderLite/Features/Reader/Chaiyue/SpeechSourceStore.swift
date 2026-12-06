import Foundation
import ChaiyueReader

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **在线朗读源仓（全 App 共用一份）**（2026-12-06 用户：「tts 语音这个版还没好」）⭐⭐⭐⭐⭐
//
//  ⚠️ **为什么必须共用一份**：
//    原来 ChaiyueHostLibrary 每次打开阅读器都 **新建** 一个 HttpTTSRepository
//    ⇒ 设置页改的是另一个实例 ⇒ 阅读页的「声音」面板读不到 ⭐⭐⭐
//    ⇒ 现在做成单例：设置页加完朗读源，阅读页立刻能选
//
//  ⚠️ **为什么之前「没有朗读源」**：
//    httpTTS.json 一开始就是空的，而**没有任何界面能往里加**
//    ⇒ 阅读页「声音」面板里 enabledEngines 恒为空 ⇒ 只剩系统语音
//    ⇒ 这就是「tts 语音还没好」的真正原因（不是 ogg/webm 那条）⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

@MainActor
final class SpeechSourceStore {
    static let shared = SpeechSourceStore()

    /// 柴阅的在线朗读源仓（它是 @Observable ⇒ 设置页读 engines 会自动刷新）
    let repo: HttpTTSRepository

    private init() {
        repo = HttpTTSRepository(fileURL: AppPaths.chaiyueDir.appendingPathComponent("httpTTS.json"))
    }
}
