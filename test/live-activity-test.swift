import Foundation

// =============================================================================
// 灵动岛（build 1048）纯逻辑门禁：ReaderLiveProgress（进度 / 文案）
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("FAIL " + m) }
}

check(ReaderLiveProgress.fraction(index: 0, count: 100) == 0.01, "★ 第 1 章 / 100 章 = 0.01")
check(ReaderLiveProgress.fraction(index: 99, count: 100) == 1.0, "★ 最后一章 = 1")
check(ReaderLiveProgress.fraction(index: 5, count: 0) == 0, "★ 没章数 = 0（不除零）")
check(ReaderLiveProgress.fraction(index: -3, count: 10) == 0.1, "★ 负章号当 0 算")
check(ReaderLiveProgress.fraction(index: 200, count: 10) == 1.0, "★ 超上限夹 1")
check(ReaderLiveProgress.fraction(index: 4, count: 10) == 0.5, "★ 第 5 / 10 章 = 0.5")
check(ReaderLiveProgress.text(index: 0, count: 120) == "1/120", "★ 文案 1/120")
check(ReaderLiveProgress.text(index: 2, count: 0) == "3/1", "★ 没章数按 1")
check(ReaderLiveProgress.text(index: -1, count: 5) == "1/5", "★ 负章号当 0")
check(ReaderLiveProgress.bookTitle(" 剑来 ") == "剑来", "★ 书名去空白")
check(ReaderLiveProgress.bookTitle("   ") == "轻阅", "★ 空书名兑底「轻阅」")
check(ReaderLiveProgress.chapterTitle("春风得意", index: 4) == "春风得意", "★ 有章名就用章名")
check(ReaderLiveProgress.chapterTitle("  ", index: 4) == "第 5 章", "★ 空章名兑底「第 N 章」")

print("")
print("通过 " + String(pass) + " / 失败 " + String(fail))
exit(fail == 0 ? 0 : 1)
