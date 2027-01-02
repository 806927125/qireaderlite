import Foundation
import UIKit
import ChaiyueReader

// =============================================================================
// ⭐⭐⭐⭐⭐ **栖阅主题包（.qitheme）导入 + 应用**（build 1093 · 用户：「你看人家主题做的」）⭐⭐⭐⭐⭐
//
//   包里能用的东西 ⇒ 映射进我们的「全局主题」：
//     · manifest.name            → 当前主题名
//     · accentColorHex           → 强调色（立刻全 App）
//     · backgroundImageFile      → 壁纸
//     · backgroundImageOpacity / darkBackgroundImageOpacity → 浅/深两档遮罩
//     · fontFiles[0]             → 导入 FontStore + 设为当前阅读字体（reader.customFont）
//     · tabIcons（bookshelf/explore/search/settings）→ 底部 Tab 图标
//   暂不映射（栖阅 App 结构专属）：文字色 / 阅读工具栏图标 / 开屏图 / 光晕 / 透明模式
// =============================================================================

@MainActor
enum QiThemeImporter {
    struct Summary: Equatable {
        let name: String
        let accentHex: UInt32?
        let hasWallpaper: Bool
        let hasMask: Bool
        let fontName: String?
        let tabIcons: [String]
        let hasSplash: Bool

        /// Toast 用的「应用了什么」
        var appliedText: String {
            var parts: [String] = []
            if hasWallpaper { parts.append("背景图") }
            if accentHex != nil { parts.append("强调色") }
            if hasMask { parts.append("遮罩") }
            if let fontName { parts.append("字体「\(fontName)」") }
            if !tabIcons.isEmpty { parts.append("\(tabIcons.count) 个 Tab 图标") }
            return parts.isEmpty ? "主题名" : parts.joined(separator: " · ")
        }
    }

    enum ImportError: LocalizedError {
        case notZip
        case noManifest

        var errorDescription: String? {
            switch self {
            case .notZip: return "这不是一个有效的 .qitheme 主题包（应该是个 zip）"
            case .noManifest: return "主题包里没找到 manifest.json，或清单解析不了"
            }
        }
    }

    /// 解析 .qitheme（zip）并应用（失败抛 ImportError，调用方 Toast 人话）
    static func apply(data: Data, fileName: String) async throws -> Summary {
        guard let entries = QiThemeArchive.entries(from: data), !entries.isEmpty else {
            throw ImportError.notZip
        }
        var byPath: [String: Data] = [:]
        for e in entries { byPath[e.path] = e.data }
        let paths = entries.map(\.path)
        guard let mPath = QiThemeManifestParser.entryPath("manifest.json", in: paths),
              let mData = byPath[mPath],
              let manifest = QiThemeManifestParser.parse(mData) else {
            throw ImportError.noManifest
        }

        let store = AppThemeStore.shared

        // ① 背景图 + 遮罩（浅/深按透明度各算一档）
        var hasWallpaper = false
        if let bgFile = manifest.backgroundImageFile,
           let p = QiThemeManifestParser.entryPath(bgFile, in: paths),
           let d = byPath[p], let img = UIImage(data: d) {
            store.setWallpaper(img)
            hasWallpaper = true
        }
        let lightMask = QiThemeManifestParser.mask(fromOpacity: manifest.backgroundOpacity)
        let darkMask = QiThemeManifestParser.mask(fromOpacity: manifest.darkBackgroundOpacity)
        var hasMask = false
        if lightMask != nil || darkMask != nil {
            store.setThemedWallpaperMask(light: lightMask ?? store.wallpaperMask, dark: darkMask)
            hasMask = true
        }

        // ② 强调色
        if let hex = manifest.accentHex {
            store.setAccentHex(hex)
        }

        // ③ 主题名
        store.setImportedThemeName(manifest.name)

        // ④ 字体（包里第一个字体文件）→ 导入 FontStore + 设为当前阅读字体
        var fontName: String? = nil
        if let f = manifest.fontFiles.first,
           let p = QiThemeManifestParser.entryPath(f, in: paths), let d = byPath[p] {
            let ext = (f as NSString).pathExtension.lowercased()
            let tmp = FileManager.default.temporaryDirectory
                .appending(path: "qi-theme-font-\(UUID().uuidString).\(ext.isEmpty ? "ttf" : ext)")
            if (try? d.write(to: tmp, options: .atomic)) != nil {
                if let added = try? await FontStore.shared.importFiles([tmp]), let first = added.first {
                    UserDefaults.standard.set(first.id, forKey: "reader.customFont")
                    fontName = first.name
                }
                try? FileManager.default.removeItem(at: tmp)
            }
        }

        // ⑤ Tab 图标（bookshelf/explore/search/settings）—— 换主题先清旧的再写新的
        store.clearTabIcons()
        var tabIcons: [String] = []
        for pair in QiThemeManifestParser.tabKeyMap {
            guard let file = manifest.tabIconFiles[pair.theirs],
                  let p = QiThemeManifestParser.entryPath(file, in: paths),
                  let d = byPath[p], store.setTabIcon(pair.ours, data: d) else { continue }
            tabIcons.append(pair.ours)
        }

        // 让全 App 重画一次（强调色是静态读 UserDefaults 的）
        store.bump()

        return Summary(name: manifest.name, accentHex: manifest.accentHex,
                       hasWallpaper: hasWallpaper, hasMask: hasMask,
                       fontName: fontName, tabIcons: tabIcons,
                       hasSplash: !manifest.splashImageFiles.isEmpty)
    }
}
