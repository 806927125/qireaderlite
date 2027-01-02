import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **栖阅主题包（.qitheme）清单解析**（build 1093 · 用户：「你看人家主题做的」）⭐⭐⭐⭐⭐
//
//   .qitheme 本质是 zip：<根目录>/manifest.json + backgrounds/ + fonts/ + icons/ + covers/
//   我们能映射进「全局主题」的字段：
//     · name                    → 当前主题名（全局主题页显示）
//     · accentColorHex          → 强调色
//     · defaultBackground.backgroundImageFile → 壁纸
//     · backgroundImageOpacity / darkBackgroundImageOpacity → 壁纸遮罩（浅/深各一档）
//     · fontFiles               → 阅读字体（导入 FontStore 并设成当前字体）
//     · tabIcons                → 底部 Tab 图标（bookshelf/explore/search/settings）
//   暂不映射（属于栖阅 App 结构专属）：文字色 / 阅读工具栏图标 / 开屏图 / 光晕 / 透明模式
//
//   ⚠️ 纯 Foundation（不 import UIKit / Compression）⇒ 沙盒 swiftc 真编真跑（门禁探针）
// =============================================================================

/// 一份 .qitheme 里我们能用的字段
struct QiThemeManifest: Equatable {
    let name: String
    let accentHex: UInt32?
    let backgroundImageFile: String?
    /// 浅色档背景图透明度（0...1；栖阅里 1 = 完全显示图）
    let backgroundOpacity: Double?
    /// 深色档背景图透明度（0...1）
    let darkBackgroundOpacity: Double?
    let fontFiles: [String]
    let splashImageFiles: [String]
    /// 底部 Tab 图标：键 = 栖阅的 tab 名（bookshelf / explore / search / settings …）→ 包内路径
    let tabIconFiles: [String: String]
    /// 阅读工具栏图标：键 = chapterList / search / settings / speech → 包内路径
    let readerToolbarIconFiles: [String: String]
}

enum QiThemeManifestParser {
    /// 遮罩范围上限（与 AppThemeStore.maskRange 同一口径：0...0.9）
    static let maxMask: Double = 0.9
    /// 默认遮罩（与 AppThemeStore 默认 0.28 一致）
    static let defaultMask: Double = 0.28

    /// 我们映射的 4 个 Tab：本地键（= AppThemeStore.tabIcon key）→ 栖阅包里的键
    ///   （短剧在栖阅包里没有对应图标 ⇒ 保留系统图标）
    static let tabKeyMap: [(ours: String, theirs: String)] = [
        ("bookshelf", "bookshelf"),   // 终端
        ("explore", "explore"),       // 发现
        ("search", "search"),         // 搜索
        ("settings", "settings"),     // 设置
    ]

    /// 解析 manifest.json（解析不了 / 不像主题包 ⇒ nil）
    static func parse(_ data: Data) -> QiThemeManifest? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return parse(obj)
    }

    static func parse(_ obj: [String: Any]) -> QiThemeManifest? {
        let name = (obj["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let id = (obj["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // 必须有名字或 id 之一 ⇒ 别把随便一个 json 当主题包
        guard !name.isEmpty || !id.isEmpty else { return nil }

        let bg = obj["defaultBackground"] as? [String: Any] ?? [:]
        let bgFile = (bg["backgroundImageFile"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let fontFiles = (obj["fontFiles"] as? [String] ?? []).filter { !$0.isEmpty }
        let splashFiles = (obj["splashImageFiles"] as? [String] ?? []).filter { !$0.isEmpty }
        let tabIcons = iconMap(obj["tabIcons"])
        let toolbarIcons = iconMap(obj["readerToolbarIcons"])

        return QiThemeManifest(
            name: name.isEmpty ? id : name,
            accentHex: parseHex(obj["accentColorHex"] as? String),
            backgroundImageFile: bgFile,
            backgroundOpacity: number(bg["backgroundImageOpacity"]),
            darkBackgroundOpacity: number(bg["darkBackgroundImageOpacity"]),
            fontFiles: fontFiles,
            splashImageFiles: splashFiles,
            tabIconFiles: tabIcons,
            readerToolbarIconFiles: toolbarIcons
        )
    }

    /// "97312C" / "#97312C" / "0x97312C" → 0x97312C
    static func parseHex(_ raw: String?) -> UInt32? {
        guard let raw else { return nil }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.hasPrefix("0x") || s.hasPrefix("0X") { s.removeFirst(2) }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return v
    }

    /// 栖阅的「背景图透明度」⇒ 我们的「壁纸遮罩」（我们是在图上盖一层纸色：越不透明越盖住图）
    ///   0.85 → 0.15（剑来浅色）；0.095 → 0.9（截到上限）
    static func mask(fromOpacity opacity: Double?) -> Double? {
        guard let o = opacity, o.isFinite else { return nil }
        return clampMask(1 - o)
    }

    static func clampMask(_ v: Double) -> Double {
        min(maxMask, max(0, v))
    }

    /// 按包内路径找文件（zip 里可能套了一层根目录 ⇒ 后缀匹配；取路径最短的那个）
    static func entryPath(_ wanted: String, in paths: [String]) -> String? {
        let w = wanted.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !w.isEmpty else { return nil }
        if let exact = paths.filter({ $0 == w || $0.hasSuffix("/" + w) }).min(by: { $0.count < $1.count }) {
            return exact
        }
        return nil
    }

    // MARK: - 私有

    /// tabIcons / readerToolbarIcons：{"bookshelf":{"imageFileName":"icons/x.png","type":"custom"}}
    private static func iconMap(_ any: Any?) -> [String: String] {
        guard let dict = any as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in dict {
            guard let d = v as? [String: Any] else { continue }
            // 只认自定义图（type = custom）；SF Symbol 名（type = symbol）我们这边没有对应表
            if let t = d["type"] as? String, t.lowercased() != "custom" { continue }
            if let f = d["imageFileName"] as? String, !f.isEmpty { out[k] = f }
        }
        return out
    }

    private static func number(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        return nil
    }
}
