import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **抓包快照 / 离线回放**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
//
//   · 把规则调试器真抓到的那份响应正文存下来（每个源最多 20 条）
//   · 以后站点改版/断网也能拿这份快照**离线回放**规则（走引擎 evalRule，不联网）
//   · 存成文件（Caches/qr-captures/），不占 UserDefaults
// =============================================================================

struct CaptureItem: Equatable {
    let id: String
    let sourceURL: String
    let url: String
    let finalURL: String
    let status: String
    let body: String
    let time: Double
}

enum CaptureStore {
    static let limit = 20

    static func dir() -> URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let d = base.appendingPathComponent("qr-captures", isDirectory: true)
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    static func load(for sourceURL: String) -> [CaptureItem] {
        guard let d = dir(), let files = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) else { return [] }
        var out: [CaptureItem] = []
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (o["sourceURL"] as? String) == sourceURL else { continue }
            out.append(CaptureItem(id: (o["id"] as? String) ?? f.lastPathComponent,
                                   sourceURL: sourceURL,
                                   url: (o["url"] as? String) ?? "",
                                   finalURL: (o["finalURL"] as? String) ?? "",
                                   status: (o["status"] as? String) ?? "",
                                   body: (o["body"] as? String) ?? "",
                                   time: (o["time"] as? NSNumber)?.doubleValue ?? 0))
        }
        return out.sorted { $0.time > $1.time }
    }

    /// 保存一份快照（body 空 ⇒ 不存；同 url+body 不重复存）；返回是否新增
    @discardableResult
    static func add(sourceURL: String, url: String, finalURL: String, status: String, body: String) -> Bool {
        guard !body.isEmpty, let d = dir() else { return false }
        let existing = load(for: sourceURL)
        if existing.contains(where: { $0.url == url && $0.body == body }) { return false }
        let trimmed = body.count > 200_000 ? String(body.prefix(200_000)) : body
        let t = Date().timeIntervalSince1970
        let id = fnv1aHex(sourceURL + "|" + url + "|" + String(Int(t)))
        let o: [String: Any] = ["id": id, "sourceURL": sourceURL, "url": url, "finalURL": finalURL,
                                "status": status, "body": trimmed, "time": t]
        guard let data = try? JSONSerialization.data(withJSONObject: o) else { return false }
        let file = d.appendingPathComponent(id + ".json")
        try? data.write(to: file, options: .atomic)
        // 超上限：删最旧的
        let all = load(for: sourceURL)
        if all.count > limit {
            for old in all.suffix(all.count - limit) {
                try? FileManager.default.removeItem(at: d.appendingPathComponent(old.id + ".json"))
            }
        }
        return true
    }

    static func remove(id: String) {
        guard let d = dir() else { return }
        try? FileManager.default.removeItem(at: d.appendingPathComponent(id + ".json"))
    }

    static func clear(for sourceURL: String) {
        guard let d = dir() else { return }
        for c in load(for: sourceURL) {
            try? FileManager.default.removeItem(at: d.appendingPathComponent(c.id + ".json"))
        }
    }
}
