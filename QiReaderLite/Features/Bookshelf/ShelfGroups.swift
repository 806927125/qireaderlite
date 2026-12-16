import SwiftUI

// =============================================================================
// ⭐⭐⭐⭐⭐ **书架分组**（2026-12-16 用户拍板：「书架分组/标签」）⭐⭐⭐⭐⭐
//
//   · 分组名单独持久化（UserDefaults `shelf.groups`）；书属于哪个组存在
//     `LibraryItem.shelfGroup`（Optional ⇒ 旧 library.json 不炸）⭐⭐⭐
//   · 删除分组**只清归属，不删书**（书回到「全部」）⭐⭐⭐
//   · 重命名分组要**同步改所有成员书**的 shelfGroup（不然书就「失踪」了）⭐⭐⭐
// =============================================================================

@MainActor
final class ShelfGroupStore: ObservableObject {
    static let shared = ShelfGroupStore()

    @Published private(set) var names: [String] = []
    private let key = "shelf.groups"

    private init() {
        names = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    /// 新建分组：去首尾空白；空名/重名拒绝（返回 false ⇒ 调用方提示）
    @discardableResult
    func add(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !names.contains(trimmed) else { return false }
        names.append(trimmed)
        persist()
        return true
    }

    /// 重命名：名单 + 所有成员书的归属一起改（书不许「失踪」）
    func rename(_ old: String, to newName: String, library: LibraryStore) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != old, !names.contains(trimmed),
              let idx = names.firstIndex(of: old) else { return }
        names[idx] = trimmed
        persist()
        for item in library.items where item.shelfGroup == old {
            library.update(item.book.id) { $0.shelfGroup = trimmed }
        }
    }

    /// 删除分组：只清归属，**不删书**（书回到「全部」）
    func remove(_ name: String, library: LibraryStore) {
        names.removeAll { $0 == name }
        persist()
        for item in library.items where item.shelfGroup == name {
            library.update(item.book.id) { $0.shelfGroup = nil }
        }
    }

    private func persist() {
        UserDefaults.standard.set(names, forKey: key)
    }
}