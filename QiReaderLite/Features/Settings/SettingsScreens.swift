import SwiftUI
import UIKit
import ChaiyueReader
import UniformTypeIdentifiers

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **App 设置区 = 柴阅的「一页一个独立子页」** ⭐⭐⭐⭐⭐
//
//  柴阅（GPL-3.0 ⇒ 只读当规格）的设置区结构：
//      Screens/Settings/AboutScreen        关于
//                   BackupScreen       备份
//                   CacheScreen        缓存
//                   FontsScreen        字体
//                   ReaderThemesScreen 阅读主题
//                   ReadingSettingsScreen 阅读设置
//                   SpeechSettingsScreen 朗读设置
//  ⇒ **每一项点进去是一个独立子页**，不是一个长列表。
//  ⇒ 轻阅这边照抄这个结构；**没有的能力做成灰态**（轻阅既有约定：
//    摆位不点，不弹「还没接」）。
//
//  ⭐⭐⭐ **被删掉的栖阅面板项都迁到「阅读设置」页**
//  （柴阅的位置：面板只放高频项，细项放 App 设置页）⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

// MARK: - 柴阅的 SettingRow / ToggleRow（轻阅版，配色走轻阅的 Theme）

/// 一行「图标 + 标题 + 副标题 + 右侧值 + chevron」。
struct SettingsRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var tint: Color = Theme.tagBlue
    /// 灰态 = 能力还没接（摆位不点）
    var disabled: Bool = false
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(disabled ? Theme.sub.opacity(0.5) : tint)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15))
                        .foregroundStyle(disabled ? Theme.sub : Theme.ink)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                if let value {
                    Text(value)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.sub)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.sub.opacity(0.6))
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// ⭐⭐⭐⭐⭐ **不可点的那一行**（给 PhotosPicker / ColorPicker / 外层 Button 当 label 用）⭐⭐⭐⭐⭐
///
/// ⚠️⚠️⚠️ **2026-12-06 真机实证**：`SettingsRow` 自己就是个 `Button`
///   ⇒ 把它塞进 `PhotosPicker` / `ColorPicker` / 外层 `Button` 的 label 里
///   ⇒ **内层按钮把点按吃掉** ⇒ 外层根本不触发
///   ⇒ 症状：「壁纸选了没反应」「色盘点不开」「恢复默认点了没反应」⭐⭐⭐
struct SettingsRowLabel: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Theme.tagBlue
    var dimmed = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(dimmed ? Theme.sub.opacity(0.5) : tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(dimmed ? Theme.sub : Theme.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub.opacity(0.6))
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

/// 一行开关（柴阅 `ToggleRow`）。
struct SettingsToggleRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var tint: Color = Theme.tagBlue

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(Theme.accent)
        }
        .padding(.vertical, 11)
    }
}

/// 子页外壳（柴阅每个设置页都是「大标题 + 若干组」）。
struct SettingsScreenScaffold<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(spacing: 14) {
                    BigTitle(title)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                    content()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - ① 阅读设置（柴阅 ReadingSettingsScreen）

/// ⭐⭐⭐⭐⭐ **阅读设置页 = 柴阅阅读器真正认的设置项**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
///
/// ⚠️⚠️⚠️ **键名必须与柴阅的 `ReaderSettings` 一模一样** ⭐⭐⭐：
///   柴阅的 `ReaderSettings` 直接读写 `UserDefaults.standard`
///   （包内 `ChaiyueReader/ReaderSettings.swift`，键如 `reader.fontSize` / `reader.spacing` / `reader.pageStyle`）
///   ⇒ 轻阅这边用 `@AppStorage` 写**同样的键** ⇒ **两边天然同步，零桥接代码** ⭐⭐⭐
///   ⇒ 而且柴阅的阅读器**立刻生效**（它读的就是这些键）⭐⭐⭐
///
/// ⚠️⚠️ **老阅读器那些细项（行底线 / 垂直两端对齐 / 宽屏双页 / 内容限制在页眉页脚之间…）清掉了** ⭐⭐⭐：
///   那些是**我们自己重写版阅读器**的功能 ⇒ 阅读器换成柴阅的 ⇒ **柴阅没有这些能力**
///   ⇒ 留在设置页里就是「摆着不点」的死设置 ⇒ 一并删掉（不做假开关）⭐⭐⭐
struct ReadingSettingsScreen: View {
    @AppStorage("reader.fontSize") private var fontSize: Double = 19
    @AppStorage("reader.spacing") private var spacing: Int = 1
    @AppStorage("reader.pageStyle") private var pageStyle: String = "slide"
    @AppStorage("reader.brightness") private var brightness: Double = -1
    @AppStorage("reader.keepScreenOn") private var keepScreenOn: Bool = true
    @AppStorage("reader.tapNext") private var tapNext: Bool = false
    /// ⭐⭐⭐ 点击区域自定义（2026-12-17 用户拍板）：与柴阅 ReaderSettings.tapLeft/Center/Right 同键同步 ⭐⭐⭐
    @AppStorage("reader.tapLeft") private var tapLeft: String = "previous"
    @AppStorage("reader.tapCenter") private var tapCenter: String = "menu"
    @AppStorage("reader.tapRight") private var tapRight: String = "next"
    /// ⭐⭐⭐ 页眉页脚自定义（2026-12-17 用户拍板）：与柴阅 ReaderSettings.headerLeft/… 同键同步 ⭐⭐⭐
    @AppStorage("reader.headerLeft") private var headerLeft: String = "title"
    @AppStorage("reader.headerRight") private var headerRight: String = "none"
    @AppStorage("reader.footerLeft") private var footerLeft: String = "pageProgress"
    @AppStorage("reader.footerRight") private var footerRight: String = "bookPercent"
    /// ⭐⭐⭐ 音量键翻页（2026-12-16 用户拍板）：与柴阅 ReaderSettings.volumeTurn 同键同步 ⭐⭐⭐
    @AppStorage("reader.volumeTurn") private var volumeTurn: Bool = false
    /// ⭐⭐⭐ 横屏双页（2026-12-16 用户拍板）：与柴阅 ReaderSettings.dualPage 同键同步 ⭐⭐⭐
    @AppStorage("reader.dualPage") private var dualPage: Bool = false
    @AppStorage("reader.paragraphComments") private var paragraphComments: Bool = true
    /// ⭐⭐⭐ 用眼提醒（build 1037）：键跟阅读器那边读的一样（reader.eyeCare / reader.eyeCareMinutes）⭐⭐⭐
    @AppStorage("reader.eyeCare") private var eyeCare: Bool = true
    /// ⭐⭐⭐ 汉字注音（build 1033）：键跟 vendor 排图层读的是同一个（reader.pinyin）⭐⭐⭐
    @AppStorage("reader.pinyin") private var pinyinRuby: Bool = false
    @AppStorage("reader.autoAddToShelf") private var autoAddToShelf: Bool = true
    @AppStorage("reader.conversion") private var conversion: Int = 0
    @AppStorage("reader.preload") private var preload: Int = 3

    /// 亮度：-1 = 跟随系统（柴阅的 `ReaderSettings.brightness` 是 `Double?`，落盘用 -1 表示 nil）⭐⭐⭐
    private var followSystemBrightness: Bool { brightness < 0 }
    private var clampedBrightness: Double { followSystemBrightness ? 0.5 : min(max(brightness, 0), 1) }

    var body: some View {
        SettingsScreenScaffold(title: "阅读设置",
                               subtitle: "这些就是流光引擎真正认的项 —— 改完立刻生效") {
            VStack(spacing: 0) {
                sectionTitle("排版")
                fontSizeRow
                divider
                spacingRow
                divider
                pageStyleRow
                divider
                fontFamilyHint
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            VStack(spacing: 0) {
                sectionTitle("屏幕")
                brightnessRow
                divider
                SettingsToggleRow(icon: "sun.max", title: "阅读时保持屏幕常亮",
                                  isOn: $keepScreenOn, tint: Theme.tagBlue)
                divider
                SettingsToggleRow(icon: "hand.tap", title: "点击两侧都翻页",
                                  subtitle: "关闭后：点中间出菜单，点两侧才翻页",
                                  isOn: $tapNext, tint: Theme.tagBlue)
                divider
                SettingsToggleRow(icon: "speaker.wave.2", title: "音量键翻页",
                                  subtitle: "音量+ 下一页 / 音量- 上一页；朗读时不抢音量",
                                  isOn: $volumeTurn, tint: Theme.tagBlue)
                divider
                SettingsToggleRow(icon: "book.pages", title: "横屏双页",
                                  subtitle: "横屏时一屏两栏并排、一次翻两页；竖屏不受影响",
                                  isOn: $dualPage, tint: Theme.tagBlue)
                divider
                SettingsToggleRow(icon: "eye", title: "用眼提醒",
                                  subtitle: "连续看满 20 分钟提醒抬头歇会儿；切后台/锁屏不计数",
                                  isOn: $eyeCare, tint: Theme.tagBlue)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ⭐⭐⭐ 点击区域自定义（2026-12-17 用户拍板）：左/中/右各选动作 ⭐⭐⭐
            VStack(spacing: 0) {
                sectionTitle("点击区域")
                tapZoneRow(icon: "arrow.left.to.line", title: "左侧（滚动模式=上区）", selection: $tapLeft)
                divider
                tapZoneRow(icon: "square.center.inset.filled", title: "中间", selection: $tapCenter)
                divider
                tapZoneRow(icon: "arrow.right.to.line", title: "右侧（滚动模式=下区）", selection: $tapRight)
                divider
                tapZoneHint
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            VStack(spacing: 0) {
                sectionTitle("正文")
                SettingsToggleRow(icon: "text.bubble", title: "显示段评",
                                  subtitle: "总开关：段末气泡与神评/本章说等段评卡片一起显示或关闭",
                                  isOn: $paragraphComments, tint: Theme.tagGreen)
                divider
                SettingsToggleRow(icon: "textformat.abc", title: "汉字注音",
                                  subtitle: "每个汉字上方标小字拼音（多音字取最常用读音）；原生主题与网页主题都生效",
                                  isOn: $pinyinRuby, tint: Theme.tagGreen)
                divider
                conversionRow
                divider
                SettingsToggleRow(icon: "books.vertical", title: "读过的书自动加入书架",
                                  isOn: $autoAddToShelf, tint: Theme.tagGreen)
                divider
                preloadRow
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ⭐⭐⭐ 页眉页脚自定义（2026-12-17 用户拍板）：四个槽位各选内容 ⭐⭐⭐
            VStack(spacing: 0) {
                sectionTitle("页眉页脚")
                chromeSlotRow(icon: "text.alignleft", title: "页眉左", selection: $headerLeft)
                divider
                chromeSlotRow(icon: "text.alignright", title: "页眉右", selection: $headerRight)
                divider
                chromeSlotRow(icon: "text.alignleft", title: "页脚左", selection: $footerLeft)
                divider
                chromeSlotRow(icon: "text.alignright", title: "页脚右", selection: $footerRight)
                divider
                chromeSlotHint
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)
        }
    }

    // MARK: - ⭐⭐⭐ 点击区域 / 页眉页脚（2026-12-17 用户拍板）⭐⭐⭐

    private func tapZoneRow(icon: String, title: String, selection: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagBlue)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Picker("", selection: selection) {
                ForEach(TapZoneAction.allCases) { a in
                    Text(a.title).tag(a.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Theme.accent)
        }
        .padding(.vertical, 11)
    }

    private var tapZoneHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 15))
                .foregroundStyle(Theme.sub)
                .frame(width: 26)
            Text("「点击两侧都翻页」开着时，左右两区固定下一页；关掉才按这里的配置")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            Spacer()
        }
        .padding(.vertical, 9)
    }

    private func chromeSlotRow(icon: String, title: String, selection: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagPurple)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Picker("", selection: selection) {
                ForEach(ReaderChromeSlot.allCases) { s in
                    Text(s.title).tag(s.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Theme.accent)
        }
        .padding(.vertical, 11)
    }

    private var chromeSlotHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 15))
                .foregroundStyle(Theme.sub)
                .frame(width: 26)
            Text("主题自带页眉页脚脚本时优先脚本；时间/电量在翻页时刷新")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            Spacer()
        }
        .padding(.vertical, 9)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.ink.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, 36)
    }

    private func sectionTitle(_ t: String) -> some View {
        HStack {
            Text(t)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Spacer()
        }
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    // MARK: - 行

    private var fontSizeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "textformat.size")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagBlue)
                .frame(width: 26)
            Text("字号")
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text("\(Int(fontSize))")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 28, alignment: .trailing)
            Stepper("", value: $fontSize, in: 12...36, step: 1)
                .labelsHidden()
        }
        .padding(.vertical, 11)
    }

    private var spacingRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.up.and.down")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagBlue)
                .frame(width: 26)
            Text("行距")
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Picker("", selection: $spacing) {
                ForEach(Self.spacingLevels, id: \.raw) { s in
                    Text(s.name).tag(s.raw)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)
            .tint(Theme.accent)
        }
        .padding(.vertical, 11)
    }

    private var pageStyleRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagBlue)
                .frame(width: 26)
            Text("翻页方式")
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Picker("", selection: $pageStyle) {
                ForEach(PageTurnStyle.allCases) { s in
                    Text(s.title).tag(s.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Theme.accent)
        }
        .padding(.vertical, 11)
    }

    private var fontFamilyHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "character")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagBlue)
                .frame(width: 26)
            Text("正文字体")
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text("在「字体」页选")
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub)
        }
        .padding(.vertical, 11)
    }

    private var brightnessRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.tagBlue)
                    .frame(width: 26)
                Text("亮度")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Toggle("跟随系统", isOn: Binding(
                    get: { followSystemBrightness },
                    set: { on in brightness = on ? -1 : clampedBrightness }
                ))
                .labelsHidden()
                .tint(Theme.accent)
            }
            if !followSystemBrightness {
                Slider(value: $brightness, in: 0...1)
                    .tint(Theme.accent)
            }
        }
        .padding(.vertical, 11)
    }

    private var conversionRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagGreen)
                .frame(width: 26)
            Text("简繁转换")
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Picker("", selection: $conversion) {
                ForEach(ChineseConversion.allCases, id: \.rawValue) { c in
                    Text(c.title).tag(c.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Theme.accent)
        }
        .padding(.vertical, 11)
    }

    private var preloadRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagGreen)
                .frame(width: 26)
            Text("预加载章节")
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text("\(preload) 章")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.accent)
            Stepper("", value: $preload, in: 0...10, step: 1)
                .labelsHidden()
        }
        .padding(.vertical, 11)
    }

    /// ⭐⭐⭐ **行距三档**（柴阅的 `ReaderSettings.spacing` 是 0/1/2 三档，不是连续值）⭐⭐⭐
    private struct SpacingLevel: Identifiable {
        let raw: Int
        let name: String
        var id: Int { raw }
    }

    private static let spacingLevels: [SpacingLevel] = [
        SpacingLevel(raw: 0, name: "紧凑"),
        SpacingLevel(raw: 1, name: "标准"),
        SpacingLevel(raw: 2, name: "宽松"),
    ]
}

// MARK: - ② 阅读主题（柴阅 ReaderThemesScreen）

/// ⭐⭐⭐⭐⭐ **阅读主题页 = 柴阅的内置主题**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
///
/// ⚠️ **不再有「我们重写版的 16 套配色 + 4 套皮肤」** ⭐⭐⭐：
///   那是我们照着柴阅**观感重画**的产物（build322）⇒ 现在正文界面**整体换成柴阅原版**
///   ⇒ 主题也用柴阅的（`ReaderThemeSpec.all` = 宣纸 / 晴窗 / 星夜 / 烛灯 / 纸张 / 素白 / 豆绿 / 雾灰 / 暮色 / 夜间）⭐⭐⭐
///   ⇒ 自定义主题（CSS/JS）由柴阅自己的**外观面板**管理（`StylePanel` → 主题小页纸）⭐⭐⭐
///
/// ⭐⭐⭐ **【改造】整个 View 标 `@MainActor`**（2026-11-26 · 内置主题包）⭐⭐⭐
///   柴阅的 `ReaderThemeStore` / `ReaderThemePreset` 在包里是 **MainActor 隔离**的
///   ⇒ 宿主访问 `ReaderThemeStore.shared` / `ChaiyuePresetThemes.all` 必须在 MainActor 上下文
///   ⇒ SwiftUI 的 `View.body` 本来就是 @MainActor，但**自定义属性/方法默认不是**
///   ⇒ 不标的话：访问包内 MainActor 成员 ⇒ 编译报「call to main actor-isolated … in a nonisolated context」⭐⭐⭐
@MainActor
struct ReaderThemesScreen: View {
    /// ⭐⭐⭐ 柴阅的浅色主题槽 ⭐⭐⭐
    @AppStorage("reader.lightTheme") private var lightTheme: String = "paper"
    /// ⭐⭐⭐ 柴阅的深色主题槽 ⭐⭐⭐
    @AppStorage("reader.darkTheme") private var darkTheme: String = "night"
    /// ⭐⭐⭐ 柴阅的自定义主题槽（选了自定义主题就盖过内置主题）⭐⭐⭐
    @AppStorage("reader.customTheme") private var customTheme: String = ""

    /// ⭐⭐⭐⭐⭐ **现在在编辑哪一档**（2026-12-06 用户：「深浅色两套独立主题」）⭐⭐⭐⭐⭐
    ///   柴阅的 `ReaderSettings` **本来就有 `lightTheme` / `darkTheme` 两个槽**，
    ///   `theme(for: scheme)` 按深浅取对应槽，`ReaderContainer` 也监听了两个槽的变化
    ///   ⇒ **底层早就在了，只差 UI**（原来只有一个「选用」动作，还把两个槽写成同一个）⭐⭐⭐
    ///   ⚠️ 默认档跟阅读器的外观走（`appearance`）：「日间」= 浅色档；「夜间 / 自动」= 深色档
    @AppStorage("appearance") private var appearance: String = "system"
    @State private var slot: String = "dark"

    private var slotIsLight: Bool { slot == "light" }

    /// 当前档位正在用的那个槽（自定义主题盖过两个内置槽 —— 柴阅语义）
    private var currentId: String {
        if !customTheme.isEmpty { return customTheme }
        return slotIsLight ? lightTheme : darkTheme
    }

    var body: some View {
        SettingsScreenScaffold(title: "阅读主题",
                               subtitle: "浅色 / 深色各用一个主题 —— 切换日间夜间时自动换") {
            // ⭐⭐⭐⭐⭐ **深浅两档各自选主题**（2026-12-06 用户：「深浅色两套独立主题」）⭐⭐⭐⭐⭐
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $slot) {
                    Text("浅色档").tag("light")
                    Text("深色档").tag("dark")
                }
                .pickerStyle(.segmented)
                Text(slotIsLight
                     ? "这一档在阅读器「日间」时生效 —— 下面选的是浅色主题。"
                     : "这一档在阅读器「夜间 / 自动」时生效 —— 下面选的是深色主题。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glassCard(cornerRadius: 16, strong: true)

            VStack(spacing: 0) {
                ForEach(Array(ReaderThemeSpec.all.enumerated()), id: \.element.id) { index, t in
                    if index > 0 {
                        Rectangle()
                            .fill(Theme.ink.opacity(0.07))
                            .frame(height: 1)
                            .padding(.leading, 36)
                    }
                    themeRow(t)
                }
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ⭐⭐⭐⭐⭐ **柴阅的内置主题包**（2026-11-26 新增）⭐⭐⭐⭐⭐
            //   柴阅自带 7 个主题包（celadon / eink / galaxy / native-sakura / shiba /
            //   starter-web / sticker-journal，共 11 MB）⇒ **柴阅上游自己没给「一键装」的界面**
            //   （它只在启动时同步「已装过」的）⇒ 这一栏是**新增功能**，数据与包全部来自柴阅 ⭐⭐⭐
            //   ⚠️ 装进来后落在「自定义主题」区（CSS/JS 主题 ⇒ 柴阅的 `ThemeStore` 管）⭐⭐⭐
            presetThemesSection

            // ⭐⭐⭐ **主题管理**：新建 / 导入（2026-12-05）⭐⭐⭐
            VStack(spacing: 0) {
                // ⚠️ label 里必须用【不可点】的 SettingsRowLabel（SettingsRow 自己是 Button ⇒ 会把点按吃掉）⭐⭐⭐
                Button {
                    editingID = ChaiyueThemeEditor.create().id
                } label: {
                    SettingsRowLabel(icon: "plus.circle", title: "新建主题", subtitle: "从空白样式表开始", tint: Theme.tagOrange)
                }
                .buttonStyle(.plain)
                Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1).padding(.leading, 36)
                Button { pickThemePackage() } label: {
                    SettingsRowLabel(icon: "square.and.arrow.down", title: "导入主题包", subtitle: ".chaiyuetheme / .css / .html", tint: Theme.tagBlue)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            if let themeMessage {
                Text(themeMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .padding(.horizontal, 4)
            }

            // ⭐⭐⭐ **柴阅的自定义主题**（CSS/JS 主题 ⇒ `ThemeStore` 管）⭐⭐⭐
            //   自定义主题的编辑/导入在**柴阅自己的「外观」面板**里（`StylePanel` → 主题小页纸）⭐⭐⭐
            //   ⇒ 这里只负责**选用**（写 `reader.customTheme` ⇒ 盖过内置主题）⭐⭐⭐
            if !customThemes.isEmpty {
                VStack(spacing: 0) {
                    sectionTitle("自定义主题")
                    ForEach(Array(customThemes.enumerated()), id: \.element.id) { index, t in
                        if index > 0 {
                            Rectangle()
                                .fill(Theme.ink.opacity(0.07))
                                .frame(height: 1)
                                .padding(.leading, 36)
                        }
                        customThemeRow(t)
                    }
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
            }
        }
        // ⭐⭐⭐ **主题编辑器 / 导入 / 导出**（2026-12-05）⭐⭐⭐
        .navigationDestination(isPresented: Binding(get: { editingID != nil },
                                                   set: { if !$0 { editingID = nil } })) {
            if let id = editingID {
                ReaderThemeEditorView(id: id)
                    .pageZoomDestination(id, in: zoomNS)
            }
        }
        .sheet(isPresented: Binding(get: { exportURL != nil },
                                    set: { if !$0 { exportURL = nil } })) {
            if let u = exportURL { ShareSheet(items: [u]) }
        }
        .onAppear { slot = appearance == "light" ? "light" : "dark" }
        // ⭐⭐⭐ 导入失败 ⇒ 弹窗说清是哪一步、什么原因 ⭐⭐⭐
        .alert("导入失败", isPresented: Binding(get: { importError != nil },
                                              set: { if !$0 { importError = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    /// ⭐⭐⭐ 挑主题包文件（走 UIKit 的文件选择器：.fileImporter 在真机 iPhone 上「点文件没反应」）⭐⭐⭐
    private func pickThemePackage() {
        FilePicker.present(types: Self.themeTypes, onPick: { urls in
            guard let url = urls.first else { return }
            importTheme(url)
        })
    }

    /// 导入一个主题包（zip / 旧版 JSON / .css / .html）
    private func importTheme(_ url: URL) {
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let theme = try ChaiyueThemeEditor.importData(data, fileName: url.lastPathComponent)
            themeMessage = "已导入「\(theme.name)」"
        } catch {
            // ⭐⭐⭐ 失败要**弹窗**说原因（2026-12-06 用户：「文件管理的文件导不进去」）
            //   ⇒ 以前只写一行小字，用户根本看不到 ⇒ 不知道是格式问题还是权限问题 ⭐⭐⭐
            importError = "「\(url.lastPathComponent)」导入失败：\(error.localizedDescription)"
            themeMessage = "导入失败"
        }
    }

    /// ⭐⭐⭐ 柴阅主题仓里的自定义主题（`@Observable` ⇒ 读了就会自动刷新）⭐⭐⭐
    private var customThemes: [CustomReaderTheme] { ReaderThemeStore.shared.themes }

    // MARK: - 内置主题包（柴阅自带，2026-11-26 新增）⭐⭐⭐⭐⭐

    /// 柴阅的主题包仓（装入后下面的「自定义主题」区会自动刷新）
    private var themeStore: ReaderThemeStore { ReaderThemeStore.shared }

    // ⭐⭐⭐ **主题管理**（2026-12-05 用户：「编辑器 + 管理都要」）⭐⭐⭐
    @State private var editingID: String?
    /// ⭐⭐⭐ 页面进出的放大转场（2026-12-06 用户：「页面进出动画也要有」）⭐⭐⭐
    @Namespace private var zoomNS
    @State private var exportURL: URL?
    @State private var themeMessage: String?
    /// ⭐⭐⭐ 导入失败的**弹窗**（2026-12-06 用户：「文件管理的文件导不进去」⇒ 要看到原因）⭐⭐⭐
    @State private var importError: String?

    /// 主题包能选的文件类型（`.chaiyuetheme` 是自定义扩展名 ⇒ 用 UTType(filenameExtension:)）
    private static var themeTypes: [UTType] {
        [.data, .zip, .json, .plainText, .html]
            + ["chaiyuetheme", "css"].compactMap { UTType(filenameExtension: $0) }
    }

    /// 可用的内置包数量（柴阅有 9 个预设，其中 2 个（海贼王 / 蜡笔小新）仓库里没放包 ⇒ 不可用）
    private var availablePresetCount: Int { ChaiyuePresetThemes.all.filter { $0.isAvailable }.count }

    /// ⭐⭐⭐ **内置主题包一栏**（横滑卡片）⭐⭐⭐
    private var presetThemesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("内置主题包")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                Spacer()
                Text("内置 \(availablePresetCount) 套")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            .padding(.top, 16)
            .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ChaiyuePresetThemes.all) { preset in
                        presetCard(preset)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 2)
            }
            .padding(.horizontal, -14)
        }
    }

    private func presetCard(_ preset: ChaiyuePresetTheme) -> some View {
        let installed = preset.isInstalled(in: themeStore)
        let usable = preset.isAvailable
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(rgb(preset.paper))
                Text("文")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(rgb(preset.ink))
            }
            .frame(width: 104, height: 66)
            .overlay(alignment: .topTrailing) {
                if installed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(rgb(preset.accent))
                        .padding(5)
                }
            }

            Text(preset.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)

            Text(preset.summary)
                .font(.system(size: 10))
                .foregroundStyle(Theme.sub)
                .lineLimit(2)
                .frame(height: 24, alignment: .top)

            Button {
                install(preset)
            } label: {
                Text(usable ? (installed ? "已装入" : "装入") : "未内置")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(usable ? Theme.accent : Theme.sub)
            .background((usable ? Theme.accent : Theme.sub).opacity(0.12), in: Capsule())
            .disabled(!usable || installed)
        }
        .frame(width: 104)
    }

    /// 装入内置主题包 ⇒ 装好后**直接选用**（用户马上能看到效果）
    private func install(_ preset: ChaiyuePresetTheme) {
        guard let theme = preset.install(into: themeStore) else {
            Toast.show("「\(preset.name)」装入失败")
            return
        }
        customTheme = theme.id
        Toast.show("已装入「\(preset.name)」")
    }

    /// 柴阅的预设配色是 UInt32（0xRRGGBB）⇒ 宿主没有 `Color(hex:)` ⇒ 这里自己换算 ⭐⭐⭐
    private func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }

    private func sectionTitle(_ t: String) -> some View {
        HStack {
            Text(t)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Spacer()
        }
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    private func customThemeRow(_ t: CustomReaderTheme) -> some View {
        HStack(spacing: 12) {
            // ⭐⭐⭐ 编辑入口（2026-12-05 主题管理）
            Button { editingID = t.id } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pageZoomSource(t.id, in: zoomNS)
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.ink.opacity(0.07))
                    .frame(width: 34, height: 42)
                Image(systemName: "paintbrush")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.sub)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                Text(t.mode.rawValue == "web" ? "网页渲染" : "原生渲染")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
            if currentId == t.id {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            // ⭐⭐⭐ 自定义主题只写 `customTheme`（柴阅语义：它盖过两个内置槽，
            //   它的 spec 会按深浅各出一套）⇒ 不再顺手写 darkTheme ⭐⭐⭐
            customTheme = t.id
        }
        // ⭐⭐⭐ **主题管理**：编辑 / 复制 / 导出 / 删除（2026-12-05）⭐⭐⭐
        .contextMenu {
            Button { editingID = t.id } label: { Label("编辑", systemImage: "pencil") }
            Button {
                _ = ChaiyueThemeEditor.duplicate(t.id)
                themeMessage = "已复制一份"
            } label: { Label("复制", systemImage: "doc.on.doc") }
            Button { exportTheme(t.id) } label: { Label("导出主题包", systemImage: "square.and.arrow.up") }
            Button(role: .destructive) {
                ChaiyueThemeEditor.remove(t.id)
                if customTheme == t.id { customTheme = "" }
                themeMessage = "已删除"
            } label: { Label("删除", systemImage: "trash") }
        }
    }

    /// 导出成 .chaiyuetheme 交给系统分享面板
    private func exportTheme(_ id: String) {
        guard let data = try? ChaiyueThemeEditor.exportData(id) else {
            themeMessage = "导出失败"
            return
        }
        let name = (ChaiyueThemeEditor.snapshot(id)?.name ?? "theme") + ".chaiyuetheme"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            exportURL = url
        } catch {
            themeMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func themeRow(_ t: ReaderThemeSpec) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(t.bg)
                    .frame(width: 34, height: 42)
                Text("文")
                    .font(.system(size: 14))
                    .foregroundStyle(t.fg)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                Text(t.skinName.map { "皮肤 · \($0)" } ?? (t.isDark ? "深色" : "浅色"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
            if currentId == t.id {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { select(t) }
    }

    private func select(_ t: ReaderThemeSpec) {
        customTheme = ""
        // ⭐⭐⭐ **只写当前档的槽**（原来两个槽都写 ⇒ 深浅永远同一个主题）⭐⭐⭐
        if slotIsLight { lightTheme = t.id } else { darkTheme = t.id }
    }
}

// MARK: - ③ 字体（柴阅 FontsScreen）

/// ⭐⭐⭐⭐⭐ **字体页 = 柴阅的字体选择**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
///
/// ⚠️ 柴阅的 `ReaderSettings.font` 是 **`ReaderFontChoice`（Int 原始值）** ⭐⭐⭐
///   ⇒ 键 `reader.font`；`reader.customFont` 是导入字体的 PostScript 名（优先级更高）⭐⭐⭐
struct FontsScreen: View {
    @AppStorage("reader.font") private var font: Int = ReaderFontChoice.song.rawValue
    /// ⭐ 导入字体的 PostScript 名（柴阅 ReaderSettings.customFont 同一个键；优先级高于内置字体）（2026-12-26「全做」P2）
    @AppStorage("reader.customFont") private var customFont = ""

    var body: some View {
        SettingsScreenScaffold(title: "字体") {
            VStack(spacing: 0) {
                ForEach(Array(ReaderFontChoice.allCases.enumerated()), id: \.element.id) { index, f in
                    if index > 0 {
                        Rectangle()
                            .fill(Theme.ink.opacity(0.07))
                            .frame(height: 1)
                            .padding(.leading, 36)
                    }
                    fontRow(f)
                }
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ⭐ 导入的字体（2026-12-26「全做」P2）：导 ttf/otf/zip、选用、删除
            FontImportSection()
        }
    }

    private func fontRow(_ f: ReaderFontChoice) -> some View {
        HStack(spacing: 12) {
            Text("永")
                .font(Self.previewFont(f, size: 20))
                .foregroundStyle(Theme.ink)
                .frame(width: 34, height: 42)
                .background(Theme.ink.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(f.name)
                .font(Self.previewFont(f, size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            if font == f.rawValue && customFont.isEmpty {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        // ⚠️ 选内置字体要顺手清掉 customFont：不改的话导入字体优先级更高 ⇒ 点了没反应（2026-12-26）⭐⭐⭐
        .onTapGesture {
            font = f.rawValue
            customFont = ""
        }
    }

    /// 每项用它自己的字体渲染（柴阅同款）
    private static func previewFont(_ f: ReaderFontChoice, size: CGFloat) -> Font {
        switch f {
        case .song: return .custom("Songti SC", size: size)
        case .kai:  return .custom("Kaiti SC", size: size)
        case .ping: return .system(size: size)
        }
    }
}

// MARK: - ④ 缓存（柴阅 CacheScreen）

struct CacheScreen: View {
    @State private var sizeText: String = "计算中…"
    @State private var cleared = false

    var body: some View {
        SettingsScreenScaffold(title: "缓存") {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.tagBlue)
                        .frame(width: 26)
                    Text("已下载的章节")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Text(sizeText)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.sub)
                }
                .padding(.vertical, 13)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            Button {
                ContentCache.shared.clearAll()
                cleared = true
                sizeText = "已清空"
            } label: {
                Text(cleared ? "已清空" : "清除全部缓存")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            Text("已下载的章节与封面都会删除，书架不受影响")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
        .task { sizeText = cacheSizeText() }
    }

    private func cacheSizeText() -> String {
        let dir = AppPaths.cacheDir
        let files = (try? FileManager.default.contentsOfDirectory(at: dir,
                                                                 includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var total: Int64 = 0
        for f in files {
            let sz = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(sz)
        }
        let mb = Double(total) / 1024 / 1024
        return mb < 0.1 ? "不到 0.1 MB" : String(format: "%.1f MB", mb)
    }
}

// MARK: - ⑤ 关于（柴阅 AboutScreen）

struct AboutScreen: View {
    var body: some View {
        SettingsScreenScaffold(title: "关于") {
            VStack(spacing: 0) {
                aboutRow("App", "轻阅 Lite", "qireaderlite")
                divider
                aboutRow("版本", "build \(AppBuildInfo.number)", "iOS 26+")
                divider
                aboutRow("规则引擎", EngineInfo.version, nil)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            VStack(spacing: 0) {
                aboutRow("开源许可", "阅读界面基于柴阅（GPL-3.0）改造", "已按 GPL-3.0 公开完整源码")
                divider
                aboutRow("书源", "兼容标准书源 JSON", nil)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.ink.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, 36)
    }

    private func aboutRow(_ title: String, _ value: String, _ note: String?) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.sub)
                    .multilineTextAlignment(.trailing)
                if let note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub.opacity(0.8))
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(.vertical, 12)
    }
}

// MARK: - ⑥ 备份（柴阅 BackupScreen）

/// ⭐⭐⭐ **WebDAV 备份恢复**（2026-12-16 用户拍板 · 批5）⭐⭐⭐
///   · 配置：地址 / 账号 / 应用密码（alert 输入 ⇒ 不在玻璃里放 TextField，输入法安全）
///   · 备份：PUT 到服务器 QingYueBackup/；恢复：PROPFIND 列表 → GET → 验明正身落盘
///   · 本地兜底：导出备份文件（系统分享）/ 从文件导入（FilePicker）
///   · 恢复后**重启 App 生效**（Store 是启动时异步加载，热替换会被内存旧值盖掉）
struct BackupScreen: View {
    @AppStorage(WebDAVBackup.urlKey) private var webURL = ""
    @AppStorage(WebDAVBackup.userKey) private var webUser = ""
    @AppStorage(WebDAVBackup.passKey) private var webPass = ""

    /// 正在编辑哪一项（alert 输入）
    @State private var editing: EditField?
    @State private var editText = ""
    @State private var busy = false
    @State private var errText: String?
    /// 恢复列表
    @State private var showRestoreList = false
    @State private var remoteFiles: [String] = []
    @State private var listBusy = false
    /// 要恢复的远端文件（二次确认）
    @State private var restoreTarget: String?
    /// 本地导出
    @State private var exportURL: URL?

    private enum EditField: String, Identifiable {
        case url, user, pass
        var id: String { rawValue }
        var title: String {
            switch self {
            case .url: return "WebDAV 地址"
            case .user: return "账号"
            case .pass: return "应用密码"
            }
        }
    }

    var body: some View {
        SettingsScreenScaffold(title: "备份",
                               subtitle: "WebDAV 云备份（坚果云 / Alist / Nextcloud）· 备份书架、进度、书源与阅读设置") {
            VStack(spacing: 14) {
                // ── 服务器配置 ──
                VStack(spacing: 0) {
                    SettingsRow(icon: "link", title: "服务器地址",
                                subtitle: "例：https://dav.jianguoyun.com/dav/",
                                value: webURL.isEmpty ? "未设置" : webURL) {
                        editText = webURL; editing = .url
                    }
                    divider
                    SettingsRow(icon: "person.crop.circle", title: "账号",
                                value: webUser.isEmpty ? "未设置" : webUser) {
                        editText = webUser; editing = .user
                    }
                    divider
                    SettingsRow(icon: "key", title: "应用密码",
                                subtitle: "坚果云等要用「应用密码」，不是登录密码",
                                value: webPass.isEmpty ? "未设置" : "已设置") {
                        editText = webPass; editing = .pass
                    }
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
                .cardAppear(0)

                // ── 云备份动作 ──
                VStack(spacing: 0) {
                    SettingsRow(icon: "icloud.and.arrow.up", title: busy ? "备份中…" : "备份到 WebDAV",
                                subtitle: "书架 + 阅读进度 + 书源 + 订阅 + 阅读设置",
                                disabled: busy || !WebDAVBackup.isConfigured) {
                        runUpload()
                    }
                    divider
                    SettingsRow(icon: "icloud.and.arrow.down", title: "从 WebDAV 恢复",
                                subtitle: "列出云端备份，选一份恢复（重启 App 生效）",
                                disabled: busy || !WebDAVBackup.isConfigured) {
                        runList()
                    }
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
                .cardAppear(1)

                // ── 本地兜底 ──
                VStack(spacing: 0) {
                    SettingsRow(icon: "square.and.arrow.up", title: "导出备份文件",
                                subtitle: "存到「文件」或发给别的设备") {
                        runExport()
                    }
                    divider
                    SettingsRow(icon: "folder", title: "从文件恢复",
                                subtitle: "选轻阅备份 JSON（重启 App 生效）") {
                        FilePicker.present(types: [.json], onPick: { urls in
                            guard let u = urls.first else { return }
                            do {
                                let summary = try WebDAVBackup.restore(try Data(contentsOf: u))
                                Toast.show("\(summary)，重启 App 生效")
                            } catch {
                                errText = error.localizedDescription
                            }
                        })
                    }
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
                .cardAppear(2)

                // ⭐ 迁移 / 配置分享码 / 加密备份（build 1046 · P4）
                BackupExtrasCard()
                    .cardAppear(3)
            }
        }
        // ── 配置输入（alert ⇒ 系统自己的输入框，不踩玻璃输入法坑）──
        .alert(editing?.title ?? "", isPresented: Binding(
            get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if editing == .pass {
                SecureField("应用密码", text: $editText)
            } else {
                TextField(editing == .url ? "https://…" : "账号", text: $editText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Button("取消", role: .cancel) {}
            Button("保存") {
                let v = editText.trimmingCharacters(in: .whitespacesAndNewlines)
                switch editing {
                case .url: webURL = v
                case .user: webUser = v
                case .pass: webPass = v
                case nil: break
                }
            }
        }
        // ── 云端备份列表 ──
        .sheet(isPresented: $showRestoreList) {
            NavigationStack {
                Group {
                    if listBusy {
                        ProgressView("读取云端列表…")
                    } else if remoteFiles.isEmpty {
                        EmptyHint(icon: "icloud", title: "云端还没有备份",
                                  subtitle: "先点「备份到 WebDAV」传一份")
                    } else {
                        List(remoteFiles, id: \.self) { name in
                            Button {
                                restoreTarget = name
                            } label: {
                                Label(name, systemImage: "doc.zipper")
                                    .font(.system(size: 14, design: .monospaced))
                            }
                        }
                    }
                }
                .navigationTitle("云端备份")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { showRestoreList = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        // ── 恢复二次确认（会覆盖本机数据）──
        .confirmationDialog("用「\(restoreTarget ?? "")」覆盖本机书架/书源/设置？",
                            isPresented: Binding(
                                get: { restoreTarget != nil },
                                set: { if !$0 { restoreTarget = nil } }),
                            titleVisibility: .visible) {
            Button("恢复（重启 App 生效）", role: .destructive) {
                if let name = restoreTarget { runRestore(name: name) }
            }
            Button("取消", role: .cancel) {}
        }
        // ── 本地导出走系统分享 ──
        .sheet(isPresented: Binding(
            get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) {
            if let u = exportURL { ShareSheet(items: [u]) }
        }
        .alert("备份", isPresented: Binding(
            get: { errText != nil }, set: { if !$0 { errText = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(errText ?? "") }
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.ink.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, 36)
    }

    private func runUpload() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let name = try await WebDAVBackup.upload()
                Toast.show("已备份：\(name)")
            } catch {
                errText = error.localizedDescription
            }
        }
    }

    private func runList() {
        showRestoreList = true
        listBusy = true
        Task {
            defer { listBusy = false }
            do {
                remoteFiles = try await WebDAVBackup.list()
            } catch {
                showRestoreList = false
                errText = error.localizedDescription
            }
        }
    }

    private func runRestore(name: String) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let data = try await WebDAVBackup.download(name: name)
                let summary = try WebDAVBackup.restore(data)
                showRestoreList = false
                Toast.show("\(summary)，重启 App 生效")
            } catch {
                errText = error.localizedDescription
            }
        }
    }

    private func runExport() {
        do {
            let data = try WebDAVBackup.makePayload()
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyyMMdd-HHmmss"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("轻阅备份-\(fmt.string(from: Date())).json")
            try data.write(to: url, options: .atomic)
            exportURL = url
        } catch {
            errText = error.localizedDescription
        }
    }
}
