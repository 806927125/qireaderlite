import SwiftUI

// ⭐⭐⭐ 通知中心（build 1039 · 2026-12-26「全做」清单 P3 第 2 项）⭐⭐⭐
//
// 一块留痕看板：追更 / 换源 / 规则库 / 备份 / 其余提醒，翻记录用
//   · 逻辑在 Core/AppNotice.swift（纯 Foundation ⇒ 沙盒门禁真跑）：合并去重 / 未读 / 已读 / 上限 60
//   · 这文件：落盘仓（ObservableObject → Documents/app_notices.json）+ 通知中心页
//   · 生产者：ShelfUpdateCenter（书架追更，每轮有更新发一条）、BookDetailView.applySourceSwitch（换源成功）

final class NoticeCenter: ObservableObject {
    static let shared = NoticeCenter()

    @Published private(set) var items: [AppNotice] = []
    private var board = NoticeBoard()
    private let fileURL: URL

    init(fileURL: URL = AppPaths.documents.appendingPathComponent("app_notices.json")) {
        self.fileURL = fileURL
        board = NoticeBoard.decode((try? Data(contentsOf: fileURL)) ?? Data())
        items = board.items
    }

    var unreadCount: Int { board.unreadCount }

    @discardableResult
    func post(kind: NoticeKind, title: String, detail: String = "", route: String = "") -> String {
        let id = board.post(kind: kind, title: title, detail: detail, route: route)
        publish()
        return id
    }

    func markRead(_ id: String) { if board.markRead(id: id) { publish() } }
    func markAllRead() { _ = board.markAllRead(); publish() }
    func remove(_ id: String) { if board.remove(id: id) { publish() } }
    func clearAll() { _ = board.clearAll(); publish() }

    private func publish() {
        items = board.items
        try? board.encoded().write(to: fileURL, options: .atomic)
    }
}

/// 通知中心页：列表（未读点 / 图标 / 标题 / 内容 / 时间）+ 全部已读 + 清空
struct NoticeCenterScreen: View {
    @ObservedObject private var center = NoticeCenter.shared

    var body: some View {
        SettingsScreenScaffold(title: "通知中心", subtitle: "追更 / 换源 / 规则库 / 备份的提醒都在这儿留痕") {
            VStack(alignment: .leading, spacing: 0) {
                if center.items.isEmpty {
                    Text("还没有通知")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .padding(.vertical, 16)
                } else {
                    HStack(spacing: 10) {
                        Text("共 \(center.items.count) 条 · \(center.unreadCount) 条未读")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                        Spacer(minLength: 6)
                        Button("全部已读") { center.markAllRead() }
                            .font(.system(size: 12))
                            .disabled(center.unreadCount == 0)
                        Button("清空", role: .destructive) { center.clearAll() }
                            .font(.system(size: 12))
                    }
                    .padding(.vertical, 10)
                    divider
                    ForEach(center.items) { item in
                        row(item)
                        divider
                    }
                }
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)
            Text("同一件事 5 分钟内只留一条（比如一轮追更）；最多留 60 条，老的自动削掉。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ item: AppNotice) -> some View {
        Button {
            center.markRead(item.id)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.kind.icon)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.tagPurple)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 14, weight: item.read ? .regular : .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if !item.detail.isEmpty {
                        Text(item.detail)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(3)
                    }
                    Text(NoticeCenterScreen.relativeTime(item.createdAt))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub.opacity(0.7))
                }
                Spacer(minLength: 6)
                if !item.read {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7).padding(.top, 6)
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("删除", role: .destructive) { center.remove(item.id) }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }

    /// 时间：刚刚 / N 分钟前 / 今天 HH:mm / M月d日
    static func relativeTime(_ ts: Double, now: Double = Date().timeIntervalSince1970) -> String {
        let date = Date(timeIntervalSince1970: ts)
        let diff = now - ts
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60)) 分钟前" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(date) {
            f.dateFormat = "HH:mm"
            return "今天 " + f.string(from: date)
        }
        f.dateFormat = "M月d日 HH:mm"
        return f.string(from: date)
    }
}
