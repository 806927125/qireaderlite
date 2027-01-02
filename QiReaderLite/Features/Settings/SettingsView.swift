import SwiftUI
import ChaiyueReader

/// ⭐⭐⭐⭐⭐ **设置入口页**（柴阅式）⭐⭐⭐⭐⭐
///
/// 柴阅的设置区 = **一页一个独立子页**（About / Backup / Cache / Fonts /
/// ReaderThemes / ReadingSettings / SpeechSettings）⇒ 轻阅照抄这个结构，
/// 子页在 `SettingsScreens.swift`。
///
/// ⚠️ 这里**只做入口**：排版细项在「阅读设置」页、配色在「阅读主题」页 ——
///    （原来它们塞在阅读页的**栖阅面板**里，本轮已按柴阅的位置搬走）⭐⭐⭐
///
/// 从 Info.plist 的 CFBundleVersion 读 build 号（CI 注入的 CURRENT_PROJECT_VERSION）。
enum AppBuildInfo {
    /// CI 注入的 CURRENT_PROJECT_VERSION（拼在 CFBundleVersion 里）
    static let number: String = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "?"
}

struct SettingsView: View {
    @EnvironmentObject private var store: SourceStore
    @EnvironmentObject private var library: LibraryStore
    /// ⭐⭐⭐ **应用锁 / 追更通知**（2026-12-16 用户拍板）⭐⭐⭐
    @ObservedObject private var appLock = AppLockController.shared
    @ObservedObject private var shelfUpdater = ShelfUpdateCenter.shared
    /// ⭐⭐⭐ 后台任务中心（build 1038 · P3-1）：入口上显示「N 个进行中」⭐⭐⭐
    @ObservedObject private var backgroundTasks = BackgroundTaskCenter.shared
    /// ⭐⭐⭐ 通知中心（build 1039 · P3-2）：入口上显示「N 条未读」⭐⭐⭐
    @ObservedObject private var noticeCenter = NoticeCenter.shared
    /// ⭐⭐⭐ 自动追更下载（build 1043 · P3-3）：键跟 ShelfUpdateCenter 读的一样（shelf.autoDownload）⭐⭐⭐
    @AppStorage("shelf.autoDownload") private var autoDownload = false
    /// ⭐ P4（build 1047）：隐私模式（切后台 / 多任务时盖模糊）
    @AppStorage("privacy.shield") private var privacyShield = false
    /// ⭐⭐⭐ 限速与反爬 / 定时巡检 / 实验室（build 1044 · P3-4/5/9）：行尾小字 + 实验室开关
    @AppStorage(RateLimitPolicy.intervalKey) private var rateLimitMs = 0
    @AppStorage(SourcePatrol.enabledKey) private var patrolOn = false
    @AppStorage(SourcePatrol.intervalKey) private var patrolHours = SourcePatrol.defaultIntervalHours
    @AppStorage(LabsFlags.key("rateLimit")) private var labsRateLimit = LabsFlags.defaultOn("rateLimit")
    @AppStorage(LabsFlags.key("sourcePatrol")) private var labsSourcePatrol = LabsFlags.defaultOn("sourcePatrol")
    @AppStorage(LabsFlags.key("sourceTemplates")) private var labsTemplates = LabsFlags.defaultOn("sourceTemplates")
    @AppStorage(LabsFlags.key("adLearning")) private var labsAdLearning = LabsFlags.defaultOn("adLearning")
    @AppStorage(LabsFlags.key("webDebugger")) private var labsWebDebugger = LabsFlags.defaultOn("webDebugger")
    @AppStorage(LabsFlags.key("jsSandbox")) private var labsSandbox = LabsFlags.defaultOn("jsSandbox")
    private var rateLimitRowValue: String {
        if rateLimitMs <= 0 { return "不限" }
        return rateLimitMs % 1000 == 0 ? "\(rateLimitMs / 1000) 秒" : String(format: "%.1f 秒", Double(rateLimitMs) / 1000)
    }
    private var patrolRowValue: String {
        patrolOn ? "每 \(SourcePatrol.clampInterval(patrolHours)) 小时" : "未开启"
    }
    private var labsRowValue: String {
        let n = [labsRateLimit, labsSourcePatrol, labsTemplates, labsAdLearning, labsWebDebugger, labsSandbox].filter { $0 }.count
        return "\(n) / \(LabsFlags.all.count) 项"
    }

    // ⭐⭐⭐ **主题/字体都改成柴阅的槽位**（2026-11-25 接柴阅阅读器）⭐⭐⭐
    //   轻阅全局强制深色外观 ⇒ 阅读页里 `colorScheme == .dark`
    //   ⇒ 柴阅的 `settings.theme(for: .dark)` 取的是 **`darkTheme`** ⭐⭐⭐
    @AppStorage("reader.darkTheme") private var themeKey: String = "night"
    //   柴阅的 `ReaderSettings.font` 是 `ReaderFontChoice` 的原始值（Int）⭐⭐⭐
    @AppStorage("reader.font") private var fontKey: Int = ReaderFontChoice.song.rawValue
    /// 液态玻璃浓度 —— 跟阅读器「更多设置 → 玻璃通透度」**同一个 key**，两边实时同步。
    ///
    /// ⚠️ 为什么设置页也要放一份：
    ///    玻璃浓度影响的是**全站**（书架/发现/详情/阅读），
    ///    但滑块原来只藏在阅读器面板里 —— 站在发现页想调玻璃，
    ///    得先进一本书再翻到「更多设置」，绕得没法用。
    @AppStorage(GlassTintStore.key) private var glassTintPercent: Double = 45
    /// 外壳外观：浅色 / 深色 / 跟随系统
    @AppStorage(ShellAppearance.key) private var shellAppearance: String = ShellAppearance.auto
    /// ⭐⭐⭐ **开屏配色**（青瓷 / 晨曦 / 暮色；默认青瓷）⭐⭐⭐
    @AppStorage(SplashSettings.paletteKey) private var splashPaletteRaw: String = SplashPalette.celadon.rawValue
    /// ⭐⭐⭐ 页面进出的放大转场（2026-12-06 用户：「页面进出动画也要有」· 选了「全部 push 页面」）⭐⭐⭐
    @Namespace private var zoomNS
    /// ⭐ build 1083：设置里的「重看新手引导」
    @State private var showOnboarding = false
    /// ⭐⭐⭐ AI 设置『行尾的小字』（2026-12-24）：@AppStorage 盯两个键 ⇒ 改完返回设置页立即刷新
    @AppStorage(AIConfig.enabledKey) private var aiEnabled = false
    @AppStorage(AIConfig.modelKey) private var aiModel = ""
    private var aiRowValue: String {
        guard aiEnabled else { return "未开启" }
        guard AIConfig.hasKey else { return "未填 Key" }
        return AIConfig.model
    }
    /// ⭐ 青少年模式 / 生词本（2026-12-26「全做」P2）：行尾小字盯键实时刷新
    @AppStorage(TeenMode.enabledKey) private var teenOn = false
    @AppStorage(TeenMode.limitKey) private var teenLimitRaw = 0
    @AppStorage(VocabStore.countKey) private var vocabCount = 0
    private var teenRowValue: String {
        guard teenOn else { return "未开启" }
        return "已开启 · 每日 \(TeenMode.clampLimit(teenLimitRaw)) 分钟"
    }

    var body: some View {
        ZStack {
            PageBackdrop()

            ScrollView {
                VStack(spacing: 14) {
                    BigTitle("设置")

                    // 概览卡：替代栖阅的「会员中心」，放真实数据
                    summaryCard

                    settingsGroup {
                        // 书源管理搬进设置（用户定的）：底栏四格是
                        // 书架 / 发现 / 搜索 / 设置，书源不占格子
                        NavigationLink {
                            SourcesView()
                                .pageZoomDestination("set-sources", in: zoomNS)
                        } label: {
                            rowLabel("slider.horizontal.3", "书源管理", "\(store.sources.count) 个", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-sources", in: zoomNS)

                        NavigationLink {
                            BookshelfView()
                                .pageZoomDestination("set-bookshelf", in: zoomNS)
                        } label: {
                            rowLabel("books.vertical", "书库", "\(library.items.count) 本", Theme.tagGreen)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-bookshelf", in: zoomNS)

                        // ⭐⭐⭐ 后台任务中心（build 1038 · P3-1）⭐⭐⭐
                        NavigationLink {
                            TaskCenterScreen()
                                .pageZoomDestination("set-tasks", in: zoomNS)
                        } label: {
                            rowLabel("clock.arrow.circlepath", "后台任务",
                                     backgroundTasks.activeCount > 0 ? "\(backgroundTasks.activeCount) 个进行中" : "",
                                     Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-tasks", in: zoomNS)

                        // ⭐⭐⭐ 通知中心（build 1039 · P3-2）⭐⭐⭐
                        NavigationLink {
                            NoticeCenterScreen()
                                .pageZoomDestination("set-notice", in: zoomNS)
                        } label: {
                            rowLabel("bell.badge", "通知中心",
                                     noticeCenter.unreadCount > 0 ? "\(noticeCenter.unreadCount) 条未读" : "",
                                     Theme.tagPink)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-notice", in: zoomNS)
                    }

                    // ⭐⭐⭐⭐⭐ **设置项 = 柴阅的「一页一个独立子页」** ⭐⭐⭐⭐⭐
                    //   柴阅：About / Backup / Cache / Fonts / ReaderThemes /
                    //        ReadingSettings / SpeechSettings
                    //   轻阅：阅读设置 / 阅读主题 / 字体 / 缓存 / 备份 / 关于
                    settingsGroup {
                        NavigationLink {
                            ReadingSettingsScreen()
                                .pageZoomDestination("set-reading", in: zoomNS)
                        } label: {
                            rowLabel("textformat.size", "阅读设置", "", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-reading", in: zoomNS)

                        NavigationLink {
                            ReaderThemesScreen()
                                .pageZoomDestination("set-themes", in: zoomNS)
                        } label: {
                            rowLabel("paintpalette", "阅读主题", "\(ReaderThemeSpec.find(themeKey)?.name ?? "")", Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-themes", in: zoomNS)

                        NavigationLink {
                            FontsScreen()
                                .pageZoomDestination("set-fonts", in: zoomNS)
                        } label: {
                            rowLabel("character", "字体", ReaderFontChoice(rawValue: fontKey)?.name ?? "宋体", Theme.tagGreen)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-fonts", in: zoomNS)

                        // ⭐ 主题字体商店 / 离线词典（build 1045 · P2 余项）
                        NavigationLink {
                            ThemeFontStoreScreen()
                                .pageZoomDestination("set-store", in: zoomNS)
                        } label: {
                            rowLabel("bag", "主题字体商店", "", Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-store", in: zoomNS)

                        NavigationLink {
                            DictionaryScreen()
                                .pageZoomDestination("set-dict", in: zoomNS)
                        } label: {
                            rowLabel("character.book.closed", "离线词典", "", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-dict", in: zoomNS)

                        NavigationLink {
                            SpeechSettingsScreen()
                                .pageZoomDestination("set-speech", in: zoomNS)
                        } label: {
                            rowLabel("waveform", "朗读设置",
                                     "\(SpeechSourceStore.shared.repo.engines.count) 个在线源", Theme.tagGreen)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-speech", in: zoomNS)

                        // ⭐⭐⭐ **AI（DeepSeek）**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐
                        //   值用 @AppStorage 的两个键拼：开了且填了 key 才显示模型名；否则「未配置」
                        NavigationLink {
                            AISettingsScreen()
                                .pageZoomDestination("set-ai", in: zoomNS)
                        } label: {
                            rowLabel("sparkles", "AI", aiRowValue, Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-ai", in: zoomNS)

                        NavigationLink {
                            CacheScreen()
                                .pageZoomDestination("set-cache", in: zoomNS)
                        } label: {
                            rowLabel("externaldrive", "缓存", "", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-cache", in: zoomNS)

                        NavigationLink {
                            BackupScreen()
                                .pageZoomDestination("set-backup", in: zoomNS)
                        } label: {
                            rowLabel("icloud", "备份", "", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-backup", in: zoomNS)

                        NavigationLink {
                            AboutScreen()
                                .pageZoomDestination("set-about", in: zoomNS)
                        } label: {
                            rowLabel("info.circle", "关于", "build \(AppBuildInfo.number)", Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-about", in: zoomNS)

                        // ⭐ build 1083：更新日志（全部历史）+ 重看新手引导
                        NavigationLink {
                            WhatsNewHistoryScreen()
                                .pageZoomDestination("set-whatsnew", in: zoomNS)
                        } label: {
                            rowLabel("sparkles", "更新日志", "build \(AppBuildInfo.number)", Theme.tagOrange)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-whatsnew", in: zoomNS)

                        Button {
                            OnboardingStore.reset()
                            showOnboarding = true
                        } label: {
                            rowLabel("hand.wave", "重看新手引导", "3 步上手", Theme.tagGreen)
                        }
                        .buttonStyle(.plain)
                    }

                    // ⭐⭐⭐ **安全与提醒**（2026-12-16 用户拍板：「app 锁（Face ID）+ 书架追更通知」）⭐⭐⭐
                    settingsGroup {
                        SettingsToggleRow(icon: "faceid",
                                          title: "应用锁（\(appLock.biometryName)）",
                                          subtitle: "退到后台自动上锁，回来要验证才能进；开关本身也要验证",
                                          isOn: appLockBinding, tint: Theme.tagGreen)
                        Divider()
                        SettingsToggleRow(icon: "bell.badge",
                                          title: "书架追更通知",
                                          subtitle: "后台定期检查书架，有新章节时通知你；书架上也会亮「N 章新」",
                                          isOn: notifyBinding, tint: Theme.tagOrange)
                        Divider()
                        // ⭐ 自动追更下载（build 1043 · P3-3）：有新章就自动入离线下载队列
                        SettingsToggleRow(icon: "arrow.down.circle",
                                          title: "自动追更下载",
                                          subtitle: "追更发现有新章 ⇒ 自动加进离线下载队列（已缓存的章跳过；每本一次最多补 20 章）",
                                          isOn: $autoDownload, tint: Theme.tagOrange)
                        Divider()
                        // ⭐ 隐私模式（build 1047 · P4）：切后台 / 多任务时盖模糊（不锁 App）
                        SettingsToggleRow(icon: "eye.slash",
                                          title: "隐私模式",
                                          subtitle: "切到后台 / 多任务切换器时盖一层模糊（不用扫脸，回前台直接恢复）",
                                          isOn: $privacyShield, tint: Theme.tagGreen)
                        // ⭐ 限速与反爬（build 1044 · P3-4）+ 定时巡检（P3-9）：实验室开关关掉就藏
                        if labsRateLimit {
                            Divider()
                            NavigationLink {
                                RateLimitScreen()
                                    .pageZoomDestination("set-rate", in: zoomNS)
                            } label: {
                                rowLabel("speedometer", "限速与反爬", rateLimitRowValue, Theme.tagOrange)
                            }
                            .buttonStyle(.plain)
                            .pageZoomSource("set-rate", in: zoomNS)
                        }
                        if labsSourcePatrol {
                            Divider()
                            NavigationLink {
                                SourcePatrolScreen()
                                    .pageZoomDestination("set-patrol", in: zoomNS)
                            } label: {
                                rowLabel("stethoscope", "定时巡检", patrolRowValue, Theme.tagGreen)
                            }
                            .buttonStyle(.plain)
                            .pageZoomSource("set-patrol", in: zoomNS)
                        }
                        Divider()
                        // ⭐ 青少年模式（2026-12-26「全做」P2）：4 位密码 + 每日时长上限 + 锁 AI
                        NavigationLink {
                            TeenModeScreen()
                                .pageZoomDestination("set-teen", in: zoomNS)
                        } label: {
                            rowLabel("figure.and.child.holdinghands", "青少年模式", teenRowValue, Theme.tagOrange)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-teen", in: zoomNS)
                        Divider()
                        // ⭐ 生词本（2026-12-26「全做」P2）：划词菜单「加入生词本」收进来的词
                        NavigationLink {
                            VocabScreen()
                                .pageZoomDestination("set-vocab", in: zoomNS)
                        } label: {
                            rowLabel("text.badge.plus", "生词本", "\(vocabCount) 个", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-vocab", in: zoomNS)
                    }
                    .alert("应用锁", isPresented: Binding(
                        get: { appLock.authError != nil },
                        set: { if !$0 { appLock.authError = nil } })) {
                        Button("好", role: .cancel) {}
                    } message: {
                        Text(appLock.authError ?? "")
                    }

                    // ⭐⭐⭐ 全局主题：壁纸 + 强调色（2026-12-05）
                    // ⭐⭐⭐ 实验室（build 1044 · P3-5）：新功能总开关（关掉 ⇒ 对应入口藏起来）
                    settingsGroup {
                        NavigationLink {
                            LabsScreen()
                                .pageZoomDestination("set-labs", in: zoomNS)
                        } label: {
                            rowLabel("eyeglasses", "实验室", labsRowValue, Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-labs", in: zoomNS)
                    }

                    settingsGroup {
                        NavigationLink {
                            AppThemeScreen()
                                .pageZoomDestination("set-apptheme", in: zoomNS)
                        } label: {
                            rowLabel("paintpalette", "全局主题", "壁纸 · 遮罩 · 强调色", Theme.tagPurple)
                        }
                        .buttonStyle(.plain)
                        .pageZoomSource("set-apptheme", in: zoomNS)
                    }

                    // ⭐⭐⭐ 开屏动画：配色三选一 + 重播（2026-12-06）⭐⭐⭐
                    settingsGroup {
                        Menu {
                            Picker("开屏配色", selection: $splashPaletteRaw) {
                                ForEach(SplashPalette.allCases) { p in
                                    Text(p.title).tag(p.rawValue)
                                }
                            }
                        } label: {
                            rowLabel("sparkles", "开屏配色",
                                     SplashPalette(rawValue: splashPaletteRaw)?.title ?? "青瓷 · 青绿米白",
                                     Theme.tagGreen)
                        }
                        Button {
                            SplashPresenter.shared.play()
                        } label: {
                            rowLabel("play.circle", "重播开屏", "看效果", Theme.tagBlue)
                        }
                        .buttonStyle(.plain)
                    }

                    // 外观：外壳的深浅色（阅读器有自己那一套，不受这一项影响）
                    settingsGroup {
                        Menu {
                            Picker("外观", selection: $shellAppearance) {
                                Text("跟随系统").tag(ShellAppearance.auto)
                                Text("浅色").tag(ShellAppearance.light)
                                Text("深色").tag(ShellAppearance.dark)
                            }
                        } label: {
                            rowLabel("sun.max", "外观", ShellAppearance.title(shellAppearance), Theme.tagPurple)
                        }
                    }

                    // 外观：液态玻璃浓度（全局，跟阅读器里的滑块同一个 key）
                    settingsGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: "circle.lefthalf.filled")
                                    .font(.system(size: 17))
                                    .foregroundStyle(Theme.tagPurple)
                                    .frame(width: 26)
                                Text("玻璃通透度")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                Text("\(Int(glassTintPercent))")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                            }
                            Slider(value: $glassTintPercent, in: 0...100, step: 5)
                                .tint(Theme.accent)
                            Text("数值越大越不透明（玻璃越实、字越清楚）")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.sub)
                        }
                        .padding(.vertical, 4)
                    }

                    // ⭐ 把 **build 号**显示出来。
                    //    这轮来回里最大的坑是「用户装的到底是哪一版」——
                    //    build 107 之后又出了 108 / 109，拿旧版截图对栖阅
                    //    会白改好几轮。版本号摆在这儿，一眼就能确认。
                    Text("轻阅 Lite · iOS 26+ · build \(AppBuildInfo.number)")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 28)
            }
        }
        // ⭐ build 1083：设置里「重看新手引导」⇒ 全屏引导
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView { showOnboarding = false }
        }
    }

    /// ⭐⭐⭐ 应用锁开关：set 里先过系统验证（Face ID/密码），验证过了才真翻转 ⇒
    ///   验证失败时 Binding.get 读回旧值 ⇒ 开关自动弹回，不会「看着开了其实没开」⭐⭐⭐
    private var appLockBinding: Binding<Bool> {
        Binding(get: { appLock.enabled },
                set: { want in Task { await appLock.setEnabled(want) } })
    }

    /// ⭐⭐⭐ 追更通知开关：开之前先要通知权限，被拒了就 Toast 指路、开关弹回 ⭐⭐⭐
    private var notifyBinding: Binding<Bool> {
        Binding(get: { shelfUpdater.notificationsEnabled },
                set: { want in Task { await shelfUpdater.setNotificationsEnabled(want) } })
    }

    private var summaryCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 22))
                .foregroundStyle(Theme.accent)
                .frame(width: 52, height: 52)
                .background(Theme.accent.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text("我的书库")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("在读 \(library.items.filter { $0.lastChapterIndex > 0 && !$0.finished }.count) 本 · 共 \(library.items.count) 本")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
        }
        .padding(14)
        .glassCard(cornerRadius: 18, strong: true)
    }

    /// 栖阅那种一叠圆角行
    @ViewBuilder
    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    /// 一行「图标 + 标题 + 右侧值 + chevron」，NavigationLink 和 Button 共用
    private func rowLabel(_ icon: String, _ title: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(tint)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text(value)
                .font(.system(size: 14))
                .foregroundStyle(Theme.sub)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub.opacity(0.6))
        }
        .padding(.vertical, 13)
    }
}

/// 引擎版本号（2026-11-19：引擎整个换成 `LegadoEngine`）
enum EngineInfo {
    static let version = "流光引擎 · 标准书源语义（iOS 重建）"
}
