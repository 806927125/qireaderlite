import SwiftUI
import PhotosUI

// =============================================================================
// ⭐⭐⭐⭐⭐ **全局主题设置页**（2026-12-05 用户：「app 的全局主题功能开发一下」）⭐⭐⭐⭐⭐
//
// · **壁纸**：从相册选一张（长边压到 1600 存 App Support）⇒ 全 App 的页面底换成它
// · **强调色**：色盘随便调 ⇒ `Theme.accent`（按钮 / 选中 / 进度 / 图标那一套）全 App 跟着变
// · 两者都能单独恢复默认；也能一键全部恢复
//
// ⚠️ **为什么不在拖色盘时立刻重画全 App**：
//   整棵重画会把**当前这个设置页也重建掉** ⇒ 色盘被关掉 ⇒ 没法调。
//   ⇒ 这里只更新 `@Published`（预览实时变），**离开页面时**再 `bump()` 让全 App 重画 ⭐⭐⭐
// =============================================================================
struct AppThemeScreen: View {
    @ObservedObject private var theme = AppThemeStore.shared
    @State private var pickerItem: PhotosPickerItem?
    @State private var accent = Color.cyan
    @State private var loaded = false

    var body: some View {
        SettingsScreenScaffold(title: "全局主题",
                               subtitle: "壁纸与强调色，全 App 生效") {
            VStack(spacing: 14) {
                preview

                // ── 壁纸 ──
                VStack(spacing: 0) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        SettingsRow(icon: "photo", title: "壁纸",
                                    subtitle: theme.wallpaper == nil ? "默认（星澜终端）" : "已自定义")
                    }
                    .buttonStyle(.plain)
                    divider
                    Button { theme.setWallpaper(nil) } label: {
                        SettingsRow(icon: "arrow.counterclockwise", title: "恢复默认壁纸", subtitle: "")
                    }
                    .buttonStyle(.plain)
                    .disabled(theme.wallpaper == nil)
                    .opacity(theme.wallpaper == nil ? 0.45 : 1)
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)

                // ── 内置壁纸（一点就换，不用进相册）──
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

                // ── 强调色 ──
                VStack(spacing: 0) {
                    ColorPicker(selection: $accent, supportsOpacity: false) {
                        SettingsRow(icon: "paintpalette", title: "强调色",
                                    subtitle: theme.accentHex == 0 ? "默认（青）" : "已自定义")
                    }
                    divider
                    Button { theme.resetAccent() } label: {
                        SettingsRow(icon: "arrow.counterclockwise", title: "恢复默认强调色", subtitle: "")
                    }
                    .buttonStyle(.plain)
                    .disabled(theme.accentHex == 0)
                    .opacity(theme.accentHex == 0 ? 0.45 : 1)
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)

                Button { theme.resetAll() } label: {
                    SettingsRow(icon: "trash", title: "全部恢复默认", subtitle: "")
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
        // ⭐⭐⭐ 离开页面 ⇒ 让全 App 重画一次（延迟一点，避开 pop 动画）⭐⭐⭐
        .onDisappear {
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                theme.bump()
            }
        }
    }

    /// 实时预览：壁纸 + 强调色（跟着 @Published 变）
    private var preview: some View {
        ZStack {
            if let wp = theme.wallpaper {
                Image(uiImage: wp).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Terminal.pageTop, Terminal.pageBottom],
                               startPoint: .top, endPoint: .bottom)
            }
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Circle().fill(theme.accentColor).frame(width: 26, height: 26)
                    Text("强调色").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("预览").font(.system(size: 12)).foregroundStyle(Theme.sub)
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
