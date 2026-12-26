import Foundation

// =============================================================================
// 批注本（ReaderNotesStore）行为探针
//   读/写与 vendor 同 key（reader.annotations）的 JSON ⇒ 纯 Foundation ⇒ 沙盒真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// 用和 vendor ReaderAnnotation 一样的 JSON 形状造数据（模拟阅读器写过批注）
let book = "u://book-note-test"
let id1 = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
let id2 = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
let id3 = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
let raw: [String: [[String: Any]]] = [
    book: [
        ["id": id2.uuidString, "chapter": 2, "offset": 50, "length": 4, "text": "第二章的摘录", "note": "想法二", "createdAt": 700000000.0],
        ["id": id1.uuidString, "chapter": 0, "offset": 120, "length": 6, "text": "第一章靠后的摘录", "note": "", "createdAt": 700000000.0],
        ["id": id3.uuidString, "chapter": 0, "offset": 30, "length": 4, "text": "第一章靠前的摘录", "note": "开头不错", "createdAt": 700000000.0],
        ["id": UUID().uuidString, "chapter": 1, "offset": 0, "length": 0, "text": "   ", "note": "", "createdAt": 700000000.0],
    ],
    "u://other": [
        ["id": UUID().uuidString, "chapter": 0, "offset": 0, "length": 2, "text": "别的书的批注", "note": "", "createdAt": 700000000.0],
    ],
]
UserDefaults.standard.set(try! JSONSerialization.data(withJSONObject: raw), forKey: ReaderNotesStore.key)

// ── 读 ──
let marks = ReaderNotesStore.marks(bookUrl: book)
check(marks.count == 4, "★ 读到这本书 4 条批注（不串到别的书）")
check(marks[0].chapter == 0 && marks[0].offset == 30 && marks[0].text == "第一章靠前的摘录", "★ 排序：同章按章内偏移升序（第一条是 offset 30）")
check(marks[1].offset == 120 && marks[2].chapter == 1 && marks[3].chapter == 2 && marks[3].note == "想法二", "★ 排序：跨章按章号升序（0 → 1 → 2）")
check(marks[1].note == "" && marks[3].createdAt.timeIntervalSinceReferenceDate > 0, "★ 没写想法的 note 为空；createdAt 解出来了")

// ── 改想法 ──
ReaderNotesStore.updateNote(bookUrl: book, id: id1, note: "后来补的想法")
let afterNote = ReaderNotesStore.marks(bookUrl: book)
check(afterNote.first(where: { $0.id == id1 })?.note == "后来补的想法", "★ updateNote 改到同一条（别的字段不动）")
check(ReaderNotesStore.marks(bookUrl: "u://other").count == 1, "★ 改这本书不影响别的书")
ReaderNotesStore.updateNote(bookUrl: book, id: UUID(), note: "不存在")
check(ReaderNotesStore.marks(bookUrl: book).count == 4, "★ 改不存在的 id ⇒ 不添乱")

// ── 删 ──
ReaderNotesStore.remove(bookUrl: book, id: id3)
let afterRemove = ReaderNotesStore.marks(bookUrl: book)
check(afterRemove.count == 3 && !afterRemove.contains(where: { $0.id == id3 }), "★ remove 删掉那一条")
check(ReaderNotesStore.marks(bookUrl: "u://other").count == 1, "★ remove 不动别的书")

// ── 导出 Markdown ──
let full = afterNote
let md = ReaderNotesStore.exportMarkdown(book: "长夜", chapterTitles: ["第1章 开端", "第2章 起程", "第3章 长夜"],
                                          marks: [full[2], full[0], full[1], full[3]])
check(md.hasPrefix("# 《长夜》批注"), "★ 导出以「# 《书名》批注」开头")
check(md.contains("## 第1章 开端") && md.contains("## 第3章 长夜"), "★ 按章分组带章节标题")
check(md.range(of: "## 第1章 开端")!.lowerBound < md.range(of: "## 第3章 长夜")!.lowerBound, "★ 章节按章号顺序（即使传入顺序乱了）")
check(md.contains("> 第一章靠前的摘录") && md.contains("想法：开头不错"), "★ 摘录 > 引用 + 想法一行")
check(md.contains("> 第一章靠后的摘录") && md.contains("想法：后来补的想法"), "★ 后补的想法也导出来")
check(md.range(of: "> 第一章靠前的摘录")!.lowerBound < md.range(of: "> 第一章靠后的摘录")!.lowerBound, "★ 同章按偏移顺序")
check(!md.contains("> \n") && !md.contains(">    \n"), "★ 空白摘录不输出")
check(!md.contains("## 第2章 起程"), "★ 只有空摘录的章 ⇒ 连章标题也不出（不留空标题）")
let mdEmpty = ReaderNotesStore.exportMarkdown(book: "", chapterTitles: [], marks: [])
check(mdEmpty.hasPrefix("# 《未命名》批注"), "★ 空书名兜底「未命名」")
let mdFallback = ReaderNotesStore.exportMarkdown(book: "书", chapterTitles: [], marks: [marks[0]])
check(mdFallback.contains("## 第 1 章"), "★ 没传章节标题 ⇒ 「第 N 章」")
check(mdFallback.hasSuffix("\n"), "★ 导出末尾换行")

// ── 清空本书 ──
ReaderNotesStore.clear(bookUrl: book)
check(ReaderNotesStore.marks(bookUrl: book).isEmpty, "★ clear 清空这本书")
check(ReaderNotesStore.marks(bookUrl: "u://other").count == 1, "★ clear 不动别的书")
check(ReaderNotesStore.loadAll()[book] == nil, "★ 清空后这张书的键也删掉（不占着空数组）")

// ── 坏数据不崩 ──
UserDefaults.standard.set(Data("not json".utf8), forKey: ReaderNotesStore.key)
check(ReaderNotesStore.loadAll().isEmpty, "★ JSON 坏了 ⇒ 当作没有批注（不崩）")
UserDefaults.standard.removeObject(forKey: ReaderNotesStore.key)
check(ReaderNotesStore.marks(bookUrl: book).isEmpty, "★ 没数据 ⇒ 空")
check(ReaderNotesStore.loadAll().isEmpty, "★ 没数据 ⇒ loadAll 空")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
