import Foundation

// =============================================================================
// AI 整本问答（BookQA）+ 章节摘要存档（ChapterSummaryStore）行为探针
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── keywords ──
check(BookQA.keywords("林默是谁") == ["林默"], "★ 问题抽词：虚词（是）不当关键词 ⇒ 只剩「林默」")
check(BookQA.keywords("Hello WORLD 123 好") == ["hello", "world", "123", "好"], "★ 英文/数字整词转小写 + 单字中文（非停用字）")
let kw2 = BookQA.keywords("这本书讲了什么")
check(kw2.contains("本书") && !kw2.contains("什么") && !kw2.contains("这本"), "★ 中文 2 字滑窗 + 停用字过滤")
check(BookQA.keywords("的了吗").isEmpty, "★ 全是停用字 ⇒ 空")
check(BookQA.keywords("").isEmpty, "★ 空问题 ⇒ 空")
check(BookQA.keywords("林默 林默") == ["林默"], "★ 关键词去重")

// ── pickContext：命中排序 / 片段 / 预算 ──
let chapters: [(index: Int, title: String, text: String)] = [
    (0, "第1章 开端", "林默的旁白：天气很好，什么大事都没有发生。"),
    (1, "第2章 林默登场", "林默走进房间，看了看四周，又走了出去。"),
    (2, "第3章 夜晚", "夜里很静。林默坐在窗前想着白天的事。林默没说话。"),
]
let pick = BookQA.pickContext(chapters: chapters, question: "林默做了什么")
check(pick.chapterIndexes == [1, 2, 0], "★ 命中排序：标题+正文命中(第2章, 4分) > 两处命中(第3章, 2分) > 一处(第1章, 1分)")
check(pick.context.contains("【第 2 章 · 第2章 林默登场】") && pick.context.contains("林默走进房间"), "★ 上下文带章节头 + 命中片段")
check(pick.context.components(separatedBy: "林默").count - 1 >= 3, "★ 第3章两处命中都进上下文")
let small = BookQA.pickContext(chapters: chapters, question: "林默做了什么", budget: 30)
check(small.context.count <= 30 && small.chapterIndexes.count == 1, "★ 预算 30 字：截断到 ≤30 且只取一章")
let none = BookQA.pickContext(chapters: chapters, question: "量子力学", budget: 1000)
check(none.context.isEmpty && none.chapterIndexes.isEmpty, "★ 关键词完全没命中 ⇒ 空上下文（不硬塞无关内容）")
let fb = BookQA.pickContext(chapters: chapters, question: "的了吗", budget: 1000)
check(fb.chapterIndexes == [0, 1, 2], "★ 没关键词（全是虚词）⇒ 兜底取开头的章节（按目录顺序）")
check(fb.context.contains("【第 1 章 · 第1章 开端】"), "★ 兜底上下文带章节头")
let emptyText = BookQA.pickContext(chapters: [(0, "第1章 空", ""), (1, "第2章 有", "林默在这")], question: "林默", budget: 1000)
check(emptyText.chapterIndexes == [1], "★ 空正文的章不入选（只按标题命中又不给内容 ⇒ 跳过）")
let big = String(repeating: "林默林默", count: 3000)
let bigCtx = BookQA.pickContext(chapters: [(0, "大章", big)], question: "林默", budget: 500)
check(bigCtx.context.count <= 500, "★ 超长章节：上下文仍 ≤ 预算")

// ── firstMessages / nextMessages ──
let m1 = BookQA.firstMessages(book: "长夜", author: "林某", context: "【第 1 章 · 开端】\n林默走进房间", question: "林默是谁")
check(m1.count == 2 && m1[0]["role"] == "system" && m1[1]["role"] == "user", "★ 首轮：system + user 两条")
check((m1[0]["content"] ?? "").contains("《长夜》") && (m1[0]["content"] ?? "").contains("不要编造") && (m1[0]["content"] ?? "").contains("林某"), "★ system：书名 / 不编造 / 作者")
check((m1[1]["content"] ?? "").contains("【正文片段】") && (m1[1]["content"] ?? "").contains("林默走进房间") && (m1[1]["content"] ?? "").contains("【问题】"), "★ user：正文片段 + 问题")
let m1e = BookQA.firstMessages(book: "长夜", author: "", context: "", question: "林默是谁")
check((m1e[1]["content"] ?? "").contains("没有找到与问题相关的正文片段"), "★ 空上下文 ⇒ 明说没找到（不塞空片段）")
check(!(m1e[0]["content"] ?? "").contains("作者："), "★ 作者空 ⇒ system 不带作者")
let m2 = BookQA.nextMessages(history: m1, question: "那他后来呢")
check(m2.count == 3 && m2[2]["role"] == "user" && m2[2]["content"] == "那他后来呢", "★ 后续轮：追加 user，历史原样保留")
check(m2[0]["role"] == "system" && m2[1]["role"] == "user", "★ 后续轮：system 仍在最前")
var longHist: [[String: String]] = [["role": "system", "content": "s"]]
for i in 0..<5 {
    longHist.append(["role": "user", "content": "q\(i)"])
    longHist.append(["role": "assistant", "content": "a\(i)"])
}
let m3 = BookQA.nextMessages(history: longHist, question: "最后一句")
check(m3.count <= BookQA.maxHistory, "★ 长对话裁剪到 ≤ maxHistory")
check(m3[0]["role"] == "system" && m3[1]["role"] == "user", "★ 裁剪后仍 system 开头 + user 接上（轮次完整）")
check(m3.last?["content"] == "最后一句", "★ 最后一条是新问题")
let longQ = String(repeating: "问", count: 500)
let m4 = BookQA.nextMessages(history: m1, question: longQ)
check((m4.last?["content"] ?? "").count == BookQA.maxQuestion, "★ 超长提问截到 maxQuestion")

// ── ChapterSummaryStore ──
let bookUrl = "book-qa-test-" + UUID().uuidString
ChapterSummaryStore.clear(bookUrl: bookUrl)
check(ChapterSummaryStore.load(bookUrl: bookUrl).isEmpty, "★ 初始无摘要")
ChapterSummaryStore.save(bookUrl: bookUrl, chapterTitle: "第1章 开端", text: "林默走进房间。", time: 100)
ChapterSummaryStore.save(bookUrl: bookUrl, chapterTitle: "第2章 夜晚", text: "林默坐在窗前。", time: 200)
check(ChapterSummaryStore.load(bookUrl: bookUrl).count == 2, "★ 存 2 条摘要")
ChapterSummaryStore.save(bookUrl: bookUrl, chapterTitle: "第1章 开端", text: "重写后的摘要。", time: 300)
let after = ChapterSummaryStore.load(bookUrl: bookUrl)
check(after.count == 2 && after.first(where: { $0.chapterTitle == "第1章 开端" })?.text == "重写后的摘要。", "★ 同一章再存 ⇒ 覆盖旧的（不重复）")
ChapterSummaryStore.save(bookUrl: bookUrl, chapterTitle: "  ", text: "x")
ChapterSummaryStore.save(bookUrl: bookUrl, chapterTitle: "第3章", text: "   ")
check(ChapterSummaryStore.load(bookUrl: bookUrl).count == 2, "★ 空标题 / 空正文 ⇒ 忽略")
let aligned = ChapterSummaryStore.aligned(summaries: [
    ChapterSummary(chapterTitle: "第2章 夜晚", text: "b", time: 2),
    ChapterSummary(chapterTitle: "第9章 不在目录", text: "z", time: 9),
    ChapterSummary(chapterTitle: "第1章 开端", text: "a", time: 1),
], chapterTitles: ["第1章 开端", "第2章 夜晚", "第3章 新"])
check(aligned.count == 3 && aligned[0].index == 0 && aligned[1].index == 1 && aligned[2].index == nil, "★ 时间线按当前目录顺序排；找不到的排最后（index=nil）")
check(aligned[2].summary.chapterTitle == "第9章 不在目录", "★ 找不到的那条也保留（标注出来给人看）")
ChapterSummaryStore.remove(bookUrl: bookUrl, chapterTitle: "第2章 夜晚")
check(ChapterSummaryStore.load(bookUrl: bookUrl).count == 1, "★ remove 删一条")
ChapterSummaryStore.clear(bookUrl: bookUrl)
check(ChapterSummaryStore.load(bookUrl: bookUrl).isEmpty, "★ clear 清空")

// ── 上限 ──
let limUrl = "book-qa-limit-" + UUID().uuidString
ChapterSummaryStore.clear(bookUrl: limUrl)
for i in 0..<(ChapterSummaryStore.limit + 5) {
    ChapterSummaryStore.save(bookUrl: limUrl, chapterTitle: "章\(i)", text: "摘要\(i)", time: Double(i))
}
let lim = ChapterSummaryStore.load(bookUrl: limUrl)
check(lim.count == ChapterSummaryStore.limit, "★ 超过上限 ⇒ 只留 \(ChapterSummaryStore.limit) 条")
check(lim.first?.chapterTitle == "章5" && lim.last?.chapterTitle == "章\(ChapterSummaryStore.limit + 4)", "★ 丢最旧的、留最新的")
ChapterSummaryStore.clear(bookUrl: limUrl)

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
