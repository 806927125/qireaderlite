import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **P1 质量三件套**（2026-12-26「全做」P1）⭐⭐⭐⭐⭐
//   · 目录体检 TocCheck：重复章节 / 空章节名 / 只有 1 章
//   · 正文完整性 ContentCheck：字数偏短 / 重复段落 / 结尾截断
//   · 搜索容错 SearchTolerance：全角转半角 / 去多余空白 / 大小写 + 变体重试
//   纯 Foundation ⇒ 沙盒真编真跑，门禁能真验 ⭐⭐⭐
// =============================================================================

enum TocCheck {
    /// 目录体检：返回发现的问题（空 = 没问题）
    static func check(_ chapters: [Chapter]) -> [String] {
        if chapters.isEmpty { return ["目录为空"] }
        var out: [String] = []
        var seenURL = Set<String>()
        var dupURL = 0
        var emptyTitle = 0
        var emptyURL = 0
        for c in chapters {
            let u = c.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let t = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { emptyTitle += 1 }
            if u.isEmpty { emptyURL += 1 } else if !seenURL.insert(u).inserted { dupURL += 1 }
        }
        if dupURL > 0 { out.append("重复章节 \(dupURL) 条") }
        if emptyTitle > 0 { out.append("空章节名 \(emptyTitle) 条") }
        if emptyURL > 0 { out.append("空章节地址 \(emptyURL) 条") }
        if chapters.count == 1 { out.append("只有 1 章（可能目录没抓全）") }
        return out
    }
}

enum ContentCheck {
    /// 正文完整性检查：返回发现的问题（空 = 没问题）
    static func check(text: String) -> [String] {
        var out: [String] = []
        let n = text.count
        if n < 200 { out.append("正文偏短（\(n) 字）") }
        let paras = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 12 }
        if paras.count >= 6 {
            let uniq = Set(paras).count
            if Double(uniq) / Double(paras.count) < 0.5 {
                out.append("重复段落偏多（可能混了广告/重复抓取）")
            }
        }
        let endMarks = Set("。！？.!?\"”」』…)")
        if let last = paras.last, last.count < 10, let lc = last.last, !endMarks.contains(lc) {
            out.append("结尾疑似截断")
        }
        return out
    }
}

enum SearchTolerance {
    /// 归一化：全角转半角 / 全角空格 / 合并空白 / 小写
    static func normalize(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            if u.value >= 0xFF01 && u.value <= 0xFF5E, let c = UnicodeScalar(u.value - 0xFEE0) {
                out.unicodeScalars.append(c)
            } else if u.value == 0x3000 {
                out.append(" ")
            } else {
                out.unicodeScalars.append(u)
            }
        }
        let collapsed = out.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.lowercased().trimmingCharacters(in: .whitespaces)
    }

    /// 变体（用于「原关键词搜不到时重试」）：归一化版 / 去空格版（去重、排除与原文相同的）
    static func variants(_ keyword: String) -> [String] {
        var out: [String] = []
        let n = normalize(keyword)
        if !n.isEmpty && n != keyword { out.append(n) }
        let noSpace = n.replacingOccurrences(of: " ", with: "")
        if !noSpace.isEmpty && noSpace != n && noSpace != keyword { out.append(noSpace) }
        return out
    }
}
