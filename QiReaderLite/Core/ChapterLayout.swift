import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ 章节整理：排序 / 合并 / 拆分（2026-12-26「全做」P1）⭐⭐⭐⭐⭐
//
//   · 只改**本机目录**（不动书源规则、不改站方）；整理结果按书落一份，可一键恢复原始目录
//   · 合并章：`url` 自描述成员（`qireaderlite-merge://` + base64url(JSON 成员表)）
//     ⇒ **不新增 Codable 字段**（老 library.json / 目录 JSON 解码不受影响；Book.swift 那条坑）⭐⭐⭐
//   · 拆开 = 把合并章解回成员章节；排序 = 按标题数字 / 反转正文章节顺序（卷章原地不动）
//   · 刷新目录（站方加更）⇒ `reconcile` 把整理结果对齐到最新原始目录：
//       还在的章保留整理后的顺序/合并 · 消失的章剔掉 · 新章补进来（反转过的插到最前）
//   · 纯 Foundation（UserDefaults 落盘）⇒ 沙盒 swiftc 真编真跑（见 test/chapter-layout-test.swift）
// =============================================================================

/// 合并章里的一个成员（原始章节的 url + 标题）
struct MergedMember: Codable, Equatable {
    var url: String
    var title: String
}

/// 一本书的目录整理结果（整张目录落盘）
struct ChapterLayout: Codable, Equatable {
    /// 整理后的整张目录（含合并章；index 已重排成 0..<n）
    var chapters: [Chapter]
    /// 是否「反转顺序」过 ⇒ 刷新目录时新章节插到最前（不是末尾）
    var reversed: Bool = false
}

enum ChapterLayoutOps {
    /// 合并章 url 前缀（宿主私有 scheme；Book.normalizeURL 对 qireaderlite: 前缀原样返回）
    static let mergePrefix = "qireaderlite-merge://"

    // MARK: - 合并章自描述 url

    static func isMerged(_ c: Chapter) -> Bool { c.url.hasPrefix(mergePrefix) }

    /// base64url（无 = 号）—— url 里不能出现 + / =
    static func encodeMembers(_ members: [MergedMember]) -> String {
        // ⚠️ 必须 sortedKeys：JSONEncoder 默认键序不稳定 ⇒ 同一组员两次编码出两个 url
        //    ⇒ 落盘/读回后 url 变了 ⇒ 章 id 变、章内进度对不上 ⭐⭐⭐
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(members) else { return "" }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decodeMembers(_ url: String) -> [MergedMember] {
        guard url.hasPrefix(mergePrefix) else { return [] }
        var s = String(url.dropFirst(mergePrefix.count))
        // 补回 base64 的 = 填充
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        s = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let data = Data(base64Encoded: s),
              let members = try? JSONDecoder().decode([MergedMember].self, from: data) else { return [] }
        return members
    }

    static func mergeURL(_ members: [MergedMember]) -> String { mergePrefix + encodeMembers(members) }

    /// 合并后的标题：「首章标题（合并 N 章）」
    static func mergedTitle(_ members: [MergedMember]) -> String {
        let first = (members.first?.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = first.isEmpty ? "合并章节" : first
        return "\(base)（合并 \(members.count) 章）"
    }

    /// 把一个章节展开成成员（合并章 ⇒ 解成员；普通章 ⇒ 自己）
    static func flatten(_ c: Chapter) -> [MergedMember] {
        if isMerged(c) {
            let m = decodeMembers(c.url)
            if !m.isEmpty { return m }
        }
        return [MergedMember(url: c.url, title: c.title)]
    }

    // MARK: - 合并 / 拆分

    /// 合并：`indices` 是**整表下标**（数组位置），必须 ≥2 个、连续、都不是卷
    /// - Returns: 合并后的整张目录（已重排章号）；不满足条件 ⇒ nil
    static func merge(_ chapters: [Chapter], indices: [Int]) -> [Chapter]? {
        let sorted = Array(Set(indices)).sorted()
        guard sorted.count >= 2, sorted.count == indices.count else { return nil }
        guard let first = sorted.first, let last = sorted.last, last < chapters.count else { return nil }
        guard last - first == sorted.count - 1 else { return nil }          // 必须连续
        guard sorted.allSatisfy({ !chapters[$0].isVolume }) else { return nil } // 卷章不参与
        var members: [MergedMember] = []
        for i in sorted { members += flatten(chapters[i]) }
        guard members.count >= 2 else { return nil }
        var merged = Chapter(url: mergeURL(members), title: mergedTitle(members), index: 0)
        merged.isVolume = false
        var out = chapters
        out.replaceSubrange(first...last, with: [merged])
        return renumber(out)
    }

    /// 拆开：把某个合并章还原成成员章节（不是合并章 ⇒ nil）
    static func split(_ chapters: [Chapter], at index: Int) -> [Chapter]? {
        guard chapters.indices.contains(index), isMerged(chapters[index]) else { return nil }
        let members = decodeMembers(chapters[index].url)
        guard members.count >= 2 else { return nil }
        let restored = members.map { Chapter(url: $0.url, title: $0.title, index: 0) }
        var out = chapters
        out.replaceSubrange(index...index, with: restored)
        return renumber(out)
    }

    // MARK: - 排序

    /// 反转正文章节顺序（卷章原地不动）
    static func reversed(_ chapters: [Chapter]) -> [Chapter] {
        let slots = chapters.indices.filter { !chapters[$0].isVolume }
        guard slots.count > 1 else { return renumber(chapters) }
        var out = chapters
        let plain = slots.map { chapters[$0] }
        for (k, slot) in slots.enumerated() { out[slot] = plain[plain.count - 1 - k] }
        return renumber(out)
    }

    /// 标题里的第一个数字（阿拉伯数字优先，其次中文数字）
    static func titleNumber(_ title: String) -> Int? {
        var digits = ""
        for ch in title {
            if ch.isASCII, ch.isNumber { digits.append(ch) }
            else if !digits.isEmpty { break }
        }
        if let n = Int(digits) { return n }
        let cn = Set("零〇一二两三四五六七八九十百千万")
        var run = ""
        for ch in title {
            if cn.contains(ch) { run.append(ch) }
            else if !run.isEmpty { break }
        }
        if !run.isEmpty { return chineseNumber(run) }
        return nil
    }

    /// 中文数字 → Int（十 / 十二 / 一百零三 / 两千三百 / 一万二千）
    static func chineseNumber(_ s: String) -> Int? {
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3,
                                        "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000]
        var total = 0, section = 0, number = 0
        var any = false
        for ch in s {
            if let d = digits[ch] { number = d; any = true }
            else if let u = units[ch] {
                if number == 0 { number = 1 }
                section += number * u
                number = 0
                any = true
            } else if ch == "万" {
                total += (section + number) * 10000
                section = 0
                number = 0
                any = true
            } else { return nil }
        }
        let v = total + section + number
        return (any && v > 0) ? v : nil
    }

    /// 按标题里的数字升序排（稳定：没数字的章节跟着前一章走）
    static func sortedByTitleNumber(_ chapters: [Chapter]) -> [Chapter] {
        let slots = chapters.indices.filter { !chapters[$0].isVolume }
        guard slots.count > 1 else { return renumber(chapters) }
        var items: [(pos: Int, key: Int, c: Chapter)] = []
        var lastNum = 0
        for (pos, slot) in slots.enumerated() {
            let c = chapters[slot]
            if let n = titleNumber(c.title) { lastNum = n }
            items.append((pos, lastNum, c))
        }
        let sorted = items.sorted { a, b in a.key != b.key ? a.key < b.key : a.pos < b.pos }
        var out = chapters
        for (k, slot) in slots.enumerated() { out[slot] = sorted[k].c }
        return renumber(out)
    }

    /// 重排章号：index = 数组位置（0..<n）
    @discardableResult
    static func renumber(_ chapters: [Chapter]) -> [Chapter] {
        var out = chapters
        for i in out.indices { out[i].index = i }
        return out
    }

    // MARK: - 刷新目录后的对齐

    /// 刷新目录后把整理结果对齐到最新原始目录
    ///   · 还在的章节 ⇒ 保留整理后的顺序 / 合并（标题取最新原始目录那份）
    ///   · 消失的章节 ⇒ 剔除；合并组少成员 ⇒ 重算（剩 1 个恢复成普通章）
    ///   · 新增章节 ⇒ reversed 过就插到最前（按反转后的顺序），否则追加到末尾
    static func reconcile(saved: [Chapter], original: [Chapter], reversed: Bool) -> [Chapter] {
        let origPlain = original.filter { !$0.isVolume }
        var origByURL: [String: Chapter] = [:]
        for c in origPlain { origByURL[c.url] = c }
        var used = Set<String>()
        var out: [Chapter] = []
        for c in saved {
            if c.isVolume {
                if let o = original.first(where: { $0.isVolume && $0.url == c.url }) { out.append(o) }
                continue
            }
            if isMerged(c) {
                let members = decodeMembers(c.url).filter { origByURL[$0.url] != nil }
                for m in members { used.insert(m.url) }
                if members.count == 1, let o = origByURL[members[0].url] {
                    out.append(o)
                } else if members.count >= 2 {
                    var mc = Chapter(url: mergeURL(members), title: mergedTitle(members), index: 0)
                    mc.isVolume = false
                    out.append(mc)
                }
            } else if let o = origByURL[c.url] {
                used.insert(c.url)
                out.append(o)
            }
        }
        let fresh = origPlain.filter { !used.contains($0.url) }
        if !fresh.isEmpty {
            out = reversed ? (Array(fresh.reversed()) + out) : (out + fresh)
        }
        // 原始目录里本来就没有任何整理（out 空）⇒ 直接给原始目录
        if out.isEmpty { return original }
        return renumber(out)
    }

    // MARK: - 进度迁移

    /// 某个 url 在（可能整理过的）目录里的**正章节下标**（在合并组里 ⇒ 合并章的下标）
    static func plainIndex(of url: String, in chapters: [Chapter]) -> Int? {
        let plain = chapters.filter { !$0.isVolume }
        if let i = plain.firstIndex(where: { $0.url == url }) { return i }
        for (i, c) in plain.enumerated() where isMerged(c) {
            if decodeMembers(c.url).contains(where: { $0.url == url }) { return i }
        }
        return nil
    }

    /// 整理前的正章节下标 → 整理后的正章节下标（同一章找不到 ⇒ 夹到合法范围内）
    static func remapPlainIndex(from old: [Chapter], to new: [Chapter], oldPlainIndex: Int) -> Int {
        let oldPlain = old.filter { !$0.isVolume }
        let newPlain = new.filter { !$0.isVolume }
        guard !oldPlain.isEmpty, !newPlain.isEmpty else { return 0 }
        let clamped = max(0, min(oldPlainIndex, oldPlain.count - 1))
        if let i = plainIndex(of: oldPlain[clamped].url, in: new) { return i }
        return max(0, min(clamped, newPlain.count - 1))
    }
}

// MARK: - 落盘 + 打开目录时统一入口

enum ChapterLayoutStore {
    static func key(_ bookId: String) -> String { "chapter.layout." + layoutHash(bookId) }

    /// 本地 FNV-1a（私有，避免与 Core 里别的 fnv1aHex 撞名）
    private static func layoutHash(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }

    static func load(bookId: String) -> ChapterLayout? {
        guard let data = UserDefaults.standard.data(forKey: key(bookId)) else { return nil }
        return try? JSONDecoder().decode(ChapterLayout.self, from: data)
    }

    static func save(_ layout: ChapterLayout, bookId: String) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        UserDefaults.standard.set(data, forKey: key(bookId))
    }

    static func clear(bookId: String) {
        UserDefaults.standard.removeObject(forKey: key(bookId))
    }

    /// 打开目录统一入口：有整理结果 ⇒ 对齐最新原始目录；没有 ⇒ 原样返回
    static func apply(saved layout: ChapterLayout?, to original: [Chapter]) -> [Chapter] {
        guard let layout, !layout.chapters.isEmpty, !original.isEmpty else { return original }
        return ChapterLayoutOps.reconcile(saved: layout.chapters, original: original, reversed: layout.reversed)
    }
}
