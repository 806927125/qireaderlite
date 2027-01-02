import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// =============================================================================
// ⭐⭐⭐⭐⭐ **全局主题设置页**（2026-12-05 用户：「app 的全局主题功能开发一下」）⭐⭐⭐⭐⭐
//
// · **壁纸**：**从相册选** / **从文件选**（自己想要的图片）+ 5 套内置壁纸（一点就换）
// · **强调色**：色盘随便调 ⇒ `Theme.accent` 全 App 跟着变
// · 两者都能单独恢复默认；也能一键全部恢复
//
// ⚠️⚠️⚠️ **2026-12-06 真机实证的大坑**：
//   `SettingsRow` 自己就是个 `Button` ⇒ 塞进 `PhotosPicker` / `ColorPicker` / 外层 `Button` 的 label 里
//   ⇒ **内层按钮把点按吃掉** ⇒ 选壁纸没反应、色盘点不开、恢复默认点了没反应 ⭐⭐⭐
//   ⇒ 这里一律用**不可点**的 `SettingsRowLabel` ⭐⭐⭐
//
// ⚠️ **为什么不在拖色盘时立刻重画全 App**：
//   整棵重画会把**当前这个设置页也重建掉** ⇒ 色盘被关掉。
//   ⇒ 壁纸是 `@Published` ⇒ `PageBackdrop` 盯得住 ⇒ **立刻生效**；
//     强调色是静态读 UserDefaults ⇒ **离开页面时** `bump()` 让全 App 重画 ⭐⭐⭐
// =============================================================================
struct AppThemeScreen: View {
    @ObservedObject private var theme = AppThemeStore.shared
    @State private var pickerItem: PhotosPickerItem?
    @State private var accent = Color.cyan
    @State private var loaded = false
    /// ⭐ build 1093：正在导入栖阅 .qitheme 主题包
    @State private var importingQiTheme = false

    var body: some View {
        SettingsScreenScaffold(title: "全局主题",
                               subtitle: "壁纸 · 遮罩 · 强调色，全 App 生效") {
            VStack(spacing: 14) {
                preview

                // ── 栖阅主题包（.qitheme）──
                // ⭐ build 1093（用户：「你看人家主题做的」）：导入栖阅 .qitheme ⇒
                //   自动应用 背景图 / 强调色 / 遮罩 / 字体 / Tab 图标 / 主题名
                VStack(spacing: 0) {
                    if !theme.importedThemeName.isEmpty {
                        SettingsRowLabel(icon: "shippingbox", title: "当前主题包",
                                         subtitle: theme.importedThemeName, tint: Theme.tagGreen)
                        divider
                    }
                    Button { pickQiTheme() } label: {
                        SettingsRowLabel(icon: "square.and.arrow.down",
                                         title: importingQiTheme ? "正在应用主题包…" : "导入栖阅主题包",
                                         subtitle: ".qitheme（背景 · 强调色 · 遮罩 · 字体 · Tab 图标）",
                                         tint: Theme.tagBlue)
                    }
                    .buttonStyle(.plain)
                    .disabled(importingQiTheme)
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)

                // ── 壁纸：自己的图片 ──
                VStack(spacing: 0) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        SettingsRowLabel(icon: "photo.on.rectangle", title: "从相册选图片",
                                         subtitle: theme.wallpaper == nil ? "当前：默认（星澜终端）" : "当前：已自定义",
                                         tint: Theme.tagBlue)
                    }
                    divider
                    Button { pickWallpaperFile() } label: {
                        SettingsRowLabel(icon: "folder", title: "从文件选图片",
                                         subtitle: "相册选不到？走文件选择器", tint: Theme.tagBlue)
                    }
                    .buttonStyle(.plain)
                    divider
                    Button { theme.setWallpaper(nil) } label: {
                        SettingsRowLabel(icon: "arrow.counterclockwise", title: "恢复默认壁纸",
                                         subtitle: "", tint: Theme.tagBlue, dimmed: theme.wallpaper == nil)
                    }
                    .buttonStyle(.plain)
                    .disabled(theme.wallpaper == nil)
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)

                // ── 内置壁纸（一点就换）──
                VStack(alignment: .leading, spacing: 8) {
                    Text("内置壁纸")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.sub)
                        .padding(.horizontal, 4)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(AppThemeStore.builtins) { w in
                                Button { theme.setBuiltin(w) } label: {
                                    VStack(spacing: 6) {
                                        LinearGradient(colors: [Color(uiColor: UIColor(appHex: w.top)),
                                                                Color(uiColor: UIColor(appHex: w.bottom))],
                                                       startPoint: .top, endPoint: .bottom)
                                            .frame(width: 74, height: 110)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .stroke(Theme.line, lineWidth: 1))
                                        Text(w.name)
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.ink)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .glassCard(cornerRadius: 16, strong: true)

                // ── 壁纸遮罩（壁纸上的压暗/提亮层）──
                // ⭐ build 1092：以前写死 0.28 ⇒ 壁纸花看不清 / 纯色又被压灰 ⇒ 现在滑块自己调（立刻生效）
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.tagBlue)
                            .frame(width: 26)
                        Text("壁纸遮罩")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(Int((theme.wallpaperMask * 100).rounded()))%")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.accent)
                    }
                    Slider(value: Binding(get: { theme.wallpaperMask },
                                          set: { theme.setWallpaperMask($0) }),
                           in: AppThemeStore.maskRange, step: 0.02)
                        .tint(Theme.accent)
                    Text("壁纸太花、字看不清 ⇒ 往大调；想更透出壁纸 ⇒ 往小调（拖动立刻生效）")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .glassCard(cornerRadius: 16, strong: true)

                // ── 强调色 ──
                VStack(spacing: 0) {
                    ColorPicker(selection: $accent, supportsOpacity: false) {
                        SettingsRowLabel(icon: "paintpalette", title: "强调色",
                                         subtitle: theme.accentHex == 0 ? "默认（青）" : "已自定义",
                                         tint: Theme.tagPurple)
                    }
                    divider
                    // ⭐ build 1092：**预设强调色**（一点就换，不用翻系统色盘）
                    VStack(alignment: .leading, spacing: 8) {
                        Text("预设强调色")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.sub)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(AppThemeStore.accentPresets) { p in
                                    accentDot(p)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    divider
                    Button { theme.resetAccent() } label: {
                        SettingsRowLabel(icon: "arrow.counterclockwise", title: "恢复默认强调色",
                                         subtitle: "", tint: Theme.tagPurple, dimmed: theme.accentHex == 0)
                    }
                    .buttonStyle(.plain)
                    .disabled(theme.accentHex == 0)
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)

                Button { theme.resetAll() } label: {
                    SettingsRowLabel(icon: "trash", title: "全部恢复默认", subtitle: "", tint: .red)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
            }
        }
        .onAppear {
            guard !loaded else { return }
            accent = theme.accentColor
            loaded = true
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    theme.setWallpaper(img)
                }
                pickerItem = nil
            }
        }
        .onChange(of: accent) { _, new in
            guard loaded else { return }
            theme.setAccent(new)
        }
        // ⭐⭐⭐ 离开页面 ⇒ 让全 App 重画一次（强调色是静态读 UserDefaults 的）⭐⭐⭐
        .onDisappear {
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                theme.bump()
            }
        }
    }

    /// ⭐⭐⭐ 从文件选图片（相册选不到时的另一条路）⭐⭐⭐
    ///   ⇒ 走 UIKit 的文件选择器（SwiftUI 的 .fileImporter 在真机 iPhone 上「点文件没反应」）⭐⭐⭐
    private func pickWallpaperFile() {
        FilePicker.present(types: [.image], onPick: { urls in
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
                Toast.show("这张图读不出来：\(url.lastPathComponent)")
                return
            }
            theme.setWallpaper(img)
        })
    }

    /// ⭐ build 1092：预设强调色圆点（选中的描一圈白边 + 名字高亮）
    private func accentDot(_ p: AppThemeStore.AccentPreset) -> some View {
        let on = theme.currentAccentHex == p.hex
        return Button {
            theme.setAccentHex(p.hex)
            accent = Color(uiColor: UIColor(appHex: p.hex))
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(Color(uiColor: UIColor(appHex: p.hex)))
                        .frame(width: 28, height: 28)
                    if on {
                        Circle()
                            .stroke(Theme.ink.opacity(0.95), lineWidth: 2)
                            .frame(width: 22, height: 22)
                    }
                }
                .frame(width: 32, height: 32)
                .overlay(Circle().stroke(Theme.line, lineWidth: on ? 0 : 1))
                Text(p.name)
                    .font(.system(size: 10))
                    .foregroundStyle(on ? Theme.accent : Theme.sub)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    /// ⭐ build 1093：栖阅 .qitheme 主题包能选的文件类型
    private static var qiThemeTypes: [UTType] {
        [UTType(filenameExtension: "qitheme")].compactMap { $0 } + [.zip]
    }

    /// 选一个 .qitheme 主题包 ⇒ 解析并应用（背景/强调色/遮罩/字体/Tab 图标/主题名）
    private func pickQiTheme() {
        FilePicker.present(types: Self.qiThemeTypes, onPick: { urls in
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                Toast.show("主题包读不出来：\(url.lastPathComponent)")
                return
            }
            importingQiTheme = true
            Task {
                do {
                    let sum = try await QiThemeImporter.apply(data: data, fileName: url.lastPathComponent)
                    importingQiTheme = false
                    Toast.show("已应用主题「\(sum.name)」：\(sum.appliedText)")
                } catch {
                    importingQiTheme = false
                    Toast.show("主题包导入失败：\(error.localizedDescription)")
                }
            }
        })
    }

    /// 实时预览：壁纸 + 遮罩 + 强调色（跟着 @Published 变）
    private var preview: some View {
        ZStack {
            if let wp = theme.wallpaper {
                Image(uiImage: wp).resizable().scaledToFill()
                // ⭐ build 1092：预览也叠上壁纸遮罩 ⇒ 拖滑块立刻看得到
                Terminal.pageBottom.opacity(theme.wallpaperMask)
            } else {
                LinearGradient(colors: [Terminal.pageTop, Terminal.pageBottom],
                               startPoint: .top, endPoint: .bottom)
            }
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Circle().fill(theme.accentColor).frame(width: 26, height: 26)
                    Text("强调色").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(theme.wallpaper == nil ? "默认壁纸" : "我的壁纸")
                        .font(.system(size: 12)).foregroundStyle(Theme.sub)
                }
                Text("背景 + 玻璃卡片 + 强调色")
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                HStack(spacing: 8) {
                    Text("按钮")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(theme.accentColor, in: Capsule())
                    Text("已选")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 14).frame(height: 32)
                        .overlay(Capsule().stroke(theme.accentColor, lineWidth: 1.5))
                }
            }
            .padding(14)
            .glassCard(cornerRadius: 16, strong: true)
            .padding(14)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.ink.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, 36)
    }
}
