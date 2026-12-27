import Foundation

// ⭐⭐⭐ 朗读进阶 · 纯逻辑（build 1045 · 2026-12-27「全做」清单 P2 余项）⭐⭐⭐
//
// 已有（阅读器 vendor 自带）：多角色音色（LocalVoice 男/女声）、锁屏 / 耳机控制（MPRemoteCommandCenter +
//   Now Playing）、在线源失败自动退回系统语音（双模）、定时关闭、逐句预取缓存
// ⇒ 这个补的是宿主这边缺的两件：**系统音色可选（按质量排序 + 试听）** 和 **语速档位**
//   （键跟阅读器同一对：speech.voice / speech.rate）
//
// 纯 Foundation ⇒ 沙盒能真编真测

struct SpeechVoiceOption: Hashable, Identifiable {
    let id: String
    let name: String
    let language: String
    /// 1 标准 / 2 增强 / 3 高级
    let quality: Int

    var qualityName: String {
        switch quality {
        case 3: return "高级"
        case 2: return "增强"
        default: return "标准"
        }
    }

    var languageName: String {
        switch language {
        case "zh-CN": return "普通话"
        case "zh-TW": return "台湾"
        case "zh-HK": return "粤语"
        case "zh": return "中文"
        default: return language
        }
    }
}

enum SpeechEnhanced {
    static let voiceKey = "speech.voice"
    static let rateKey = "speech.rate"
    static let defaultRate = 0.5
    static let minRate = 0.1
    static let maxRate = 0.9

    static func clampRate(_ r: Double) -> Double { min(maxRate, max(minRate, r)) }

    /// 「0.50×」
    static func rateText(_ r: Double) -> String { String(format: "%.2f×", clampRate(r)) }

    static func isChinese(_ language: String) -> Bool {
        let l = language.lowercased()
        return l == "zh" || l.hasPrefix("zh-") || l.hasPrefix("zh_")
    }

    /// 排序：中文优先 → 质量高优先 → 语言（zh-CN 靠前）→ 名字
    static func sorted(_ voices: [SpeechVoiceOption]) -> [SpeechVoiceOption] {
        voices.sorted { a, b in
            let ac = isChinese(a.language), bc = isChinese(b.language)
            if ac != bc { return ac }
            if a.quality != b.quality { return a.quality > b.quality }
            if a.language != b.language { return a.language < b.language }
            return a.name < b.name
        }
    }

    static func current(voiceID: String?, in voices: [SpeechVoiceOption]) -> SpeechVoiceOption? {
        guard let voiceID, !voiceID.isEmpty else { return nil }
        return voices.first { $0.id == voiceID }
    }

    /// 「婷婷 · 普通话 · 增强」/ 「系统默认」
    static func summary(voiceID: String?, in voices: [SpeechVoiceOption]) -> String {
        if let v = current(voiceID: voiceID, in: voices) {
            return v.name + " · " + v.languageName + " · " + v.qualityName
        }
        if let voiceID, !voiceID.isEmpty { return "系统默认（原音色已不可用）" }
        return "系统默认"
    }
}
