import Foundation

// ⭐⭐⭐ 通知中心（build 1039 · 2026-12-26「全做」清单 P3 第 2 项）⭐⭐⭐
//
// 一条通知 = 一件事发生了（追更 / 源失效换源 / 补丁更新 / 备份完成 / 其余提醒），给人翻记录用
//   · 新通知插最前面；同 kind + 同标题 + 同内容 在 5 分钟内**不重复堆**（同一轮追更只留一条）
//   · 未读数、已读、删一条、全部已读、清空、最多留 60 条（削最老的）
//   · 纯 Foundation（只存不算 UI）⇒ Linux 沙盒能真编真测；宿主仓/页面在 Features/Settings/NoticeCenterScreen.swift

enum NoticeKind: String, Codable, CaseIterable {
    case update, sourceFailed, patch, backup, system

    var title: String {
        switch self {
        case .update: return "追更"
        case .sourceFailed: return "换源"
        case .patch: return "规则库"
        case .backup: return "备份"
        case .system: return "提醒"
        }
    }

    var icon: String {
        switch self {
        case .update: return "arrow.triangle.2.circlepath"
        case .sourceFailed: return "arrow.triangle.swap"
        case .patch: return "shippingbox"
        case .backup: return "externaldrive"
        case .system: return "bell"
        }
    }
}

struct AppNotice: Codable, Identifiable, Equatable {
    let id: String
    var kind: NoticeKind
    var title: String
    var detail: String
    var createdAt: Double
    var read: Bool
    /// 点进去要跳的地方（书 id 之类）；空 = 不跳
    var route: String
}

struct NoticeBoard: Codable, Equatable {
    private(set) var items: [AppNotice] = []

    /// 最多留多少条（删最老的）
    static let limit = 60
    /// 同款通知在这个时间窗（秒）内不重复堆
    static let mergeWindow: Double = 300

    var unreadCount: Int { items.filter { !$0.read }.count }
    var isEmpty: Bool { items.isEmpty }

    func notice(id: String) -> AppNotice? { items.first { $0.id == id } }

    /// 发一条通知；5 分钟内同 kind+标题+内容的那条还在 ⇒ 不新增（返回它的 id）
    @discardableResult
    mutating func post(kind: NoticeKind, title: String, detail: String = "", route: String = "",
                       now: Double = Date().timeIntervalSince1970, id: String? = nil) -> String {
        let t = title.isEmpty ? kind.title : title
        let merged = items.first { item in
            item.kind == kind && item.title == t && item.detail == detail && !item.read
                && now >= item.createdAt && now - item.createdAt <= NoticeBoard.mergeWindow
        }
        if let merged { return merged.id }
        let notice = AppNotice(id: id ?? UUID().uuidString, kind: kind, title: t, detail: detail,
                               createdAt: now, read: false, route: route)
        items.insert(notice, at: 0)
        prune()
        return notice.id
    }

    @discardableResult
    mutating func markRead(id: String) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), !items[i].read else { return false }
        items[i].read = true
        return true
    }

    /// 全部已读；返回这次标了几条
    @discardableResult
    mutating func markAllRead() -> Int {
        var count = 0
        for i in items.indices where !items[i].read { items[i].read = true; count += 1 }
        return count
    }

    @discardableResult
    mutating func remove(id: String) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: i)
        return true
    }

    @discardableResult
    mutating func clearAll() -> Int {
        let n = items.count
        items.removeAll()
        return n
    }

    /// 超过上限 ⇒ 削最老的（末尾）
    mutating func prune(limit: Int = NoticeBoard.limit) {
        guard items.count > limit else { return }
        items.removeLast(items.count - limit)
    }

    // MARK: 落盘

    static func decode(_ data: Data) -> NoticeBoard {
        guard let board = try? JSONDecoder().decode(NoticeBoard.self, from: data) else { return NoticeBoard() }
        return board
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }
}