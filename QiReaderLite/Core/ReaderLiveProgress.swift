import Foundation

// ⭐⭐⭐ 灵动岛（Live Activity）· 纯逻辑（build 1048）⭐⭐⭐
//
// 一句话：阅读器打开时在锁屏 / 灵动岛显示「书名 + 当前章 + 进度条」
//   ⇒ 这里只管算：进度比例 / 「第几章/共几章」文案
//   ⇒ 纯 Foundation ⇒ 沙盒能真编真测

enum ReaderLiveProgress {
    /// 进度比例 0…1（章序从 1 开始算：第 1 章 / 100 章 = 0.01，最后一章 = 1）
    static func fraction(index: Int, count: Int) -> Double {
        guard count > 0 else { return 0 }
        let done = Double(max(0, index) + 1)
        return min(1, max(0, done / Double(count)))
    }

    /// 「第几章/共几章」：「3/120」
    static func text(index: Int, count: Int) -> String {
        String(max(0, index) + 1) + "/" + String(max(1, count))
    }

    /// 锁屏卡片的标题：书名（空就写「轻阅」）
    static func bookTitle(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "轻阅" : t
    }

    /// 章名（空就以「第 N 章」兑底）
    static func chapterTitle(_ title: String, index: Int) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "第 " + String(max(0, index) + 1) + " 章" : t
    }
}
