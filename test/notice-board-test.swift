import Foundation

// =============================================================================
// 通知中心（build 1039）：发 / 合并 / 未读 / 已读 / 删 / 清 / 上限 / 落盘
//   Core/AppNotice.swift ⇒ 纯 Foundation，沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

var board = NoticeBoard()
let t0 = 1_800_000_000.0

// ── ① 发通知 ──
let n1 = board.post(kind: .update, title: "书架追更", detail: "《甲》更新 2 章", now: t0)
check(board.items.count == 1, "★ 发一条 ⇒ 1 条")
check(board.items.first?.id == n1, "★ 新的在最前面")
check(board.items.first?.read == false, "★ 新通知未读")
check(board.unreadCount == 1, "★ 未读 1")
check(board.notice(id: n1)?.createdAt == t0, "★ 时间记上了")
check(board.notice(id: n1)?.title == "书架追更", "★ 标题")
let n2 = board.post(kind: .backup, title: "", detail: "已备份到 WebDAV", now: t0 + 1)
check(board.notice(id: n2)?.title == "备份", "★ 空标题 ⇒ 用类型名")
check(board.items.first?.id == n2, "★ 后发的排前面")

// ── ② 同款合并（5 分钟内同 kind+标题+内容 不重复堆）──
let dup = board.post(kind: .update, title: "书架追更", detail: "《甲》更新 2 章", now: t0 + 100)
check(dup == n1, "★ 5 分钟内重复 ⇒ 返回同一条 id")
check(board.items.count == 2, "★ 没多出条目")
let later = board.post(kind: .update, title: "书架追更", detail: "《甲》更新 2 章", now: t0 + 400)
check(later != n1, "★ 超过 5 分钟 ⇒ 算新的一条")
check(board.items.count == 3, "★ 现在 3 条")
let other = board.post(kind: .update, title: "书架追更", detail: "《乙》更新 1 章", now: t0 + 400)
check(other != n1 && other != later, "★ 内容不同 ⇒ 不合")
// 已读的旧条不再合并
_ = board.markRead(id: later)
let afterRead = board.post(kind: .update, title: "书架追更", detail: "《甲》更新 2 章", now: t0 + 500)
check(afterRead != later, "★ 已读的旧条不参与合并")

// ── ③ 未读 / 已读 ──
var b2 = NoticeBoard()
let a = b2.post(kind: .system, title: "提醒", detail: "一", now: t0)
let b = b2.post(kind: .system, title: "提醒", detail: "二", now: t0 + 1)
let c = b2.post(kind: .system, title: "提醒", detail: "三", now: t0 + 2)
check(b2.unreadCount == 3, "★ 3 条未读")
check(b2.markRead(id: b), "★ 标一条已读")
check(!b2.markRead(id: b), "★ 再标 ⇒ 假（本来就已读）")
check(b2.unreadCount == 2, "★ 未读 2")
check(!b2.markRead(id: "没有这个"), "★ 不存在的 id ⇒ 假")
check(b2.markAllRead() == 2, "★ 全部已读返回 2")
check(b2.unreadCount == 0, "★ 未读 0")
check(b2.markAllRead() == 0, "★ 再全部已读返回 0")

// ── ④ 删 / 清空 ──
check(b2.remove(id: a), "★ 删一条")
check(b2.notice(id: a) == nil && b2.items.count == 2, "★ 删完剩 2")
check(!b2.remove(id: a), "★ 删不存在的 ⇒ 假")
check(b2.clearAll() == 2, "★ 清空返回 2")
check(b2.isEmpty, "★ 清完就空")
check(b2.clearAll() == 0, "★ 空再清 ⇒ 0")

// ── ⑤ 上限（削最老的）──
var b3 = NoticeBoard()
for i in 0..<(NoticeBoard.limit + 15) {
    _ = b3.post(kind: .system, title: "提醒", detail: "第 \(i) 条", now: t0 + Double(i))
}
check(b3.items.count == NoticeBoard.limit, "★ 最多 \(NoticeBoard.limit) 条 → \(b3.items.count)")
check(b3.items.first?.detail == "第 \(NoticeBoard.limit + 14) 条", "★ 最新那条在最前")
check(b3.items.last?.detail == "第 \(NoticeBoard.limit + 14 - (NoticeBoard.limit - 1)) 条", "★ 最老的那些被削掉（末尾 = 第 15 条）")
check(b3.items.last?.detail == "第 15 条", "★ 末尾正好是第 15 条")

// ── ⑥ 落盘 ──
var b4 = NoticeBoard()
let x = b4.post(kind: .patch, title: "规则库已更新", detail: "+3 条补丁", route: "compat", now: t0)
_ = b4.markRead(id: x)
let decoded = NoticeBoard.decode(b4.encoded())
check(decoded.items.count == 1, "★ 编码→解码 还在")
check(decoded.items.first?.read == true && decoded.items.first?.route == "compat", "★ 已读/route 一起保留")
check(decoded.unreadCount == 0, "★ 解码后未读 0")
check(NoticeBoard.decode(Data("not json".utf8)).isEmpty, "★ 坏 JSON ⇒ 空（不崩）")

// ── ⑦ 类型文案 ──
check(NoticeKind.allCases.count == 5, "★ 五种通知")
check(NoticeKind.update.title == "追更" && NoticeKind.sourceFailed.title == "换源" && NoticeKind.backup.title == "备份", "★ 类型标题")
check(NoticeKind.allCases.allSatisfy { !$0.icon.isEmpty }, "★ 每种都有图标")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
