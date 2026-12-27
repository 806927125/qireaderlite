import ActivityKit
import WidgetKit
import SwiftUI

// ⭐⭐⭐ 灵动岛 / 锁屏实时活动（build 1048）⭐⭐⭐
//
// 阅读器打开时在锁屏 + 灵动岛显示：书名 / 当前章 / 进度条
//   · 本 target 不含 App 源码 ⇒ 属性类型自己带一份（与 App 侧同名同字段）
//   · 颜色自己带（与小组件同纸墨色），不引用 App 的 Theme

struct ReaderActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var bookName: String
        var chapterTitle: String
        var chapterIndex: Int
        var chapterCount: Int
        var fraction: Double
    }
    var title: String
}

struct ReaderLiveActivityWidget: Widget {
    private let ink = Color(red: 0.16, green: 0.15, blue: 0.13)
    private let sub = Color(red: 0.45, green: 0.42, blue: 0.37)
    private let paper = Color(red: 0.97, green: 0.95, blue: 0.90)
    private let accent = Color(red: 0.72, green: 0.30, blue: 0.22)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReaderActivityAttributes.self) { context in
            // 锁屏 / 横幅
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(context.state.bookName)
                        .font(.system(size: 13, weight: .semibold, design: .serif))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(String(max(0, context.state.chapterIndex) + 1) + "/" + String(max(1, context.state.chapterCount)))
                        .font(.system(size: 11))
                        .foregroundStyle(sub)
                }
                Text(context.state.chapterTitle)
                    .font(.system(size: 12))
                    .foregroundStyle(sub)
                    .lineLimit(1)
                ProgressView(value: min(1, max(0, context.state.fraction)))
                    .tint(accent)
            }
            .padding(14)
            .activityBackgroundTint(paper)
            .activitySystemActionForegroundColor(ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "book.closed.fill")
                        .foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(String(max(0, context.state.chapterIndex) + 1) + "/" + String(max(1, context.state.chapterCount)))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(sub)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.bookName)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.chapterTitle)
                            .font(.system(size: 12))
                            .foregroundStyle(sub)
                            .lineLimit(1)
                        ProgressView(value: min(1, max(0, context.state.fraction)))
                            .tint(accent)
                    }
                }
            } compactLeading: {
                Image(systemName: "book.closed.fill")
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text(String(max(0, context.state.chapterIndex) + 1))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ink)
            } minimal: {
                Image(systemName: "book.closed.fill")
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}
