import Foundation

// =============================================================================
// 后台任务看板（build 1038）：入队 / 开跑 / 进度 / 完成 / 暂停 / 继续 / 取消 / 重试 / 历史
//   Core/BackgroundTaskBoard.swift ⇒ 纯 Foundation，沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

var board = BackgroundTaskBoard()
let t0 = 1_800_000_000.0

// ── ① 入队 ──
let id1 = board.enqueue(kind: .speedTest, title: "书源测速", detail: "12 个源", total: 12, now: t0)
check(board.tasks.count == 1, "★ 入队后 1 条")
check(board.task(id: id1)?.state == .queued, "★ 新任务 = 排队中")
check(board.task(id: id1)?.done == 0 && board.task(id: id1)?.fraction == 0, "★ 进度 0")
check(board.activeCount == 1 && board.queuedCount == 1 && board.runningCount == 0, "★ active/queued/running 计数")
check(board.nextRunnable() == id1, "★ 下一个该跑的就是它")
let id2 = board.enqueue(kind: .aiFix, title: "批量修源", total: 3, now: t0 + 1)
check(board.tasks.count == 2, "★ 再入队 1 条")

// ── ② 开跑 / 串行名额 ──
check(board.start(id: id1), "★ 排队 → 跑")
check(board.task(id: id1)?.state == .running, "★ 状态 = 进行中")
check(!board.start(id: id1), "★ 已在跑再 start ⇒ 假")
check(board.nextRunnable() == nil, "★ 串行名额满（1 个在跑）⇒ 下一个不可跑")
check(board.runningCount == 1 && board.queuedCount == 1, "★ 计数：1 跑 1 排队")

// ── ③ 进度（夹到 0…total）──
check(board.progress(id: id1, done: 5), "★ 记进度 5")
check(board.task(id: id1)?.done == 5 && board.task(id: id1)?.fraction == 5.0 / 12.0, "★ 5/12")
check(board.task(id: id1)?.progressText == "5 / 12", "★ 进度文本")
check(board.progress(id: id1, done: 99), "★ 超了也记")
check(board.task(id: id1)?.done == 12, "★ 夹到 total")
check(board.progress(id: id1, done: -3), "★ 负数也记")
check(board.task(id: id1)?.done == 0, "★ 夹到 0")
check(!board.progress(id: id2, done: 1), "★ 排队中的不能记进度")
check(!board.progress(id: "没有这个", done: 1), "★ 不存在的 id ⇒ 假")

// ── ④ 暂停 / 继续 ──
check(board.pause(id: id1), "★ 跑着能暂停")
check(board.task(id: id1)?.state == .paused, "★ 状态 = 已暂停")
check(board.activeCount == 2, "★ 暂停也算 active（还占着名额）")
check(!board.progress(id: id1, done: 3), "★ 暂停中不记进度")
check(board.resume(id: id1), "★ 暂停能继续")
check(board.task(id: id1)?.state == .running, "★ 状态 = 进行中")
check(!board.pause(id: id2), "★ 排队中的不能暂停")

// ── ⑤ 完成 / 失败 ──
check(board.finish(id: id1, ok: true, message: "最快：某某源 320ms", now: t0 + 10), "★ 跑完")
check(board.task(id: id1)?.state == .done, "★ 状态 = 已完成")
check(board.task(id: id1)?.done == 12, "★ 完成时进度补满")
check(board.task(id: id1)?.message == "最快：某某源 320ms", "★ 完成摘要")
check(board.task(id: id1)?.finishedAt == t0 + 10, "★ 结束时间")
check(board.task(id: id1)?.fraction == 1, "★ 进度条走满")
check(board.nextRunnable() == id2, "★ 名额空出来了 ⇒ 排队的那条可跑")
check(board.start(id: id2), "★ 开跑第二条")
check(board.finish(id: id2, ok: false, message: "超时"), "★ 第二条失败")
check(board.task(id: id2)?.state == .failed && board.task(id: id2)?.message == "超时", "★ 状态 = 失败 + 原因")
check(board.activeCount == 0, "★ 都结束了 ⇒ active 0")
check(!board.finish(id: id1, ok: true), "★ 已结束的再 finish ⇒ 假")

// ── ⑥ 重试 / 取消 ──
check(board.retry(id: id2), "★ 失败能重试")
check(board.task(id: id2)?.state == .queued && board.task(id: id2)?.done == 0 && board.task(id: id2)?.message == "", "★ 重试 = 重新排队 + 进度清零 + 清掉原因")
check(board.task(id: id2)?.finishedAt == nil, "★ 重试清结束时间")
check(board.retry(id: id1), "★ 完成也能重跑")
check(board.start(id: id2), "★ 重排后能开跑")
check(board.cancel(id: id2, now: t0 + 20), "★ 跑着能取消")
check(board.task(id: id2)?.state == .cancelled && board.task(id: id2)?.message == "已取消", "★ 状态 = 已取消")
check(!board.cancel(id: id2), "★ 已取消再取消 ⇒ 假")

// ── ⑦ 清历史 / 删除 ──
check(board.remove(id: id1), "★ 删掉一条")
check(board.task(id: id1) == nil, "★ 删完就没了")
check(!board.remove(id: "没有这个"), "★ 删不存在的 ⇒ 假")
var b2 = BackgroundTaskBoard()
for i in 0..<5 { let id = b2.enqueue(kind: .update, title: "追更 \(i)", total: 1, now: t0 + Double(i)); b2.start(id: id); b2.finish(id: id, now: t0 + Double(i) + 1) }
let keep = b2.enqueue(kind: .update, title: "还在跑", total: 1, now: t0 + 10)
b2.start(id: keep)
check(b2.clearFinished() == 5, "★ 清历史清掉 5 条")
check(b2.tasks.count == 1 && b2.task(id: keep)?.state == .running, "★ 在跑的不被清掉")

// ── ⑧ 历史条数上限 ──
var b3 = BackgroundTaskBoard()
var lastIDs: [String] = []
for i in 0..<(BackgroundTaskBoard.historyLimit + 10) {
    let id = b3.enqueue(kind: .speedTest, title: "测速 \(i)", total: 1, now: t0 + Double(i))
    b3.start(id: id)
    b3.finish(id: id, now: t0 + Double(i) + 1)
    lastIDs.append(id)
}
check(b3.tasks.count == BackgroundTaskBoard.historyLimit, "★ 历史最多 \(BackgroundTaskBoard.historyLimit) 条 → \(b3.tasks.count)")
check(b3.task(id: lastIDs.last!) != nil, "★ 最近的那条还在")
check(b3.task(id: lastIDs.first!) == nil, "★ 最老的那条被削掉")

// ── ⑨ 落盘往返 / 坏数据 ──
let data = b2.encoded()
let decodedBoard = BackgroundTaskBoard.decode(data)
check(decodedBoard.tasks.count == b2.tasks.count && decodedBoard.task(id: keep)?.state == .running, "★ 编码→解码往返还在")
check(BackgroundTaskBoard.decode(Data("not json".utf8)).tasks.isEmpty, "★ 坏 JSON ⇒ 空看板（不崩）")

// ── ⑩ 类型 / 状态文案 ──
check(BackgroundTaskKind.allCases.count == 4, "★ 四种类型")
check(BackgroundTaskKind.speedTest.title == "书源测速" && BackgroundTaskKind.aiFix.title == "批量修源", "★ 类型标题")
check(!BackgroundTaskKind.download.serial && BackgroundTaskKind.speedTest.serial, "★ 下载不是串行类型（引擎自己管并发）")
check(BackgroundTaskState.running.title == "进行中" && BackgroundTaskState.cancelled.isActive == false, "★ 状态标题 / isActive")
check(BackgroundTaskState.done.isActive == false && BackgroundTaskState.paused.isActive, "★ 暂停算 active")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
