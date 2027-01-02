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
    /// ⭐ build 1092：壁纸遮罩强度（Double 0...0.7；没存过 ⇒ 0.28 = 旧版写死值）
    static let wallpaperMask = "appTheme.wallpaperMask"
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
    /// ⭐ build 1092：**壁纸遮罩强度**（壁纸上的压暗/提亮层；0 = 完全透出壁纸，0.7 = 很实）
    ///   以前写死 0.28 ⇒ 壁纸花一点字就看不清 / 纯色壁纸又被压得发灰 ⇒ 现在用户自己调
    @Published private(set) var wallpaperMask: Double = 0.28

    /// 遮罩可调范围（再高壁纸就看不见了）
    static let maskRange: ClosedRange<Double> = 0...0.7

    private static var wallpaperURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "app-wallpaper.jpg")
    }

    private init() {
        accentHex = UInt32(truncatingIfNeeded: UserDefaults.standard.integer(forKey: AppThemeKeys.accent))
        if UserDefaults.standard.object(forKey: AppThemeKeys.wallpaperMask) != nil {
            wallpaperMask = min(Self.maskRange.upperBound,
                                max(Self.maskRange.lowerBound,
                                    UserDefaults.standard.double(forKey: AppThemeKeys.wallpaperMask)))
        }
        wallpaper = Self.loadWallpaper()
    }

    /// 当前生效的强调色 hex（没改过 ⇒ 默认青 0x7DD3FC；给预设色板做高亮用）
    var currentAccentHex: UInt32 { accentHex == 0 ? 0x7DD3FC : accentHex }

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
        setAccentHex(hex)
    }

    /// ⭐ build 1092：预设色板直接给 hex（不用过系统色盘）
    func setAccentHex(_ hex: UInt32) {
        accentHex = hex
        UserDefaults.standard.set(Int(hex), forKey: AppThemeKeys.accent)
    }

    func resetAccent() {
        accentHex = 0
        UserDefaults.standard.removeObject(forKey: AppThemeKeys.accent)
    }

    // MARK: - ⭐ build 1092：壁纸遮罩强度

    /// 设遮罩（自动夹到 maskRange；立刻生效 —— PageBackdrop 盯着 @Published）
    func setWallpaperMask(_ v: Double) {
        let c = min(Self.maskRange.upperBound, max(Self.maskRange.lowerBound, v))
        wallpaperMask = c
        UserDefaults.standard.set(c, forKey: AppThemeKeys.wallpaperMask)
    }

    func resetWallpaperMask() {
        setWallpaperMask(0.28)
        UserDefaults.standard.removeObject(forKey: AppThemeKeys.wallpaperMask)
    }

    /// 全部恢复默认
    func resetAll() {
        try? FileManager.default.removeItem(at: Self.wallpaperURL)
        wallpaper = nil
        resetAccent()
        resetWallpaperMask()
    }

    /// 让全 App 重画一次（离开设置页时调）⭐⭐⭐
    func bump() { revision += 1 }

    // MARK: - 内置壁纸（不用相册也能换）⭐⭐⭐

    /// 一套内置壁纸（渐变）——「更换壁纸」不用进相册也能立刻换 ⭐⭐⭐
    struct BuiltinWallpaper: Identifiable, Hashable {
        public let id: String
        public let name: String
        public let top: UInt32
        public let bottom: UInt32
    }

    /// ⭐ build 1092：**内置壁纸 5 → 10 套**（浅色 / 深色都有，纯色也能当壁纸）
    static let builtins: [BuiltinWallpaper] = [
        BuiltinWallpaper(id: "dawn", name: "青蓝晨雾", top: 0xDAE5F6, bottom: 0xF2F6FB),
        BuiltinWallpaper(id: "paper", name: "暖纸", top: 0xF7F1E3, bottom: 0xEADFC8),
        BuiltinWallpaper(id: "sky", name: "晴空", top: 0xBFDBFE, bottom: 0xEFF6FF),
        BuiltinWallpaper(id: "sakura", name: "樱粉", top: 0xFBCFE8, bottom: 0xFDF2F8),
        BuiltinWallpaper(id: "amber", name: "琥珀", top: 0xFDE68A, bottom: 0xFFF7ED),
        BuiltinWallpaper(id: "dusk", name: "暮色紫", top: 0x2B1B4A, bottom: 0x6B3FA0),
        BuiltinWallpaper(id: "forest", name: "墨绿", top: 0x0F2A24, bottom: 0x1F4A3F),
        BuiltinWallpaper(id: "night", name: "深空", top: 0x070912, bottom: 0x1D1E2E),
        BuiltinWallpaper(id: "ink", name: "墨夜", top: 0x0B1220, bottom: 0x1E293B),
        BuiltinWallpaper(id: "graphite", name: "石墨", top: 0x111827, bottom: 0x374151),
    ]

    /// ⭐ build 1092：**预设强调色**（一点就换，不用翻系统色盘）
    struct AccentPreset: Identifiable, Hashable {
        public let id: String
        public let name: String
        public let hex: UInt32
    }

    static let accentPresets: [AccentPreset] = [
        AccentPreset(id: "cyan", name: "星澜青", hex: 0x7DD3FC),
        AccentPreset(id: "blue", name: "天蓝", hex: 0x60A5FA),
        AccentPreset(id: "indigo", name: "靛蓝", hex: 0x818CF8),
        AccentPreset(id: "violet", name: "星紫", hex: 0xC084FC),
        AccentPreset(id: "pink", name: "樱粉", hex: 0xF0ABFC),
        AccentPreset(id: "rose", name: "玫瑰", hex: 0xFB7185),
        AccentPreset(id: "amber", name: "琥珀", hex: 0xFBBF24),
        AccentPreset(id: "mint", name: "薄荷", hex: 0x5AE0B4),
        AccentPreset(id: "green", name: "松绿", hex: 0x34D399),
        AccentPreset(id: "graphite", name: "石墨", hex: 0x94A3B8),
    ]

    /// 把一套内置壁纸画成图（1200×2600，够任何机型铺满）
    static func render(_ w: BuiltinWallpaper) -> UIImage {
        let size = CGSize(width: 1200, height: 2600)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let colors = [UIColor(appHex: w.top).cgColor, UIColor(appHex: w.bottom).cgColor] as CFArray
            if let space = CGColorSpace(name: CGColorSpace.sRGB),
               let g = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero,
                                                 end: CGPoint(x: 0, y: size.height), options: [])
            }
        }
    }

    func setBuiltin(_ w: BuiltinWallpaper) { setWallpaper(Self.render(w)) }
}
