import Foundation

// ⭐⭐⭐ 手写批注的纯逻辑（build 1034）⭐⭐⭐
//
// 用法：阅读器里点「更多 → 手写批注」⇒ 整页盖一层画板（手指画）⇒ 点「完成」存下来
//   ⇒ 以后翻回这一页会看到笔迹（只读，不拦点按）
//
// 坐标：**归一化到 0…1**（相对整个阅读层宽高）⇒ 换字号/换机型位置会漂一点，但不会丢
// 键：书 + 章号 + **本页稳定起点偏移**（跟进度/书签同一套偏移 ⇒ 字号变了只要还落在这段就认得）
//
// ⚠️ 纯 Foundation（只存不画）⇒ Linux 沙盒能真编真测；画的那一层在 Features/Reader/Chaiyue/InkNoteLayer.swift

/// 一个笔迹点（0…1）
struct InkPoint: Codable, Hashable {
    var x: Double
    var y: Double
}

/// 一「笔」（从按下到抬起）
struct InkStroke: Codable, Hashable {
    var points: [InkPoint]
    /// 线宽（按屏宽的比例存的：0…1）⇒ 换屏不用改
    var width: Double
    /// 0 墨黑 / 1 朱红 / 2 靛蓝
    var color: Int

    /// 至少两个点才算一笔（点一下不算）
    var isDrawable: Bool { points.count >= 2 }
}

enum InkNoteCore {
    /// 键的分隔符（书 id 里本来就带 ?? ⇒ 用一个不会冲突的竖线）
    static let separator = "|"
    /// 一页最多留多少笔（防无限累积把 json 吹大）
    static let maxStrokesPerPage = 400
    /// 一笔最多留多少个点（画得快也够用；超过就丢中间点）
    static let maxPointsPerStroke = 4000
    /// 去抖阈值：相邻两点离得太近（小于这个距离）就不记
    static let minDistance = 0.0025

    // MARK: 键

    static func key(book: String, chapter: Int, startOffset: Int) -> String {
        "\(book)\(separator)\(chapter)\(separator)\(max(0, startOffset))"
    }

    /// 把键拆回去（门禁/排查用；拆不出来 ⇒ nil）
    static func parseKey(_ key: String) -> (book: String, chapter: Int, startOffset: Int)? {
        let parts = key.components(separatedBy: separator)
        guard parts.count >= 3, let chapter = Int(parts[parts.count - 2]),
              let offset = Int(parts[parts.count - 1]), chapter >= 0, offset >= 0 else { return nil }
        let book = parts.dropLast(2).joined(separator: separator)
        guard !book.isEmpty else { return nil }
        return (book, chapter, offset)
    }

    // MARK: 落盘

    static func decode(_ data: Data) -> [String: [InkStroke]] {
        guard let map = try? JSONDecoder().decode([String: [InkStroke]].self, from: data) else { return [:] }
        // 空页/空键不要（不然 json 越存越大）
        return map.filter { !$0.key.isEmpty && !$0.value.isEmpty }
    }

    static func encode(_ map: [String: [InkStroke]]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(map)) ?? Data()
    }

    // MARK: 几何

    static func clamp(_ point: InkPoint) -> InkPoint {
        InkPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
    }

    /// 采样去抖：手指一抖就会冒出成串的每一帧点 ⇒ 只留「离上一个点够远」的
    static func simplify(_ points: [InkPoint], minDistance: Double = InkNoteCore.minDistance) -> [InkPoint] {
        guard !points.isEmpty else { return [] }
        var out: [InkPoint] = []
        out.reserveCapacity(points.count)
        let limit = minDistance * minDistance
        for raw in points {
            let p = clamp(raw)
            if let last = out.last {
                let dx = p.x - last.x
                let dy = p.y - last.y
                if dx * dx + dy * dy < limit { continue }
            }
            out.append(p)
        }
        // 只点了一下（或抖得太近）⇒ 笔画至少两点才画得出来
        if let first = out.first, out.count == 1 { out.append(first) }
        return out.count > maxPointsPerStroke ? Array(out.prefix(maxPointsPerStroke)) : out
    }

    // MARK: 增删

    /// 加一笔（顺手归一化 + 去抖 + 限长）；返回有没有真的加进去
    @discardableResult
    static func append(_ stroke: InkStroke, to map: inout [String: [InkStroke]], key: String) -> Bool {
        guard !key.isEmpty else { return false }
        let clean = InkStroke(points: simplify(stroke.points), width: max(0.001, min(0.05, stroke.width)), color: stroke.color)
        guard clean.isDrawable else { return false }
        var list = map[key] ?? []
        list.append(clean)
        if list.count > maxStrokesPerPage { list.removeFirst(list.count - maxStrokesPerPage) }
        map[key] = list
        return true
    }

    /// 撤销最后一笔；撤完为空 ⇒ 把键删掉（不留空数组）
    @discardableResult
    static func undoLast(_ map: inout [String: [InkStroke]], key: String) -> Bool {
        guard var list = map[key], !list.isEmpty else { return false }
        list.removeLast()
        if list.isEmpty { map.removeValue(forKey: key) } else { map[key] = list }
        return true
    }

    /// 清空这一页；清完为空 ⇒ 删键
    @discardableResult
    static func clear(_ map: inout [String: [InkStroke]], key: String) -> Bool {
        guard map[key] != nil else { return false }
        map.removeValue(forKey: key)
        return true
    }

    /// 有多少页有笔迹（门禁/清缓存提示用）
    static func pageCount(_ map: [String: [InkStroke]]) -> Int {
        map.values.filter { !$0.isEmpty }.count
    }

    /// 整本书的页数（换书后清本书笔迹用）
    static func removeBook(_ book: String, from map: inout [String: [InkStroke]]) -> Int {
        let prefix = book + separator
        let keys = map.keys.filter { $0.hasPrefix(prefix) }
        for k in keys { map.removeValue(forKey: k) }
        return keys.count
    }
}
