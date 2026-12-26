import Foundation

// =============================================================================
// 章节整理（排序 / 合并 / 拆分 / 刷新对齐 / 进度迁移）行为探针
//   纯 Foundation（ChapterLayout.swift + Book.swift）⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

func ch(_ title: String, _ url: String, volume: Bool = false) -> Chapter {
    var c = Chapter(url: url, title: title, index: 0)
    c.isVolume = volume
    return c
}

let base: [Chapter] = [
    ch("第一卷", "vol://1", volume: true),
    ch("第1章 开端", "u://1"),
    ch("第2章 起程", "u://2"),
    ch("第3章 长夜", "u://3"),
    ch("第4章 破晓", "u://4"),
]
let plain = base.filter { !$0.isVolume }

// ── 合并 ──
let merged = ChapterLayoutOps.merge(base, indices: [1, 2, 3])
check(merged != nil, "★ 相邻 3 章（整表下标 1...3）可合并")
check(merged?.count == 3, "★ 5 章（含 1 卷）合并 3 章后剩 3 条（1 卷 + 1 合并 + 1 原章）")
check(merged?[1].isVolume == false && ChapterLayoutOps.isMerged(merged?[1] ?? plain[0]), "★ 合并章落在原位置且是合并章")
check((merged?[1].title ?? "").contains("第1章 开端") && (merged?[1].title ?? "").contains("合并 3 章"), "★ 合并标题 = 首章标题（合并 N 章）")
let members = ChapterLayoutOps.decodeMembers(merged?[1].url ?? "")
check(members.count == 3 && members[0].url == "u://1" && members[2].title == "第3章 长夜", "★ 合并章 url 自描述 3 个成员（url + 标题）")
check(merged?[2].url == "u://4" && merged?[2].index == 2, "★ 后面的章跟着前移 + 章号重排（index=2）")
check(ChapterLayoutOps.merge(base, indices: [1, 3]) == nil, "★ 不连续的 2 章 ⇒ 不能合并")
check(ChapterLayoutOps.merge(base, indices: [1]) == nil, "★ 只选 1 章 ⇒ 不能合并")
check(ChapterLayoutOps.merge(base, indices: [0, 1]) == nil, "★ 含卷章 ⇒ 不能合并")
check(ChapterLayoutOps.merge(base, indices: [3, 4, 9]) == nil, "★ 越界 ⇒ 不能合并")
check(ChapterLayoutOps.merge(base, indices: [1, 1, 2]) == nil, "★ 重复下标 ⇒ 不能合并")

// ── 嵌套合并（合并章再合并）──
if let m1 = ChapterLayoutOps.merge(base, indices: [1, 2]),
   let m2 = ChapterLayoutOps.merge(m1, indices: [1, 2]) {
    let mm = ChapterLayoutOps.decodeMembers(m2[1].url)
    check(mm.count == 3 && mm.map { $0.url } == ["u://1", "u://2", "u://3"], "★ 合并章再合并 ⇒ 成员摊平（不嵌套）")
} else {
    check(false, "★ 合并章再合并 ⇒ 成员摊平（不嵌套）")
}

// ── 拆分 ──
if let merged {
    let split = ChapterLayoutOps.split(merged, at: 1)
    check(split?.count == 5, "★ 拆开合并章 ⇒ 回到 5 条（含卷）")
    check(split?[1].url == "u://1" && split?[2].url == "u://2" && split?[3].url == "u://3", "★ 拆开后原序恢复 3 个成员")
    check(split?[3].title == "第3章 长夜" && split?[4].url == "u://4" && split?[4].index == 4, "★ 拆开后标题恢复 + 章号重排")
    check(ChapterLayoutOps.split(base, at: 1) == nil, "★ 普通章不能拆")
    check(ChapterLayoutOps.split(merged, at: 0) == nil, "★ 卷章不能拆")
}

// ── 反转（卷章原地不动）──
let rev = ChapterLayoutOps.reversed(base)
check(rev[0].isVolume && rev[0].url == "vol://1", "★ 反转：卷章留在原位")
check(rev[1].url == "u://4" && rev[2].url == "u://3" && rev[4].url == "u://1", "★ 反转：正文章节倒过来")
check(rev.map { $0.index } == [0, 1, 2, 3, 4], "★ 反转后章号连续")
check(ChapterLayoutOps.reversed(rev).map { $0.url } == base.map { $0.url }, "★ 反转两次回到原样")

// ── 按标题数字排序 ──
let messy: [Chapter] = [
    ch("第10章 十", "m://10"), ch("第2章 二", "m://2"), ch("第1章 一", "m://1"),
]
let sorted = ChapterLayoutOps.sortedByTitleNumber(messy)
check(sorted.map { $0.url } == ["m://1", "m://2", "m://10"], "★ 按数字排序：1 < 2 < 10（不是字符串序）")
let withFront: [Chapter] = [ch("序章", "f://0"), ch("第2章 二", "f://2"), ch("第1章 一", "f://1")]
check(ChapterLayoutOps.sortedByTitleNumber(withFront).map { $0.url } == ["f://0", "f://1", "f://2"], "★ 没数字的序章在最前 ⇒ 当 0 排最前")
let withExtra: [Chapter] = [ch("第1章", "e://1"), ch("番外", "e://x"), ch("第2章", "e://2")]
check(ChapterLayoutOps.sortedByTitleNumber(withExtra).map { $0.url } == ["e://1", "e://x", "e://2"], "★ 没数字的「番外」跟着前一章（稳定，不乱跑）")
let cn: [Chapter] = [ch("第十二章", "c://12"), ch("第三章", "c://3"), ch("第一百零三章", "c://103")]
check(ChapterLayoutOps.sortedByTitleNumber(cn).map { $0.url } == ["c://3", "c://12", "c://103"], "★ 中文数字也认（三 < 十二 < 一百零三）")
check(ChapterLayoutOps.titleNumber("第两千三百章") == 2300 && ChapterLayoutOps.titleNumber("第三十章") == 30, "★ 中文数字：两千三百 / 三十")
check(ChapterLayoutOps.titleNumber("楔子") == nil && ChapterLayoutOps.chineseNumber("零") == nil, "★ 没数字 ⇒ nil（零不算）")
let noNum: [Chapter] = [ch("楔子", "n://0"), ch("正文", "n://1")]
check(ChapterLayoutOps.sortedByTitleNumber(noNum).map { $0.url } == ["n://0", "n://1"], "★ 都没数字 ⇒ 保持原序（稳定）")

// ── 刷新目录对齐 ──
let originalV2: [Chapter] = [
    ch("第一卷", "vol://1", volume: true),
    ch("第1章 开端", "u://1"), ch("第2章 起程", "u://2"), ch("第3章 长夜", "u://3"),
    ch("第4章 破晓", "u://4"), ch("第5章 新", "u://5"), ch("第6章 更新", "u://6"),
]
if let merged {
    let rec = ChapterLayoutOps.reconcile(saved: merged, original: originalV2, reversed: false)
    check(rec.count == 5, "★ 刷新对齐：卷 + 合并组 + 第4章 + 新增 2 章 = 5 条")
    check(rec[0].isVolume && rec[1].url.hasPrefix(ChapterLayoutOps.mergePrefix), "★ 刷新对齐：卷原位、合并组原位")
    check(rec[3].url == "u://5" && rec[4].url == "u://6", "★ 刷新对齐：新增章节追加到末尾（原序）")
    check(rec.map { $0.index } == [0, 1, 2, 3, 4], "★ 刷新对齐：章号重排")
    let basePlain: [Chapter] = [ch("第1章 开端", "u://1"), ch("第2章 起程", "u://2"), ch("第3章 长夜", "u://3"), ch("第4章 破晓", "u://4")]
    let mergedPlain = ChapterLayoutOps.merge(basePlain, indices: [0, 1, 2]) ?? []
    let recRev = ChapterLayoutOps.reconcile(saved: ChapterLayoutOps.reversed(mergedPlain),
                                            original: Array(originalV2.dropFirst()), reversed: true)
    check(recRev[0].url == "u://6" && recRev[1].url == "u://5", "★ 反转布局 + 新章插到最前（106, 105 …）")
    check(recRev[2].url == "u://4" && ChapterLayoutOps.isMerged(recRev[3]), "★ 反转布局：4 章后是合并组（1-3）")
    let v3: [Chapter] = [ch("第1章 开端", "u://1"), ch("第2章 起程", "u://2"), ch("第4章 破晓", "u://4")]
    let rec3 = ChapterLayoutOps.reconcile(saved: merged, original: v3, reversed: false)
    let ms = ChapterLayoutOps.decodeMembers(rec3[0].url)
    check(ChapterLayoutOps.isMerged(rec3[0]) && ms.count == 2 && ms.map { $0.url } == ["u://1", "u://2"], "★ 合并组少 1 个成员 ⇒ 按剩的 2 个重算")
    let v4: [Chapter] = [ch("第1章 开端", "u://1"), ch("第4章 破晓", "u://4")]
    let rec4 = ChapterLayoutOps.reconcile(saved: merged, original: v4, reversed: false)
    check(!ChapterLayoutOps.isMerged(rec4[0]) && rec4[0].url == "u://1" && rec4[1].url == "u://4", "★ 合并组只剩 1 个成员 ⇒ 恢复成普通章")
    let rec0 = ChapterLayoutOps.reconcile(saved: merged, original: [], reversed: false)
    check(rec0.isEmpty, "★ 原始目录为空 ⇒ 对齐结果为空（交给调用方兜底）")
}

// ── 进度迁移 ──
if let merged {
    let newIdx = ChapterLayoutOps.remapPlainIndex(from: base, to: merged, oldPlainIndex: 2)
    check(newIdx == 0, "★ 进度迁移：原第 3 章并进了合并章 ⇒ 落在合并章下标 0")
    let idx4 = ChapterLayoutOps.remapPlainIndex(from: base, to: merged, oldPlainIndex: 3)
    check(idx4 == 1, "★ 进度迁移：原第 4 章 ⇒ 合并后下标 1")
    check(ChapterLayoutOps.plainIndex(of: "u://2", in: merged) == 0, "★ 合并组里的成员 url ⇒ 找到合并章下标")
    check(ChapterLayoutOps.remapPlainIndex(from: base, to: merged, oldPlainIndex: 99) == 1, "★ 越界旧下标 ⇒ 夹到最后一章")
}

// ── 落盘 ──
let testId = "test-book-" + UUID().uuidString
ChapterLayoutStore.clear(bookId: testId)
check(ChapterLayoutStore.load(bookId: testId) == nil, "★ 初始无整理记录")
if let merged {
    ChapterLayoutStore.save(ChapterLayout(chapters: merged, reversed: true), bookId: testId)
    let loaded = ChapterLayoutStore.load(bookId: testId)
    check(loaded?.chapters == merged && loaded?.reversed == true, "★ 整理结果落盘 / 读回一致")
    let applied = ChapterLayoutStore.apply(saved: loaded, to: base)
    check(applied.map { $0.url } == merged.map { $0.url }, "★ apply(saved:to:) 对齐最新目录")
    ChapterLayoutStore.clear(bookId: testId)
    check(ChapterLayoutStore.load(bookId: testId) == nil, "★ clear 清掉整理记录")
}
check(ChapterLayoutStore.apply(saved: nil, to: base).map { $0.url } == base.map { $0.url }, "★ 没整理记录 ⇒ 原样返回")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
