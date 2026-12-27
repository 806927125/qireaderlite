import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

// ⭐⭐⭐ Spotlight 索引（build 1047 · P4 第 8 项）⭐⭐⭐
//
// 把书架上的书索引进系统搜索（Spotlight）⇒ 搜书名 / 作者能出轻阅的条目，点一下回 App 开书
//   · 私密书架的书不索引（本来就不露脸）
//   · 点结果的回跳在 App 的 onContinueUserActivity 里：取 bookId ⇒ AppRouter.openBook

@MainActor
enum SpotlightIndexer {
    static let domain = "com.qireaderlite.bookshelf"
    /// 上次索引了多少本（诊断 / 门禁用）
    static var lastCount = 0

    static func reindex(_ items: [LibraryItem]) {
        let searchable: [CSSearchableItem] = items.filter { !$0.inPrivateShelf }.map { item in
            let attrs = CSSearchableItemAttributeSet(contentType: UTType.text)
            attrs.title = item.book.name
            attrs.creator = item.book.author
            attrs.keywords = [item.book.name, item.book.author]
            attrs.contentDescription = [item.book.sourceName, item.book.lastChapter,
                                        "第 " + String(item.lastChapterIndex + 1) + " 章"]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            return CSSearchableItem(uniqueIdentifier: item.book.id, domainIdentifier: domain, attributeSet: attrs)
        }
        CSSearchableIndex.default().indexSearchableItems(searchable) { _ in }
        lastCount = searchable.count
    }
}
