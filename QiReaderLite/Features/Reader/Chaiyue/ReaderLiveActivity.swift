import ActivityKit
import Foundation

// ⭐⭐⭐ 灵动岛 · 阅读状态 Live Activity（build 1048）⭐⭐⭐
//
// 阅读器打开 ⇒ 锁屏 / 灵动岛出现「书名 + 当前章 + 进度条」；翻章就更新；退出阅读器就结束
//   · 属性类型 ReaderActivityAttributes 在小组件 target 里有一份同名同字段的副本
//     （两个 target 各编一份，ActivityKit 按类型名匹配）
//   · 用户关了系统的实时活动权限 ⇒ areActivitiesEnabled = false ⇒ 这里全部安静跳过

struct ReaderActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var bookName: String
        var chapterTitle: String
        var chapterIndex: Int
        var chapterCount: Int
        /// 进度 0…1（小组件那边自己算，避免跨 target 类型依赖）
        var fraction: Double
    }
    var title: String
}

@MainActor
enum ReaderLiveActivity {
    /// 现在有没有活着的阅读活动
    static var isRunning: Bool { !Activity<ReaderActivityAttributes>.activities.isEmpty }

    static func start(bookName: String, chapterTitle: String, chapterIndex: Int, chapterCount: Int) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = makeState(bookName: bookName, chapterTitle: chapterTitle,
                              chapterIndex: chapterIndex, chapterCount: chapterCount)
        if !Activity<ReaderActivityAttributes>.activities.isEmpty {
            update(chapterTitle: chapterTitle, chapterIndex: chapterIndex, chapterCount: chapterCount)
            return
        }
        let attrs = ReaderActivityAttributes(title: ReaderLiveProgress.bookTitle(bookName))
        _ = try? Activity<ReaderActivityAttributes>.request(
            attributes: attrs,
            content: ActivityContent(state: state, staleDate: nil),
            pushType: nil)
    }

    static func update(chapterTitle: String, chapterIndex: Int, chapterCount: Int) {
        let list = Activity<ReaderActivityAttributes>.activities
        guard !list.isEmpty else { return }
        for activity in list {
            Task { @MainActor in
                var state = activity.content.state
                state.chapterTitle = ReaderLiveProgress.chapterTitle(chapterTitle, index: chapterIndex)
                state.chapterIndex = max(0, chapterIndex)
                state.chapterCount = max(1, chapterCount)
                state.fraction = ReaderLiveProgress.fraction(index: chapterIndex, count: chapterCount)
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    static func end() {
        let list = Activity<ReaderActivityAttributes>.activities
        guard !list.isEmpty else { return }
        for activity in list {
            Task { @MainActor in
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private static func makeState(bookName: String, chapterTitle: String, chapterIndex: Int, chapterCount: Int) -> ReaderActivityAttributes.ContentState {
        ReaderActivityAttributes.ContentState(
            bookName: ReaderLiveProgress.bookTitle(bookName),
            chapterTitle: ReaderLiveProgress.chapterTitle(chapterTitle, index: chapterIndex),
            chapterIndex: max(0, chapterIndex),
            chapterCount: max(1, chapterCount),
            fraction: ReaderLiveProgress.fraction(index: chapterIndex, count: chapterCount))
    }
}
