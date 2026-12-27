import Foundation

// ⭐⭐⭐ 剪贴板识别（build 1046 · 2026-12-27「全做」清单 P4 第 4 项）⭐⭐⭐
//
// 回 App 时看一眼剪贴板：是书源 JSON / 配置分享码 / 进度码 ⇒ 弹窗问要不要导入
//   · 只认这四类，普通文本不打扰
//   · 「要不要弹窗」由 prompt(_:) 决定（普通链接只认不发弹窗）
//
// ⚠️ 分享扩展（Share Extension）要单独建 target ⇒ 本轮没做，写在这里不装
// 纯 Foundation ⇒ 沙盒能真编真测

enum ClipboardKind: String {
    case sourceJSON, shareCode, progressCode, bookLink, none
}

enum ClipboardDetect {
    static func detect(_ text: String) -> ClipboardKind {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .none }
        if t.hasPrefix(ShareCode.prefix) { return .shareCode }
        if t.hasPrefix(ProgressCode.prefix) { return .progressCode }
        if t.hasPrefix("{") || t.hasPrefix("[") {
            if t.contains("\"bookSourceUrl\"") && t.contains("{") { return .sourceJSON }
        }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return .bookLink }
        return .none
    }

    /// 弹窗文案（nil = 不弹窗：普通文本 / 普通链接）
    static func prompt(_ kind: ClipboardKind) -> String? {
        switch kind {
        case .shareCode: return "剪贴板里有一条配置分享码，要导入吗？"
        case .progressCode: return "剪贴板里有一条阅读进度码，要导入吗？"
        case .sourceJSON: return "剪贴板里有一份书源 JSON，要导入吗？"
        case .bookLink, .none: return nil
        }
    }

    static func isHandled(_ kind: ClipboardKind) -> Bool { prompt(kind) != nil }
}
