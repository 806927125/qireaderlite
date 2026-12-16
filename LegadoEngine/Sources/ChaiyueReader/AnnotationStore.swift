#if os(iOS)
// ⭐⭐⭐⭐⭐ **【改造·新增】划线批注**（2026-12-16 用户拍板：「段落划线批注」）⭐⭐⭐⭐⭐
//
//   · 长按选字菜单「划线」⇒ 存一条批注（书 bookUrl + 章 + 稳定偏移 + 选中文本 + 想法）⭐⭐⭐
//   · 稳定偏移与书签/朗读同一套（TextOffsetMap）⇒ 换字号/重排版后位置仍然对得上 ⭐⭐⭐
//   · 持久化：UserDefaults `reader.annotations`（JSON，按书分组）⭐⭐⭐
//   · 高亮渲染：ReaderModel.spokenRects 把批注矩形并进朗读高亮同一条绘制通道
//     （翻页/滚动两种原生模式都走这条路；网页皮肤模式暂不画高亮，批注列表照常可用）⭐⭐⭐
import Foundation
import Observation

struct ReaderAnnotation: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var chapter: Int
    /// 章内稳定偏移（与书签/朗读同一套口径）
    var offset: Int
    /// 选中文本长度（稳定字符数）
    var length: Int
    var text: String
    var note: String = ""
    var createdAt: Date = Date()
}

@Observable
final class AnnotationStore {
    static let shared = AnnotationStore()

    private static let key = "reader.annotations"
    private(set) var byBook: [String: [ReaderAnnotation]]

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([String: [ReaderAnnotation]].self, from: data) {
            byBook = decoded
        } else {
            byBook = [:]
        }
    }

    func marks(for bookUrl: String) -> [ReaderAnnotation] {
        byBook[bookUrl] ?? []
    }

    func marks(for bookUrl: String, chapter: Int) -> [ReaderAnnotation] {
        (byBook[bookUrl] ?? []).filter { $0.chapter == chapter }
    }

    func add(_ annotation: ReaderAnnotation, for bookUrl: String) {
        byBook[bookUrl, default: []].append(annotation)
        persist()
    }

    func remove(id: UUID, for bookUrl: String) {
        byBook[bookUrl]?.removeAll { $0.id == id }
        persist()
    }

    func updateNote(id: UUID, note: String, for bookUrl: String) {
        guard let idx = byBook[bookUrl]?.firstIndex(where: { $0.id == id }) else { return }
        byBook[bookUrl]?[idx].note = note
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(byBook) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
#endif  // #if os(iOS)
