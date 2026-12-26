#if canImport(JavaScriptCore) && !os(Linux)
import Foundation

// ⭐⭐⭐ 影视来源的对外服务（build 1027）⭐⭐⭐
//
// 把「模块的方法」包成 async Swift 接口：
//   categories(sourceId)            → 分类胶囊
//   catalogPage(sourceId, page, cat)→ 分类列表（带 hasMore）
//   search(sourceId, page, keyword) → 搜索
//   detail(sourceId, dramaId)       → 详情 + 选集
//   resolveMedia(sourceId, dramaId, chapterId) → 播放地址（带多线路 variants）
//
// ⚠️ 所有调用都套在同一个**串行队列**上：JS 执行 + 同步网络都在那里，不阻塞主线程

final class VideoSourceService {
    static let shared = VideoSourceService()

    private let runtime = VideoJSRuntime.shared

    /// 可用的影视来源（已剔除红果/黄果系）
    var modules: [VideoModuleEntry] { runtime.modules() }

    func module(_ id: String) -> VideoModuleEntry? { runtime.module(id) }

    private func run<T>(_ body: @escaping () throws -> T) async throws -> T {
        let queue = runtime.queue
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try body()) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func dictionary(_ any: Any?) -> [String: Any] {
        if let dict = any as? [String: Any] { return dict }
        if let dict = any as? NSDictionary {
            var out: [String: Any] = [:]
            for (key, value) in dict { out["\(key)"] = value }
            return out
        }
        return [:]
    }

    private func rows(_ any: Any?) -> [[String: Any]] {
        guard let list = any as? [Any] else { return [] }
        return list.map { dictionary($0) }
    }

    // MARK: 分类

    func categories(sourceId: String) async -> [VideoCategory] {
        let raw = try? await run { try self.runtime.invoke(sourceId: sourceId, method: "categories", args: []) }
        var out: [VideoCategory] = []
        var seen = Set<String>()
        for row in rows(raw) {
            let id = VideoJSON.string(row["id"])
            let name = VideoJSON.string(row["name"])
            guard !name.isEmpty, seen.insert(id + "|" + name).inserted else { continue }
            out.append(VideoCategory(id: id, name: name))
        }
        return out
    }

    // MARK: 列表 / 搜索

    func catalog(sourceId: String, page: Int, category: String) async throws -> VideoCatalogPage {
        let raw = try await run {
            try self.runtime.invoke(sourceId: sourceId, method: "catalogPage", args: [page, category])
        }
        return VideoCatalogPage(json: dictionary(raw), source: sourceId)
    }

    func search(sourceId: String, page: Int, keyword: String) async throws -> VideoCatalogPage {
        let raw = try await run {
            try self.runtime.invoke(sourceId: sourceId, method: "search", args: [page, keyword])
        }
        return VideoCatalogPage(json: dictionary(raw), source: sourceId)
    }

    // MARK: 详情 / 播放

    func detail(sourceId: String, rawId: String) async throws -> VideoDetail {
        let raw = try await run {
            try self.runtime.invoke(sourceId: sourceId, method: "detail", args: [rawId])
        }
        let payload = dictionary(raw)
        guard let drama = VideoDrama(json: dictionary(payload["drama"]), source: sourceId) else {
            throw VideoSourceError.message("这个来源没有返回片子信息")
        }
        let chapters = rows(payload["chapters"]).enumerated().compactMap { index, row in
            VideoChapter(json: row, fallbackIndex: index + 1)
        }
        return VideoDetail(drama: drama, chapters: chapters)
    }

    func media(sourceId: String, dramaId: String, chapterId: String) async throws -> VideoMedia? {
        let task: [String: Any] = [
            "dramaId": dramaId,
            "chapter": ["id": chapterId, "source": sourceId],
        ]
        let raw = try await run {
            try self.runtime.invoke(sourceId: sourceId, method: "resolveMedia", args: [task])
        }
        return VideoMedia(json: dictionary(raw))
    }
}
#endif
