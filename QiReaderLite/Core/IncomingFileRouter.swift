import Foundation
import UIKit
import ChaiyueReader

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **从「文件 App / 分享」送进来的文件，按类型分流** ⭐⭐⭐⭐⭐
//
//  2026-12-06 用户：「文件管理的文件导不进去」
//
//  ⚠️ 以前 onOpenURL **不管什么文件都当书源 JSON 解析**
//    ⇒ 主题包 / 图片送进来 ⇒ 只会报「不是合法的书源 JSON」⇒ 用户以为导不进去 ⭐⭐⭐
//    ⇒ 现在按扩展名分流：主题包 → 主题仓；图片 → 壁纸；其余 → 书源 ⭐
//
//  ⚠️ 以前 Info.plist 只声明了 public.json / public.plain-text
//    ⇒ 「文件」App 里点 .chaiyuetheme / 图片 ⇒ 打开方式里**根本没有轻阅**
//    ⇒ 现在补了主题包（自己导出的 UTI）+ 图片 + html/css ⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

@MainActor
enum IncomingFileRouter {

    /// 图片扩展名（走「设为壁纸」）
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "bmp", "tiff", "tif"
    ]

    /// 主题包扩展名（走主题仓导入）
    private static let themeExtensions: Set<String> = ["chaiyuetheme", "zip"]

    /// ⭐ build 1093：栖阅主题包（.qitheme）—— 走「全局主题」导入（背景/强调色/遮罩/字体/Tab 图标）
    private static let qiThemeExtensions: Set<String> = ["qitheme"]

    /// ⭐⭐⭐ 本地书扩展名（2026-12-16 本地导入）：TXT/EPUB ⇒ 拷进沙盒解析入书架 ⭐⭐⭐
    private static let bookExtensions: Set<String> = ["txt", "epub"]

    static func handle(_ url: URL, sources: SourceStore, library: LibraryStore) {
        let ext = url.pathExtension.lowercased()
        engineLog("[文件打开] \(url.lastPathComponent)")

        // ⚠️ 安全作用域要**整个处理过程**都开着
        //   （SourceFileImport 内部还会再开一次 ⇒ 引用计数，不冲突）
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        if qiThemeExtensions.contains(ext) {
            importQiTheme(url)
        } else if themeExtensions.contains(ext) {
            importThemePackage(url)
        } else if imageExtensions.contains(ext) {
            setWallpaper(url)
        } else if bookExtensions.contains(ext) {
            // ⭐⭐⭐ 本地书（2026-12-16）：以前 txt 会掉进书源解析 ⇒ 报「不是合法书源 JSON」⭐⭐⭐
            LocalBooksBridge.importFile(url, into: library)
        } else {
            importBookSources(url, into: sources)
        }
    }

    /// ⭐ build 1093：栖阅 .qitheme 主题包 ⇒ 全局主题（背景/强调色/遮罩/字体/Tab 图标）
    private static func importQiTheme(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            Toast.show("主题包读不出来：\(url.lastPathComponent)")
            return
        }
        Task {
            do {
                let sum = try await QiThemeImporter.apply(data: data, fileName: url.lastPathComponent)
                Toast.show("已应用主题「\(sum.name)」：\(sum.appliedText)")
            } catch {
                Toast.show("主题包导入失败：\(error.localizedDescription)")
            }
        }
    }

    private static func importThemePackage(_ url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let theme = try ChaiyueThemeEditor.importData(data, fileName: url.lastPathComponent)
            Toast.show("已导入主题「\(theme.name)」")
        } catch {
            Toast.show("主题包导入失败：\(error.localizedDescription)")
        }
    }

    private static func setWallpaper(_ url: URL) {
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
            Toast.show("这张图读不出来：\(url.lastPathComponent)")
            return
        }
        AppThemeStore.shared.setWallpaper(img)
        Toast.show("已设为壁纸：\(url.lastPathComponent)")
    }

    private static func importBookSources(_ url: URL, into sources: SourceStore) {
        do {
            let st = try SourceFileImport.importFile(url, into: sources)
            // ⭐⭐⭐ **说清「新增/更新/未变」**（旧版只报新增个数 ⇒ 更新时显示 0）⭐⭐⭐
            Toast.show("从文件导入完成：\(st.summary)")
        } catch {
            Toast.show("导入失败：\(error.localizedDescription)")
        }
    }
}
