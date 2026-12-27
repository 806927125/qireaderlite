import WidgetKit
import SwiftUI

/// ⭐⭐⭐ **桌面小组件**（2026-12-16 用户拍板 · 批5）⭐⭐⭐
///
/// 数据流：App 在书架落盘时把「最近在读」快照写进 App Group 容器
///   （Core/WidgetSnapshot.swift）⇒ WidgetKit 重载时间线 ⇒ 小组件读同一份 JSON。
/// ⚠️ 小组件 target 不含 App 源码 ⇒ 颜色/字体自持（不引用 Theme）
/// ⚠️ 读不到快照（重签没带 App Group / 还没打开过 App）⇒ 显示引导占位，不崩

private let appGroup = "group.com.qireaderlite.shared"
private let snapshotFile = "widget-snapshot.json"

struct ReadingEntry: TimelineEntry {
    let date: Date
    var bookName: String = ""
    var author: String = ""
    var chapterTitle: String = ""
    var chapterIndex: Int = 0
    var bookCount: Int = 0
    var readingCount: Int = 0

    var hasBook: Bool { !bookName.isEmpty }
}

struct ReadingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadingEntry {
        ReadingEntry(date: Date(), bookName: "雪中悍刀行", author: "烽火戏诸侯",
                     chapterTitle: "第一百章 剑开天门", chapterIndex: 99,
                     bookCount: 12, readingCount: 3)
    }

    func getSnapshot(in context: Context, completion: @escaping (ReadingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadingEntry>) -> Void) {
        // 快照由 App 写入时主动 reload ⇒ 这里只兜底每小时刷新一次
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry() -> ReadingEntry {
        var entry = ReadingEntry(date: Date())
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
              let data = try? Data(contentsOf: dir.appendingPathComponent(snapshotFile)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return entry
        }
        entry.bookName = obj["bookName"] as? String ?? ""
        entry.author = obj["author"] as? String ?? ""
        entry.chapterTitle = obj["chapterTitle"] as? String ?? ""
        entry.chapterIndex = obj["chapterIndex"] as? Int ?? 0
        entry.bookCount = obj["bookCount"] as? Int ?? 0
        entry.readingCount = obj["readingCount"] as? Int ?? 0
        return entry
    }
}

struct QingYueWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ReadingEntry

    // 纸墨配色（与 App 的宣纸皮肤同气质；小组件不依赖 App 的 Theme）
    private let ink = Color(red: 0.16, green: 0.15, blue: 0.13)
    private let sub = Color(red: 0.45, green: 0.42, blue: 0.37)
    private let paper = Color(red: 0.97, green: 0.95, blue: 0.90)
    private let accent = Color(red: 0.72, green: 0.30, blue: 0.22)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                Text("轻阅 · 在读")
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .foregroundStyle(sub)
                Spacer(minLength: 0)
            }
            if entry.hasBook {
                Text(entry.bookName)
                    .font(.system(size: 17, weight: .bold, design: .serif))
                    .foregroundStyle(ink)
                    .lineLimit(family == .systemSmall ? 2 : 1)
                if !entry.author.isEmpty {
                    Text(entry.author)
                        .font(.system(size: 11))
                        .foregroundStyle(sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                Text(entry.chapterTitle.isEmpty ? "第 \(entry.chapterIndex + 1) 章" : entry.chapterTitle)
                    .font(.system(size: 12))
                    .foregroundStyle(ink.opacity(0.8))
                    .lineLimit(family == .systemSmall ? 2 : 1)
                if family != .systemSmall {
                    HStack(spacing: 10) {
                        Label("\(entry.bookCount) 本在架", systemImage: "books.vertical")
                        Label("\(entry.readingCount) 本在读", systemImage: "bookmark")
                        Spacer(minLength: 0)
                        Text("第 \(entry.chapterIndex + 1) 章")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(sub)
                }
            } else {
                Spacer(minLength: 0)
                Text("打开轻阅开始阅读")
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(ink)
                Text("读过的书会出现在这里")
                    .font(.system(size: 11))
                    .foregroundStyle(sub)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { paper }
    }
}

struct QingYueReadingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QingYueReadingWidget", provider: ReadingProvider()) { entry in
            QingYueWidgetView(entry: entry)
        }
        .configurationDisplayName("轻阅 · 在读")
        .description("桌面直达最近在读的书与进度")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct QingYueWidgetBundle: WidgetBundle {
    var body: some Widget {
        QingYueReadingWidget()
        // ⭐ 灵动岛 / 锁屏实时活动（build 1048）
        ReaderLiveActivityWidget()
    }
}