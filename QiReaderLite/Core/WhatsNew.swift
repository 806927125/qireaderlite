import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **「新版本有什么」更新日志 + 首次启动新手引导**（build 1083 · 用户 2027-01-01 点单第 4、5 条）⭐⭐⭐⭐⭐
//
//   · 纯 Foundation（不 import SwiftUI）⇒ 沙盒 swiftc 真编真跑（门禁探针）⭐⭐⭐
//   · 更新日志 = 内置表（新→旧）：升级后只在「当前 build ≠ 上次看过的 build」时弹一次
//   · 新手引导 = 3 步（导入书源 → 发现页 → 开始阅读）：只看一次，设置里可重看
// =============================================================================

/// 一条「新版本有什么」
struct WhatsNewEntry: Identifiable, Equatable {
    let build: Int
    let date: String
    let items: [String]
    var id: Int { build }
    var title: String { "build \(build)" }
}

enum WhatsNewStore {
    static let lastSeenKey = "whatsnew.lastSeenBuild"

    /// 内置更新日志（**新版本在前**）
    /// ⚠️ build 1086：**每出一个包就要往这里加一条**（1084/1085 当时漏加 ⇒ 升级后不弹「新版本有什么」、
    ///   设置→更新日志最新只到 1083 ⇒ 用户「更新日志怎么没有」）⭐⭐⭐
    static let entries: [WhatsNewEntry] = [
        WhatsNewEntry(build: 1093, date: "2027-01-02", items: [
            "支持导入栖阅 .qitheme 主题包：自动应用 背景图 / 强调色 / 浅深两档壁纸遮罩 / 字体（设为阅读字体）/ Tab 图标 / 主题名（全局主题页新增「导入栖阅主题包」；文件 App 里点 .qitheme 也能直接导入）",
        ]),
        WhatsNewEntry(build: 1092, date: "2027-01-02", items: [
            "全局主题增强：内置壁纸 5 → 10 套（浅色/深色都有）；强调色加 10 个预设色板（一点就换）；壁纸遮罩强度可调（0–70%，默认 28%）—— 壁纸太花看不清字就调大",
        ]),
        WhatsNewEntry(build: 1091, date: "2027-01-02", items: [
            "健康看板检测期间滑动掉帧修复：体检并发 3→2 + 每完成一个歇 200ms 再补位；检测中不再每 0.5 秒刷一次看板（结束统一刷）；体检不再算分类缓存键（省掉每个源一遍全键扫描）",
        ]),
        WhatsNewEntry(build: 1090, date: "2027-01-02", items: [
            "健康看板检测不再卡：检测中看板不再每批结果都重排 1,355 行 / 整份拷贝书源列表；体检也不再顺手把每个源的发现分类写成磁盘缓存（主线程零编码、零写盘）",
        ]),
        WhatsNewEntry(build: 1089, date: "2027-01-02", items: [
            "详情页「类型」多了「听书」档：自动 / 小说 / 漫画 / 视频 / 听书 —— 选「听书」按钮变「开始收听」，进听书播放页",
        ]),
        WhatsNewEntry(build: 1088, date: "2027-01-02", items: [
            "修复：合并源在「发现」页列表里看不到（合并源没有自己的发现页规则，被当成「没有发现页」过滤掉了）—— 现在发现页能选到合并源，点进去用「平台」下拉切换子源",
        ]),
        WhatsNewEntry(build: 1087, date: "2027-01-02", items: [
            "合并源（新）：书源页批量选择 ≥2 个书源 → 「合并」成一个入口；发现页筛选栏用「平台」下拉切换子源，搜索/详情/目录/正文都跟着走",
        ]),
        WhatsNewEntry(build: 1086, date: "2027-01-01", items: [
            "补上 1084 / 1085 两版的更新说明（之前升级这两版没弹「新版本有什么」，设置→更新日志也只到 1083）",
        ]),
        WhatsNewEntry(build: 1085, date: "2027-01-01", items: [
            "书源页滑动卡死十几秒修复：进书源页的自动「书源体检」不再在主线程把整表健康档案 JSON 编码/落盘（后台编码 + 0.5s 防抖 + 进度节流）",
        ]),
        WhatsNewEntry(build: 1084, date: "2027-01-01", items: [
            "统一骨架屏：书源页 / 搜索 / 书架 / 详情 / 发现 加载时都用骨架卡占位（不再转圈或白屏）",
            "听书源播放页：开始收听 → 播放/暂停、上一集下一集、倍速 0.75–2.0×、睡眠定时、选集、锁屏控制、后台播放",
        ]),
        WhatsNewEntry(build: 1083, date: "2027-01-01", items: [
            "「新版本有什么」：更新后第一屏告诉你这一版改了什么（设置 → 更新日志可看全部历史）",
            "「新手引导」：首次使用 3 步上手 —— 导入书源 → 发现页找书 → 点开就能读",
        ]),
        WhatsNewEntry(build: 1082, date: "2027-01-01", items: [
            "书源页右上「+」恢复成原来的系统菜单（26 项原样在）",
        ]),
        WhatsNewEntry(build: 1081, date: "2026-12-31", items: [
            "书源列表卡片进场：一个一个弹出来（跨分组连续错峰）",
        ]),
        WhatsNewEntry(build: 1080, date: "2026-12-31", items: [
            "详情页「类型」加第四档「视频」：选它直接进短剧播放页",
            "详情页简介下面直接看到目录卡片（共 N 章 / 首章 / 最新，点开完整目录）",
            "元数据补全改从百度百科找候选",
        ]),
        WhatsNewEntry(build: 1079, date: "2026-12-31", items: [
            "发现页去掉顶栏重复的「平台」按钮（下面筛选行里本来就有）",
        ]),
        WhatsNewEntry(build: 1077, date: "2026-12-31", items: [
            "短剧「开始阅读后第一集总是失败」修好：站方没给地址时自动重试 5 次",
            "部分集站方不支持（bytevc2 编码）时显示站方原话 + 一键看下一集",
        ]),
        WhatsNewEntry(build: 1076, date: "2026-12-30", items: [
            "短剧「有时候加载不了」修复：不再缓存过期视频地址、失败会重试并报原因",
        ]),
    ]

    /// 上次看过的 build（0 = 没看过）
    static func lastSeen() -> Int { UserDefaults.standard.integer(forKey: lastSeenKey) }
    static func markSeen(_ build: Int) { UserDefaults.standard.set(build, forKey: lastSeenKey) }

    /// 这次该不该弹：当前 build 跟上次看过的不一样（没版本号就不弹）
    static func shouldPrompt(current: Int, lastSeen: Int) -> Bool {
        guard current > 0 else { return false }
        return current != lastSeen
    }

    /// 这次要展示哪些条（新→旧）
    ///   · 老用户（lastSeen > 0）：给 (lastSeen, current] 里的条目
    ///   · 新装（lastSeen = 0）：只给最新一条（不把历史全抖出来）
    ///   · 当前 build 没有条目（例如只有文档改动）⇒ 空（不弹）
    static func entriesToShow(current: Int, lastSeen: Int,
                              all: [WhatsNewEntry] = entries) -> [WhatsNewEntry] {
        if lastSeen <= 0 {
            guard let newest = all.max(by: { $0.build < $1.build }) else { return [] }
            return newest.build <= current ? [newest] : []
        }
        return all.filter { $0.build > lastSeen && $0.build <= current }
                  .sorted { $0.build > $1.build }
    }
}

/// ⭐⭐⭐⭐⭐ **首次启动新手引导（3 步）**
enum OnboardingStore {
    static let doneKey = "onboarding.v1.done"

    struct Step: Identifiable, Equatable {
        let id: Int
        let icon: String
        let title: String
        let body: String
    }

    /// 3 步：导入书源 → 发现页逛书 → 开始阅读
    static let steps: [Step] = [
        Step(id: 0, icon: "square.and.arrow.down.on.square",
             title: "① 先导入书源",
             body: "书源就是「去哪里找书」的规则。\n在「设置 → 书源管理」右上角 + 里：粘贴 JSON 导入 / 从文件 / 从链接 / 扫码都可以；也可以去「书源市场」挑现成的。"),
        Step(id: 1, icon: "safari",
             title: "② 到「发现」页逛书",
             body: "底部「发现」→ 选一个书源 → 下面那行胶囊可以切分类、平台、频道、状态；顶部搜索可以一次搜全部已启用书源。"),
        Step(id: 2, icon: "book",
             title: "③ 点开就能读",
             body: "点书进详情页 → 「开始阅读」。阅读界面点中间出菜单：目录、字号主题、朗读、批注都在；书架里还能整本离线缓存。"),
    ]

    static func isDone() -> Bool { UserDefaults.standard.bool(forKey: doneKey) }
    static func markDone() { UserDefaults.standard.set(true, forKey: doneKey) }
    /// 设置里的「重看新手引导」
    static func reset() { UserDefaults.standard.removeObject(forKey: doneKey) }
}
