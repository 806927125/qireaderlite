import SwiftUI
import UIKit

// =============================================================================
// ⭐⭐⭐⭐⭐ **全局主题：自定义壁纸 + 强调色**（2026-12-05 用户：「app 的全局主题功能开发一下」）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么要有 `revision`**：
//   `Theme.accent` 是【静态读 UserDefaults】的 ⇒ SwiftUI **不会**因为 UserDefaults 变了就重画。
//   ⇒ 所以改动时把 `revision` +1 ⇒ RootView 用 `.id(revision)` 把整棵树重画一次 ⇒ 全 App 立刻换肤 ⭐⭐⭐
//   ⚠️ 但**不能**在用户拖色盘时每一下都重画（会把设置页自己重建掉 ⇒ 色盘被关）
//   ⇒ 设置页只更新 `@Published`（预览实时变），**离开页面时**再 bump ⭐⭐⭐
// =============================================================================

enum AppThemeKeys {
    /// 强调色（Int = 0xRRGGBB；0 = 用默认的青）
    static let accent = "appTheme.accent"
}

extension UIColor {
    /// 0xRRGGBB
    convenience init(appHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

@MainActor
final class AppThemeStore: ObservableObject {
    static let shared = AppThemeStore()

    /// 改动版本号：RootView 用 `.id(revision)` 整棵重画
    @Published private(set) var revision = 0
    @Published private(set) var wallpaper: UIImage?
    @Published private(set) var accentHex: UInt32 = 0

    private static var wallpaperURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "app-wallpaper.jpg")
    }

    private init() {
        accentHex = UInt32(truncatingIfNeeded: UserDefaults.standard.integer(forKey: AppThemeKeys.accent))
        wallpaper = Self.loadWallpaper()
    }

    var accentColor: Color {
        accentHex == 0 ? Terminal.cyan : Color(uiColor: UIColor(appHex: accentHex))
    }

    // MARK: - 壁纸

    private static func loadWallpaper() -> UIImage? {
        guard let data = try? Data(contentsOf: wallpaperURL) else { return nil }
        return UIImage(data: data)
    }

    /// 存壁纸（长边压到 1600，JPEG 0.85）
    func setWallpaper(_ image: UIImage?) {
        if let image {
            let maxSide: CGFloat = 1600
            let scale = min(1, maxSide / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            if let data = resized.jpegData(compressionQuality: 0.85) {
                try? FileManager.default.createDirectory(
                    at: Self.wallpaperURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: Self.wallpaperURL, options: .atomic)
            }
        } else {
            try? FileManager.default.removeItem(at: Self.wallpaperURL)
        }
        wallpaper = image == nil ? nil : Self.loadWallpaper()
    }

    // MARK: - 强调色

    func setAccent(_ color: Color) {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
        let hex = (UInt32(r * 255) << 16) | (UInt32(g * 255) << 8) | UInt32(b * 255)
        accentHex = hex
        UserDefaults.standard.set(Int(hex), forKey: AppThemeKeys.accent)
    }

    func resetAccent() {
        accentHex = 0
        UserDefaults.standard.removeObject(forKey: AppThemeKeys.accent)
    }

    /// 全部恢复默认
    func resetAll() {
        try? FileManager.default.removeItem(at: Self.wallpaperURL)
        wallpaper = nil
        resetAccent()
    }

    /// 让全 App 重画一次（离开设置页时调）⭐⭐⭐
    func bump() { revision += 1 }
}
