import Foundation

// =============================================================================
// 书内搜索（BookTextSearch）+ 缓存大小格式化 行为探针
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── find：中文命中 / 次数 / 片段 ──
let text = "凌晨三点，林默站在窗前。雨还在下。林默想起那个约定：林默说过一定会回来。"
let r1 = BookTextSearch.find(in: text, keyword: "林默")
check(r1.count == 3, "★ 中文关键词命中 3 次（count=3）")
check(r1.snippets.count == 2, "★ 片段最多 limit=2 个")
check(r1.snippets.first?.contains("林默") == true, "★ 片段里带关键词")
check(r1.snippets.first?.hasSuffix("…") == true, "★ 后面还有内容 ⇒ 加后省略号")
let deep = BookTextSearch.find(in: String(repeating: "甲", count: 50) + "关键词" + String(repeating: "乙", count: 50), keyword: "关键词", context: 10)
check(deep.snippets.first?.hasPrefix("…") == true && deep.snippets.first?.hasSuffix("…") == true, "★ 前后都截断 ⇒ 两端都加省略号")
let tail = BookTextSearch.find(in: "开头就是关键词", keyword: "开头")
check(tail.snippets.first?.hasPrefix("…") == false, "★ 从章首开始命中 ⇒ 不加前省略号")
check(tail.count == 1 && tail.snippets.first?.contains("开头") == true, "★ 命中一次")

// ── 换行压成空格 ──
let nl = BookTextSearch.find(in: "第一行\n关键词\n第三行", keyword: "关键词", context: 20)
check(nl.snippets.first?.contains("\n") == false && nl.snippets.first?.contains(" ") == true, "★ 片段里换行压成空格")
check(nl.snippets.first?.contains("第一行") == true && nl.snippets.first?.contains("第三行") == true, "★ 片段保留前后文")

// ── 英文不区分大小写 ──
let en = BookTextSearch.find(in: "Hello world, HELLO again, hello!", keyword: "hello")
check(en.count == 3, "★ 英文不区分大小写（3 次）")

// ── 空关键词 / 无命中 ──
check(BookTextSearch.find(in: text, keyword: "   ").count == 0, "★ 空关键词 ⇒ 0")
check(BookTextSearch.find(in: text, keyword: "不存在").count == 0, "★ 查不到 ⇒ 0")
check(BookTextSearch.find(in: "", keyword: "林默").count == 0, "★ 空正文 ⇒ 0")
check(BookTextSearch.find(in: text, keyword: "林默", limit: 0).snippets.isEmpty, "★ limit=0 ⇒ 不给片段")

// ── search：多章 / 标题命中 / 顺序 / 下标 ──
let hits = BookTextSearch.search(chapters: [
    (index: 0, title: "第1章 开端", text: "这是第一章，没有关键词。"),
    (index: 1, title: "第2章 林默", text: "正文里也没有。"),
    (index: 2, title: "第3章 长夜", text: "林默来了，林默又走了。"),
    (index: 3, title: "第4章 破晓", text: ""),
], keyword: "林默")
check(hits.count == 2, "★ 3+1 章里命中 2 章")
check(hits[0].chapterIndex == 1 && hits[0].count == 1 && hits[0].snippet == "第2章 林默", "★ 标题命中：片段 = 标题、count=1")
check(hits[1].chapterIndex == 2 && hits[1].count == 2 && (hits[1].snippet.contains("林默")), "★ 正文命中：count=2（标题没中）")
check(hits[1].title == "第3章 长夜", "★ 标题带回来（UI 用）")
let both = BookTextSearch.search(chapters: [(index: 5, title: "第5章 林默归来", text: "林默回来了")], keyword: "林默")
check(both.count == 1 && both[0].count == 2, "★ 标题 + 正文都命中 ⇒ count=2")
check(BookTextSearch.search(chapters: [(index: 0, title: "a", text: "b")], keyword: "  ").isEmpty, "★ 空关键词 ⇒ 空结果")

// ── humanSize ──
check(BookTextSearch.humanSize(0) == "0 B", "★ 0 B")
check(BookTextSearch.humanSize(1023) == "1023 B", "★ 1023 B")
check(BookTextSearch.humanSize(1024) == "1.0 KB", "★ 1024 ⇒ 1.0 KB")
check(BookTextSearch.humanSize(1536) == "1.5 KB", "★ 1536 ⇒ 1.5 KB")
check(BookTextSearch.humanSize(1024 * 1024) == "1.0 MB", "★ 1MB ⇒ 1.0 MB")
check(BookTextSearch.humanSize(1024 * 1024 * 1024) == "1.00 GB", "★ 1GB ⇒ 1.00 GB")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
