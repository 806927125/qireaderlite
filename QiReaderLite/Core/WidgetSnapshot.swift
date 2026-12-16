import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// ⭐⭐⭐ **桌面小组件快照**（2026-12-16 用户拍板 · 批5）⭐⭐⭐
///
/// App 侧唯一职责：书架每次落盘时，把「最近在读」写进 App Group 容器 + 让 WidgetKit 重载。
/// 小组件（QiReaderLiteWidget/QingYueWidget.swift）读同一份 JSON。
/// ⚠️ 拿不到 App Group 容器（重签没带 entitlement）⇒ 静默跳过，不影响书架落盘
enum WidgetSnapshot {
    static let appGroup = "group.com.qireaderlite.shared"
    static let fileName = "widget-snapshot.json"

    @MainActor
    static func update(items: [LibraryItem]) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return }
        let recent = items
            .filter { $0.lastReadAt != nil }
            .sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }
        var payload: [String: Any] = [
            "bookCount": items.count,
            "readingCount": recent.count,
            "updatedAt": ISO8601DateFormatter().string(from: Date()),
        ]
        if let it = recent.first {
            payload["bookName"] = it.book.name
            payload["author"] = it.book.author
            payload["chapterTitle"] = it.book.lastChapter
            payload["chapterIndex"] = it.lastChapterIndex
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        try? data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}