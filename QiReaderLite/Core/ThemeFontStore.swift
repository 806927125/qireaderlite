import Foundation

// ⭐⭐⭐ 主题字体商店（build 1045 · 2026-12-27「全做」清单 P2 余项）⭐⭐⭐
//
// 说明：没有后端服务器 ⇒ 这个「商店」不是真的联网买货，是**把 App 自带的主题 / 字体摆成商店那样**：
//   · 10 套主题卡片（预览色块 + 一句人话介绍 + 标签），点一下换到当前槽（浅色档 / 深色档）
//   · 3 款内置字体（带预览字 + 介绍），更多字体去设置 → 字体 导入 ttf/otf
//
// 纯 Foundation（只存目录数据 + 搜索）⇒ 沙盒能真编真测

struct StoreThemeEntry: Hashable, Identifiable {
    let id: String      // 与阅读器主题 id 一致（xuan / qing / xing / zhu / paper / white / green / mist / dusk / night）
    let name: String
    let blurb: String
    let tag: String
    let isDark: Bool
}

struct StoreFontEntry: Hashable, Identifiable {
    let id: Int         // 与 ReaderFontChoice 的 rawValue 一致（0 宋体 / 1 苹方 / 2 楷体）
    let name: String
    let blurb: String
    let postScript: String
}

enum ThemeFontStore {
    static let previewText = "书山有路勤为径，学海无涯苦作舟。"
    static let previewChar = "永"

    static let themes: [StoreThemeEntry] = [
        StoreThemeEntry(id: "xuan", name: "宣纸", blurb: "米黄纸色 + 墨字，白天看长文不刺眼", tag: "经典", isDark: false),
        StoreThemeEntry(id: "qing", name: "晴窗", blurb: "冷白透亮，像窗边的天光", tag: "清透", isDark: false),
        StoreThemeEntry(id: "paper", name: "纸张", blurb: "带纸纹的旧书页感", tag: "纸感", isDark: false),
        StoreThemeEntry(id: "white", name: "素白", blurb: "极简白底黑字，对比干净", tag: "极简", isDark: false),
        StoreThemeEntry(id: "green", name: "豆绿", blurb: "淡绿底 + 纸纹，护眼首选", tag: "护眼", isDark: false),
        StoreThemeEntry(id: "mist", name: "雾灰", blurb: "灰调低饱和，长时间看不累", tag: "柔和", isDark: false),
        StoreThemeEntry(id: "xing", name: "星夜", blurb: "深蓝夜空 + 冷灰字", tag: "夜间", isDark: true),
        StoreThemeEntry(id: "zhu", name: "烛灯", blurb: "暖褐灯光 + 米黄字", tag: "夜间", isDark: true),
        StoreThemeEntry(id: "dusk", name: "暮色", blurb: "黄昏暖灰，夜间不刺眼", tag: "夜间", isDark: true),
        StoreThemeEntry(id: "night", name: "夜间", blurb: "纯黑省电，字色压暗", tag: "夜间", isDark: true),
    ]

    static let fonts: [StoreFontEntry] = [
        StoreFontEntry(id: 0, name: "宋体", blurb: "衬线正文字体，最适合长篇小说", postScript: "Songti SC"),
        StoreFontEntry(id: 1, name: "苹方", blurb: "系统无衬线，清晰利落", postScript: ""),
        StoreFontEntry(id: 2, name: "楷体", blurb: "手写感，读古风/诗词舒服", postScript: "Kaiti SC"),
    ]

    static func theme(_ id: String) -> StoreThemeEntry? { themes.first { $0.id == id } }

    static func font(_ id: Int) -> StoreFontEntry? { fonts.first { $0.id == id } }

    /// 搜主题（名字 / 介绍 / 标签）
    static func searchThemes(_ keyword: String, in list: [StoreThemeEntry]? = nil) -> [StoreThemeEntry] {
        let all = list ?? themes
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(q) || $0.blurb.lowercased().contains(q) || $0.tag.lowercased().contains(q)
        }
    }

    /// 当前这一槽（浅/深）用的是哪个主题（自定义主题盖过内置）
    static func currentThemeID(slotIsLight: Bool, light: String, dark: String, custom: String) -> String {
        if !custom.isEmpty { return custom }
        return slotIsLight ? light : dark
    }

    /// 这套主题是不是当前在用的（给卡片上的对勾）
    static func isCurrent(_ id: String, slotIsLight: Bool, light: String, dark: String, custom: String) -> Bool {
        currentThemeID(slotIsLight: slotIsLight, light: light, dark: dark, custom: custom) == id
    }

    /// 主题卡片上显示的颜色一句说明：「浅色 · 白天」「深色 · 夜间」
    static func slotHint(for entry: StoreThemeEntry) -> String { entry.isDark ? "深色 · 夜间用" : "浅色 · 白天用" }
}
