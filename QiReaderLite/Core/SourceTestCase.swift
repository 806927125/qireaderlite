import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **书源固定用例回归**（2026-12-26 用户：「全做」P0 第 1 件）⭐⭐⭐⭐⭐
//
//   · 给每个书源存几条「固定搜索用例」（关键词）⇒ 改规则 / AI 修源后一键全跑
//   · 每条用例：搜这个词 → 有没有结果 / 首本叫什么 / 耗时 / 报错
//   · 目的：防止「修好搜索、坏了目录」这种回归（改完能立刻知道有没有退步）
//   · 纯 Foundation 存储 + 调 SourceService ⇒ 沙盒可真编真跑 ⭐⭐⭐
// =============================================================================

struct SourceTestCase: Equatable {
    let id: String
    let keyword: String
    let createdAt: Double
}

struct SourceTestCaseResult: Equatable {
    let id: String
    let keyword: String
    let ok: Bool
    let summary: String
    let ms: Int
}

enum SourceTestCaseStore {
    static func key(for url: String) -> String { "source.tests." + fnv1aHex(url) }

    static func load(for url: String) -> [SourceTestCase] {
        guard let raw = UserDefaults.standard.string(forKey: key(for: url)),
              let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var out: [SourceTestCase] = []
        for item in arr {
            guard let kw = item["keyword"] as? String, !kw.isEmpty else { continue }
            let id = (item["id"] as? String) ?? ("c" + fnv1aHex(kw).prefix(10))
            out.append(SourceTestCase(id: id, keyword: kw, createdAt: (item["createdAt"] as? NSNumber)?.doubleValue ?? 0))
        }
        return out
    }

    static func save(_ cases: [SourceTestCase], for url: String) {
        let arr: [[String: Any]] = cases.map { ["id": $0.id, "keyword": $0.keyword, "createdAt": $0.createdAt] }
        guard let data = try? JSONSerialization.data(withJSONObject: arr),
              let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: key(for: url))
    }

    /// 添加一条用例（同关键词不重复）
    @discardableResult
    static func add(for url: String, keyword: String) -> Bool {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return false }
        var list = load(for: url)
        if list.contains(where: { $0.keyword == kw }) { return false }
        list.append(SourceTestCase(id: "c" + String(fnv1aHex(kw).prefix(10)), keyword: kw, createdAt: Date().timeIntervalSince1970))
        save(list, for: url)
        return true
    }

    static func remove(for url: String, id: String) {
        save(load(for: url).filter { $0.id != id }, for: url)
    }

    static func clear(for url: String) {
        UserDefaults.standard.removeObject(forKey: key(for: url))
    }
}

enum SourceTestCaseRunner {
    /// 跑完全部用例（每条独立计时；失败不中断）
    static func runAll(source: BookSource, service: SourceService = .shared) async -> [SourceTestCaseResult] {
        let cases = SourceTestCaseStore.load(for: source.bookSourceUrl)
        var out: [SourceTestCaseResult] = []
        for c in cases {
            let t0 = Date()
            do {
                let books = try await service.search(source: source, keyword: c.keyword, page: 1)
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                if books.isEmpty {
                    out.append(SourceTestCaseResult(id: c.id, keyword: c.keyword, ok: false,
                                                    summary: "0 本", ms: ms))
                } else {
                    out.append(SourceTestCaseResult(id: c.id, keyword: c.keyword, ok: true,
                                                    summary: "\(books.count) 本 · 首本《\(books.first?.name ?? "")》", ms: ms))
                }
            } catch {
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                out.append(SourceTestCaseResult(id: c.id, keyword: c.keyword, ok: false,
                                                summary: error.localizedDescription, ms: ms))
            }
        }
        return out
    }
}
